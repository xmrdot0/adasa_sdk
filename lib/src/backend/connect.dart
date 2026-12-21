import '../core/region.dart';
import 'adasa_backend.dart';
import 'firebase/connect.dart';

typedef AdasaConnector =
    Future<AdasaConnection?> Function({
      required String accountId,
      required String token,
      required AdasaRegion region,
    });

/// Connects to the server Adasa uses. This is the only place that chooses it:
/// to replace Firebase, write another [AdasaConnection] and return it here.
///
/// Null, after saying why, when nothing can be recorded on this device.
Future<AdasaConnection?> connectBackend({
  required String accountId,
  required String token, // Not checked by Firebase.
  required AdasaRegion region, // Firebase has one location.
}) => connectFirebase(accountId: accountId);
