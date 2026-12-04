import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'account_deletion.dart';
import 'expense_repository.dart';
import 'group_details.dart';
import 'group_repository.dart';
import 'invitation_repository.dart';
import 'invitation_widgets.dart';
import 'party_item_repository.dart';
import 'password_reset_dialog.dart';

class CloudAuthGate extends StatelessWidget {
  const CloudAuthGate({
    super.key,
    required this.auth,
    required this.repository,
    required this.expenseRepository,
    this.invitations,
    this.partyItemRepository,
  });
  final FirebaseAuth auth;
  final GroupRepository repository;
  final ExpenseRepository expenseRepository;
  final InvitationRepository? invitations;
  final PartyItemRepository? partyItemRepository;

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
    stream: auth.userChanges(),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Scaffold(
          body: Center(
            child: Text(
              'Unable to restore your sign-in. Please reopen the app.',
            ),
          ),
        );
      }
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      final user = snapshot.data;
      if (user == null) return SignInPage(auth: auth);
      return CloudGroupsPage(
        key: ValueKey(user.uid),
        userId: user.uid,
        displayName: user.displayName,
        onUpdateDisplayName: user.updateDisplayName,
        repository: repository,
        expenseRepository: expenseRepository,
        invitations: invitations,
        partyItemRepository: partyItemRepository,
        onSignOut: auth.signOut,
        onRequestDeletion: user.email == null
            ? null
            : (password) => requestAccountDeletion(
                user,
                FirebaseFirestore.instance,
                password,
              ),
      );
    },
  );
}

class SignInPage extends StatefulWidget {
  const SignInPage({super.key, required this.auth});
  final FirebaseAuth auth;
  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final name = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  final form = GlobalKey<FormState>();
  bool register = false, busy = false;
  String? error;

