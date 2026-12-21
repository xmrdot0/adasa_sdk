import 'package:flutter/material.dart';

import 'app.dart';
import 'data/connect.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final (:auth, :repository) = await connectBackend();
  runApp(DashboardApp(auth: auth, repository: repository));
}
