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
