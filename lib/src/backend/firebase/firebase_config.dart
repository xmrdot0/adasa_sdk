import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

// Phase 0 is hard-coded on purpose, like Nabd. These values identify the Adasa
// Firebase project (not the host app's). They are not secrets: access is
// controlled by firebase/firestore.rules and firebase/storage.rules.
//
// The apps "Adasa SDK (Android)" and "Adasa SDK (iOS)", registered as
// io.adasa.sdk in the adasa-phase0 project. DEVELOPMENT.md says where each
// value comes from.
const _projectId = 'adasa-phase0';
const _messagingSenderId = '284634436224';
const _storageBucket = 'adasa-phase0.firebasestorage.app';
const _androidApiKey = 'AIzaSyC2G9Tq5OjLj4yMtqdsEvY6E-wltSf1eiA';
const _androidAppId = '1:284634436224:android:c04593dcd622a287e30c65';
const _iosApiKey = 'AIzaSyDYFExayr_1Hy7Fj5OI3ijT-UWgVgxqHJ0';
const _iosAppId = '1:284634436224:ios:240c5c12de90c690e30c65';

/// The Phase 0 dashboard (`dashboard/`, on Firebase Hosting), for links to a
/// recording. Empty for none.
const adasaDashboardUrl = 'https://adasa-phase0.web.app';

/// Where segment files go. False: in Firestore, in pieces, which works on the
/// free plan. True: in Storage, which needs the Blaze plan and a bucket
/// (DEVELOPMENT.md). Both are indexed in Firestore the same way.
const adasaSegmentsInStorage = false;

/// Null on platforms other than Android and iOS, and until the values above
/// are filled in.
FirebaseOptions? adasaFirebaseOptions() {
  if (kIsWeb || _projectId.isEmpty || _storageBucket.isEmpty) return null;
  final (apiKey, appId) = switch (defaultTargetPlatform) {
    TargetPlatform.android => (_androidApiKey, _androidAppId),
    TargetPlatform.iOS => (_iosApiKey, _iosAppId),
    _ => ('', ''),
  };
  if (apiKey.isEmpty || appId.isEmpty) return null;
  return FirebaseOptions(
    apiKey: apiKey,
    appId: appId,
    projectId: _projectId,
    messagingSenderId: _messagingSenderId,
    storageBucket: _storageBucket,
  );
}
