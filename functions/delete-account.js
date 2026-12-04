const { FieldValue, Timestamp } = require('firebase-admin/firestore');

const batchSize = 100;
const oneDay = 24 * 60 * 60 * 1000;

async function deleteMatching(db, query, beforeDelete) {
  while (true) {
    const snapshot = await query.limit(batchSize).get();
    if (snapshot.empty) return;
    const batch = db.batch();
    for (const record of snapshot.docs) {
      if (beforeDelete) await beforeDelete(record);
      batch.delete(record.ref);
    }
    await batch.commit();
  }
}

async function detachFromGroup(db, group, tasks, uid) {
  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(group);
    if (!snapshot.exists || !snapshot.get('memberIds').includes(uid)) return;
    const memberIds = snapshot.get('memberIds').filter((member) => member !== uid);
    const changes = { memberIds };
    const memberNames = snapshot.get('memberNames');
    if (memberNames && Object.hasOwn(memberNames, uid)) {
      const remainingNames = { ...memberNames };
      delete remainingNames[uid];
      changes.memberNames = remainingNames;
    }
    if (snapshot.get('ownerId') === uid) {
      changes.ownerId = memberIds[0] ?? null;
      changes.activeInviteCode = FieldValue.delete();
      changes.lastJoinCode = FieldValue.delete();
    }

    // Save the cleanup task atomically. A retry can find this group after the
    // membership query no longer returns it.
    transaction.set(tasks.doc(group.id), { emptyGroup: memberIds.length === 0 });
    transaction.update(group, changes);
  });
}

async function cleanGroup(db, group, task, uid) {
  if (task.get('emptyGroup')) {
    await db.recursiveDelete(group);
    await deleteMatching(db, db.collection('invitations').where('groupId', '==', group.id));
  } else {
    const expenses = group.collection('expenses');
    const payments = group.collection('settlements');
    const items = group.collection('party_items');
    const activity = group.collection('activity');

    for (const [field, comparison] of [
      ['createdBy', '=='],
      ['payerId', '=='],
      ['participantIds', 'array-contains'],
    ]) {
      await deleteMatching(db, expenses.where(field, comparison, uid), (expense) =>
        deleteMatching(db, activity.where('expenseId', '==', expense.id)),
      );
    }
    await deleteMatching(db, activity.where('actorId', '==', uid));

    for (const [collection, field, comparison] of [
      [payments, 'createdBy', '=='],
      [payments, 'fromId', '=='],
      [payments, 'toId', '=='],
      [items, 'createdBy', '=='],
    ]) {
      await deleteMatching(db, collection.where(field, comparison, uid));
    }

    await clearUserField(db, expenses, 'updatedBy', uid, FieldValue.delete());
    await clearUserField(db, items, 'assignedToUserId', uid, null);
  }
  await task.ref.delete();
}

async function clearUserField(db, collection, field, uid, replacement) {
  while (true) {
    const snapshot = await collection.where(field, '==', uid).limit(batchSize).get();
    if (snapshot.empty) return;
    for (const record of snapshot.docs) {
      await db.runTransaction(async (transaction) => {
        const current = await transaction.get(record.ref);
        if (current.exists && current.get(field) === uid) {
          transaction.update(record.ref, { [field]: replacement });
        }
      });
    }
  }
}

async function ignoreMissingUser(operation) {
  try {
    await operation();
  } catch (error) {
    if (error.code !== 'auth/user-not-found') throw error;
  }
}

async function deleteAccount(db, auth, uid) {
  const request = db.collection('accountDeletionRequests').doc(uid);
  const snapshot = await request.get();
  if (!snapshot.exists || snapshot.get('expiresAt')) return;

  await ignoreMissingUser(() => auth.updateUser(uid, { disabled: true }));
  const groups = db.collection('groups');
  const tasks = request.collection('groups');
  while (true) {
    const memberships = await groups.where('memberIds', 'array-contains', uid).limit(batchSize).get();
    if (memberships.empty) break;
    for (const group of memberships.docs) await detachFromGroup(db, group.ref, tasks, uid);
  }
  while (true) {
    const pending = await tasks.limit(batchSize).get();
    if (pending.empty) break;
    for (const task of pending.docs) await cleanGroup(db, groups.doc(task.id), task, uid);
  }

  await deleteMatching(db, db.collection('invitations').where('ownerId', '==', uid));
  await ignoreMissingUser(() => auth.deleteUser(uid));
  // Block already-issued ID tokens from reconnecting until they have expired.
  await request.update({ expiresAt: Timestamp.fromMillis(Date.now() + oneDay) });
}

module.exports = { deleteAccount };
