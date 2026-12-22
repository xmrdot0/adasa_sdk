import 'package:adasa_sdk/src/replay/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

/// Drives a tracker the way the recorder does, and keeps what it reports.
class Fingers {
  Fingers() {
    tracker = GestureTracker(
      onGesture: gestures.add,
      onRageTap: rages.add,
      onDeadTap: deads.add,
    );
  }

  late final GestureTracker tracker;
  final gestures = <Gesture>[];
  final rages = <RageTap>[];
  final deads = <DeadTap>[];

  /// What the screen did so far.
  int activity = 0;

  List<String> get kinds => [for (final g in gestures) g.kind];

  void tap(int t, double x, double y, {int ms = 80, int pointer = 1}) {
    tracker
      ..down(pointer, t, x, y, activity: activity, screen: '/home')
      ..up(pointer, t + ms, x, y);
  }

  /// A straight move from ([x], [y]) by ([dx], [dy]) over [ms].
  void drag(int t, double x, double y, double dx, double dy, int ms) {
    tracker.down(1, t, x, y, activity: activity);
    for (var step = 1; step <= 4; step++) {
      tracker.move(1, x + dx * step / 4, y + dy * step / 4);
    }
    tracker.up(1, t + ms, x + dx, y + dy);
  }

  void advance(int now) => tracker.advance(now, activity);
}

void main() {
  test('a tap the screen answers is a tap, a second later', () {
    final f = Fingers()..tap(1000, 100, 200);
    f.activity++; // A frame was drawn.
    f.advance(1500);
    expect(f.gestures, isEmpty, reason: 'it could still be a double tap');

    f.advance(2100);
    expect(f.kinds, ['tap']);
    final tap = f.gestures.single;
    expect((tap.t, tap.x, tap.y, tap.ms), (1000, 100, 200, 80));
    expect(f.deads, isEmpty);
  });

  test('a tap with nothing on screen in its second is dead', () {
    final f = Fingers()..tap(1000, 100, 200);
    f.advance(2100);
    expect(f.gestures, isEmpty);
    expect(f.deads, [(t: 1000, x: 100.0, y: 200.0, screen: '/home')]);
  });

  test('two quick taps are a double tap', () {
    final f = Fingers()
      ..tap(1000, 100, 200)
      ..tap(1200, 104, 203);
    f.advance(2100);
    expect(f.kinds, ['double_tap']);
    expect(f.gestures.single.ms, 280);
    expect(f.deads, isEmpty);

    // Further apart than a rage tap allows, still near enough for this.
    final g = Fingers()
      ..tap(1000, 100, 200)
      ..tap(1200, 160, 200);
    expect(g.kinds, ['double_tap']);
  });

  test('two slow taps are two taps', () {
    final f = Fingers()
      ..tap(1000, 100, 200)
      ..tap(1600, 100, 200);
    f.activity++;
    f.advance(2700);
    expect(f.kinds, ['tap', 'tap']);
  });

  test('three taps in a second on one spot are a rage tap', () {
    final f = Fingers()
      ..tap(1000, 100, 200)
      ..tap(1250, 110, 190)
      ..tap(1500, 96, 230)
      ..tap(1900, 120, 210);
    f.advance(1999);
    expect(f.rages, isEmpty, reason: 'more may come');
    f.advance(2000);
    expect(f.rages, [(t: 1000, count: 4, x: 100.0, y: 200.0, screen: '/home')]);
    expect(f.gestures, isEmpty, reason: 'its taps are not listed again');
    f.advance(5000);
    expect(f.deads, isEmpty);
  });

  test('taps far apart are no rage tap', () {
    final f = Fingers()
      ..tap(1000, 100, 200)
      ..tap(1250, 100, 400)
      ..tap(1500, 300, 200);
    f.activity++;
    f.advance(3000);
    expect(f.rages, isEmpty);
    expect(f.kinds, ['tap', 'tap', 'tap']);
  });

  test('a still touch held half a second is a long press', () {
    final f = Fingers()..tap(1000, 50, 50, ms: 650);
    expect(f.kinds, ['long_press']);
    expect(f.gestures.single.ms, 650);
  });

  test('quick moves are swipes, slow ones trails', () {
    final f = Fingers()
      ..drag(0, 300, 400, -200, 10, 200)
      ..drag(1000, 50, 400, 180, -20, 300)
      ..drag(2000, 200, 600, 5, -300, 250)
      ..drag(3000, 200, 100, -10, 400, 400)
      ..drag(4000, 200, 300, 120, 160, 1500)
      ..drag(6000, 200, 300, 30, 0, 100);
    expect(f.kinds, [
      'swipe_left',
      'swipe_right',
      'swipe_up',
      'swipe_down',
      'trail',
      'trail', // Too short to be a swipe.
    ]);
  });

  test('two fingers together are one pinch', () {
    final f = Fingers();
    f.tracker
      ..down(1, 1000, 100, 300, activity: 0)
      ..down(2, 1050, 200, 300, activity: 0)
      ..move(1, 60, 300)
      ..move(2, 260, 300)
      ..up(1, 1600, 60, 300);
    expect(f.gestures, isEmpty);
    f.tracker.up(2, 1650, 260, 300);
    expect(f.kinds, ['pinch']);
    expect((f.gestures.single.t, f.gestures.single.ms), (1000, 650));
  });

  test('a cancelled touch is no gesture', () {
    final f = Fingers();
    f.tracker
      ..down(1, 1000, 100, 300, activity: 0)
      ..cancel(1)
      ..up(1, 1100, 100, 300);
    f.advance(5000);
    expect(f.gestures, isEmpty);
    expect(f.deads, isEmpty);
  });

  test('flushing reports what is open, as plain taps when too early', () {
    final f = Fingers()
      ..tap(1000, 100, 200)
      ..tap(1200, 100, 200)
      ..tap(1300, 100, 200)
      ..tap(3000, 400, 400);
    f.tracker.flush(3300, f.activity);
    expect(f.rages.single.count, 3);
    expect(f.kinds, ['tap'], reason: 'its second had not passed');
    expect(f.deads, isEmpty);

    final g = Fingers()..tap(1000, 100, 200);
    g.tracker.flush(2500, g.activity);
    expect(g.deads, hasLength(1), reason: 'its second had passed');
  });

  test('a reset forgets what was not reported', () {
    final f = Fingers()
      ..tap(1000, 100, 200)
      ..tap(1200, 100, 200);
    f.tracker
      ..down(3, 1300, 10, 10, activity: 0)
      ..reset()
      ..up(3, 1400, 10, 10);
    f.advance(5000);
    expect(f.gestures, isEmpty);
    expect(f.rages, isEmpty);
    expect(f.deads, isEmpty);
  });
}
