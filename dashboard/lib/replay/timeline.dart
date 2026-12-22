/// Where things happened in a recording, and what to show at a moment of it.
/// No Flutter here, so all of it can be tested alone.
library;

import 'dart:math' as math;

import '../data/models.dart';
import 'adz.dart';

/// "1:05", or "1:02:05" past an hour.
String formatClock(int ms) {
  final seconds = (ms / 1000).floor();
  String two(int n) => n.toString().padLeft(2, '0');
  final h = seconds ~/ 3600;
  final m = seconds ~/ 60 % 60;
  final s = seconds % 60;
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// "1:05.3": a moment, to the tenth of a second, as taps come fast.
String formatMoment(int ms) {
  final tenths = math.max(0, ms) ~/ 100;
  return '${formatClock(tenths * 100)}.${tenths % 10}';
}

/// "0.4s", "56s", "5m 56s", "1h 2m": how long something lasted.
String formatSpan(int ms) {
  if (ms < 1000) return '${(math.max(0, ms) / 1000).toStringAsFixed(1)}s';
  final seconds = ms ~/ 1000;
  if (seconds < 60) return '${seconds}s';
  if (seconds < 3600) return '${seconds ~/ 60}m ${seconds % 60}s';
  return '${seconds ~/ 3600}h ${seconds ~/ 60 % 60}m';
}

/// What a mark is. In drawing order on the bar: gestures are not drawn, and
/// problems go last, so nothing hides them.
enum MarkKind { gesture, info, screen, event, problem }

/// One point on the bar and line in the list.
class Mark {
  const Mark({
    required this.ms,
    required this.kind,
    required this.label,
    this.detail,
    this.problem,
    this.gesture,
  });

  /// Milliseconds into the recording.
  final int ms;
  final MarkKind kind;
  final String label;
  final String? detail;

  /// Which, for a [MarkKind.problem].
  final Problem? problem;

  /// The SDK's name of a [MarkKind.gesture], such as `swipe_left`.
  final String? gesture;
}

// The names the SDK gives its own events (lib/src/core/validation.dart).
const _screenViewed = 'Screen Viewed';

/// [events] placed on [replay], in time order.
List<Mark> eventMarks(ReplayItem replay, List<EventItem> events) {
  final marks = <Mark>[];
  for (final event in events) {
    final ms = _msInto(replay, event);
    if (ms == null) continue;
    final props = event.props;
    if (event.problem case final problem?) {
      marks.add(_problemMark(ms, problem, props));
      continue;
    }
    String? prop(String key) => props[key] == null ? null : '${props[key]}';
    final mark = switch ((event.type, event.name)) {
      ('login', _) => Mark(ms: ms, kind: MarkKind.event, label: 'Signed in'),
      (_, _screenViewed) => Mark(
        ms: ms,
        kind: MarkKind.screen,
        label: prop('Screen Name') ?? 'Screen',
      ),
      (_, 'Replay Started') => Mark(
        ms: ms,
        kind: MarkKind.info,
        label: 'Recording started',
      ),
      (_, 'Replay Stopped') => Mark(
        ms: ms,
        kind: MarkKind.info,
        label: 'Recording stopped',
        detail: prop('reason'),
      ),
      (_, 'App Launched') => Mark(
        ms: ms,
        kind: MarkKind.info,
        label: 'App opened',
      ),
      (_, 'Background') => Mark(
        ms: ms,
        kind: MarkKind.info,
        label: 'Back from the background',
        detail: switch (asInt(props['background_ms'])) {
          final away? => '${(away / 1000).round()} s away',
          null => null,
        },
      ),
      (_, 'Rotation') => Mark(
        ms: ms,
        kind: MarkKind.info,
        label: 'Turned ${prop('orientation') ?? ''}'.trim(),
      ),
      (_, 'Consent Given' || 'Consent Withdrawn') => Mark(
        ms: ms,
        kind: MarkKind.info,
        label: event.title,
      ),
      _ => Mark(
        ms: ms,
        kind: MarkKind.event,
        label: event.title,
        detail: propsSummary(props),
      ),
    };
    marks.add(mark);
  }
  return marks..sort((a, b) => a.ms.compareTo(b.ms));
}

Mark _problemMark(int ms, Problem problem, Map<String, dynamic> props) {
  String? prop(String key) => props[key] == null ? null : '${props[key]}';
  final detail = switch (problem) {
    Problem.error => prop('message'),
    Problem.uiFreeze => switch (asInt(props['ms'])) {
      final frozen? => 'Stopped answering for ${_seconds(frozen)}',
      null => null,
    },
    Problem.rageTap => switch (asInt(props['count'])) {
      final count? => '$count taps',
      null => null,
    },
    Problem.deadTap => 'Nothing changed for a second',
    Problem.rageQuit => [
      'Left',
      if (asInt(props['ms']) case final since?) _seconds(since),
      'after ${switch (Problem.ofEvent(prop('after'))) {
        Problem.error => 'an error',
        Problem.uiFreeze => 'a UI freeze',
        Problem.rageTap => 'a rage tap',
        _ => 'a problem',
      }}',
    ].join(' '),
  };
  return Mark(
    ms: ms,
    kind: MarkKind.problem,
    problem: problem,
    label: problem == Problem.error
        ? 'Error: ${prop('type') ?? '?'}'
        : problem.label,
    detail: detail,
  );
}

