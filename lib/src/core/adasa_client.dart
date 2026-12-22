import 'dart:math';

import '../backend/adasa_backend.dart';
import 'device_info.dart';
import 'ids.dart';
import 'local_state.dart';
import 'log.dart';
import 'record.dart';
import 'storage.dart';
import 'validation.dart';

/// A visit ends after this long without activity. The same rule as Nabd.
const sessionTimeout = Duration(minutes: 20);

/// Where an event falls on the recording that is running.
typedef ReplayPosition = ({String replayId, int ms});

/// Who the user is, which visit this is, and what gets sent. The same rules
/// as Nabd's client, so the two can share one core in phase 1.
///
/// Knows nothing about Firebase or recordings.
class AdasaClient {
  AdasaClient({
    required this._backend,
    required this._storage,
    required this.device,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _identity = _storage.read(PreferencesStorage.identityKey);
    _anonId = _storage.read(PreferencesStorage.anonIdKey) ?? _newAnonId();
    _deviceId = _storage.read(PreferencesStorage.deviceIdKey) ?? _newDeviceId();
    _optOut = _storage.read(PreferencesStorage.optOutKey);
    _state = AdasaLocalState(_storage);
  }

  final AdasaBackend _backend;
  final AdasaStorage _storage;
  final DateTime Function() _clock;
  final AdasaDeviceInfo device;

  late String _anonId;
  late final String _deviceId;
  late final AdasaLocalState _state;
  String? _identity;

  /// null: sending. 'all': nothing is recorded. 'system': only events the SDK
  /// makes itself (app launched and the like) are recorded.
  String? _optOut;
  String? _sessionId;
  DateTime? _lastTouchSaved;

  /// Asked for every record, so events land on the recording's timeline.
  ReplayPosition? Function()? replayPosition;

  /// Called when a visit starts, before its "App Launched" event is recorded.
  void Function(String sessionId)? onSessionStart;

  String get anonId => _anonId;
  String get deviceId => _deviceId;
  String? get identity => _identity;
  String? get sessionId => _sessionId;

  /// 1 for the first visit on this install, 2 for the next...
  int get visitNumber => _state.visits;
  bool get isOptedOut => _optOut != null;

  /// Identifies the user. [profile] must contain `Identity`.
  void onUserLogin(Map<String, Object?> profile) {
    final identity = parseIdentity(profile['Identity']);
    if (identity == null) {
      // Without it, this data could be attached to the wrong person.
      adasaLog('onUserLogin ignored: "Identity" is missing or invalid.');
      return;
    }
    // Another account on the same device must not inherit the history.
    if (_identity != null && _identity != identity) _anonId = _newAnonId();
    _identity = identity;
    _storage.write(PreferencesStorage.identityKey, identity);

    final props = cleanProperties(
      Map.of(profile)..remove('Identity'),
      maxCount: maxProfileProperties,
      allowLists: true,
    );
    _send(AdasaRecordType.login, props: props);
  }

  /// Sets properties on the profile without signing in anyone.
  void profileSet(Map<String, Object?> values) {
    final props = cleanProperties(
      Map.of(values)..remove('Identity'),
      maxCount: maxProfileProperties,
      allowLists: true,
    );
    if (props.isEmpty) return;
    _send(AdasaRecordType.profile, props: props);
  }

  /// Records something the user did.
  void recordEvent(String name, [Map<String, Object?> properties = const {}]) {
    if (!isValidEventName(name)) {
      adasaLog('Event "$name" dropped: invalid name.');
      return;
    }
    _send(
      AdasaRecordType.event,
      name: name,
      props: cleanProperties(properties, maxCount: maxEventProperties),
    );
  }

  /// A purchase: [details] for the whole order, [items] for what was in it.
  void recordChargedEvent(
    Map<String, Object?> details,
    List<Map<String, Object?>> items,
  ) {
    _send(
      AdasaRecordType.event,
      name: chargedEventName,
      props: cleanProperties(details, maxCount: maxEventProperties),
      items: cleanItems(items),
    );
  }

  /// False when [screenName] cannot be used.
  bool recordScreenView(String screenName) {
    final name = screenName.trim();
    if (name.isEmpty || name.length > maxNameLength) {
      adasaLog('Screen view dropped: invalid name.');
      return false;
    }
    _send(
      AdasaRecordType.event,
      name: screenViewedEventName,
      props: {'Screen Name': name},
    );
    return true;
  }

  /// An event the SDK makes itself, such as a recording starting. One known
  /// only later, such as a rage tap, happened [ago].
  void recordSdkEvent(
    String name,
    Map<String, Object?> properties, {
    Duration ago = Duration.zero,
  }) {
    _send(
      AdasaRecordType.event,
      name: name,
      props: cleanProperties(properties, maxCount: maxEventProperties),
      ago: ago,
    );
  }

  /// Later events go to a new anonymous profile.
  void logout() {
    if (_identity == null) return;
    _identity = null;
    _storage.write(PreferencesStorage.identityKey, null);
    _anonId = _newAnonId();
  }

  /// Stops sending. With [allowSystemEvents], events the SDK makes itself,
  /// such as the app being launched, still go out.
  void setOptOut(bool optOut, [bool allowSystemEvents = false]) {
    _optOut = optOut ? (allowSystemEvents ? 'system' : 'all') : null;
    _storage.write(PreferencesStorage.optOutKey, _optOut);
  }

  void setOffline(bool offline) => _backend.setOffline(offline);

  // ---- Visits

  /// Call once per app launch.
  void start() {
    _state.countLaunch();
    touch();
  }

  /// Call when the app comes back to the foreground. A visit that has been
  /// idle for [sessionTimeout] ends and a new one starts.
  void touch() {
    final now = _clock();
    final last = _state.lastActivity;
    if (_sessionId == null ||
        last == null ||
        now.difference(last) > sessionTimeout) {
      final id = randomHex();
      _sessionId = id;
      _state.startVisit(now);
      onSessionStart?.call(id);
      _send(AdasaRecordType.event, name: appLaunchedEventName, system: true);
    } else {
      _state.touch(now);
    }
    _lastTouchSaved = now;
  }

  void _send(
    AdasaRecordType type, {
    String? name,
    Map<String, Object> props = const {},
    List<Map<String, Object>>? items,
    bool system = false,
    Duration ago = Duration.zero,
  }) {
    if (_optOut == 'all' || (_optOut == 'system' && !system)) {
      adasaDebug('Not recorded: opted out.');
      return;
    }
    final now = _clock();
    // Activity keeps the visit alive. Saved at most once a minute.
    final saved = _lastTouchSaved;
    if (saved == null || now.difference(saved) > const Duration(minutes: 1)) {
      _state.touch(now);
      _lastTouchSaved = now;
    }
    ReplayPosition? position;
    try {
      position = replayPosition?.call();
    } catch (_) {}
    final replayMs = position == null
        ? null
        : max(0, position.ms - ago.inMilliseconds);
    adasaDebug('Recording ${name ?? type.name}.');
    _backend.send(
      AdasaRecord(
        id: randomHex(),
        type: type,
        name: name,
        ts: now.subtract(ago).toUtc(),
        anonId: _anonId,
        deviceId: _deviceId,
        device: device,
        identity: _identity,
        props: props,
        items: items,
        session: _sessionId,
        replayId: position?.replayId,
        replayMs: replayMs,
      ),
    );
  }

  String _newAnonId() {
    final id = 'a-${randomHex()}';
    _storage.write(PreferencesStorage.anonIdKey, id);
    return id;
  }

  String _newDeviceId() {
    final id = 'd-${randomHex()}';
    _storage.write(PreferencesStorage.deviceIdKey, id);
    return id;
  }
}
