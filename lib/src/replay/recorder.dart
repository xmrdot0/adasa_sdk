import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../backend/adasa_backend.dart';
import '../core/adasa_client.dart';
import '../core/ids.dart';
import '../core/log.dart';
import '../core/storage.dart';
import '../core/validation.dart';
import 'capture.dart';
import 'gestures.dart';
import 'masking.dart';
import 'native.dart';
import 'options.dart';
import 'replay_config.dart';
import 'segment.dart';
import 'segment_queue.dart';
import 'sensitive_text.dart';
import 'surface.dart';
import 'uploader.dart';

/// A recording ends after this long, and a new one starts.
const maxReplayLength = Duration(minutes: 60);

/// A recording ends when the app stays in the background longer than this.
const backgroundLimit = Duration(minutes: 5);

/// Recordings shorter than this are not kept.
const minReplayLength = Duration(seconds: 3);

/// The settings are downloaded again when the app comes back after this.
const configRefreshInterval = Duration(hours: 1);

/// How often the UI thread is checked, and taps decided, while recording.
const watchInterval = Duration(milliseconds: 100);

/// The UI thread stopped longer than this: a UI freeze (the plan's 700 ms).
const freezeThreshold = Duration(milliseconds: 700);

/// Longer than this, the phone slept or a debugger paused the app.
const maxFreeze = Duration(minutes: 1);

/// Leaving the app this soon after a rage tap, a UI freeze or an error is a
/// rage quit.
const rageQuitWindow = Duration(seconds: 10);

/// At most this many events of each problem in one recording. The recording
/// is still tagged with it.
const maxProblemEvents = 30;

final _uptime = Stopwatch()..start();

/// Milliseconds on a clock that only moves forwards: a change of the phone's
/// clock doesn't move a recording's timeline.
int _monotonicMs() => _uptime.elapsedMilliseconds;

class _Replay {
  _Replay(this.id, this.startTs, this._now) : _start = _now();

  final String id;

  /// Milliseconds since 1970 when it began.
  final int startTs;
  final int Function() _now;
  final int _start;
  int seq = 0;
  SegmentBuilder? segment;
  String? lastHash;

  /// Its problems so far, as tags: `rage_tap`, `dead_tap`, `ui_freeze`,
  /// `rage_quit`.
  final friction = <String>{};

  /// Problem events sent, by tag.
  final problems = <String, int>{};

  /// The latest rage tap, UI freeze or error, and when it was known: a
  /// freeze once it ended.
  ({String name, int t})? lastProblem;

  /// Milliseconds since it began.
  int get ms => _now() - _start;
}

/// Decides when to record, and turns frames, touches and scrolling into
/// segments on disk for the uploader.
///
/// Records only while all of these hold: the platform is supported, the user
/// has not opted out, consent is given (when required), the server's
/// settings allow it, this session was sampled in, nothing stopped it, the
/// app is in the foreground, and an `AdasaRoot` is on screen.
class ReplayRecorder with WidgetsBindingObserver {
  ReplayRecorder({
    required this.client,
    required this.storage,
    required this.capture,
    required this.options,
    this.queue,
    this.uploader,
    this.replayUrl,
    this.supported = true,
    Random? random,
    DateTime Function()? clock,
    int Function()? monotonicMs,
  }) : _random = random ?? Random(),
       _clock = clock ?? DateTime.now,
       _monotonic = monotonicMs ?? _monotonicMs {
    _consent = switch (storage.read(PreferencesStorage.consentKey)) {
      'granted' => true,
      'denied' => false,
      _ => null,
    };
    _loadCachedConfig();
  }

  final AdasaClient client;
  final AdasaStorage storage;
  final ScreenCapture capture;
  final AdasaOptions options;
  final SegmentQueue? queue;
  final SegmentUploader? uploader;
  final Uri? Function(String replayId, int ms)? replayUrl;
  final bool supported;
  final Random _random;
  final DateTime Function() _clock;
  final int Function() _monotonic;
  late final _ticker = FrameTicker(_onTick);
  late final _gestures = GestureTracker(
    onGesture: (gesture) => _replay?.segment?.addGesture(gesture),
    onRageTap: _onRageTap,
    onDeadTap: _onDeadTap,
  );

