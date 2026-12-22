import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../data/models.dart';
import '../data/replay_repository.dart';
import 'adz.dart';
import 'session_details.dart';
import 'timeline.dart';

typedef FrameDecoder = Future<ui.Image> Function(Uint8List bytes);

/// WebP and JPEG both, in the browser.
Future<ui.Image> decodeFrame(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// The picture on screen, and the frame it was decoded from.
typedef Picture = ({ui.Image image, ReplayFrame frame});

/// Plays one recording: fetches its segments in order, the next one before
/// the current one ends, and says what to show at each moment.
///
/// Only the segments around the current moment are kept, so an hour-long
/// recording does not fill the browser's memory.
class PlayerController extends ChangeNotifier {
  PlayerController({
    required this.repository,
    required this.replay,
    int startMs = 0,
    this._decode = decodeFrame,
    this.tick = const Duration(milliseconds: 100),
  }) : _position = math.max(0, startMs);

  final ReplayRepository repository;
  final ReplayItem replay;
  final FrameDecoder _decode;

  /// How often the position moves while playing.
  final Duration tick;

  /// Segments kept before and after the current one.
  static const keepBehind = 2;
  static const keepAhead = 3;

  bool _loadingIndex = true;
  Object? _error;
  Object? _eventsError;
  List<SegmentItem> _segments = const [];
  List<int> _starts = const [];
  int _end = 0;
  List<Mark> _eventMarks = const [];
  List<Mark> _gestureMarks = const [];

  /// Found in the touches of each segment the phone named no gestures in.
  final _rages = <int, List<RageTap>>{};

  /// The rage taps the phone found.
  List<RageTap> _reportedRages = const [];
  List<Mark> _marks = const [];
  List<JourneyStep>? _journey;

  final _loaded = <int, SegmentData>{};
  final _loading = <int>{};
  final _failed = <int, Object>{};
  List<ReplayFrame> _frames = const [];

  int _position;
  Timer? _timer;
  Picture? _picture;
  ReplayFrame? _wanted;
  bool _disposed = false;

  /// True until the list of segments is in.
  bool get loadingIndex => _loadingIndex;

  /// Why the list of segments could not be read.
  Object? get error => _error;

  /// Why the events could not be read. The recording still plays.
  Object? get eventsError => _eventsError;

  /// No segment of this recording has arrived.
  bool get isEmpty => !_loadingIndex && _error == null && _segments.isEmpty;

  int get durationMs => math.max(replay.durationMs, _end);
  int get positionMs => _position;
  bool get playing => _timer != null;

  /// Screens, events, problems and gestures, in time order.
  List<Mark> get marks => _marks;

  /// [marks], screen by screen.
  List<JourneyStep> get journey => _journey ??= journeyOf(_marks, durationMs);

  /// Null until the first frame is decoded.
  Picture? get picture => _picture;

  int get _current => segmentIndexAt(_starts, _position);

  /// The segment for this moment is on its way. Playing waits for it.
  bool get buffering =>
      _current >= 0 &&
      !_loaded.containsKey(_current) &&
      !_failed.containsKey(_current);

  /// Why the segment for this moment could not be read. Playing goes on
  /// past it.
  Object? get segmentError => _current < 0 ? null : _failed[_current];

  /// The touches to draw now, on [picture].
  List<VisibleTouch> get touches {
    final index = _current;
    final segment = _loaded[index];
    if (segment == null) return const [];
    return [
      ...touchesAt(segment.touches, [
        ...?_rages[index],
        ..._reportedRages,
      ], _position),
    ];
  }

  Future<void> load() async {
    unawaited(_loadEvents());
    try {
      final segments = await repository.segments(replay);
      if (_disposed) return;
      _segments = segments;
      _starts = [for (final segment in segments) _span(segment).start];
      _end = segments.isEmpty ? 0 : _span(segments.last).end;
      _gestureMarks = gestureMarks(segments);
    } catch (error) {
      _error = error;
    }
    _loadingIndex = false;
    if (_disposed) return;
    _updateMarks();
    _position = math.min(_position, durationMs);
    _fetchAround();
    notifyListeners();
  }

  ({int start, int end}) _span(SegmentItem segment) =>
      segment.spanIn(replay) ??
      // Every segment has its times. Guessed from the default length if not.
      (start: segment.seq * 30000, end: (segment.seq + 1) * 30000);

  Future<void> _loadEvents() async {
    try {
      final events = await repository.replayEvents(replay);
      _eventMarks = eventMarks(replay, events);
      _reportedRages = reportedRageTaps(replay, events);
    } catch (error) {
      _eventsError = error;
    }
    if (_disposed) return;
    _updateMarks();
    notifyListeners();
  }

  void _updateMarks() {
    _marks = [
      ..._eventMarks,
      ..._gestureMarks,
      for (final rages in _rages.values)
        for (final rage in rages) rage.mark,
    ]..sort((a, b) => a.ms.compareTo(b.ms));
    _journey = null;
  }

  // ---- Playing

  void play() {
    if (playing || durationMs == 0) return;
    if (_position >= durationMs) _position = 0;
    _timer = Timer.periodic(tick, (_) => _advance());
    _fetchAround();
    notifyListeners();
  }

  void pause() {
    if (!playing) return;
    _timer?.cancel();
    _timer = null;
    notifyListeners();
  }

  void toggle() => playing ? pause() : play();

  void seek(int ms) {
    _position = ms.clamp(0, durationMs);
    _fetchAround();
    notifyListeners();
  }

  void skip(Duration by) => seek(_position + by.inMilliseconds);

  /// Tries the segment for this moment again.
  void retry() {
    if (_current < 0) return;
    _failed.remove(_current);
    _fetchAround();
    notifyListeners();
  }

  void _advance() {
    if (buffering) return;
    _position = math.min(durationMs, _position + tick.inMilliseconds);
    _fetchAround();
    if (_position >= durationMs) {
      pause();
    } else {
      notifyListeners();
    }
  }

  // ---- Segments

  void _fetchAround() {
    final index = _current;
    if (index < 0) return;
    _fetch(index);
    if (index + 1 < _segments.length) _fetch(index + 1);
    final before = _loaded.length;
    _loaded.removeWhere(
      (i, _) => i < index - keepBehind || i > index + keepAhead,
    );
    if (_loaded.length != before) _updateFrames();
    _show();
  }

  void _fetch(int index) {
    if (_loaded.containsKey(index) ||
        _loading.contains(index) ||
        _failed.containsKey(index)) {
      return;
    }
    _loading.add(index);
    unawaited(_read(index));
  }

  Future<void> _read(int index) async {
    try {
      final file = await repository.segmentFile(replay, _segments[index]);
      final segment = await decodeSegment(file);
      if (_disposed) return;
      _loaded[index] = segment;
      if (!_rages.containsKey(index)) {
        // A phone that names gestures finds rage taps itself, and sends them.
        _rages[index] = _segments[index].gestures == null
            ? findRageTaps(segment.touches)
            : const [];
        _updateMarks();
      }
      _updateFrames();
    } catch (error) {
      if (_disposed) return;
      _failed[index] = error;
    } finally {
      _loading.remove(index);
    }
    // Moved on while it loaded: it may be too far behind to keep.
    _fetchAround();
    notifyListeners();
  }

  void _updateFrames() {
    final indexes = _loaded.keys.toList()..sort();
    _frames = [for (final i in indexes) ..._loaded[i]!.frames];
  }

  // ---- The picture

  void _show() {
    final frame = frameAt(_frames, _position);
    if (frame == null || identical(frame, _wanted)) return;
    _wanted = frame;
    _decode(frame.bytes).then(
      (image) {
        if (_disposed || !identical(frame, _wanted)) {
          image.dispose();
          return;
        }
        _picture?.image.dispose();
        _picture = (image: image, frame: frame);
        notifyListeners();
      },
      // A frame that does not decode is skipped: the last one stays.
      onError: (Object _) {},
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _picture?.image.dispose();
    super.dispose();
  }
}
