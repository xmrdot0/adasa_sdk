import 'package:flutter/material.dart';

import 'data/auth.dart';
import 'data/replay_repository.dart';
import 'replay/timeline.dart';
import 'screens/auth_gate.dart';

class DashboardApp extends StatelessWidget {
  const DashboardApp({super.key, required this.auth, required this.repository});

  final AdminAuth auth;
  final ReplayRepository repository;

  /// Every address starts at sign-in. One that names a recording
  /// (`#/replays/{id}?t=ms`, from `Adasa.getReplayUrl()`) opens it after.
  Route<void> _gate(String? name) => MaterialPageRoute(
    settings: const RouteSettings(name: '/'),
    builder: (_) => AuthGate(
      auth: auth,
      repository: repository,
      link: ReplayLink.parse(name),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Adasa Dashboard',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF2F6BFF)),
      onGenerateInitialRoutes: (name) => [_gate(name)],
      onGenerateRoute: (settings) => _gate(settings.name),
    );
  }
}
