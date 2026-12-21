import 'package:flutter/foundation.dart';

/// How much the SDK prints. Release builds never print, whatever the level.
enum AdasaLogLevel {
  /// Nothing.
  off,

  /// Problems, such as an event that was dropped. The default.
  info,

  /// Also one line for everything that is recorded (names only).
  debug,
}

AdasaLogLevel adasaLogLevel = AdasaLogLevel.info;

/// Debug-only logging. Never pass personal data to this.
void adasaLog(String message) {
  if (kDebugMode && adasaLogLevel != AdasaLogLevel.off) {
    debugPrint('[Adasa] $message');
  }
}

/// Like [adasaLog], for the [AdasaLogLevel.debug] level only.
void adasaDebug(String message) {
  if (kDebugMode && adasaLogLevel == AdasaLogLevel.debug) {
    debugPrint('[Adasa] $message');
  }
}
