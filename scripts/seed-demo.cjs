#!/usr/bin/env node
// Fills the demo account in the local Firebase emulators (project
// demo-fitcheck) for the recorded demo. Run with the emulators started:
//
//   npm run seed:demo
//
// Running it again resets the demo account's clothes, fragrances, daily
// fragrance picks, and weather city. Worn outfit records can't be deleted
// (the rules keep them), so restart the emulators for a completely fresh start.

const PROJECT_ID = 'demo-fitcheck';
const EMULATOR_HOST = '127.0.0.1';
const DEMO_ACCOUNT = { email: 'demo@fitcheck.test', password: 'fitcheck-demo' };

// The app's default occasions: School, Work, Church, Date. They need no
// documents.
const OCCASIONS = ['school', 'work', 'church', 'date'];

// [id, name, color, category, formality, occasions, washAfterWears, wearsSinceWash]
const CLOTHES = [
  ['demo-top-navy-polo', 'Navy polo', 'Navy blue', 'top', 'smartCasual', ['school', 'work'], 2, 0],
  ['demo-top-white-oxford', 'White oxford shirt', 'White', 'top', 'formal', ['work', 'church'], 2, 0],
  // Worn: one wear of two.
  ['demo-top-gray-henley', 'Gray henley', 'Gray', 'top', 'casual', ['school', 'date'], 2, 1],
  ['demo-top-black-tee', 'Black graphic tee', 'Black', 'top', 'casual', ['school', 'date'], 2, 0],
  // To wash: two wears of two.
  ['demo-bottom-beige-chinos', 'Beige chinos', 'Beige', 'bottom', 'smartCasual', ['school', 'work', 'church'], 2, 2],
  ['demo-bottom-dark-jeans', 'Dark denim jeans', 'Indigo', 'bottom', 'casual', ['school', 'date'], 3, 0],
  ['demo-bottom-charcoal-trousers', 'Charcoal dress trousers', 'Charcoal', 'bottom', 'formal', ['work', 'church', 'date'], 2, 0],
  // The Sunday Church plan chooses these, so they include Church.
  ['demo-shoes-white-sneakers', 'White sneakers', 'White', 'shoes', 'casual', ['school', 'church', 'date'], 3, 0],
  ['demo-shoes-brown-loafers', 'Brown leather loafers', 'Brown', 'shoes', 'smartCasual', ['work', 'church', 'date'], 3, 0],
  ['demo-shoes-black-oxfords', 'Black dress shoes', 'Black', 'shoes', 'formal', ['work', 'church'], 3, 0],
];

// Different weather bands, so the ranking visibly changes with the weather.
const FRAGRANCES = [
  ['demo-scent-citrus', 'Citrus Eau de Toilette', 'Bergamot, lemon, and neroli.', 'warm', 'humid'],
  ['demo-scent-green-tea', 'Green Tea Cologne', 'Green tea, mint, and white musk.', 'mild', 'balanced'],
  ['demo-scent-cedar', 'Cedar Evening', 'Cedarwood, vetiver, and amber.', 'cool', 'dry'],
];

// The Open-Meteo geocoding result the app's city search returns for
// "Iloilo City" (GeoNames 1711005).
const LOCATION = {
  id: 1711005,
  name: 'Iloilo City',
  latitude: 10.69694,
  longitude: 122.56444,
  country: 'Philippines',
};

// Same rule as ClothingItem.laundryStatus in lib/wardrobe/wardrobe_models.dart.
function laundryStatus(item) {
  if (!item.tracksLaundry || item.wearsSinceWash === 0) return 'clean';
  return item.wearsSinceWash >= item.washAfterWears ? 'toWash' : 'worn';
}

/**
 * What the seed deletes and writes for user [uid], in order. Pure, so it can
 * be checked without the emulators.
 * @param {string} uid
 * @param {{ serverTimestamp: () => unknown, now: Date }} options
 */
