import 'package:flutter/material.dart';

import 'ai/ai_settings.dart';
import 'ai/summarizer.dart';
import 'data/auth.dart';
import 'data/replay_repository.dart';
import 'replay/timeline.dart';
import 'screens/auth_gate.dart';

/// The AI model, and the admin's settings for it.
typedef AiSetup = ({AiSettings settings, SummaryModel model});

class DashboardApp extends StatelessWidget {
  const DashboardApp({
    super.key,
    required this.auth,
    required this.repository,
    this.ai,
  });

  final AdminAuth auth;
  final ReplayRepository repository;

  /// Null leaves out AI summaries.
  final AiSetup? ai;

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
    final ai = this.ai;
    return MaterialApp(
      title: 'Adasa Dashboard',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF2F6BFF)),
      onGenerateInitialRoutes: (name) => [_gate(name)],
      onGenerateRoute: (settings) => _gate(settings.name),
      // Above the navigator, so every page and dialog sees it.
      builder: ai == null
          ? null
          : (context, child) =>
                AiScope(settings: ai.settings, model: ai.model, child: child!),
    );
  }
}
