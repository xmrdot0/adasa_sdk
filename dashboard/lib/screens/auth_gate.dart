import 'package:flutter/material.dart';

import '../data/auth.dart';
import '../data/models.dart';
import '../data/replay_repository.dart';
import '../replay/timeline.dart';
import 'home_shell.dart';
import 'login_screen.dart';

/// Login, then an admin check, then the dashboard.
///
/// This only decides what to show. The security rules are what protect data.
class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    required this.auth,
    required this.repository,
    this.link,
  });

  final AdminAuth auth;
  final ReplayRepository repository;

  /// A recording to open once signed in: the dashboard was opened with a
  /// link from a phone.
  final ReplayLink? link;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late final Stream<String?> _users = widget.auth.userId;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<String?>(
      stream: _users,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final uid = snapshot.data;
        if (uid == null) return LoginScreen(auth: widget.auth);
        return AdminGate(
          key: ValueKey(uid),
          uid: uid,
          repository: widget.repository,
          onSignOut: widget.auth.signOut,
          link: widget.link,
        );
      },
    );
  }
}

class AdminGate extends StatefulWidget {
  const AdminGate({
    super.key,
    required this.uid,
    required this.repository,
    required this.onSignOut,
    this.link,
  });

  final String uid;
  final ReplayRepository repository;
  final VoidCallback onSignOut;
  final ReplayLink? link;

  @override
  State<AdminGate> createState() => _AdminGateState();
}

class _AdminGateState extends State<AdminGate> {
  late Future<Access?> _access = widget.repository.access(widget.uid);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Access?>(
      future: _access,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final access = snapshot.data;
        // A company admin with no app listed has nothing to see yet.
        if (access != null && (access.accounts?.isNotEmpty ?? true)) {
          return HomeShell(
            repository: widget.repository,
            access: access,
            onSignOut: widget.onSignOut,
            link: widget.link,
          );
        }
        return Scaffold(
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  const Icon(Icons.lock_outline, size: 48),
                  Text(
                    access == null
                        ? 'This account is not an admin yet.'
                        : 'This account has no apps yet.',
                  ),
                  const Text(
                    'Ask the owner of this dashboard to give it access, and '
                    'send them this ID:',
                    textAlign: TextAlign.center,
                  ),
                  SelectableText(
                    widget.uid,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (snapshot.hasError)
                    SelectableText('Error: ${snapshot.error}'),
                  FilledButton(
                    onPressed: () => setState(() {
                      _access = widget.repository.access(widget.uid);
                    }),
                    child: const Text('Check again'),
                  ),
                  TextButton(
                    onPressed: widget.onSignOut,
                    child: const Text('Sign out'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