  bool _started = false;
  bool? _consent;
  ReplayConfig? _config;
  bool _configKnown = false;
  AdasaConfigSource? _configSource;
  DateTime? _configFetchedAt;
  /// Drawn once per visit. The visit is recorded while it is under the
  /// sample rate, so a lower rate from the server applies to it at once.
  double? _sampleDraw;
  bool _paused = false;
  bool _stopped = false;
  bool _foreground = true;
  bool _maskScreen = false;
  bool _busy = false;
  String? _screen;
  String? _orientation;
  DateTime? _backgroundSince;
  CaptureSurface? _surface;
  _Replay? _replay;

  final _hiddenPointers = <int, bool>{};
  final _lastMove = <int, int>{};
  double _scrollPending = 0;
  int _scrollAt = -1000;

  bool _overlay = false;
  Timer? _overlayTimer;
  MaskScan? _shown;

  Timer? _watch;
  int? _lastWatch;
  int _screenChanges = 0;
  int _lifecycleChanges = 0;
  PhoneContext? _phone;

  // ---- What the app asks

  bool? get consent => _consent;
  String? get replayId => _replay?.id;
  String? get screen => _screen;

  ReplayPosition? position() {
    final replay = _replay;
    return replay == null ? null : (replayId: replay.id, ms: replay.ms);
  }

  Uri? replayLink() {
    final replay = _replay;
    return replay == null ? null : replayUrl?.call(replay.id, replay.ms);
  }

  /// Until the settings were read once, everything is masked.
  MaskLevel get maskLevel {
    if (!_configKnown) return MaskLevel.strict;
    final server = _config?.maskLevel;
    return server == null
        ? options.maskLevel
        : stricterMaskLevel(options.maskLevel, server);
  }

  ReplayConfig get _settings => _config ?? const ReplayConfig();
  double get _sampleRate => _config?.sampleRate ?? options.sampleRate;
  bool get _screenHidden => _maskScreen || isSensitiveScreenName(_screen);

  // ---- Starting

