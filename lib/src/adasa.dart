import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'backend/connect.dart';
import 'core/adasa_client.dart';
import 'core/device_info.dart';
import 'core/log.dart';
import 'core/region.dart';
import 'core/storage.dart';
import 'core/validation.dart';
import 'replay/capture.dart';
import 'replay/errors.dart';
import 'replay/native.dart';
import 'replay/options.dart';
import 'replay/recorder.dart';
import 'replay/segment_queue.dart';
import 'replay/surface.dart';
import 'replay/uploader.dart';
import 'widgets/consent_sheet.dart';
import 'widgets/navigator_observer.dart';

/// Everything [Adasa.init] sets up.
class _Runtime {
  _Runtime(this.client, this.recorder, this.errors);

  final AdasaClient client;
  final ReplayRecorder recorder;
  final ErrorReporter errors;
}

/// Entry point of the SDK.
///
/// No method here ever throws: a problem inside the SDK must not crash the
/// host app. Problems are printed in debug builds.
abstract final class Adasa {
  static Future<_Runtime?>? _runtime;

  /// Names screens from routes: `navigatorObservers: [Adasa.navigatorObserver]`.
  static final AdasaNavigatorObserver navigatorObserver =
      AdasaNavigatorObserver();

  /// Call once, after `WidgetsFlutterBinding.ensureInitialized()`, and wrap
  /// the app in `AdasaRoot`.
  ///
  /// Awaiting it is optional: calls made before it completes run afterwards,
  /// in the order they were made.
  static Future<void> init({
    required String accountId,
    required String token, // Not verified until there is a server (phase 1).
    AdasaRegion region = AdasaRegion.ksa,
    AdasaOptions options = const AdasaOptions(),
  }) {
    adasaScreenListener ??= (name) => tagScreen(name);
    return _runtime ??= _connect(accountId, token, region, options);
  }

  // ---- Consent

  /// Recording starts after `setConsent(true)` when `requireConsent` is on,
  /// which is the default. `false` stops it and deletes what is waiting on
  /// the device. [textVersion] names the text the user agreed to, and is
  /// recorded with the answer.
  static Future<void> setConsent(bool granted, {String? textVersion}) =>
      _run((r) => r.recorder.setConsent(granted, textVersion));

  /// The user's answer, or null if they were never asked.
  static Future<bool?> getConsent() => _ask(null, (r) => r.recorder.consent);

  /// Shows the ready-made consent sheet, in Arabic or English, and records
  /// the answer. Needs [navigatorObserver] on your navigator. Null when it
  /// could not be shown.
  static Future<bool?> showConsentSheet({
    String? title,
    String? message,
    String? allowLabel,
    String? declineLabel,
    String textVersion = defaultConsentTextVersion,
  }) async {
    try {
      final navigator = navigatorObserver.navigator;
      if (navigator == null) {
        adasaLog(
          'showConsentSheet needs Adasa.navigatorObserver in '
          'navigatorObservers.',
        );
        return null;
      }
      final answer = await showAdasaConsentSheet(
        navigator,
        title: title,
        message: message,
        allowLabel: allowLabel,
        declineLabel: declineLabel,
      );
      if (answer != null) await setConsent(answer, textVersion: textVersion);
      return answer;
    } catch (error) {
      adasaLog('showConsentSheet failed: $error');
      return null;
    }
  }

  // ---- Who the user is and what they do: the same calls as Nabd

  /// Identifies the user. Call on login and sign-up only.
  ///
  /// [profile] must contain `Identity`, your own ID for this user.
  static Future<void> onUserLogin(Map<String, Object?> profile) {
    final copy = Map.of(profile);
    return _run((r) {
      final identity = parseIdentity(copy['Identity']);
      final current = r.client.identity;
      if (identity != null && current != null && identity != current) {
        r.recorder.changeOwner(() => r.client.onUserLogin(copy));
      } else {
        r.client.onUserLogin(copy);
      }
    });
  }

  /// Sets properties on the profile without signing in anyone.
  static Future<void> profileSet(Map<String, Object?> properties) {
    final copy = Map.of(properties);
    return _run((r) => r.client.profileSet(copy));
  }

