import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show kDoubleTapSlop, kDoubleTapTimeout, kLongPressTimeout, kTouchSlop;

/// Taps this many times or more...
const rageTapCount = 3;

/// ...within this long of the first...
const rageWindowMs = 1000;

/// ...each within this many logical pixels of the first, are a rage tap: the
/// plan's 44-point circle.
const rageRadius = 44.0;

/// A tap after which nothing on the screen changed for this long, and the
/// screen was not left, is a dead tap.
const deadTapWindowMs = 1000;

/// A finger that moves this far within this long swipes. Slower or shorter,
/// it leaves a trail.
const swipeMinDistance = 50.0;
const swipeMaxMs = 500;

/// One gesture, as the timeline shows it.
class Gesture {
  const Gesture({
    required this.t,
    required this.kind,
    required this.x,
    required this.y,
    required this.ms,
  });

  /// Milliseconds into the recording, when the first finger went down.
  final int t;

  /// `tap`, `double_tap`, `long_press`, `swipe_left`, `swipe_right`,
  /// `swipe_up`, `swipe_down`, `trail`, or `pinch` (two fingers or more).
  final String kind;

  /// Where it began, in logical pixels of the captured area.
  final double x;
  final double y;

  /// How long it lasted.
  final int ms;

  Map<String, Object> toJson() => {
    't': t,
    'k': kind,
    'x': x.round(),
    'y': y.round(),
    'ms': ms,
  };
}

/// Taps that came too fast on one spot. [t] is the first.
typedef RageTap = ({int t, int count, double x, double y, String? screen});

/// A tap the screen did not answer.
typedef DeadTap = ({int t, double x, double y, String? screen});

class _Finger {
  _Finger(this.t, this.x, this.y, this.activity, this.screen)
    : lastX = x,
      lastY = y;

  final int t;
  final double x;
  final double y;
  final int activity;
  final String? screen;
  double lastX;
  double lastY;

  /// The farthest it went from where it started.
  double reach = 0;

  void moveTo(double x, double y) {
    lastX = x;
    lastY = y;
    reach = math.max(reach, _distance(x, y, this.x, this.y));
  }
}

class _Tap {
  _Tap(this.finger, this.up);

  final _Finger finger;
  final int up;

  int get t => finger.t;
  double get x => finger.x;
  double get y => finger.y;
}

/// Names what the fingers did, from the touches as they happen.
///
/// A tap is only known for what it was later: a second one may make it a
/// double tap, more a rage tap, and the screen has a second to answer it.
/// [advance] reports what has been decided by then, [flush] everything.
///
/// Times are milliseconds into the recording. `activity` counts what the
/// screen did so far (frames the app drew, screens shown): a tap with no
/// change in it for [deadTapWindowMs] is dead.
class GestureTracker {
  GestureTracker({
    required this.onGesture,
    required this.onRageTap,
    required this.onDeadTap,
  });

  final void Function(Gesture gesture) onGesture;
  final void Function(RageTap rage) onRageTap;
  final void Function(DeadTap dead) onDeadTap;

  final _fingers = <int, _Finger>{};

  /// The first finger of those down together, and whether there were more.
  _Finger? _first;
  bool _several = false;

  /// Taps close in time and place, until it is known what they were.
  final _taps = <_Tap>[];

  /// Single taps waiting to see whether the screen answers.
  final _waiting = <_Tap>[];

  void down(
    int pointer,
    int t,
    double x,
    double y, {
    required int activity,
    String? screen,
  }) {
    final finger = _Finger(t, x, y, activity, screen);
    if (_fingers.isEmpty) {
      _first = finger;
      _several = false;
    } else {
      _several = true;
    }
    _fingers[pointer] = finger;
  }

  void move(int pointer, double x, double y) => _fingers[pointer]?.moveTo(x, y);

  void up(int pointer, int t, double x, double y) {
    final finger = _fingers.remove(pointer);
    if (finger == null) return;
    finger.moveTo(x, y);
    if (!_several) return _finish(finger, t);
    final first = _first;
    if (_fingers.isEmpty && first != null) {
      onGesture(
        Gesture(t: first.t, kind: 'pinch', x: first.x, y: first.y, ms: t - first.t),
      );
    }
  }

