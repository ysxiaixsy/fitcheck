const { before, after, test } = require('node:test');
const fs = require('node:fs');
const { randomUUID } = require('node:crypto');
const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require('@firebase/rules-unit-testing');
const {
  doc, setDoc, getDoc, updateDoc, deleteDoc, deleteField, serverTimestamp, Timestamp,
} = require('firebase/firestore');

let env;
const ownerId = `outfit-owner-${randomUUID()}`;
const suggestion = {
  date: '2026-11-03',
  topId: 'navy-polo',
  bottomId: 'black-trousers',
  shoesId: 'white-sneakers',
  occasionId: 'school',
  reason: 'Clean pieces for school.',
  worn: false,
};

// What wear() stores for undo: each piece's lastWorn before and count after.
const undo = {
  'navy-polo': { lastWorn: null, wearsSinceWash: 1 },
  'black-trousers': { lastWorn: '2026-11-01T08:00:00.000Z', wearsSinceWash: 2 },
  'white-sneakers': { lastWorn: null, wearsSinceWash: 1 },
};
const wearNow = () => ({ worn: true, wornAt: serverTimestamp(), undo });
const undoWear = { worn: false, wornAt: deleteField(), undo: deleteField() };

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

function outfit(db, date = suggestion.date) {
  return doc(db, `users/${ownerId}/outfits/${date}`);
}

test('only the owner can read, create, change, and delete an unworn outfit', async () => {
  const owner = env.authenticatedContext(ownerId).firestore();
  const other = env.authenticatedContext('outfit-other').firestore();
  const guest = env.unauthenticatedContext().firestore();
  const reference = outfit(owner);

  await assertSucceeds(setDoc(reference, suggestion));
  await assertSucceeds(getDoc(reference));
  await assertSucceeds(updateDoc(reference, { topId: 'blue-shirt' }));
  await assertSucceeds(updateDoc(reference, { reason: 'x' }));
  for (const db of [other, guest]) {
    await assertFails(getDoc(outfit(db)));
    await assertFails(setDoc(outfit(db, '2026-11-04'), { ...suggestion, date: '2026-11-04' }));
    await assertFails(updateDoc(outfit(db), { reason: 'Changed by someone else.' }));
    await assertFails(deleteDoc(outfit(db)));
  }
  await assertSucceeds(deleteDoc(reference));
});

test('outfits require the exact schema, matching date key, and valid field values', async () => {
  const owner = env.authenticatedContext(ownerId).firestore();
  const reference = outfit(owner);
  const invalidRecords = [
    { ...suggestion, date: '2026-11-04' },
    { ...suggestion, topId: suggestion.bottomId },
    { ...suggestion, topId: suggestion.shoesId },
    { ...suggestion, bottomId: suggestion.shoesId },
    { ...suggestion, reason: '' },
    { ...suggestion, reason: 42 },
    { ...suggestion, reason: 'x'.repeat(501) },
    { ...suggestion, reason: 'First line\nSecond line' },
    { ...suggestion, reason: 'First line\rSecond line' },
    { ...suggestion, worn: 'false' },
    { ...suggestion, unrelated: true },
  ];
  for (const key of ['topId', 'bottomId', 'shoesId', 'occasionId']) {
    for (const value of ['', null, 42, '.', '..', 'nested/id', 'x'.repeat(1501)]) {
      invalidRecords.push({ ...suggestion, [key]: value });
    }
  }
  for (const key of Object.keys(suggestion)) {
    const missingField = { ...suggestion };
    delete missingField[key];
    invalidRecords.push(missingField);
  }
  for (const record of invalidRecords) {
    await assertFails(setDoc(reference, record));
  }
  for (const date of ['2026-1-03', '2026-11-3', 'not-a-date']) {
    await assertFails(setDoc(outfit(owner, date), { ...suggestion, date }));
  }
  await assertSucceeds(setDoc(reference, {
    ...suggestion,
    topId: 't'.repeat(1500),
    bottomId: 'b'.repeat(1500),
    shoesId: 's'.repeat(1500),
    occasionId: 'o'.repeat(1500),
    reason: 'x'.repeat(500),
  }));
  await assertSucceeds(deleteDoc(reference));
});

test('an outfit picked without an occasion stores any and can be worn', async () => {
  const owner = env.authenticatedContext(ownerId).firestore();
  const reference = outfit(owner, '2026-11-05');
  const anyOutfit = {
    ...suggestion,
    date: '2026-11-05',
    occasionId: 'any',
    reason: 'Clean pieces that match: all casual.',
  };
  await assertSucceeds(setDoc(reference, anyOutfit));
  await assertSucceeds(updateDoc(reference, wearNow()));
});

test('recording an outfit as worn prevents reverting, replacing, or deleting it', async () => {
  const owner = env.authenticatedContext(ownerId).firestore();
  const reference = outfit(owner);
  await assertSucceeds(setDoc(reference, suggestion));
  await assertSucceeds(updateDoc(reference, wearNow()));
  await assertSucceeds(getDoc(reference));
  await assertFails(updateDoc(reference, { worn: false }));
  await assertFails(updateDoc(reference, { topId: 'another-top' }));
  await assertFails(updateDoc(reference, { bottomId: 'another-bottom' }));
  await assertFails(updateDoc(reference, { shoesId: 'another-pair' }));
  await assertFails(updateDoc(reference, { occasionId: 'work' }));
  await assertFails(updateDoc(reference, { reason: 'Another reason.' }));
  // Writing the same outfit back unworn is an undo; another outfit is not.
  await assertFails(setDoc(reference, { ...suggestion, topId: 'another-top' }));
  await assertFails(deleteDoc(reference));
});