function buildSeed(uid, { serverTimestamp, now }) {
  const root = `users/${uid}`;
  const yesterday = new Date(now.getTime() - 24 * 60 * 60 * 1000).toISOString();
  const clothes = CLOTHES.map(
    ([id, name, colorName, category, formality, occasionIds, washAfterWears, wearsSinceWash]) => ({
      path: `${root}/clothes/${id}`,
      data: {
        name,
        colorName,
        category,
        formality,
        occasionIds,
        tracksLaundry: true,
        washAfterWears,
        wearsSinceWash,
        lastWorn: wearsSinceWash > 0 ? yesterday : null,
        photoUrl: null,
        createdAt: serverTimestamp(),
      },
    }),
  );
  const fragrances = FRAGRANCES.map(([id, name, scentNotes, temperatureBand, humidityBand]) => ({
    path: `${root}/fragrances/${id}`,
    data: { name, scentNotes, temperatureBand, humidityBand, photoUrl: null },
  }));
  return {
    // Picks first: each one refers to a fragrance.
    clearCollections: ['fragrancePicks', 'clothes', 'fragrances'].map(name => `${root}/${name}`),
    writes: [
      ...clothes,
      ...fragrances,
      { path: `${root}/settings/weather`, data: { ...LOCATION } },
      // TODO(plan): once the plan model (lib/planner/plan.dart) is on main, add
      // one plan at `${root}/plans/demo-plan-sunday-church`: occasionId 'church',
      // period 'morning', repeat 'weekly', weekdays [7], startDate and endDate
      // = the next Sunday (YYYY-MM-DD, local), repeatUntil null,
      // shoesId 'demo-shoes-white-sneakers', topId/bottomId/fragranceId null,
      // skipDates [], createdAt serverTimestamp(). Clear `${root}/plans` too.
    ],
  };
}

async function main() {
  const { initializeApp, deleteApp } = require('firebase/app');
  const {
    getAuth, connectAuthEmulator, createUserWithEmailAndPassword, signInWithEmailAndPassword,
  } = require('firebase/auth');
  const {
    getFirestore, connectFirestoreEmulator, collection, getDocs, doc, setDoc, deleteDoc,
    serverTimestamp, terminate,
  } = require('firebase/firestore');

  const app = initializeApp({ projectId: PROJECT_ID, apiKey: 'emulator-only' }, 'fitcheck-seed');
  const auth = getAuth(app);
  connectAuthEmulator(auth, `http://${EMULATOR_HOST}:9099`, { disableWarnings: true });
  const db = getFirestore(app);
  connectFirestoreEmulator(db, EMULATOR_HOST, 8080);

  try {
    let credential;
    try {
      credential = await createUserWithEmailAndPassword(auth, DEMO_ACCOUNT.email, DEMO_ACCOUNT.password);
    } catch (error) {
      if (error.code !== 'auth/email-already-in-use') throw error;
      credential = await signInWithEmailAndPassword(auth, DEMO_ACCOUNT.email, DEMO_ACCOUNT.password);
    }
    const seed = buildSeed(credential.user.uid, { serverTimestamp, now: new Date() });
    for (const path of seed.clearCollections) {
      const snapshot = await getDocs(collection(db, path));
      for (const existing of snapshot.docs) await deleteDoc(existing.ref);
    }
    // One at a time, so each item gets its own added time.
    for (const write of seed.writes) await setDoc(doc(db, write.path), write.data);
    console.log(
      `Demo account ready: ${DEMO_ACCOUNT.email} / ${DEMO_ACCOUNT.password} ` +
        `(${CLOTHES.length} clothes, ${FRAGRANCES.length} fragrances, ${LOCATION.name}).`,
    );
  } catch (error) {
    if (error.code === 'auth/network-request-failed' || /ECONNREFUSED/.test(String(error))) {
      throw new Error(
        'Could not reach the Firebase emulators. Start them first: ' +
          'npx firebase emulators:start --only auth,firestore,storage --project demo-fitcheck',
      );
    }
    throw error;
  } finally {
    await terminate(db);
    await deleteApp(app);
  }
}

module.exports = { DEMO_ACCOUNT, OCCASIONS, CLOTHES, FRAGRANCES, LOCATION, laundryStatus, buildSeed };

if (require.main === module) {
  main().catch(error => {
    console.error(error.message);
    process.exitCode = 1;
  });
}
