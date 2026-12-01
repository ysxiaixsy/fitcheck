const { before, after, test } = require('node:test');
const fs = require('node:fs');
const { randomUUID } = require('node:crypto');
const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require('@firebase/rules-unit-testing');
const {
  doc,
  setDoc,
  getDoc,
  updateDoc,
  deleteDoc,
  serverTimestamp,
  Timestamp,
  arrayUnion,
  runTransaction,
} = require('firebase/firestore');

let env;
const ownerId = `plan-owner-${randomUUID()}`;
const once = {
  occasionId: 'church',
  startDate: '2026-10-11',
  endDate: '2026-10-11',
  period: 'morning',
  repeat: 'once',
  weekdays: [],
  repeatUntil: null,
  topId: null,
  bottomId: null,
  shoesId: 'white-sneakers',
  fragranceId: null,
  skipDates: [],
  createdAt: Timestamp.fromMillis(1_790_000_000_000),
};
const weekly = {
  ...once,
  period: 'allDay',
  repeat: 'weekly',
  weekdays: [7],
  repeatUntil: '2026-12-20',
};
const trip = { ...once, period: 'allDay', endDate: '2026-10-24' };

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-fitcheck',
    firestore: {
      host: '127.0.0.1',
      port: 8080,
      rules: fs.readFileSync('firestore.rules', 'utf8'),
    },
  });
});

after(async () => { await env?.cleanup(); });

function plan(db, id = 'plan') {
  return doc(db, `users/${ownerId}/plans/${id}`);
}

test('only the owner can read, create, change, and delete plans', async () => {
  const owner = env.authenticatedContext(ownerId).firestore();
  const other = env.authenticatedContext('plan-other').firestore();
  const guest = env.unauthenticatedContext().firestore();

  await assertSucceeds(setDoc(plan(owner), { ...once, createdAt: serverTimestamp() }));
  await assertSucceeds(getDoc(plan(owner)));
  await assertSucceeds(updateDoc(plan(owner), { period: 'evening' }));
  await assertSucceeds(updateDoc(plan(owner), { skipDates: arrayUnion('2026-10-11') }));
  for (const db of [other, guest]) {
    await assertFails(getDoc(plan(db)));
    await assertFails(setDoc(plan(db, 'theirs'), once));
    await assertFails(updateDoc(plan(db), { period: 'allDay' }));
    await assertFails(deleteDoc(plan(db)));
  }
  await assertSucceeds(deleteDoc(plan(owner)));
});

test('valid one-day, range, and repeating plans can be saved', async () => {
  const owner = env.authenticatedContext(ownerId).firestore();
  for (const [id, record] of [
    ['once', once],
    ['trip', trip],
    ['weekly', weekly],
    ['forever', { ...weekly, repeatUntil: null, weekdays: [1, 3, 7] }],
    ['chosen', { ...once, topId: 't', bottomId: 'b', fragranceId: 'f' }],
    // A plan without an occasion stores the reserved ID 'any'.
    ['no-occasion', { ...once, occasionId: 'any' }],
    ['skips', { ...weekly, skipDates: Array.from({ length: 366 }, () => '2026-10-18') }],
  ]) {
    await assertSucceeds(setDoc(plan(owner, id), record));
  }
});