/// "1.5 s".
String _seconds(int ms) => '${(ms / 1000).toStringAsFixed(1)} s';

/// What the SDK calls each gesture (lib/src/replay/gestures.dart), as the
/// dashboard says it. A kind a later SDK adds shows as it is named.
const gestureLabels = {
  'tap': 'Single tap',
  'double_tap': 'Double tap',
  'long_press': 'Long press',
  'swipe_left': 'Swipe left',
  'swipe_right': 'Swipe right',
  'swipe_up': 'Swipe up',
  'swipe_down': 'Swipe down',
  'trail': 'Trail',
  'pinch': 'Pinch',
};

/// The gestures the phone named in [segments], in time order.
List<Mark> gestureMarks(Iterable<SegmentItem> segments) => [
  for (final segment in segments)
    for (final gesture in segment.gestures ?? const <GestureItem>[])
      Mark(
        ms: gesture.t,
        kind: MarkKind.gesture,
        gesture: gesture.kind,
        label: gestureLabels[gesture.kind] ?? gesture.kind,
        detail: switch (gesture.kind) {
          'long_press' || 'trail' when gesture.ms > 0 => _seconds(gesture.ms),
          _ => null,
        },
      ),
]..sort((a, b) => a.ms.compareTo(b.ms));

int? _msInto(ReplayItem replay, EventItem event) {
  if (event.replayMs case final ms?) return math.max(0, ms);
  final start = replay.startedAt;
  final ts = event.ts;
  if (start == null || ts == null) return null;
  return math.max(0, ts.difference(start).inMilliseconds);
}

/// "Item: Tea, Price: 12", or null when there is nothing to show.
String? propsSummary(Map<String, dynamic> props, {int max = 120}) {
  if (props.isEmpty) return null;
  final text = props.entries.map((e) => '${e.key}: ${e.value}').join(', ');
  return text.length <= max ? text : '${text.substring(0, max - 1)}…';
}

// ---- Rage taps
//
// The SDK finds them on the phone, and sends a Rage Tap event for each. These
// find them in the touches of recordings from an SDK that did not, by the
// same rule (lib/src/replay/gestures.dart).

/// Taps this many times or more...
const rageTapCount = 3;

/// ...within this long...
const rageWindowMs = 1000;

/// ...within this many logical pixels of the first: someone trying
/// something that does not answer.
const rageRadius = 44.0;

class RageTap {
  const RageTap({
    required this.start,
    required this.end,
    required this.count,
    required this.x,
    required this.y,
  });

  /// Milliseconds into the recording, of the first and last tap.
  final int start;
  final int end;
  final int count;
  final double x;
  final double y;

  Mark get mark => Mark(
    ms: start,
    kind: MarkKind.problem,
    label: 'Rage tap',
    detail: '$count taps in ${((end - start) / 1000).toStringAsFixed(1)} s',
  );

  bool includes(ReplayTouch touch) =>
      touch.t >= start && touch.t <= end && _near(touch.x, touch.y, x, y);
}

