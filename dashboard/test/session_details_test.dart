import 'package:adasa_dashboard/data/models.dart';
import 'package:adasa_dashboard/replay/session_details.dart';
import 'package:adasa_dashboard/replay/timeline.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

Mark mark(int ms, MarkKind kind, [String label = '']) =>
    Mark(ms: ms, kind: kind, label: label);

ReplayItem session(String id, DateTime? startedAt) =>
    ReplayItem(id: id, accountId: 'acc-1', anonId: 'a-1', startedAt: startedAt);

void main() {
  group('a journey', () {
    test('screen by screen, with how long each was on', () {
      final steps = journeyOf([
        mark(0, MarkKind.info, 'App opened'),
        mark(300, MarkKind.gesture, 'Single tap'),
        mark(1000, MarkKind.screen, '/home'),
        mark(1500, MarkKind.event, 'Added To Cart'),
        // Shown again with nothing between: the same visit.
        mark(2000, MarkKind.screen, '/home'),
        mark(4000, MarkKind.screen, '/cart'),
        mark(4100, MarkKind.problem, 'UI freeze'),
      ], 9000);

      expect(
        [
          for (final step in steps)
            (
              step.screen,
              step.durationMs,
              [for (final mark in step.marks) mark.label].join(', '),
            ),
        ],
        [
          (null, 1000, 'Single tap'),
          ('/home', 3000, 'Added To Cart'),
          ('/cart', 5000, 'UI freeze'),
        ],
      );
    });

    test('nothing for a recording with nothing in it', () {
      expect(journeyOf(const [], 5000), isEmpty);
      expect(journeyOf([mark(10, MarkKind.info)], 5000), isEmpty);
    });

    test('another recording is read once, from its index', () async {
      final repository = FakeRepository(
        gestures: const [GestureItem(t: 700, kind: 'tap')],
      );
      final journeys = JourneyLoader(repository);
      final steps = await journeys.of(FakeRepository.item);
      expect(
        identical(
          journeys.of(FakeRepository.item),
          journeys.of(FakeRepository.item),
        ),
        isTrue,
      );
      expect(steps.single.screen, '/home');
      expect(
        [for (final mark in steps.single.marks) mark.label],
        ['Single tap', 'Error: StateError', 'Added To Cart'],
      );
    });
  });

  group('a user\'s sessions', () {
    final now = DateTime(2026, 12, 22, 15);

    test('the days they were active, of the last 30', () {
      expect(
        activeDays([
          session('1', DateTime(2026, 12, 22, 9)),
          session('2', DateTime(2026, 12, 22, 14)),
          session('3', DateTime(2026, 12, 1)),
          session('4', DateTime(2026, 11, 23)),
          // A day too far back.
          session('5', DateTime(2026, 11, 22, 23)),
          session('6', null),
        ], now),
        3,
      );
    });

    test('by day, week and month, newest first', () {
      final sessions = [
        session('old', DateTime(2026, 11, 30, 8)),
        session('today', DateTime(2026, 12, 22, 9)),
        session('yesterday', DateTime(2026, 12, 21, 20)),
        session('monday last week', DateTime(2026, 12, 14, 10)),
        session('unknown', null),
        session('today later', DateTime(2026, 12, 22, 14)),
      ];
      List<(String, String)> grouped(JourneyPeriod period) => [
        for (final group in groupSessions(sessions, period, now))
          (group.title, [for (final s in group.sessions) s.id].join(', ')),
      ];

      expect(grouped(JourneyPeriod.day), [
        ('Today', 'today later, today'),
        ('Yesterday', 'yesterday'),
        ('2026-12-14', 'monday last week'),
        ('2026-11-30', 'old'),
        ('Unknown date', 'unknown'),
      ]);
      expect(grouped(JourneyPeriod.week), [
        ('This week', 'today later, today, yesterday'),
        ('Last week', 'monday last week'),
        ('Week of 2026-11-30', 'old'),
        ('Unknown date', 'unknown'),
      ]);
      expect(grouped(JourneyPeriod.month), [
        ('This month', 'today later, today, yesterday, monday last week'),
        ('November 2026', 'old'),
        ('Unknown date', 'unknown'),
      ]);
    });
  });

  group('properties', () {
    test('of the user, the session, the app, the phone and its network', () {
      final sections = sessionProperties(
        FakeRepository.item,
        FakeRepository.profileItem,
      );
      expect(
        [for (final s in sections) s.title],
        [
          'User',
          'Custom user properties',
          'Session',
          'App & environment',
          'Device',
          'Network & location',
        ],
      );
      final values = {for (final s in sections) ...s.values};
      expect(values, containsPair('Plan', 'Gold'));
      expect(values, containsPair('Total Orders', '0'));
      expect(values, containsPair('Session', '#3 on this install'));
      expect(values, containsPair('Installed from', 'Google Play'));
      expect(values, containsPair('Model', 'Google Pixel 9'));
      expect(values, containsPair('Network', 'Wi-Fi'));
      // Unknown, and shown so.
      expect(values, containsPair('Carrier', null));
      expect(values, containsPair('Country', 'Egypt (from the time zone)'));
    });

    test('the country of the mobile network, when the phone says', () {
      final replay = ReplayItem(
        id: 'r-1',
        accountId: 'acc-1',
        anonId: 'a-1',
        platform: 'ios',
        model: 'iPhone17,3',
        brand: 'Apple',
        country: 'SA',
        timeZone: 'Africa/Cairo',
        store: 'testflight',
      );
      final values = {
        for (final s in sessionProperties(replay, null)) ...s.values,
      };
      expect(values, containsPair('Country', 'Saudi Arabia'));
      expect(values, containsPair('Installed from', 'TestFlight'));
      expect(values, containsPair('Model', 'Apple iPhone17,3'));
      expect(values, containsPair('OS', 'iOS'));
      // An older SDK says less.
      expect(values, containsPair('Network', null));
      expect(values, containsPair('Session', null));
    });

    test('searched by label or value', () {
      final sections = sessionProperties(
        FakeRepository.item,
        FakeRepository.profileItem,
      );
      expect(searchProperties(sections, '  '), same(sections));
      expect(
        [
          for (final s in searchProperties(sections, 'WI-FI'))
            (s.title, s.values.keys.join(', ')),
        ],
        [('Network & location', 'Network')],
      );
      expect(searchProperties(sections, 'cairo').single.values.keys, [
        'Time zone',
      ]);
      expect(searchProperties(sections, 'nothing like it'), isEmpty);
    });
  });
}