test('plans require the exact schema and valid values', async () => {
  const owner = env.authenticatedContext(ownerId).firestore();
  const invalid = [
    { ...once, unrelated: true },
    { ...once, occasionId: '' },
    { ...once, occasionId: 'a/b' },
    { ...once, startDate: '2026-1-11' },
    { ...once, endDate: 'tomorrow' },
    { ...once, endDate: '2026-10-10' },
    { ...once, period: 'night' },
    { ...once, repeat: 'daily' },
    { ...once, weekdays: [7] },
    { ...once, repeatUntil: '2026-12-20' },
    { ...weekly, endDate: '2026-10-12' },
    { ...weekly, weekdays: [] },
    { ...weekly, weekdays: [0] },
    { ...weekly, weekdays: [8] },
    { ...weekly, weekdays: 'sunday' },
    { ...weekly, repeatUntil: '2026-10-10' },
    { ...weekly, repeatUntil: 'later' },
    { ...once, skipDates: 'none' },
    { ...once, skipDates: Array.from({ length: 367 }, () => '2026-10-18') },
    { ...once, createdAt: '2026-10-01' },
  ];
  for (const key of ['topId', 'bottomId', 'shoesId', 'fragranceId']) {
    for (const value of ['', 42, '.', '..', 'nested/id', 'x'.repeat(1501)]) {
      invalid.push({ ...once, [key]: value });
    }
  }
  for (const key of Object.keys(once)) {
    const missing = { ...once };
    delete missing[key];
    invalid.push(missing);
  }
  for (const record of invalid) {
    await assertFails(setDoc(plan(owner, 'invalid'), record));
  }
});

test('a plan keeps its creation time', async () => {
  const owner = env.authenticatedContext(ownerId).firestore();
  const reference = plan(owner, 'kept');
  await assertSucceeds(setDoc(reference, once));
  await assertFails(updateDoc(reference, { createdAt: Timestamp.fromMillis(1) }));
  await assertFails(setDoc(reference, { ...once, createdAt: serverTimestamp() }));
  await assertSucceeds(setDoc(reference, { ...once, period: 'afternoon' }));
});

// Mirrors FirestorePlanRepository.restore: read the plan in a transaction,
// update it if it still exists, otherwise re-create it with its creation time.
function restore(db, reference, fields, createdAt) {
  return runTransaction(db, async (transaction) => {
    const snapshot = await transaction.get(reference);
    if (snapshot.exists()) {
      transaction.update(reference, fields);
    } else {
      transaction.set(reference, { ...fields, createdAt });
    }
  });
}

test('Undo brings back a deleted plan with its original creation time', async () => {
  const owner = env.authenticatedContext(ownerId).firestore();
  const other = env.authenticatedContext('plan-other').firestore();
  const reference = plan(owner, 'restored');
  const { createdAt: _, ...fields } = weekly;
  await assertSucceeds(setDoc(reference, { ...fields, createdAt: serverTimestamp() }));
  const stored = (await getDoc(reference)).data().createdAt;
  // The app reads the stored time as a DateTime and writes it back as a
  // client Timestamp, losing anything finer than the platform's precision.
  const original = Timestamp.fromMillis(stored.toMillis());
  await assertSucceeds(deleteDoc(reference));

  // Why Undo used to fail: an update of the missing plan is denied (the
  // rule reads its stored createdAt), so the error is permission-denied,
  // not the not-found the old code waited for before re-creating it.
  await assertFails(updateDoc(reference, fields));
  // Reading the missing plan is allowed, so the transaction can check first.
  await assertSucceeds(getDoc(reference));

  // Nobody else can restore into the owner's plans, before or after.
  await assertFails(setDoc(plan(other, 'restored'), { ...fields, createdAt: original }));
  await assertFails(restore(other, plan(other, 'restored'), fields, original));

  await assertSucceeds(restore(owner, reference, fields, original));
  const restored = (await getDoc(reference)).data();
  if (restored.createdAt.toMillis() !== original.toMillis()) {
    throw new Error('The restored plan lost its creation time.');
  }

  // Undo of "Only this day" updates the plan and keeps its creation time.
  await assertSucceeds(updateDoc(reference, { skipDates: arrayUnion('2026-10-18') }));
  await assertSucceeds(restore(owner, reference, fields, Timestamp.fromMillis(1)));
  const unskipped = (await getDoc(reference)).data();
  if (unskipped.skipDates.length !== 0
    || unskipped.createdAt.toMillis() !== original.toMillis()) {
    throw new Error('Undo of a skipped day changed the wrong fields.');
  }
  await assertFails(restore(other, plan(other, 'restored'), fields, original));
});
