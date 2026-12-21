import 'package:flutter/foundation.dart';

import 'sensitive_text.dart';

const _maxPerError = 3;
const _maxErrors = 100;

/// Turns uncaught Flutter errors into `Error` events on the recording's
/// timeline. The app's own handlers, such as Crashlytics or Sentry, still run.
class ErrorReporter {
  ErrorReporter(this._record);

  final void Function(Map<String, Object> properties) _record;
  final _counts = <String, int>{};
  int _total = 0;

  /// The same error is reported 3 times at most, and 100 errors in all, so
  /// a broken build method cannot flood the app's data.
  void report(Object error, StackTrace? stack) {
    final hash = stackHash(error, stack);
    final count = _counts[hash] ?? 0;
    if (count >= _maxPerError || _total >= _maxErrors) return;
    _counts[hash] = count + 1;
    _total++;
    var message = redactText(error.toString());
    if (message.length > 1024) message = message.substring(0, 1024);
    _record({
      'type': error.runtimeType.toString(),
      'message': message,
      'stack_hash': hash,
    });
  }

  /// Wraps the handlers in place now. Call `Adasa.init` after setting up
  /// other error tools, or call `Adasa.recordError` from yours.
  void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      _safely(() => report(details.exception, details.stack));
      (previous ?? FlutterError.presentError)(details);
    };
    final dispatcher = PlatformDispatcher.instance;
    final previousPlatform = dispatcher.onError;
    dispatcher.onError = (error, stack) {
      _safely(() => report(error, stack));
      return previousPlatform?.call(error, stack) ?? false;
    };
  }

  static void _safely(void Function() action) {
    try {
      action();
    } catch (_) {}
  }
}

/// Groups the same error together: its type and the top of its stack.
String stackHash(Object error, StackTrace? stack) {
  final top = (stack?.toString() ?? '').split('\n').take(8).join('\n');
  var hash = 0x811c9dc5;
  for (final unit in '${error.runtimeType}\n$top'.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}