  /// Same as [profileSet].
  static Future<void> pushProfile(Map<String, Object?> properties) =>
      profileSet(properties);

  /// Records something the user did. It shows on the recording's timeline.
  static Future<void> recordEvent(
    String name, [
    Map<String, Object?> properties = const {},
  ]) {
    final copy = Map.of(properties);
    return _run((r) => r.client.recordEvent(name, copy));
  }

  /// Same as [recordEvent].
  static Future<void> logEvent(
    String name, [
    Map<String, Object?> properties = const {},
  ]) => recordEvent(name, properties);

  /// A purchase. [details] describe the whole order (`Amount`, `Currency`...),
  /// [items] what was in it, one map per product.
  static Future<void> recordChargedEvent(
    Map<String, Object?> details,
    List<Map<String, Object?>> items,
  ) {
    final copyDetails = Map.of(details);
    final copyItems = [for (final item in items) Map.of(item)];
    return _run((r) => r.client.recordChargedEvent(copyDetails, copyItems));
  }

  /// Names the screen the user is on. Screens named like payment, card, OTP,
  /// wallet, bank, PIN or password screens are hidden whole.
  static Future<void> tagScreen(String screenName) => _run((r) {
    if (r.client.recordScreenView(screenName)) {
      r.recorder.setScreen(screenName.trim());
    }
  });

  /// Same as [tagScreen].
  static Future<void> recordScreenView(String screenName) =>
      tagScreen(screenName);

  /// Call when the user logs out. Later events go to a new anonymous profile.
  static Future<void> logout() => _run((r) {
    if (r.client.identity != null) r.recorder.changeOwner(r.client.logout);
  });

  // ---- Masking

  /// Hides the whole screen until called with false, such as on a screen
  /// that shows a statement. Taps are left out too.
  static Future<void> maskScreen(bool masked) =>
      _run((r) => r.recorder.maskScreen = masked);

  // ---- Recording

  /// Stops taking frames until [resumeRecording]. The recording goes on.
  static Future<void> pauseRecording() => _run((r) => r.recorder.pause());

  /// After [pauseRecording] or [stopRecording].
  static Future<void> resumeRecording() => _run((r) => r.recorder.resume());

  /// Ends the recording. A new one starts on [resumeRecording].
  static Future<void> stopRecording() => _run((r) => r.recorder.stop());

  // ---- Privacy

  /// Stops all recording and events, and deletes recordings waiting on the
  /// device. With [allowSystemEvents] the SDK's own events, such as the app
  /// being launched, still go out. Remembered between launches.
  static Future<void> setOptOut(
    bool optOut, [
    bool allowSystemEvents = false,
  ]) => _run((r) {
    r.client.setOptOut(optOut, allowSystemEvents);
    r.recorder.optOutChanged();
  });

  /// While offline nothing is sent. It is kept on the device and sent once
  /// back online. Not remembered between launches.
  static Future<void> setOffline(bool offline) => _run((r) {
    r.client.setOffline(offline);
    r.recorder.setOffline(offline);
  });

  /// Deletes the recordings waiting on this device and forgets the consent
  /// answer, so recording stops until consent is given again.
  static Future<void> deleteLocalData() async {
    final runtime = await _ready();
    try {
      await runtime?.recorder.deleteLocalData();
    } catch (error) {
      adasaLog('deleteLocalData failed: $error');
    }
  }

  // ---- The current recording

  /// The ID of the recording running now, or null.
  static Future<String?> getReplayId() =>
      _ask(null, (r) => r.recorder.replayId);

  /// A dashboard link to this moment of the recording, for a crash report or
  /// a support ticket. Null when nothing is being recorded.
  static Future<String?> getReplayUrl() =>
      _ask(null, (r) => r.recorder.replayLink()?.toString());

  // ---- Errors

  /// Records an error your app caught, on the recording's timeline.
  static Future<void> recordError(Object error, [StackTrace? stack]) =>
      _run((r) => r.errors.report(error, stack));

  // ---- Debug

