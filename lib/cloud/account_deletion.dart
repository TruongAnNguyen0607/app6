import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

Future<void> requestAccountDeletion(
  User user,
  FirebaseFirestore firestore,
  String password,
) async {
  await user.reauthenticateWithCredential(
    EmailAuthProvider.credential(email: user.email!, password: password),
  );
  await user.getIdToken(true);
  final request = firestore.collection('accountDeletionRequests').doc(user.uid);
  await firestore.runTransaction((transaction) async {
    if (!(await transaction.get(request)).exists) {
      transaction.set(request, {'requestedAt': FieldValue.serverTimestamp()});
    }
  });
}

class AccountDeletionDialog extends StatefulWidget {
  const AccountDeletionDialog({super.key, required this.onRequest});

  final Future<void> Function(String password) onRequest;

  @override
  State<AccountDeletionDialog> createState() => _AccountDeletionDialogState();
}

class _AccountDeletionDialogState extends State<AccountDeletionDialog> {
  String password = '';
  String? error;
  bool submitting = false;

  Future<void> submit() async {
    setState(() {
      submitting = true;
      error = null;
    });
    try {
      await widget.onRequest(password);
      if (mounted) {
        // Let PopScope rebuild before closing the dialog.
        setState(() => submitting = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.of(context).pop(true);
        });
      }
    } on FirebaseAuthException catch (exception) {
      if (!mounted) return;
      setState(() {
        submitting = false;
        error = switch (exception.code) {
          'wrong-password' || 'invalid-credential' => 'Check your password.',
          _ => 'Could not verify your account. Please try again.',
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        submitting = false;
        error = 'Could not submit the request. Check your connection and try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !submitting,
    child: AlertDialog(
      scrollable: true,
      title: const Text('Delete your account?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'This sends a request for the Together team to permanently delete '
            'your account and linked records. Account access is paused once '
            'you submit it. '
            'Groups with other members stay, but their balances may change '
            'when linked expenses and payments are removed.',
          ),
          const SizedBox(height: 16),
          TextField(
            enabled: !submitting,
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            decoration: InputDecoration(
              labelText: 'Password',
              errorText: error,
            ),
            onChanged: (value) => setState(() => password = value),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: submitting || password.isEmpty ? null : submit,
          child: Text(submitting ? 'Submitting…' : 'Request deletion'),
        ),
      ],
    ),
  );
}