  /// Call once, after the client has started its first session.
  void start(AdasaConfigSource config) {
    _started = true;
    _configSource = config;
    adasaSurface.addListener(_onSurface);
    _surface = adasaSurface.value;
    adasaScrollListener = _onScroll;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    WidgetsBinding.instance.addObserver(this);
    _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);
    _orientation = _currentOrientation();
    unawaited(_refreshConfig());
    unawaited(_refreshPhone());
    final queue = this.queue;
    if (queue is DiskSegmentQueue) {
      // Segments left from earlier launches go first.
      unawaited(queue.prune().then((_) => uploader?.kick()));
    } else {
      uploader?.kick();
    }
    _update();
  }

  /// For tests: lets go of everything [start] took.
  void dispose() {
    _started = false;
    _ticker.stop();
    _watch?.cancel();
    _watch = null;
    _overlayTimer?.cancel();
    uploader?.cancel();
    adasaSurface.removeListener(_onSurface);
    if (adasaScrollListener == _onScroll) adasaScrollListener = null;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    WidgetsBinding.instance.removeObserver(this);
    adasaIndicator.value = false;
  }

  /// Given to the client: each visit is in or out of the sample, once.
  void onSessionStart(String sessionId) {
    if (_replay != null) _endReplay('background');
    _sampleDraw = _random.nextDouble();
    if (!_sampledIn) adasaDebug('This session is not in the recording sample.');
  }

  bool get _sampledIn {
    final draw = _sampleDraw;
    return draw != null && draw < _sampleRate;
  }

  // ---- What the app tells us

  void setConsent(bool granted, String? textVersion) {
    _consent = granted;
    storage.write(
      PreferencesStorage.consentKey,
      granted ? 'granted' : 'denied',
    );
    client.recordSdkEvent(
      granted ? consentGivenEventName : consentWithdrawnEventName,
      {'text_version': textVersion ?? 'app'},
    );
    if (!granted) _forget('consent');
    _update();
  }

  /// Call after the client's opt-out changed.
  void optOutChanged() {
    if (client.isOptedOut) {
      _forget('optout');
    } else {
      uploader?.kick();
    }
    _update();
  }

  /// A recording belongs to one person: it ends before [change] hands what
  /// follows to someone else (logout, or another user's login), and a new
  /// one starts after.
  void changeOwner(void Function() change) {
    if (_replay != null) _endReplay('owner');
    change();
    _update();
  }

  void pause() {
    _paused = true;
    _update();
  }

  void resume() {
    _paused = false;
    _stopped = false;
    _update();
  }

  void stop() {
    _stopped = true;
    _update();
  }

  set maskScreen(bool masked) {
    _maskScreen = masked;
    _updateOverlay();
  }

  void setScreen(String name) {
    _screen = name;
    _screenChanges++;
    _replay?.segment?.addScreen(name);
  }

  void noteError() {
    final replay = _replay;
    if (replay == null) return;
    replay.segment?.markError();
    replay.lastProblem = (name: errorEventName, t: replay.ms);
  }

  void setOffline(bool offline) => uploader?.setOffline(offline);

  /// Deletes what waits on this device and forgets the consent answer.
  Future<void> deleteLocalData() async {
    _consent = null;
    storage.write(PreferencesStorage.consentKey, null);
    _forget('consent');
    _update();
    await queue?.clear();
  }

  set showMaskOverlay(bool show) {
    if (kReleaseMode) return; // A tool for review, never for users.
    _overlay = show;
    _updateOverlay();
  }

  // ---- Deciding

  String? get _blocked {
    if (!supported) return 'unsupported';
    if (client.isOptedOut) return 'optout';
    if (_consent == false || (options.requireConsent && _consent != true)) {
      return 'consent';
    }
    final config = _config;
    if (config != null && (config.kill || !config.record)) return 'kill';
    if (!_sampledIn) return 'sample';
    if (_stopped) return 'stop';
    return null;
  }

  bool get _capturing =>
      _replay != null && _foreground && !_paused && _surface != null;

  void _update() {
    if (!_started) return;
    final blocked = _blocked;
    if (blocked != null) {
      if (_replay != null) _endReplay(blocked);
    } else if (_replay == null && _foreground && !_paused && _surface != null) {
      _startReplay();
    }
    final replay = _replay;
    if (replay != null && _capturing) {
      replay.segment ??= _newSegment(replay);
      _ticker.start(Duration(milliseconds: 1000 ~/ _settings.maxFps));
      if (_watch == null) {
        _lastWatch = null;
        _watch = Timer.periodic(watchInterval, _onWatch);
      }
    } else {
      _ticker.stop();
      if (_watch != null) {
        _stopWatch();
        // Paused: what the taps were is decided now.
        if (replay != null) _gestures.flush(replay.ms, _activity());
      }
    }
    adasaIndicator.value = _capturing && options.showRecordingIndicator;
    _updateOverlay();
  }

  void _startReplay() {
    final replay = _Replay(
      'r-${randomHex()}',
      _clock().millisecondsSinceEpoch,
      _monotonic,
    );
    _replay = replay;
    _gestures.reset();
    client.recordSdkEvent(replayStartedEventName, {'replay_id': replay.id});
    adasaDebug('Recording ${replay.id}.');
  }

  /// [keep] false throws away what wasn't saved yet, for opt-out and consent.
  void _endReplay(String reason, {bool keep = true}) {
    final replay = _replay;
    if (replay == null) return;
    if (keep) {
      _closeSegment(replay);
    } else {
      _gestures.reset();
      replay.segment = null;
    }
    // Sent before the replay is forgotten, so it lands on its timeline.
    client.recordSdkEvent(replayStoppedEventName, {
      'replay_id': replay.id,
      'reason': reason,
    });
    _replay = null;
    _ticker.stop();
    _stopWatch();
    adasaDebug('Recording ${replay.id} stopped: $reason.');
  }

  void _forget(String reason) {
    if (_replay != null) _endReplay(reason, keep: false);
    uploader?.cancel();
    unawaited(queue?.clear());
  }

  // ---- Segments

  SegmentBuilder _newSegment(_Replay replay) {
    replay.lastHash = null; // Every segment starts with a whole frame.
    final segment = SegmentBuilder(
      replayId: replay.id,
      seq: replay.seq,
      replayStartTs: replay.startTs,
      startMs: replay.ms,
    );
    final screen = _screen;
    if (screen != null) segment.addScreen(screen);
    return segment;
  }

  void _closeSegment(_Replay replay) {
    // What is still open belongs to this segment.
    if (identical(replay, _replay)) _gestures.flush(replay.ms, _activity());
    final segment = replay.segment;
    replay.segment = null;
    replay.lastHash = null;
    if (segment == null || segment.frameCount == 0) return;
    if (replay.seq == 0 && replay.ms < minReplayLength.inMilliseconds) {
      return; // Too short to be worth keeping.
    }
    final built = segment.build(
      endMs: replay.ms,
      owner: (
        sessionId: client.sessionId ?? '',
        sessionNumber: client.visitNumber > 0 ? client.visitNumber : null,
        anonId: client.anonId,
        deviceId: client.deviceId,
        identity: client.identity,
        device: client.device,
        phone: _phone,
      ),
      friction: replay.friction,
    );
    replay.seq++;
    final queue = this.queue;
    if (queue == null) return;
    unawaited(
      queue
          .add(built.info, built.bytes)
          .then(
            (_) => uploader?.kick(),
            onError: (Object error) =>
                adasaLog('A segment could not be kept: $error'),
          ),
    );
  }

  // ---- Frames

  void _onTick(bool drawn) {
    final replay = _replay;
    if (replay == null || !_capturing) return;
    if (replay.ms >= maxReplayLength.inMilliseconds) {
      _endReplay('max');
      _update();
      return;
    }
    var segment = replay.segment ??= _newSegment(replay);
    if (replay.ms - segment.startMs >= _settings.segmentSeconds * 1000 ||
        segment.byteCount >= maxSegmentBytes) {
      _closeSegment(replay);
      segment = replay.segment = _newSegment(replay);
    }
    // A still screen is captured once per segment, so each plays alone.
    if (_busy || (!drawn && segment.frameCount > 0)) return;
    _busy = true;
    FrameTicker.afterNextFrame(() => _captureFrame(replay));
  }

  void _captureFrame(_Replay replay) {
    final surface = _surface;
    final boundary = surface?.boundary;
    if (surface == null ||
        boundary == null ||
        !boundary.hasSize ||
        !identical(replay, _replay) ||
        !_capturing) {
      _busy = false;
      return;
    }
    _ticker.markSeen();
    final logicalSize = boundary.size;
    final settings = _settings;
    capture
        .capture(
          surface,
          t: replay.ms,
          width: settings.width,
          quality: settings.quality,
          level: maskLevel,
          fullScreen: _screenHidden,
          previousHash: replay.lastHash,
        )
        .then((frame) {
          final segment = replay.segment;
          if (frame == null || segment == null) return;
          replay.lastHash = frame.hash;
          segment.addFrame(frame, logicalSize: logicalSize);
        }, onError: (Object error) => adasaDebug('Frame dropped: $error'))
        .whenComplete(() => _busy = false);
  }

  // ---- Touches and scrolling

  void _onPointer(PointerEvent event) {
    if (event is! PointerDownEvent &&
        event is! PointerMoveEvent &&
        event is! PointerUpEvent &&
        event is! PointerCancelEvent) {
      return;
    }
    final replay = _replay;
    final segment = replay?.segment;
    final boundary = _surface?.boundary;
    final root = _surface?.rootElement;
    if (replay == null ||
        segment == null ||
        boundary == null ||
        root == null ||
        !_capturing ||
        !boundary.attached ||
        !boundary.hasSize) {
      return;
    }
    try {
      final pointer = event.pointer;
      final local = boundary.globalToLocal(event.position);
      if (event is PointerDownEvent) {
        // Taps on something hidden are left out: on a keypad they are the
        // code itself.
        _hiddenPointers[pointer] =
            _screenHidden ||
            capture.masks.isHiddenAt(root, boundary, local, maskLevel);
      }
      final hidden = _hiddenPointers[pointer] ?? true;
      final t = replay.ms;
      if (event is PointerUpEvent || event is PointerCancelEvent) {
        _hiddenPointers.remove(pointer);
        _lastMove.remove(pointer);
      }
      if (hidden) return;
      switch (event) {
        case PointerDownEvent():
          _gestures.down(
            pointer,
            t,
            local.dx,
            local.dy,
            activity: _activity(),
            screen: _screen,
          );
        case PointerMoveEvent():
          _gestures.move(pointer, local.dx, local.dy);
        case PointerUpEvent():
          _gestures.up(pointer, t, local.dx, local.dy);
        default:
          _gestures.cancel(pointer);
      }
      if (event is PointerMoveEvent) {
        final last = _lastMove[pointer];
        if (last != null && t - last < 100) return;
        _lastMove[pointer] = t;
      }
      final phase = switch (event) {
        PointerDownEvent() => 'down',
        PointerMoveEvent() => 'move',
        PointerUpEvent() => 'up',
        _ => 'cancel',
      };
      segment.addTouch(t, local.dx, local.dy, phase, pointer);
    } catch (_) {}
  }

  void _onScroll(ScrollUpdateNotification notification) {
    final replay = _replay;
    final segment = replay?.segment;
    final delta = notification.scrollDelta;
    if (replay == null ||
        segment == null ||
        !_capturing ||
        delta == null ||
        notification.metrics.axis != Axis.vertical) {
      return;
    }
    _scrollPending += delta;
    final t = replay.ms;
    if (t - _scrollAt >= 200) {
      segment.addScroll(t, _scrollPending);
      _scrollPending = 0;
      _scrollAt = t;
    }
  }

  // ---- The app's life

  static bool _isForeground(AppLifecycleState? state) =>
      state == null ||
      state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleChanges++;
    final foreground = _isForeground(state);
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (foreground) {
      _cameBack();
    } else {
      _wentAway();
    }
  }

  void _wentAway() {
    _backgroundSince = _clock();
    final replay = _replay;
    if (replay != null) {
      // Decided first, so a rage tap just before leaving counts.
      _gestures.flush(replay.ms, _activity());
      _noteRageQuit(replay);
      _closeSegment(replay);
    }
    _update();
    uploader?.kick();
  }

  void _cameBack() {
    final since = _backgroundSince;
    _backgroundSince = null;
    final away = since == null ? Duration.zero : _clock().difference(since);
    if (_replay != null && away > backgroundLimit) _endReplay('background');
    client.touch(); // May start a new visit, which samples again.
    unawaited(_refreshPhone());
    final fetched = _configFetchedAt;
    if (fetched == null ||
        _clock().difference(fetched) > configRefreshInterval) {
      unawaited(_refreshConfig());
    }
    _update();
    if (since != null) {
      client.recordSdkEvent(backgroundEventName, {
        'background_ms': away.inMilliseconds,
      });
    }
  }

  @override
  void didChangeMetrics() {
    final orientation = _currentOrientation();
    if (orientation == null || orientation == _orientation) return;
    _orientation = orientation;
    client.recordSdkEvent(rotationEventName, {'orientation': orientation});
  }

  static String? _currentOrientation() {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return null;
    final size = views.first.physicalSize;
    if (size.isEmpty) return null;
    return size.width > size.height ? 'landscape' : 'portrait';
  }

  void _onSurface() {
    _surface = adasaSurface.value;
    _update();
  }

  Future<void> _refreshPhone() async {
    final phone = await capture.native.context();
    if (phone != null && _started) _phone = phone;
  }

  // ---- Problems

  /// What the screen did so far: a tap with no change in it is dead.
  int _activity() =>
      FrameTicker.appFrames + _screenChanges + _lifecycleChanges;

  void _stopWatch() {
    _watch?.cancel();
    _watch = null;
  }

  /// A late check means the UI thread was stopped: a UI freeze. Also where
  /// taps are decided, once their second has passed.
  void _onWatch(Timer _) {
    final now = _monotonic();
    final last = _lastWatch;
    _lastWatch = now;
    final replay = _replay;
    if (replay == null || !_capturing) return;
    if (last != null) {
      final late = now - last - watchInterval.inMilliseconds;
      if (late >= freezeThreshold.inMilliseconds &&
          late <= maxFreeze.inMilliseconds) {
        replay.lastProblem = (name: uiFreezeEventName, t: replay.ms);
        _noteProblem(replay, 'ui_freeze', uiFreezeEventName, replay.ms - late, {
          'ms': late,
          'screen': ?_screen,
        });
      }
    }
    _gestures.advance(replay.ms, _activity());
  }

  void _onRageTap(RageTap rage) {
    final replay = _replay;
    if (replay == null) return;
    replay.lastProblem = (name: rageTapEventName, t: replay.ms);
    _noteProblem(replay, 'rage_tap', rageTapEventName, rage.t, {
      'count': rage.count,
      'x': rage.x.round(),
      'y': rage.y.round(),
      'screen': ?rage.screen,
    });
  }

  /// Too common to say much alone, so it leads to no rage quit.
  void _onDeadTap(DeadTap dead) {
    final replay = _replay;
    if (replay == null) return;
    _noteProblem(replay, 'dead_tap', deadTapEventName, dead.t, {
      'x': dead.x.round(),
      'y': dead.y.round(),
      'screen': ?dead.screen,
    });
  }

  void _noteRageQuit(_Replay replay) {
    final problem = replay.lastProblem;
    if (problem == null) return;
    replay.lastProblem = null;
    final since = replay.ms - problem.t;
    if (since > rageQuitWindow.inMilliseconds) return;
    _noteProblem(replay, 'rage_quit', rageQuitEventName, replay.ms, {
      'after': problem.name,
      'ms': since,
      'screen': ?_screen,
    });
  }

  /// Tags the recording with [tag], and sends [name] at [t] unless there
  /// were [maxProblemEvents] already.
  void _noteProblem(
    _Replay replay,
    String tag,
    String name,
    int t,
    Map<String, Object> properties,
  ) {
    replay.friction.add(tag);
    final count = replay.problems[tag] = (replay.problems[tag] ?? 0) + 1;
    if (count > maxProblemEvents) return;
    client.recordSdkEvent(
      name,
      properties,
      ago: Duration(milliseconds: max(0, replay.ms - t)),
    );
  }

  // ---- Settings

  void _loadCachedConfig() {
    final cached = storage.read(PreferencesStorage.configKey);
    if (cached == null) return;
    try {
      final json = jsonDecode(cached);
      if (json is Map) {
        _config = ReplayConfig.fromJson(Map<String, Object?>.from(json));
        _configKnown = true;
      }
    } catch (_) {}
  }

  Future<void> _refreshConfig() async {
    final source = _configSource;
    if (source == null) return;
    _configFetchedAt = _clock();
    final fresh = await source.fetchReplayConfig();
    if (fresh == null || !_started) return;
    _config = ReplayConfig.fromJson(fresh);
    _configKnown = true;
    try {
      storage.write(
        PreferencesStorage.configKey,
        jsonEncode(fresh, toEncodable: (value) => '$value'),
      );
    } catch (_) {}
    _update();
  }

  // ---- Debug overlay

  /// Never scans right away: this can be called while a frame is being
  /// built. The timer scans between frames.
  void _updateOverlay() {
    final surface = _surface;
    if (!_overlay || surface == null) {
      _overlayTimer?.cancel();
      _overlayTimer = null;
      if (_shown != null) {
        _shown = null;
        surface?.showMasks(null);
      }
      return;
    }
    _overlayTimer ??= Timer.periodic(
      const Duration(milliseconds: 150),
      (_) => _scanForOverlay(),
    );
  }

  void _scanForOverlay() {
    final surface = _surface;
    final root = surface?.rootElement;
    final boundary = surface?.boundary;
    if (surface == null ||
        root == null ||
        boundary == null ||
        !boundary.attached ||
        !boundary.hasSize) {
      return;
    }
    MaskScan scan;
    try {
      scan = _screenHidden
          ? MaskScan.full
          : capture.masks.scan(root, boundary, maskLevel);
    } catch (_) {
      scan = MaskScan.full;
    }
    if (scan.sameAs(_shown)) return;
    _shown = scan;
    surface.showMasks(scan);
  }
}
