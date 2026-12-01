const { initializeApp, deleteApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { Firestore, Timestamp } = require('@google-cloud/firestore');
const { deleteAccount } = require('./delete-account');

// Reuse the project-local Firebase CLI login without exporting its credentials.
const cli = '../tools/firestore-tests/node_modules/firebase-tools/lib';
const { getGlobalDefaultAccount, getAccessToken } = require(cli + '/auth');
const { clientId, clientSecret } = require(cli + '/api');
const { CLOUD_PLATFORM, FIREBASE_PLATFORM } = require(cli + '/scopes');

const projectId = 'together-8f74b';

async function main() {
  const [command, uid, confirmation, ...rest] = process.argv.slice(2);
  if (
    rest.length ||
    !((command === 'list' && !uid) ||
      (command === 'process' && uid && uid !== '.' && uid !== '..' &&
       !uid.includes('/') && confirmation === '--confirm') ||
      (command === 'purge-expired' && !uid))
  ) {
    throw new Error('Use list, process <uid> --confirm, or purge-expired.');
  }
  if (process.env.FIRESTORE_EMULATOR_HOST || process.env.FIREBASE_AUTH_EMULATOR_HOST) {
    throw new Error('Unset the emulator variables before managing production requests.');
  }
  const refreshToken = getGlobalDefaultAccount()?.tokens?.refresh_token;
  if (!refreshToken) throw new Error('Run firebase login with the project Firebase CLI first.');

  const credential = {
    async getAccessToken() {
      const token = await getAccessToken(refreshToken, [CLOUD_PLATFORM, FIREBASE_PLATFORM]);
      return {
        access_token: token.access_token,
        expires_in: Math.max(1, Math.floor((token.expires_at - Date.now()) / 1000)),
      };
    },
  };
  const app = initializeApp({ projectId, credential });
  const db = new Firestore({
    projectId,
    credentials: {
      type: 'authorized_user',
      client_id: clientId(),
      client_secret: clientSecret(),
      refresh_token: refreshToken,
    },
  });
  const auth = getAuth(app);
  const requests = db.collection('accountDeletionRequests');

  try {
    if (command === 'list') {
      await auth.listUsers(1); // Verify the operator also has Auth access.
      const snapshot = await requests.orderBy('requestedAt').get();
      const pending = snapshot.docs.filter((request) => !request.get('expiresAt'));
      for (const request of pending) {
        console.log(request.id, request.get('requestedAt').toDate().toISOString());
      }
      console.log(`${pending.length} pending request(s) in ${projectId}.`);
    } else if (command === 'process') {
      const request = await requests.doc(uid).get();
      if (!request.exists || request.get('expiresAt')) {
        console.log('There is no pending deletion request for this UID.');
        return;
      }
      await deleteAccount(db, auth, uid);
      console.log('Account and linked data deleted.');
    } else {
      const cutoff = Timestamp.now();
      let count = 0;
      while (true) {
        const snapshot = await requests.where('expiresAt', '<=', cutoff).limit(100).get();
        if (snapshot.empty) break;
        const batch = db.batch();
        for (const request of snapshot.docs) {
          batch.delete(request.ref, { lastUpdateTime: request.updateTime });
        }
        await batch.commit();
        count += snapshot.size;
      }
      console.log(`${count} expired request record(s) removed.`);
    }
  } finally {
    await db.terminate();
    await deleteApp(app);
  }
}

main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