test('period outfits use a suffixed ID that matches their date and period', async () => {
  const owner = env.authenticatedContext(ownerId).firestore();
  const other = env.authenticatedContext('outfit-other').firestore();
  const morning = { ...suggestion, period: 'morning' };
  await assertSucceeds(setDoc(outfit(owner, '2026-11-05_morning'), { ...morning, date: '2026-11-05' }));
  await assertSucceeds(setDoc(outfit(owner, '2026-11-05_evening'), {
    ...morning, date: '2026-11-05', period: 'evening',
  }));
  await assertFails(getDoc(outfit(other, '2026-11-05_morning')));
  for (const [id, record] of [
    ['2026-11-06_morning', { ...morning, date: '2026-11-07' }],
    ['2026-11-06_morning', { ...morning, date: '2026-11-06', period: 'evening' }],
    ['2026-11-06_morning', { ...suggestion, date: '2026-11-06' }],
    ['2026-11-06', { ...morning, date: '2026-11-06' }],
    ['2026-11-06_allDay', { ...morning, date: '2026-11-06', period: 'allDay' }],
    ['2026-11-06_night', { ...morning, date: '2026-11-06', period: 'night' }],
    ['2026-11-06_morning_x', { ...morning, date: '2026-11-06' }],
  ]) {
    await assertFails(setDoc(outfit(owner, id), record));
  }
  const worn = outfit(owner, '2026-11-05_morning');
  await assertSucceeds(updateDoc(worn, wearNow()));
  await assertFails(updateDoc(worn, { topId: 'another-top' }));
  await assertFails(deleteDoc(worn));
});

test('a worn write records the server time and valid undo data', async () => {
  const owner = env.authenticatedContext(ownerId).firestore();
  const reference = outfit(owner, '2026-11-08');
  const record = { ...suggestion, date: '2026-11-08' };
  await assertSucceeds(setDoc(reference, record));
  for (const change of [
    { worn: true },
    { worn: true, undo },
    { worn: true, wornAt: Timestamp.fromMillis(Date.now() - 60000), undo },
    { worn: true, wornAt: serverTimestamp(), undo: { 'navy-polo': undo['navy-polo'] } },
    { worn: true, wornAt: serverTimestamp(), undo: { ...undo, 'navy-polo': { lastWorn: null, wearsSinceWash: 0 } } },
    { worn: true, wornAt: serverTimestamp(), undo: { ...undo, 'navy-polo': { lastWorn: 5, wearsSinceWash: 1 } } },
    { worn: false, wornAt: serverTimestamp() },
    { undo },
  ]) {
    await assertFails(updateDoc(reference, change));
  }
  // Creating a record already worn follows the same rule.
  await assertFails(setDoc(outfit(owner, '2026-11-09'), { ...suggestion, date: '2026-11-09', worn: true }));
  await assertSucceeds(setDoc(outfit(owner, '2026-11-09'), {
    ...suggestion, date: '2026-11-09', worn: true, wornAt: serverTimestamp(), undo,
  }));
  await assertSucceeds(updateDoc(reference, wearNow()));
});

test('a wear can be undone once, by its owner, within 24 hours', async () => {
  const owner = env.authenticatedContext(ownerId).firestore();
  const other = env.authenticatedContext('outfit-other').firestore();
  const hoursAgo = hours => Timestamp.fromMillis(Date.now() - hours * 3600 * 1000);
  async function seedWorn(id, wornAt, extra = {}) {
    await env.withSecurityRulesDisabled(async context => {
      await setDoc(doc(context.firestore(), `users/${ownerId}/outfits/${id}`), {
        ...suggestion, date: id.slice(0, 10), worn: true, wornAt, undo, ...extra,
      });
    });
    return outfit(owner, id);
  }

  const recent = await seedWorn('2026-11-10', hoursAgo(1));
  await assertFails(updateDoc(outfit(other, '2026-11-10'), undoWear));
  for (const change of [
    { topId: 'another-top' }, { bottomId: 'another-bottom' }, { shoesId: 'another-pair' },
    { occasionId: 'work' }, { reason: 'Another reason.' }, { date: '2026-11-11' },
  ]) {
    await assertFails(updateDoc(recent, { ...undoWear, ...change }));
  }
  await assertFails(updateDoc(recent, { worn: false }));
  await assertFails(deleteDoc(recent));
  await assertSucceeds(updateDoc(recent, undoWear));
  // Unworn again: editable, wearable, and deletable like any suggestion.
  await assertSucceeds(updateDoc(recent, { topId: 'blue-shirt' }));
  await assertSucceeds(deleteDoc(recent));

  const morning = await seedWorn('2026-11-10_morning', hoursAgo(2), { period: 'morning' });
  await assertSucceeds(updateDoc(morning, undoWear));

  const old = await seedWorn('2026-11-12', hoursAgo(25));
  await assertFails(updateDoc(old, undoWear));
  await assertFails(deleteDoc(old));

  // Records worn before undo existed have no wornAt and stay worn.
  await env.withSecurityRulesDisabled(async context => {
    await setDoc(doc(context.firestore(), `users/${ownerId}/outfits/2026-11-13`), {
      ...suggestion, date: '2026-11-13', worn: true,
    });
  });
  await assertFails(updateDoc(outfit(owner, '2026-11-13'), { worn: false }));
});