/// The rage taps the SDK sent among [events]: where the touches to draw red
/// are. Each began at its event, and lasted at most [rageWindowMs].
List<RageTap> reportedRageTaps(ReplayItem replay, List<EventItem> events) => [
  for (final event in events)
    if (event.problem == Problem.rageTap)
      if ((
            _msInto(replay, event),
            asDouble(event.props['x']),
            asDouble(event.props['y']),
          )
          case (final ms?, final x?, final y?))
        RageTap(
          start: ms,
          end: ms + rageWindowMs,
          count: asInt(event.props['count']) ?? rageTapCount,
          x: x,
          y: y,
        ),
];

/// [touches] in time order.
List<RageTap> findRageTaps(List<ReplayTouch> touches) {
  final downs = [
    for (final touch in touches)
      if (touch.phase == 'down') touch,
  ];
  final rages = <RageTap>[];
  var i = 0;
  while (i < downs.length) {
    final first = downs[i];
    var j = i + 1;
    while (j < downs.length &&
        downs[j].t - first.t <= rageWindowMs &&
        _near(downs[j].x, downs[j].y, first.x, first.y)) {
      j++;
    }
    if (j - i >= rageTapCount) {
      rages.add(
        RageTap(
          start: first.t,
          end: downs[j - 1].t,
          count: j - i,
          x: first.x,
          y: first.y,
        ),
      );
      i = j;
    } else {
      i++;
    }
  }
  return rages;
}

bool _near(double x1, double y1, double x2, double y2) {
  final dx = x1 - x2;
  final dy = y1 - y2;
  return dx * dx + dy * dy <= rageRadius * rageRadius;
}

// ---- What to show at a moment

/// A touch stays on screen this long, fading.
const touchFadeMs = 700;

/// The last frame at or before [ms]: the SDK only captures when the screen
/// changes, so a frame stays until the next one. Before the first frame, the
/// first. [frames] in time order.
ReplayFrame? frameAt(List<ReplayFrame> frames, int ms) {
  if (frames.isEmpty) return null;
  var low = 0;
  var high = frames.length - 1;
  if (frames[low].t > ms) return frames[low];
  while (low < high) {
    final mid = (low + high + 1) >> 1;
    if (frames[mid].t <= ms) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  return frames[low];
}

/// The segment that holds [ms]: the last that starts at or before it. A gap
/// (the app in the background) belongs to the segment before it. [starts] in
/// order; -1 when there are none.
int segmentIndexAt(List<int> starts, int ms) {
  if (starts.isEmpty) return -1;
  var index = 0;
  for (var i = 1; i < starts.length; i++) {
    if (starts[i] <= ms) index = i;
  }
  return index;
}

/// A touch to draw now. [fade] goes from 1, just now, to 0.
typedef VisibleTouch = ({ReplayTouch touch, double fade, bool rage});

/// The touches of [touches] (in time order) to draw at [ms].
Iterable<VisibleTouch> touchesAt(
  List<ReplayTouch> touches,
  List<RageTap> rages,
  int ms,
) sync* {
  for (final touch in touches) {
    if (touch.t > ms) break;
    final age = ms - touch.t;
    if (age >= touchFadeMs) continue;
    yield (
      touch: touch,
      fade: 1 - age / touchFadeMs,
      rage: rages.any((rage) => rage.includes(touch)),
    );
  }
}

// ---- Links

/// `#/replays/{id}?t={ms}`: what `Adasa.getReplayUrl()` gives on the phone,
/// and what the dashboard copies.
class ReplayLink {
  const ReplayLink(this.replayId, [this.ms = 0]);

  static final _id = RegExp(r'^r-[0-9a-f]{32}$');

  final String replayId;

  /// Milliseconds into the recording.
  final int ms;

  /// Reads a route such as `/replays/r-…?t=1200`. Null for any other.
  static ReplayLink? parse(String? route) {
    final uri = Uri.tryParse(route ?? '');
    if (uri == null) return null;
    final path = uri.pathSegments;
    if (path.length != 2 || path[0] != 'replays' || !_id.hasMatch(path[1])) {
      return null;
    }
    final t = int.tryParse(uri.queryParameters['t'] ?? '') ?? 0;
    return ReplayLink(path[1], math.max(0, t));
  }

  String get route => '/replays/$replayId?t=$ms';

  /// This moment on the dashboard served at [page].
  Uri on(Uri page) => page.replace(fragment: route);
}
