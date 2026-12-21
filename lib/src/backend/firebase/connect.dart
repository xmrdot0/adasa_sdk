import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart';
// Not exported by the package, and needed for the workaround below.
// ignore: implementation_imports
import 'package:cloud_firestore_platform_interface/src/method_channel/method_channel_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../../core/log.dart';
import '../adasa_backend.dart';
import 'firebase_config.dart';
import 'firebase_replay_store.dart';
import 'firestore_backend.dart';
import 'firestore_config_source.dart';
import 'firestore_replay_store.dart';

/// A named app, so the host app's own Firebase project is left alone.
const adasaFirebaseAppName = 'adasa';

Future<AdasaConnection?> connectFirebase({required String accountId}) async {
  final options = adasaFirebaseOptions();
  if (options == null) {
    adasaLog('Firebase is not configured, so nothing will be recorded.');
    return null;
  }
  FirebaseApp? app;
  for (final existing in Firebase.apps) {
    if (existing.name == adasaFirebaseAppName) app = existing; // Hot restart.
  }
  app ??= await Firebase.initializeApp(
    name: adasaFirebaseAppName,
    options: options,
  );
  _supportHostWithoutFirebase(app);
  final firestore = FirebaseFirestore.instanceFor(app: app);
  try {
    // Pieces of recordings pass through Firestore's cache on the phone: keep
    // it small. Writes not sent yet are never dropped from it.
    firestore.settings = const Settings(cacheSizeBytes: 10 * 1024 * 1024);
  } catch (_) {} // Already in use, after a hot restart.
  return AdasaConnection(
    backend: FirestoreBackend(firestore, accountId: accountId),
    replays: adasaSegmentsInStorage
        ? FirebaseReplayStore(
            FirebaseStorage.instanceFor(app: app),
            firestore,
            accountId: accountId,
            dashboardUrl: adasaDashboardUrl,
          )
        : FirestoreReplayStore(
            firestore,
            accountId: accountId,
            dashboardUrl: adasaDashboardUrl,
          ),
    config: FirestoreConfigSource(firestore, accountId: accountId),
  );
}

/// cloud_firestore creates its platform object from the host app's default
/// Firebase app, and throws when there is none, even though we pass our own.
/// Creating it from ours first avoids that. Found and fixed the same way in
/// Nabd.
void _supportHostWithoutFirebase(FirebaseApp app) {
  if (Firebase.apps.any((other) => other.name == defaultFirebaseAppName)) {
    return;
  }
  FirebaseFirestorePlatform.instance = MethodChannelFirebaseFirestore(
    app: app,
    databaseId: '(default)',
  );
}
