import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../../ai/summarizer.dart';
import '../auth.dart';
import '../replay_repository.dart';
import 'firebase_admin_auth.dart';
import 'firebase_options.dart';
import 'firestore_replay_repository.dart';
import 'gemini_summarizer.dart';

const _useEmulator = bool.fromEnvironment('USE_EMULATOR');

Future<({AdminAuth auth, ReplayRepository repository, SummaryModel summaries})>
connectFirebase() async {
  await Firebase.initializeApp(
    options: _useEmulator ? emulatorOptions : adasaOptions,
  );
  // Before anything else, so every call carries the token. The emulators
  // have no App Check.
  if (!_useEmulator && adasaRecaptchaSiteKey.isNotEmpty) {
    await FirebaseAppCheck.instance.activate(
      providerWeb: ReCaptchaEnterpriseProvider(adasaRecaptchaSiteKey),
    );
  }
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
      uid: () => FirebaseAuth.instance.currentUser?.uid,
    ),
    // After App Check and Auth: it sends their tokens with each call.
    summaries: BackendModel(
      GeminiSummarizer(FirebaseAI.googleAI()),
      name: 'Gemini',
      company: 'Google',
      terms:
          'There is no key to give and nothing is billed: the project uses '
          'Gemini\'s free tier, through Firebase. On that tier Google may '
          'use what is sent to improve its products, and people at Google '
          'may read it. Its terms ask that no personal information is sent, '
          'so use summaries on test recordings only, until the project is '
          'on a paid plan.',
    ),
  );
}
