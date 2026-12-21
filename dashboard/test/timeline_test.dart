import 'dart:typed_data';

import 'package:adasa_dashboard/data/models.dart';
import 'package:adasa_dashboard/replay/adz.dart';
import 'package:adasa_dashboard/replay/timeline.dart';
import 'package:flutter_test/flutter_test.dart';

ReplayFrame frame(int t) => ReplayFrame(
  t: t,
  bytes: Uint8List(1),
  logicalWidth: 360,
  logicalHeight: 780,
);

ReplayTouch touch(int t, double x, double y, [String phase = 'down']) =>
    ReplayTouch(t: t, x: x, y: y, phase: phase, pointer: 1);

void main() {
  final start = DateTime(2026, 12, 21, 10);
  final replay = ReplayItem(
    id: 'r-1',
    accountId: 'acc-1',
    anonId: 'a-1',
    startedAt: start,
  );

  group('events on the timeline', () {
    test('each kind its own colour, in time order', () {
      final marks = eventMarks(replay, const [
        EventItem(
          id: '1',
          type: 'event',
          name: 'Error',
          replayMs: 9000,
          props: {'type': 'StateError', 'message': 'Bad state'},
        ),
        EventItem(
          id: '2',
          type: 'event',
          name: 'Screen Viewed',
          replayMs: 1000,
          props: {'Screen Name': '/cart'},
        ),
        EventItem(id: '3', type: 'login', replayMs: 2000),
        EventItem(
          id: '4',
          type: 'event',
          name: 'Added To Cart',
          replayMs: 3000,
          props: {'Item': 'Tea', 'Price': 12},
        ),
        EventItem(
          id: '5',
          type: 'event',
          name: 'Replay Stopped',
          replayMs: 9500,
          props: {'reason': 'background'},
        ),
      ]);

      expect(
        [for (final mark in marks) (mark.ms, mark.kind, mark.label)],
        [
          (1000, MarkKind.screen, '/cart'),
          (2000, MarkKind.event, 'Signed in'),
          (3000, MarkKind.event, 'Added To Cart'),
          (9000, MarkKind.problem, 'Error: StateError'),
          (9500, MarkKind.info, 'Recording stopped'),
        ],
      );
      expect(marks[2].detail, 'Item: Tea, Price: 12');
      expect(marks[3].detail, 'Bad state');
      expect(marks[4].detail, 'background');
    });

    test('placed by the time sent, when the phone did not say where', () {
      final [mark] = eventMarks(replay, [
        EventItem(
          id: '1',
          type: 'event',
          name: 'Paid',
          ts: start.add(const Duration(seconds: 4)),
        ),
      ]);
      expect(mark.ms, 4000);
      // Nothing to place it by.
      expect(
        eventMarks(replay, const [EventItem(id: '2', type: 'event')]),
        isEmpty,
      );
    });

    test('long properties are cut', () {
      expect(propsSummary(const {}), isNull);
      final long = propsSummary({'Note': 'x' * 300})!;
      expect(long.length, 120);
      expect(long, endsWith('…'));
    });
  });

  group('rage taps', () {
    test('3 taps in a second in one place', () {
      final [rage] = findRageTaps([
        touch(0, 10, 10),
        touch(5000, 100, 100),
        touch(5040, 100, 100, 'up'),
        touch(5300, 110, 95),
        touch(5600, 95, 105),
        touch(5900, 100, 100),
      ]);
      expect((rage.start, rage.end, rage.count), (5000, 5900, 4));
      expect(rage.mark.kind, MarkKind.problem);
      expect(rage.includes(touch(5300, 110, 95)), isTrue);
      expect(rage.includes(touch(0, 10, 10)), isFalse);
    });

    test('not when slower, or in different places', () {
      expect(
        findRageTaps([touch(0, 0, 0), touch(600, 0, 0), touch(1200, 0, 0)]),
        isEmpty,
      );
      expect(
        findRageTaps([touch(0, 0, 0), touch(100, 200, 0), touch(200, 0, 0)]),
        isEmpty,
      );
    });
  });

  group('what to show', () {
    test('a frame stays until the next one', () {
      final frames = [frame(1000), frame(2000), frame(5000)];
      expect(frameAt(const [], 0), isNull);
      expect(frameAt(frames, 0)!.t, 1000);
      expect(frameAt(frames, 1999)!.t, 1000);
      expect(frameAt(frames, 2000)!.t, 2000);
      expect(frameAt(frames, 4999)!.t, 2000);
      expect(frameAt(frames, 99999)!.t, 5000);
    });

    test('a moment belongs to the segment that started last before it', () {
      expect(segmentIndexAt(const [], 10), -1);
      expect(segmentIndexAt(const [0, 30000, 90000], 0), 0);
      expect(segmentIndexAt(const [0, 30000, 90000], 60000), 1);
      expect(segmentIndexAt(const [0, 30000, 90000], 90000), 2);
      expect(segmentIndexAt(const [500, 30000], 0), 0);
    });

    test('touches fade within 700 ms', () {
      final touches = [touch(100, 1, 1), touch(900, 2, 2), touch(2000, 3, 3)];
      final shown = touchesAt(touches, const [], 1000).toList();
      expect([for (final t in shown) t.touch.x], [2]);
      expect(shown.single.fade, closeTo(1 - 100 / 700, 1e-9));
      expect(shown.single.rage, isFalse);
    });
  });

  group('links', () {
    const id = 'r-0123456789abcdef0123456789abcdef';

    test('reads what the SDK gives', () {
      final link = ReplayLink.parse('/replays/$id?t=1500')!;
      expect((link.replayId, link.ms), (id, 1500));
      expect(ReplayLink.parse('/replays/$id')!.ms, 0);
      expect(ReplayLink.parse('/replays/$id?t=-4')!.ms, 0);
      for (final other in [
        null,
        '/',
        '/replays',
        '/replays/r-1',
        '/replays/$id/x',
        '/users/$id',
      ]) {
        expect(ReplayLink.parse(other), isNull, reason: '$other');
      }
    });

    test('points at the dashboard it was copied from', () {
      final page = Uri.parse('https://adasa-phase0.web.app/#/replays/x');
      final link = const ReplayLink(id, 2000).on(page);
      expect(
        link.toString(),
        'https://adasa-phase0.web.app/#/replays/$id?t=2000',
      );
      expect(ReplayLink.parse(link.fragment)!.ms, 2000);
    });
  });
}
