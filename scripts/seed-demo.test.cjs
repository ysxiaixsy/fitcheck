// Checks the demo seed without the emulators: counts, laundry states, and
// that every document has exactly the fields firestore.rules allows.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {
  DEMO_ACCOUNT, OCCASIONS, LOCATION, laundryStatus, buildSeed,
} = require('./seed-demo.cjs');

const rules = fs.readFileSync(path.join(__dirname, '..', 'firestore.rules'), 'utf8');
const SERVER_TIME = Symbol('serverTimestamp');
const seed = buildSeed('demo-uid', { serverTimestamp: () => SERVER_TIME, now: new Date('2026-11-30T10:00:00Z') });
const under = folder => seed.writes.filter(write => write.path.startsWith(`users/demo-uid/${folder}/`));
const clothes = under('clothes').map(write => write.data);
const fragrances = under('fragrances').map(write => write.data);

/** The hasOnly([...]) key list inside the named rules function. */
function allowedKeys(functionName) {
  const body = rules.slice(rules.indexOf(`function ${functionName}(`));
  const list = body.match(/hasOnly\(\[([^\]]*)\]\)/)[1];
  return list.split(',').map(key => key.trim().replace(/'/g, '')).filter(Boolean).sort();
}

test('the demo account matches the brief', () => {
  assert.deepEqual(DEMO_ACCOUNT, { email: 'demo@fitcheck.test', password: 'fitcheck-demo' });
});

test('4 tops, 3 bottoms, 3 shoes with mixed formality and every occasion', () => {
  const count = category => clothes.filter(item => item.category === category).length;
  assert.deepEqual([count('top'), count('bottom'), count('shoes')], [4, 3, 3]);
  assert.deepEqual(new Set(clothes.map(item => item.formality)), new Set(['casual', 'smartCasual', 'formal']));
  const used = new Set(clothes.flatMap(item => item.occasionIds));
  assert.deepEqual(used, new Set(OCCASIONS));
  for (const category of ['top', 'bottom', 'shoes']) {
    for (const occasion of OCCASIONS) {
      assert.ok(
        clothes.some(item => item.category === category && item.occasionIds.includes(occasion)
          && laundryStatus(item) !== 'toWash'),
        `a wearable ${category} for ${occasion}`,
      );
    }
  }
});

test('one bottom is To wash, one top is Worn, the rest are clean', () => {
  const statuses = clothes.map(item => `${item.category}:${laundryStatus(item)}`).sort();
  assert.deepEqual(statuses.filter(status => !status.endsWith(':clean')), ['bottom:toWash', 'top:worn']);
  for (const item of clothes) {
    assert.equal(item.lastWorn === null, item.wearsSinceWash === 0, `${item.name} lastWorn`);
  }
});

test('clothes have exactly the fields and values validClothing allows', () => {
  const keys = allowedKeys('validClothing');
  assert.ok(keys.includes('createdAt'));
  for (const item of clothes) {
    assert.deepEqual(Object.keys(item).sort(), keys, item.name);
    assert.equal(item.createdAt, SERVER_TIME, `${item.name} uses the server time`);
    assert.ok(item.name.length > 0 && item.name.length <= 120);
    assert.ok(item.colorName.length > 0 && item.colorName.length <= 60);
    assert.ok(['top', 'bottom', 'shoes'].includes(item.category));
    assert.ok(['casual', 'smartCasual', 'formal'].includes(item.formality));
    assert.ok(item.occasionIds.length > 0 && item.occasionIds.every(id => OCCASIONS.includes(id)));
    assert.ok(Number.isInteger(item.washAfterWears) && item.washAfterWears >= 1 && item.washAfterWears <= 3);
    assert.ok(Number.isInteger(item.wearsSinceWash) && item.wearsSinceWash >= 0);
  }
  assert.equal(new Set(clothes.map(item => item.name)).size, clothes.length);
});

test('the white sneakers can be chosen for the Sunday Church plan', () => {
  const sneakers = seed.writes.find(write => write.path.endsWith('/clothes/demo-shoes-white-sneakers'));
  assert.equal(sneakers.data.category, 'shoes');
  assert.ok(sneakers.data.occasionIds.includes('church'));
  assert.equal(laundryStatus(sneakers.data), 'clean');
});

test('three fragrances in different weather bands, with valid fields', () => {
  assert.equal(fragrances.length, 3);
  assert.equal(new Set(fragrances.map(item => item.temperatureBand)).size, 3);
  assert.equal(new Set(fragrances.map(item => item.humidityBand)).size, 3);
  const keys = allowedKeys('validFragrance');
  for (const item of fragrances) {
    assert.deepEqual(Object.keys(item).sort(), keys, item.name);
    assert.ok(['cool', 'mild', 'warm'].includes(item.temperatureBand));
    assert.ok(['dry', 'balanced', 'humid'].includes(item.humidityBand));
    assert.ok(item.scentNotes.length <= 500);
  }
});

test('the weather city is Iloilo City in the shape the app reads', () => {
  const weather = seed.writes.find(write => write.path === 'users/demo-uid/settings/weather');
  assert.deepEqual(weather.data, LOCATION);
  assert.ok(Number.isInteger(weather.data.id) && weather.data.id > 0);
  assert.equal(weather.data.name, 'Iloilo City');
  const allowed = allowedKeys('validWeatherLocation');
  assert.ok(Object.keys(weather.data).every(key => allowed.includes(key)));
});

test('a rerun clears picks before the fragrances they refer to', () => {
  assert.deepEqual(seed.clearCollections, [
    'users/demo-uid/fragrancePicks', 'users/demo-uid/clothes', 'users/demo-uid/fragrances',
  ]);
  for (const write of seed.writes) assert.match(write.path, /^users\/demo-uid\/[a-zA-Z]+\/[a-z0-9-]+$/);
});
