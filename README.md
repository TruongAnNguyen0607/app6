# Together

A Flutter group expense tracker using Firebase Authentication and Firestore.

## Run on Android

Together's Android package ID is `com.truongannguyen.together`. The repository
includes `firebase-config.android.json` for that package in the shared Firebase
project `together-8f74b`.

Start an Android emulator or connect an Android phone, then run from this folder:

```powershell
flutter pub get
flutter run --dart-define-from-file=firebase-config.android.json
```

Select the Android device if prompted. If you use your own Android Studio run
configuration, add
`--dart-define-from-file=firebase-config.android.json` to the Flutter run
configuration's additional arguments.

To run the Flutter app in Chrome, supply your own Firebase web configuration.
The hosted account deletion page has its own web configuration.

Client settings identify the Firebase project; access to group data is controlled
by authentication and Firestore rules. Never add service-account keys or passwords
to these configuration files. `firebase-config.local.json` remains ignored for
developer overrides.

See [cloud setup and invitations](docs/cloud-storage.md) for more details.

## Account deletion

Select **Delete account** on the Groups screen or visit the public
[account deletion page](https://together-8f74b.web.app/delete-account). Both paths
verify the user's password and send a request for manual processing.

To check the queue, run this command from the repository root after completing
the [operator setup](docs/account-deletion.md#operate-the-queue):

```powershell
npm run --prefix functions deletion -- list
```

The [account deletion guide](docs/account-deletion.md) explains how to process
requests, what data is removed, and how to maintain the queue on Firebase's
free plan.
