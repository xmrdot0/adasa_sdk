import 'package:adasa_dashboard/ai/session_timeline.dart';
import 'package:adasa_dashboard/data/models.dart';
import 'package:adasa_dashboard/replay/adz.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

ReplayTouch tap(int t, [double x = 100, double y = 200]) =>
    ReplayTouch(t: t, x: x, y: y, phase: 'down', pointer: 1);

EventItem screen(int ms, String name) => EventItem(
  id: 's$ms',
  type: 'event',
  name: 'Screen Viewed',
  replayMs: ms,
  props: {'Screen Name': name},
);

void main() {
  final replay = FakeRepository.item;

  test('lists what happened in order, with the taps on each screen', () {
    final text = sessionTimeline(
      replay,
      [
        screen(0, '/home'),
        screen(65000, '/cart'),
        ...FakeRepository.events.skip(1),
      ],
      [
        tap(500),
        tap(700, 300, 300),
        // Three quick taps on one spot, on the cart screen.
        tap(66000),
        tap(66300),
        tap(66600),
      ],
    );

    expect(
      text,
      'Recording: 0:03 long.\n'
      'Phone: Pixel 9 · android 15, app 1.0.0.\n'
      'Signed in: yes.\n'
      'Taps: 5.\n'
      '\n'
      'Timeline, in minutes:seconds into the recording:\n'
      '0:00 Screen /home (2 taps)\n'
      '0:02 Error: StateError: Bad state: no cart\n'
      '0:02 Added To Cart: Item: Tea\n'
      '1:05 Screen /cart (3 taps)\n'
      '1:06 Rage tap: 3 taps in 0.6 s',
    );
  });

  test('from a phone that names gestures, its taps and its rage taps', () {
    final text = sessionTimeline(
      replay,
      [
        screen(0, '/home'),
        const EventItem(
          id: 'r1',
          type: 'event',
          name: 'Rage Tap',
          replayMs: 66000,
          props: {'count': 3, 'x': 100, 'y': 200},
        ),
      ],
      // The touches are not read: the gestures say it all.
      [tap(66000), tap(66300), tap(66600)],
      gestures: const [
        GestureItem(t: 500, kind: 'tap'),
        GestureItem(t: 900, kind: 'double_tap'),
        GestureItem(t: 1200, kind: 'swipe_up'),
      ],
    );
    expect(text, contains('Taps: 2.'));
    expect(text, contains('0:00 Screen /home (2 taps)'));
    expect(text, contains('1:06 Rage tap: 3 taps'));
    expect('Rage tap'.allMatches(text), hasLength(1));
  });

  test('sends no user ID and none of what the app knows about them', () {
    final text = sessionTimeline(replay, [
      const EventItem(
        id: 'l1',
        type: 'login',
        replayMs: 10,
        identity: 'user-1',
        props: {'Name': 'Sara', 'Plan': 'gold'},
      ),
    ], const []);

    expect(text, contains('0:00 Signed in'));
    for (final secret in ['user-1', 'Sara', 'gold', replay.anonId, replay.id]) {
      expect(text, isNot(contains(secret)));
    }
  });

  test('hides emails and long numbers, not prices or dates', () {
    expect(
      hidePersonal(
        'sara.k+shop@mail.example.sa paid 129.50 on 2026-12-21 '
        'from 0501234567, card 4111 1111 1111 1111, +966 50 123 4567',
      ),
      '[email] paid 129.50 on 2026-12-21 from [number], card [number], '
      '[number]',
    );
  });

  test('says when it has nothing, or misses taps', () {
    final text = sessionTimeline(replay, const [], const [], missingParts: 2);
    expect(text, contains('Taps: 0 (some parts of the recording could not'));
    expect(text, endsWith('Nothing was recorded on the timeline.'));
  });
}
