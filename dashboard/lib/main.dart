import 'package:flutter/material.dart';

import 'ai/ai_settings.dart';
import 'ai/settings_store.dart';
import 'app.dart';
import 'data/connect.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final (:auth, :repository, :summaries) = await connectBackend();
  runApp(
    DashboardApp(
      auth: auth,
      repository: repository,
      // The only place that chooses the AI model: the backend's own (Gemini,
      // through Firebase), or claudeWithOwnKey() from
      // ai/anthropic_summarizer.dart, where each admin gives a key.
      ai: (settings: AiSettings(browserStore()), model: summaries),
    ),
  );
}
