import 'package:firebase_core/firebase_core.dart';

/// Web app config of the Adasa phase 0 project. Not secret: access is
/// controlled by ../firebase/firestore.rules.
const adasaOptions = FirebaseOptions(
  apiKey: 'AIzaSyDus8apsjhe13IeyitgpEVhvkIUz02iBhw',
  appId: '1:284634436224:web:16122b6f188c7a4be30c65',
  projectId: 'adasa-phase0',
  messagingSenderId: '284634436224',
  authDomain: 'adasa-phase0.firebaseapp.com',
  storageBucket: 'adasa-phase0.firebasestorage.app',
);

/// The reCAPTCHA Enterprise site key that App Check uses to vouch for the
/// dashboard, so Firebase AI Logic lets it call Gemini. Not secret either:
/// every page that uses one shows it. It works only on the project's
/// Hosting domains (see AI summaries in ../DEVELOPMENT.md).
const adasaRecaptchaSiteKey = '6LeSfU0uAAAAAMLgla-LSdBMhgmQQZzBepfqOkrx';

/// Config for the local emulators (`--dart-define=USE_EMULATOR=true`).
const emulatorOptions = FirebaseOptions(
  apiKey: 'demo-key',
  appId: '1:1:web:1',
  projectId: 'demo-adasa',
  messagingSenderId: '1',
  storageBucket: 'demo-adasa.appspot.com',
);