  /// Prints what is recorded, in debug builds only.
  static void setDebug(bool debug) =>
      adasaLogLevel = debug ? AdasaLogLevel.debug : AdasaLogLevel.info;

  /// Paints what is hidden in red on the real screen, so each screen can be
  /// checked before release. Ignored in release builds. The overlay is never
  /// recorded.
  static Future<void> showMaskOverlay(bool show) =>
      _run((r) => r.recorder.showMaskOverlay = show);

  // ---- Tests

  /// Stands in for the real server in tests. Pass null to reset.
  @visibleForTesting
  static AdasaConnector? connectorForTesting;

  @visibleForTesting
  static AdasaStorage? storageForTesting;

  @visibleForTesting
  static AdasaNative? nativeForTesting;

  @visibleForTesting
  static SegmentQueue? queueForTesting;

  @visibleForTesting
  static AdasaDeviceInfo? deviceForTesting;

  /// Tests check that error handlers are left as they were.
  @visibleForTesting
  static bool installErrorHandlers = true;

  /// Undoes [init], so a test can call it again.
  @visibleForTesting
  static Future<void> resetForTesting() async {
    final runtime = await _runtime;
    runtime?.recorder.dispose();
    _runtime = null;
    adasaScreenListener = null;
  }

  // ---- Setting up

  static Future<_Runtime?> _connect(
    String accountId,
    String token,
    AdasaRegion region,
    AdasaOptions options,
  ) async {
    try {
      if (!isValidAccountId(accountId)) {
        adasaLog(
          'Invalid accountId, so nothing will be recorded. Use 1 to 64 '
          'letters, digits, "-", "_" or ".".',
        );
        return null;
      }
      final connect = connectorForTesting ?? connectBackend;
      final connection = await connect(
        accountId: accountId,
        token: token,
        region: region,
      );
      if (connection == null) return null;
      final storage = storageForTesting ?? await PreferencesStorage.load();
      final device = deviceForTesting ?? await readDeviceInfo();
      final native = nativeForTesting ?? const AdasaNative();

      // Recording is for Android and iOS. Events work everywhere.
      final mobile =
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS);
      var queue = queueForTesting;
      if (queue == null && mobile) {
        final folder = await native.storageDirectory();
        if (folder != null) {
          queue = DiskSegmentQueue(Directory('$folder/segments'));
        }
      }

      final client = AdasaClient(
        backend: connection.backend,
        storage: storage,
        device: device,
      );
      final recorder = ReplayRecorder(
        client: client,
        storage: storage,
        capture: ScreenCapture(native: native),
        options: options,
        queue: queue,
        uploader: queue == null
            ? null
            : SegmentUploader(
                queue: queue,
                store: connection.replays,
                native: native,
              ),
        replayUrl: connection.replays.replayUrl,
        supported: mobile && queue != null,
      );
      final errors = ErrorReporter((properties) {
        client.recordSdkEvent(errorEventName, {
          ...properties,
          'screen': ?recorder.screen,
        });
        recorder.noteError();
      });
      client
        ..onSessionStart = recorder.onSessionStart
        ..replayPosition = recorder.position;
      if (installErrorHandlers) errors.install();

      client.start();
      recorder.start(connection.config);
      return _Runtime(client, recorder, errors);
    } catch (error) {
      adasaLog('init failed: $error');
      return null;
    }
  }

  static Future<_Runtime?> _ready() async {
    final pending = _runtime;
    if (pending == null) {
      adasaLog('Call Adasa.init() first. This call was ignored.');
      return null;
    }
    try {
      return await pending;
    } catch (_) {
      return null;
    }
  }

  static Future<T> _ask<T>(T fallback, T Function(_Runtime runtime) read) async {
    try {
      final runtime = await _runtime;
      return runtime == null ? fallback : read(runtime);
    } catch (error) {
      adasaLog('call failed: $error');
      return fallback;
    }
  }

  static Future<void> _run(void Function(_Runtime runtime) action) async {
    final runtime = await _ready();
    if (runtime == null) return;
    try {
      action(runtime);
    } catch (error) {
      adasaLog('call failed: $error');
    }
  }
}
