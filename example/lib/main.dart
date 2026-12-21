import 'package:adasa_sdk/adasa_sdk.dart';
import 'package:flutter/material.dart';

import 'app.dart';

/// The app's ID in Adasa. Keep it the same for an installed app.
const demoAccountId = 'adasa-demo';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Adasa.setDebug(true);
  await Adasa.init(
    accountId: demoAccountId,
    token: 'sdk_test_example',
    options: const AdasaOptions(showRecordingIndicator: true),
  );
  runApp(const AdasaRoot(child: DemoApp()));
}
