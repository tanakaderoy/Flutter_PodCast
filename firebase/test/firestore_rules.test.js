const { test, before, after, beforeEach } = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require('@firebase/rules-unit-testing');
const {
  collection,
  deleteDoc,
  doc,
  getCountFromServer,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  runTransaction,
  serverTimestamp,
  setDoc,
  startAt,
  Timestamp,
} = require('firebase/firestore');

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-podcast',
    firestore: {
      rules: fs.readFileSync(path.join(__dirname, '..', '..', 'firestore.rules'), 'utf8'),
    },
  });
});

after(async () => env.cleanup());

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'users/alice/subscriptions/s1'), { feedUrl: 'https://a.example/feed' });
    await setDoc(doc(db, 'users/alice/progress/p1'), { positionMs: 1000 });
    await setDoc(doc(db, 'FavPodCasts/alice@example.com/PodCasts/f1'), { feedUrl: 'https://a.example/feed' });
  });
});

const alice = () => env.authenticatedContext('alice', { email: 'alice@example.com', email_verified: true }).firestore();
const bob = () => env.authenticatedContext('bob', { email: 'bob@example.com', email_verified: true }).firestore();
const anon = () => env.unauthenticatedContext().firestore();

for (const sub of ['subscriptions', 'progress']) {
  test(`owner can read, write and delete own ${sub}`, async () => {
    const db = alice();
    await assertSucceeds(setDoc(doc(db, `users/alice/${sub}/x`), { updatedAt: 1 }));
    await assertSucceeds(getDoc(doc(db, `users/alice/${sub}/x`)));
    await assertSucceeds(getDocs(collection(db, `users/alice/${sub}`)));
    await assertSucceeds(deleteDoc(doc(db, `users/alice/${sub}/x`)));
  });

  test(`other user cannot read or write ${sub}`, async () => {
    const db = bob();
    await assertFails(getDoc(doc(db, `users/alice/${sub}/${sub === 'progress' ? 'p1' : 's1'}`)));
    await assertFails(getDocs(collection(db, `users/alice/${sub}`)));
    await assertFails(setDoc(doc(db, `users/alice/${sub}/x`), { updatedAt: 1 }));
    await assertFails(deleteDoc(doc(db, `users/alice/${sub}/${sub === 'progress' ? 'p1' : 's1'}`)));
  });

  test(`signed-out user cannot read or write ${sub}`, async () => {
    const db = anon();
    await assertFails(getDoc(doc(db, `users/alice/${sub}/${sub === 'progress' ? 'p1' : 's1'}`)));
    await assertFails(setDoc(doc(db, `users/alice/${sub}/x`), { updatedAt: 1 }));
  });
}

// What the app's cloud sync does (ARCHITECTURE 9.4).
test('owner can sync: count, read changes in order, write in a transaction', async () => {
  const db = alice();
  for (const sub of ['subscriptions', 'progress']) {
    const records = collection(db, `users/alice/${sub}`);
    await assertSucceeds(
      runTransaction(db, async (txn) => {
        const ref = doc(records, 'new');
        await txn.get(ref);
        txn.set(ref, { updatedAt: 1, syncedAt: serverTimestamp() });
      }),
    );
    await assertSucceeds(getCountFromServer(records));
    await assertSucceeds(
      getDocs(query(records, orderBy('syncedAt'), startAt(Timestamp.fromMillis(0)), limit(200))),
    );
  }
});

test('owner cannot write unknown paths under their own user', async () => {
  const db = alice();
  await assertFails(setDoc(doc(db, 'users/alice'), { a: 1 }));
  await assertFails(setDoc(doc(db, 'users/alice/other/x'), { a: 1 }));
});

test('legacy favorites: verified owner can read, nobody can write', async () => {
  await assertSucceeds(getDoc(doc(alice(), 'FavPodCasts/alice@example.com/PodCasts/f1')));
  await assertFails(setDoc(doc(alice(), 'FavPodCasts/alice@example.com/PodCasts/f2'), { a: 1 }));
  await assertFails(deleteDoc(doc(alice(), 'FavPodCasts/alice@example.com/PodCasts/f1')));
});

test('legacy favorites: other users, signed-out and unverified email are denied', async () => {
  await assertFails(getDoc(doc(bob(), 'FavPodCasts/alice@example.com/PodCasts/f1')));
  await assertFails(getDoc(doc(anon(), 'FavPodCasts/alice@example.com/PodCasts/f1')));
  const unverified = env
    .authenticatedContext('alice', { email: 'alice@example.com', email_verified: false })
    .firestore();
  await assertFails(getDoc(doc(unverified, 'FavPodCasts/alice@example.com/PodCasts/f1')));
});

test('any other collection is denied, even for signed-in users', async () => {
  await assertFails(setDoc(doc(alice(), 'anything/x'), { a: 1 }));
  await assertFails(getDoc(doc(alice(), 'anything/x')));
});