  @override
  void dispose() {
    name.dispose();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (register) {
        final displayName = name.text.trim();
        final messenger = ScaffoldMessenger.of(context);
        final credential = await widget.auth.createUserWithEmailAndPassword(
          email: email.text.trim(),
          password: password.text,
        );
        await saveName(credential.user!, displayName, messenger);
      } else {
        await widget.auth.signInWithEmailAndPassword(
          email: email.text.trim(),
          password: password.text,
        );
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        setState(
          () => error = switch (e.code) {
            'operation-not-allowed' => 'Email/password sign-in is not enabled for this app yet. Please contact the app owner.',
            'invalid-email' => 'Enter a valid email address.',
            'network-request-failed' =>
              'Check your internet connection and try again.',
            'weak-password' =>
              'Choose a stronger password with at least 6 characters.',
            'email-already-in-use' =>
              'This email already has an account. Try signing in.',
            'too-many-requests' => 'Too many attempts. Please try again later.',
            _ =>
              register
                  ? 'Could not create your account. Please try again later. (${e.code})'
                  : 'Could not sign in. Check your email and password, or try again later. (${e.code})',
          },
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not connect. Please try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  static Future<void> saveName(
    User user,
    String displayName,
    ScaffoldMessengerState messenger,
  ) async {
    try {
      await user.updateDisplayName(displayName);
    } on FirebaseAuthException {
      if (!messenger.mounted || FirebaseAuth.instance.currentUser?.uid != user.uid) return;
      messenger.showSnackBar(SnackBar(
        content: const Text('Account created. Your name could not be saved.'),
        action: SnackBarAction(
          label: 'Retry',
          onPressed: () => saveName(user, displayName, messenger),
        ),
      ));
    }
  }

  Future<void> resetPassword() => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PasswordResetDialog(
      auth: widget.auth,
      initialEmail: email.text,
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: AutofillGroup(
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Image.asset(
                          'assets/together_logo.png',
                          width: 132,
                          height: 132,
                          semanticLabel: 'Together logo',
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      register
                          ? 'Your shared space starts here.'
                          : 'Welcome to Together.',
                      style: Theme.of(context).textTheme.headlineLarge,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Sign in to keep your groups with you across devices.',
                    ),
                    const SizedBox(height: 28),
                    if (register) ...[
                      TextFormField(
                        key: const ValueKey('signup-name'),
                        controller: name,
                        enabled: !busy,
                        maxLength: maxDisplayNameLength,
                        autofillHints: const [AutofillHints.name],
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(labelText: 'Name'),
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? 'Enter your name'
                            : null,
                      ),
                      const SizedBox(height: 16),
                    ],
                    TextFormField(
                      controller: email,
                      enabled: !busy,
                      autofillHints: const [AutofillHints.email],
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Email'),
                      validator: (v) => v == null || !v.contains('@')
                          ? 'Enter your email address'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: password,
                      enabled: !busy,
                      obscureText: true,
                      autofillHints: [
                        register
                            ? AutofillHints.newPassword
                            : AutofillHints.password,
                      ],
                      decoration: const InputDecoration(labelText: 'Password'),
                      validator: (v) => v == null || v.length < 6
                          ? 'Use at least 6 characters'
                          : null,
                    ),
                    if (!register)
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton(
                          onPressed: busy ? null : resetPassword,
                          child: const Text('Forgot password?'),
                        ),
                      ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: busy ? null : submit,
                      child: Text(
                        busy
                            ? 'Connecting…'
                            : register
                            ? 'Create account'
                            : 'Sign in',
                      ),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              register = !register;
                              error = null;
                            }),
                      child: Text(
                        register
                            ? 'Already a member? Sign in'
                            : 'New here? Create an account',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class CloudGroupsPage extends StatefulWidget {
  const CloudGroupsPage({
    super.key,
    required this.userId,
    required this.repository,
    required this.onSignOut,
    this.onRequestDeletion,
    this.displayName,
    this.onUpdateDisplayName,
    this.expenseRepository,
    this.invitations,
    this.partyItemRepository,
  });
  final String userId;
  final GroupRepository repository;
  final ExpenseRepository? expenseRepository;
  final InvitationRepository? invitations;
  final PartyItemRepository? partyItemRepository;
  final Future<void> Function() onSignOut;
  final Future<void> Function(String password)? onRequestDeletion;
  final String? displayName;
  final Future<void> Function(String)? onUpdateDisplayName;
  @override
  State<CloudGroupsPage> createState() => _CloudGroupsPageState();
}

class _CloudGroupsPageState extends State<CloudGroupsPage> {
  late Stream<GroupFeed> feed;
  final name = TextEditingController();
  bool saving = false;
  String? error;
  @override
  void initState() {
    super.initState();
    feed = widget.repository.watchGroups(widget.userId);
  }

  @override
  void didUpdateWidget(CloudGroupsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.displayName != widget.displayName) {
      feed = widget.repository.watchGroups(widget.userId);
    }
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> createGroup() async {
    final value = name.text.trim();
    if (value.isEmpty || value.length > 80) {
      setState(() => error = 'Enter a group name with 1–80 characters.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.repository.createGroup(widget.userId, value);
      if (mounted) name.clear();
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Could not save this group. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> editDisplayName() async {
    final update = widget.onUpdateDisplayName;
    if (update == null) return;
    final updatedName = await showDialog<String>(
      context: context,
      builder: (_) => _DisplayNameDialog(initialName: widget.displayName ?? ''),
    );
    if (updatedName == null || updatedName == widget.displayName || !mounted) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      await update(updatedName);
      if (messenger.mounted) {
        messenger.showSnackBar(const SnackBar(content: Text('Name updated.')));
      }
    } on FirebaseException {
      if (messenger.mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Could not update your name. Try again.'),
          ),
        );
      }
    }
  }

  Future<void> deleteAccount() async {
    final request = widget.onRequestDeletion;
    if (request == null) return;
    final submitted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AccountDeletionDialog(onRequest: request),
    );
    if (submitted != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.onSignOut();
    } catch (_) {
      if (messenger.mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Deletion requested. Please sign out manually.'),
          ),
        );
      }
      return;
    }
    if (messenger.mounted) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Account deletion requested.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Together'),
      actions: [
        if (widget.onUpdateDisplayName != null)
          IconButton(
            onPressed: saving ? null : editDisplayName,
            tooltip: 'Edit display name',
            icon: const Icon(Icons.manage_accounts_outlined),
          ),
        TextButton(
          onPressed: saving
              ? null
              : () async {
                  try {
                    await widget.onSignOut();
                  } catch (_) {
                    if (mounted) {
                      setState(
                        () => error = 'Unable to sign out. Please try again.',
                      );
                    }
                  }
                },
          child: const Text('Sign out'),
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                'Good things, shared.',
                style: Theme.of(context).textTheme.headlineLarge,
              ),
              const SizedBox(height: 8),
              const Text(
                'Your groups, expenses, and balances. All in one place.',
              ),
              if (widget.onRequestDeletion != null) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: saving ? null : deleteAccount,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                    minimumSize: const Size.fromHeight(48),
                  ),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete account'),
                ),
              ],
              const SizedBox(height: 24),
              if (widget.invitations != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: OutlinedButton.icon(
                    onPressed: saving
                        ? null
                        : () async {
                            final joinedId = await showDialog<String>(
                              context: context,
                              barrierDismissible: false,
                              builder: (_) => JoinGroupDialog(
                                repository: widget.invitations!,
                                userId: widget.userId,
                              ),
                            );
                            if (joinedId != null && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Group joined. It will appear in your groups.',
                                  ),
                                ),
                              );
                            }
                          },
                    icon: const Icon(Icons.group_add_outlined),
                    label: const Text('Join group'),
                  ),
                ),
              TextField(
                controller: name,
                enabled: !saving,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'New group name'),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: saving ? null : createGroup,
                icon: const Icon(Icons.add),
                label: Text(
                  saving ? 'Waiting for cloud confirmation…' : 'Create group',
                ),
              ),
              if (saving)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'If you are offline, the change will sync when your connection returns.',
                  ),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 28),
              StreamBuilder<GroupFeed>(
                key: const ValueKey('cloud-group-feed'),
                stream: feed,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Column(
                      children: [
                        const Text(
                          'Unable to load groups. Check your connection or try again.',
                        ),
                        TextButton(
                          onPressed: () => setState(
                            () => feed = widget.repository.watchGroups(
                              widget.userId,
                            ),
                          ),
                          child: const Text('Retry'),
                        ),
                      ],
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final data = snapshot.data!;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        data.pendingWrites
                            ? 'Changes waiting to sync'
                            : data.fromCache
                            ? 'Showing saved data • cloud not confirmed'
                            : 'Up to date',
                        style: const TextStyle(fontSize: 15),
                      ),
                      const SizedBox(height: 16),
                      if (data.groups.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'No groups yet. Create your first shared space above.',
                          ),
                        ),
                      for (final group in data.groups)
                        Card(
                          child: ListTile(
                            onTap: widget.expenseRepository == null
                                ? null
                                : () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => widget.invitations != null
                                          ? LiveGroupDetails(
                                              group: group,
                                              userId: widget.userId,
                                              expenses:
                                                  widget.expenseRepository!,
                                              invitations: widget.invitations!,
                                              partyItems:
                                                  widget.partyItemRepository,
                                            )
                                          : GroupDetailsPage(
                                              group: group,
                                              userId: widget.userId,
                                              repository:
                                                  widget.expenseRepository!,
                                              partyItemRepository:
                                                  widget.partyItemRepository,
                                            ),
                                    ),
                                  ),
                            trailing: const Icon(Icons.chevron_right),
                            leading: const Icon(Icons.people_outline),
                            title: Text(group.name),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${group.memberIds.length} member${group.memberIds.length == 1 ? '' : 's'}',
                                ),
                                if (widget.expenseRepository != null)
                                  GroupSummary(
                                    key: ValueKey(group.id),
                                    groupId: group.id,
                                    userId: widget.userId,
                                    repository: widget.expenseRepository!,
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _DisplayNameDialog extends StatefulWidget {
  const _DisplayNameDialog({required this.initialName});

  final String initialName;

  @override
  State<_DisplayNameDialog> createState() => _DisplayNameDialogState();
}

class _DisplayNameDialogState extends State<_DisplayNameDialog> {
  late String name = widget.initialName;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Your display name'),
    scrollable: true,
    content: TextFormField(
      initialValue: name,
      maxLength: maxDisplayNameLength,
      textCapitalization: TextCapitalization.words,
      decoration: const InputDecoration(
        labelText: 'Name',
        helperText: 'Visible to people in your groups',
        helperMaxLines: 2,
      ),
      onChanged: (value) => setState(() => name = value),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: name.trim().isEmpty
            ? null
            : () => Navigator.of(context).pop(name.trim()),
        child: const Text('Save name'),
      ),
    ],
  );
}
