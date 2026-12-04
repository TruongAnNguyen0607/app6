# Account deletion

In the Android app, select **Delete account** from the Groups screen. The public
page is **/delete-account** on Together's Firebase Hosting site. Users can open it
without installing the app and can reset their password there. Both paths verify
the account password before accepting a request.

Requests pause the account's access to Together's cloud data. The operator runs
the cleanup, which disables sign-in, removes group membership, display names, and invitations,
and deletes linked expenses, payments, activity history, and authored checklist
items. It clears the user's assignments and last-editor metadata on other
records. Empty groups and their subcollections are deleted. Shared groups stay,
and ownership moves to the first remaining member when necessary. Their balances
may change when linked expenses and payments are removed. The Firebase
Authentication profile is deleted after Firestore cleanup.

## Operate the queue

From the repository root, install the tool and the project-local Firebase CLI
using Node.js and npm. The local queue tool uses the Firebase CLI's existing
Google sign-in. The operator must have permission to manage users in Firebase
Authentication and read and write Firestore.

```powershell
npm ci --prefix tools/firestore-tests
npm ci --prefix functions
.\tools\firestore-tests\node_modules\.bin\firebase.cmd login
npm run --prefix functions deletion -- list
```

Check the queue daily. Process only a UID listed as pending. This command
permanently deletes the verified account and its linked data. If cleanup is
interrupted, rerun the same command to resume it.

```powershell
npm run --prefix functions deletion -- process USER_UID --confirm
```

Periodically remove expired request markers. The tool keeps completed markers
for at least 24 hours so previously issued tokens cannot regain access.

```powershell
npm run --prefix functions deletion -- purge-expired
```

## Firebase deployment

The manual workflow needs Firestore, Email/Password Authentication, and Firebase
Hosting. It uses no Cloud Function or Firestore TTL policy. Review any existing
Hosting content and rules before deployment. Deploy the rules before Hosting.

```powershell
.\tools\firestore-tests\node_modules\.bin\firebase.cmd deploy --only firestore:rules --project together-8f74b
.\tools\firestore-tests\node_modules\.bin\firebase.cmd deploy --only hosting --project together-8f74b
```

Test both request paths with disposable accounts before adding
`https://together-8f74b.web.app/delete-account` to Play Console.

## Emulator verification

With Java and dependencies installed, run from `tools/firestore-tests`:

```powershell
npx firebase emulators:exec --project demo-together-deletion --only auth,firestore --config ../../firebase.json "node --test account-deletion.test.mjs"
```
