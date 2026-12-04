import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class PasswordResetDialog extends StatefulWidget {
  const PasswordResetDialog({
    super.key,
    required this.auth,
    required this.initialEmail,
  });

  final FirebaseAuth auth;
  final String initialEmail;

  @override
  State<PasswordResetDialog> createState() => _PasswordResetDialogState();
}

class _PasswordResetDialogState extends State<PasswordResetDialog> {
  final form = GlobalKey<FormState>();
  late final email = TextEditingController(text: widget.initialEmail.trim());
  static final emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  bool sending = false;
  bool complete = false;
  String? error;

  @override
  void dispose() {
    email.dispose();
    super.dispose();
  }

  Future<void> send() async {
    if (sending || complete || !form.currentState!.validate()) return;
    setState(() {
      sending = true;
      error = null;
    });

    String? failure;
    try {
      await widget.auth.sendPasswordResetEmail(email: email.text.trim());
    } on FirebaseAuthException catch (exception) {
      // Show the same confirmation whether or not the address has an account.
      failure = switch (exception.code) {
        'user-not-found' || 'user-disabled' => null,
        'invalid-email' => 'Enter a valid email address.',
        'network-request-failed' => 'Check your connection and try again.',
        'too-many-requests' => 'Too many attempts. Try again later.',
        _ => 'Could not request a reset. Try again.',
      };
    } catch (_) {
      failure = 'Could not request a reset. Try again.';
    }

    if (!mounted) return;
    setState(() {
      sending = false;
      error = failure;
      complete = failure == null;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !sending,
    child: AlertDialog(
      scrollable: true,
      title: Text(complete ? 'Check your inbox' : 'Reset your password'),
      content: complete
          ? const Text(
              'If this email has a Together account, you’ll receive a reset '
              'link. Check your spam folder if it doesn’t arrive.',
            )
          : Form(
              key: form,
              child: TextFormField(
                controller: email,
                enabled: !sending,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.email],
                decoration: InputDecoration(
                  labelText: 'Account email',
                  errorText: error,
                  errorMaxLines: 2,
                ),
                validator: (value) => emailPattern.hasMatch(value?.trim() ?? '')
                    ? null
                    : 'Enter a valid email address.',
                onFieldSubmitted: (_) => send(),
              ),
            ),
      actions: [
        TextButton(
          onPressed: sending ? null : () => Navigator.of(context).pop(),
          child: Text(complete ? 'Done' : 'Cancel'),
        ),
        if (!complete)
          FilledButton(
            onPressed: sending ? null : send,
            child: Text(sending ? 'Sending…' : 'Send reset link'),
          ),
      ],
    ),
  );
}
