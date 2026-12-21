import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../auth.dart';
import '../replay_repository.dart';
import 'firebase_admin_auth.dart';
import 'firebase_options.dart';
import 'firestore_replay_repository.dart';

const _useEmulator = bool.fromEnvironment('USE_EMULATOR');

Future<({AdminAuth auth, ReplayRepository repository})>
connectFirebase() async {
  await Firebase.initializeApp(
    options: _useEmulator ? emulatorOptions : adasaOptions,
  );
  if (_useEmulator) {
    // The ports in ../firebase/firebase.json.
    FirebaseFirestore.instance.useFirestoreEmulator('localhost', 8090);
    await FirebaseAuth.instance.useAuthEmulator('localhost', 9199);
    await FirebaseStorage.instance.useStorageEmulator('localhost', 9190);
  }
  return (
    auth: FirebaseAdminAuth(FirebaseAuth.instance),
    repository: FirestoreReplayRepository(
      FirebaseFirestore.instance,
      storage: () => FirebaseStorage.instance,
    ),
  );
}
