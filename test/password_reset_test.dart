import 'package:app6/cloud/cloud_home.dart';
import 'package:app6/cloud/password_reset_dialog.dart';
import 'package:app6/main.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class ResetAuth implements FirebaseAuth {
  final requests = <String>[];
  String? errorCode;

  @override
  Future<void> sendPasswordResetEmail({
    required String email,
    ActionCodeSettings? actionCodeSettings,
  }) async {
    requests.add(email);
    if (errorCode case final code?) throw FirebaseAuthException(code: code);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('Forgot password uses the sign-in email without a password', (
    tester,
  ) async {
    final auth = ResetAuth();
    await tester.pumpWidget(
      MyApp(home: SignInPage(auth: auth)),
    );
    await tester.enterText(
      find.byType(TextFormField).first,
      'alex@example.com',
    );
    final forgot = find.text('Forgot password?');
    await tester.ensureVisible(forgot);
    await tester.tap(forgot);
    await tester.pumpAndSettle();
    final dialog = find.byType(PasswordResetDialog);
    expect(
      find.descendant(of: dialog, matching: find.text('alex@example.com')),
      findsOneWidget,
    );
    await tester.tap(find.text('Send reset link'));
    await tester.pumpAndSettle();
    expect(auth.requests, ['alex@example.com']);
    expect(find.text('Check your inbox'), findsOneWidget);
  });

  testWidgets(
    'Reset validates the address, handles offline errors, and retries',
    (tester) async {
      final auth = ResetAuth()..errorCode = 'network-request-failed';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PasswordResetDialog(auth: auth, initialEmail: ''),
          ),
        ),
      );
      final send = find.text('Send reset link');
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid email address.'), findsOneWidget);
      expect(auth.requests, isEmpty);

      await tester.enterText(find.byType(TextFormField), 'alex@example.com');
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(find.text('Check your connection and try again.'), findsOneWidget);

      auth.errorCode = 'user-not-found';
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(auth.requests, ['alex@example.com', 'alex@example.com']);
      expect(find.text('Check your inbox'), findsOneWidget);
      expect(
        find.textContaining('If this email has a Together account'),
        findsOneWidget,
      );
    },
  );
}