  /// The system took the touch away: it was no gesture.
  void cancel(int pointer) => _fingers.remove(pointer);

  /// Reports what is known by [now].
  void advance(int now, int activity) {
    final taps = _taps;
    if (taps.isNotEmpty && now - taps.first.t >= rageWindowMs) _decideTaps();
    _waiting.removeWhere((tap) {
      if (now - tap.up < deadTapWindowMs) return false;
      _report(tap, dead: activity == tap.finger.activity);
      return true;
    });
  }

  /// Reports everything now, as when a segment closes. A tap that has not
  /// had its second yet is a plain tap.
  void flush(int now, int activity) {
    _decideTaps();
    for (final tap in _waiting) {
      _report(
        tap,
        dead: now - tap.up >= deadTapWindowMs && activity == tap.finger.activity,
      );
    }
    _waiting.clear();
  }

  /// Forgets everything not reported, as when a recording is thrown away.
  void reset() {
    _fingers.clear();
    _first = null;
    _several = false;
    _taps.clear();
    _waiting.clear();
  }

  void _finish(_Finger finger, int up) {
    final ms = up - finger.t;
    if (finger.reach < kTouchSlop) {
      if (ms >= kLongPressTimeout.inMilliseconds) {
        onGesture(_gesture(finger, 'long_press', ms));
      } else {
        _addTap(_Tap(finger, up));
      }
      return;
    }
    final dx = finger.lastX - finger.x;
    final dy = finger.lastY - finger.y;
    final swiped =
        _distance(finger.lastX, finger.lastY, finger.x, finger.y) >=
            swipeMinDistance &&
        ms <= swipeMaxMs;
    final kind = !swiped
        ? 'trail'
        : dx.abs() >= dy.abs()
        ? (dx < 0 ? 'swipe_left' : 'swipe_right')
        : (dy < 0 ? 'swipe_up' : 'swipe_down');
    onGesture(_gesture(finger, kind, ms));
  }

  void _addTap(_Tap tap) {
    if (_taps.isNotEmpty) {
      final first = _taps.first;
      final apart = _distance(tap.x, tap.y, first.x, first.y);
      if (tap.t - first.t <= rageWindowMs && apart <= rageRadius) {
        _taps.add(tap);
        return;
      }
      // Too far for a rage tap, near enough for a double tap.
      if (_taps.length == 1 && _isSecondTap(first, tap) && apart <= kDoubleTapSlop) {
        _taps.clear();
        onGesture(_gesture(first.finger, 'double_tap', tap.up - first.t));
        return;
      }
      _decideTaps();
    }
    _taps.add(tap);
  }

  void _decideTaps() {
    if (_taps.isEmpty) return;
    final taps = [..._taps];
    _taps.clear();
    final first = taps.first;
    if (taps.length >= rageTapCount) {
      onRageTap((
        t: first.t,
        count: taps.length,
        x: first.x,
        y: first.y,
        screen: first.finger.screen,
      ));
    } else if (taps.length == 2 && _isSecondTap(first, taps.last)) {
      onGesture(_gesture(first.finger, 'double_tap', taps.last.up - first.t));
    } else {
      _waiting.addAll(taps);
    }
  }

  static bool _isSecondTap(_Tap first, _Tap second) =>
      second.t - first.up <= kDoubleTapTimeout.inMilliseconds;

  void _report(_Tap tap, {required bool dead}) {
    if (dead) {
      onDeadTap((t: tap.t, x: tap.x, y: tap.y, screen: tap.finger.screen));
    } else {
      onGesture(_gesture(tap.finger, 'tap', tap.up - tap.t));
    }
  }

  static Gesture _gesture(_Finger finger, String kind, int ms) =>
      Gesture(t: finger.t, kind: kind, x: finger.x, y: finger.y, ms: ms);
}

double _distance(double x1, double y1, double x2, double y2) {
  final dx = x1 - x2;
  final dy = y1 - y2;
  return math.sqrt(dx * dx + dy * dy);
}
