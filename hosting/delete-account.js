import { initializeApp } from 'https://www.gstatic.com/firebasejs/12.1.0/firebase-app.js';
import {
  initializeAuth,
  inMemoryPersistence,
  sendPasswordResetEmail,
  signInWithEmailAndPassword,
  signOut,
} from 'https://www.gstatic.com/firebasejs/12.1.0/firebase-auth.js';
import {
  doc,
  getFirestore,
  runTransaction,
  serverTimestamp,
} from 'https://www.gstatic.com/firebasejs/12.1.0/firebase-firestore.js';

const form = document.querySelector('#request');
const email = document.querySelector('#email');
const password = document.querySelector('#password');
const reset = document.querySelector('#reset');
const submit = document.querySelector('#submit');
const status = document.querySelector('#status');

function setBusy(busy) {
  reset.disabled = busy;
  submit.disabled = busy;
}

async function configure() {
  const response = await fetch('/firebase-web-config.json');
  if (!response.ok) throw new Error('Firebase Hosting configuration unavailable');
  const app = initializeApp(await response.json());
  const auth = initializeAuth(app, { persistence: inMemoryPersistence });
  const db = getFirestore(app);

  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    setBusy(true);
    status.textContent = 'Submitting your request…';
    try {
      const credential = await signInWithEmailAndPassword(auth, email.value.trim(), password.value);
      const request = doc(db, 'accountDeletionRequests', credential.user.uid);
      await runTransaction(db, async (transaction) => {
        if (!(await transaction.get(request)).exists()) {
          transaction.set(request, { requestedAt: serverTimestamp() });
        }
      });
      form.hidden = true;
      status.textContent = 'Your deletion request was received. The Together team will process it.';
    } catch (error) {
      status.textContent = ['auth/invalid-credential', 'auth/wrong-password', 'auth/user-not-found'].includes(error.code)
        ? 'Check your email and password, or use the password reset link.'
        : 'Could not submit your request. Please try again.';
    } finally {
      password.value = '';
      await signOut(auth);
      setBusy(false);
    }
  });

  reset.addEventListener('click', async () => {
    if (!email.reportValidity()) return;
    setBusy(true);
    try {
      await sendPasswordResetEmail(auth, email.value.trim());
      status.textContent = 'If an account uses this email, we sent a password reset link.';
    } catch (error) {
      status.textContent = error.code === 'auth/user-not-found'
        ? 'If an account uses this email, we sent a password reset link.'
        : 'Could not request a password reset. Please try again.';
    } finally {
      setBusy(false);
    }
  });

  setBusy(false);
}

configure().catch(() => {
  status.textContent = 'The deletion service is unavailable. Please try again later.';
});
