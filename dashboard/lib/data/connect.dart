import 'auth.dart';
import 'firebase/connect.dart';
import 'replay_repository.dart';

/// Connects to the server the dashboard uses. This is the only place that
/// chooses it: to replace Firebase, implement [AdminAuth] and
/// [ReplayRepository] and return them here.
Future<({AdminAuth auth, ReplayRepository repository})> connectBackend() =>
    connectFirebase();
