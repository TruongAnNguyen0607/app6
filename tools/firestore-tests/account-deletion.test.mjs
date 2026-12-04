import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { assertFails, initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { doc, getDoc, runTransaction, serverTimestamp, setDoc } from 'firebase/firestore';

const require = createRequire(new URL('../../functions/package.json', import.meta.url));
const { initializeApp, deleteApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore } = require('firebase-admin/firestore');
const { deleteAccount } = require('./delete-account');
const projectId = 'demo-together-deletion';

test('only the recently verified account may request deletion and cleanup can be retried', async () => {
  assert.ok(process.env.FIRESTORE_EMULATOR_HOST);
  assert.ok(process.env.FIREBASE_AUTH_EMULATOR_HOST);
  const env = await initializeTestEnvironment({
    projectId,
    firestore: { rules: readFileSync('../../firestore.rules', 'utf8') },
  });
  const app = initializeApp({ projectId });
  const db = getFirestore(app);
  const auth = getAuth(app);

  try {
    await env.clearFirestore();
    await auth.createUser({ uid: 'owner', email: 'owner@example.test' });
    const shared = db.doc('groups/shared');
    const solo = db.doc('groups/solo');
    const linked = shared.collection('expenses').doc('linked');
    const unrelated = shared.collection('expenses').doc('unrelated');
    const payment = shared.collection('settlements').doc('linked');
    const linkedActivity = shared.collection('activity').doc('linked');
    const authoredActivity = shared.collection('activity').doc('authored');
    const unrelatedActivity = shared.collection('activity').doc('unrelated');
    const assignment = shared.collection('party_items').doc('assignment');
    const createdItem = shared.collection('party_items').doc('created');
    const nested = solo.collection('expenses').doc('nested');
    const invite = db.doc('invitations/old');
    const batch = db.batch();
    batch.set(shared, { ownerId: 'owner', memberIds: ['owner', 'guest', 'other'], memberNames: { owner: 'Taylor', guest: 'Alex' }, activeInviteCode: 'old' });
    batch.set(solo, { ownerId: 'owner', memberIds: ['owner'] });
    batch.set(linked, { createdBy: 'guest', payerId: 'guest', participantIds: ['owner', 'guest'] });
    batch.set(unrelated, { createdBy: 'guest', payerId: 'guest', participantIds: ['guest', 'other'], updatedBy: 'owner' });
    batch.set(payment, { createdBy: 'guest', fromId: 'guest', toId: 'owner' });
    batch.set(linkedActivity, { actorId: 'guest', expenseId: 'linked' });
    batch.set(authoredActivity, { actorId: 'owner', expenseId: 'unrelated' });
    batch.set(unrelatedActivity, { actorId: 'guest', expenseId: 'unrelated' });
    batch.set(assignment, { createdBy: 'guest', assignedToUserId: 'owner' });
    batch.set(createdItem, { createdBy: 'owner' });
    batch.set(nested, { createdBy: 'owner' });
    batch.set(invite, { ownerId: 'owner', groupId: 'shared' });
    await batch.commit();

    const now = Math.floor(Date.now() / 1000);
    const requestRef = (client) => doc(client, 'accountDeletionRequests/owner');
    const guest = env.authenticatedContext('guest', { auth_time: now }).firestore();
    const stale = env.authenticatedContext('owner', { auth_time: now - 600 }).firestore();
    const fresh = env.authenticatedContext('owner', { auth_time: now }).firestore();
    const payload = () => ({ requestedAt: serverTimestamp() });
    await assertFails(setDoc(requestRef(guest), payload()));
    await assertFails(setDoc(requestRef(stale), payload()));
    await assertFails(setDoc(requestRef(fresh), { ...payload(), expiresAt: null }));
    await runTransaction(fresh, async (transaction) => {
      const ref = requestRef(fresh);
      assert.equal((await transaction.get(ref)).exists(), false);
      transaction.set(ref, payload());
    });
    await assertFails(getDoc(requestRef(guest)));
    await assertFails(getDoc(doc(fresh, 'groups/shared')));

    // Simulate a transient error after Firestore cleanup and verify a retry
    // finishes Auth deletion without changing the surviving group's records.
    await assert.rejects(() => deleteAccount(db, {
      updateUser: auth.updateUser.bind(auth),
      deleteUser: async () => { throw new Error('transient'); },
    }, 'owner'), /transient/);
    assert.equal((await auth.getUser('owner')).disabled, true);
    await deleteAccount(db, auth, 'owner');
    await deleteAccount(db, auth, 'owner');
    await assert.rejects(() => auth.getUser('owner'), { code: 'auth/user-not-found' });
    assert.deepEqual((await shared.get()).data(), {
      ownerId: 'guest', memberIds: ['guest', 'other'], memberNames: { guest: 'Alex' },
    });
    for (const ref of [solo, nested, linked, payment, createdItem, invite, linkedActivity, authoredActivity]) {
      assert.equal((await ref.get()).exists, false, ref.path);
    }
    assert.equal((await unrelated.get()).exists, true);
    assert.equal((await unrelated.get()).get('updatedBy'), undefined);
    assert.equal((await unrelatedActivity.get()).exists, true);
    assert.equal((await assignment.get()).get('assignedToUserId'), null);
    assert.ok((await db.doc('accountDeletionRequests/owner').get()).get('expiresAt'));
  } finally {
    await db.terminate();
    await deleteApp(app);
    await env.cleanup();
  }
});
