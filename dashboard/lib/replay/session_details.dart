/// What the player shows besides the recording: its journey, screen by
/// screen, the user's other sessions, and what is known of the phone and the
/// app. No Flutter here, so all of it can be tested alone.
library;

import 'dart:math' as math;

import '../data/countries.dart';
import '../data/models.dart';
import '../data/replay_repository.dart';
import 'timeline.dart';

// ---- A journey

/// One screen of a journey: how long it was on, and what happened there.
class JourneyStep {
  const JourneyStep({
    required this.screen,
    required this.ms,
    required this.endMs,
    this.marks = const [],
  });

  /// Null before the app named its first screen.
  final String? screen;

  /// Milliseconds into the recording, when it showed and when the next one
  /// did.
  final int ms;
  final int endMs;

  int get durationMs => endMs - ms;

  /// Events, problems and gestures while it was on, in time order. Not the
  /// SDK's own events.
  final List<Mark> marks;
}

/// [marks] (in time order) of a recording [durationMs] long, screen by
/// screen. A screen shown again with none in between is one step.
List<JourneyStep> journeyOf(List<Mark> marks, int durationMs) {
  final steps = <JourneyStep>[];
  String? screen;
  var start = 0;
  var current = <Mark>[];
  void close(int end) {
    if (screen == null && current.isEmpty) return;
    steps.add(
      JourneyStep(
        screen: screen,
        ms: start,
        endMs: math.max(start, end),
        marks: current,
      ),
    );
  }

  for (final mark in marks) {
    switch (mark.kind) {
      case MarkKind.screen:
        if (mark.label == screen) continue;
        close(mark.ms);
        screen = mark.label;
        start = mark.ms;
        current = [];
      case MarkKind.info:
        break;
      case MarkKind.event || MarkKind.problem || MarkKind.gesture:
        current.add(mark);
    }
  }
  close(math.max(durationMs, marks.isEmpty ? 0 : marks.last.ms));
  return steps;
}

/// Reads the journeys of a user's other recordings, once each.
class JourneyLoader {
  JourneyLoader(this.repository);

  final ReplayRepository repository;
  final _journeys = <String, Future<List<JourneyStep>>>{};

  /// One that failed is read again when asked again.
  Future<List<JourneyStep>> of(ReplayItem replay) =>
      _journeys[replay.id] ??= _load(replay);

  Future<List<JourneyStep>> _load(ReplayItem replay) async {
    try {
      // The segments' index only: the gestures are in it, not in the files.
      final events = await repository.replayEvents(replay);
      final segments = await repository.segments(replay);
      final marks = [...eventMarks(replay, events), ...gestureMarks(segments)]
        ..sort((a, b) => a.ms.compareTo(b.ms));
      return journeyOf(marks, replay.durationMs);
    } catch (_) {
      _journeys.remove(replay.id);
      rethrow;
    }
  }
}

// ---- A user's sessions

/// How many of the [days] days up to [now] had one of [sessions] start, by
/// this computer's calendar. Recordings are kept 30 days.
int activeDays(Iterable<ReplayItem> sessions, DateTime now, {int days = 30}) {
  final from = DateTime(now.year, now.month, now.day - (days - 1));
  return {
    for (final session in sessions)
      if (session.startedAt case final started? when !started.isBefore(from))
        DateTime(started.year, started.month, started.day),
  }.length;
}

/// How [groupSessions] groups.
enum JourneyPeriod { day, week, month }

typedef SessionGroup = ({String title, List<ReplayItem> sessions});

/// [sessions], newest first, by the [period] each started in.
List<SessionGroup> groupSessions(
  List<ReplayItem> sessions,
  JourneyPeriod period,
  DateTime now,
) {
  final ordered = [...sessions]
    ..sort((a, b) {
      final (x, y) = (a.startedAt, b.startedAt);
      if (x == null || y == null) return x == null ? (y == null ? 0 : 1) : -1;
      return y.compareTo(x);
    });
  final groups = <SessionGroup>[];
  for (final session in ordered) {
    final title = switch (session.startedAt) {
      final started? => _periodTitle(started, period, now),
      null => 'Unknown date',
    };
    if (groups.isNotEmpty && groups.last.title == title) {
      groups.last.sessions.add(session);
    } else {
      groups.add((title: title, sessions: [session]));
    }
  }
  return groups;
}

String _periodTitle(DateTime time, JourneyPeriod period, DateTime now) {
  final day = DateTime(time.year, time.month, time.day);
  final today = DateTime(now.year, now.month, now.day);
  switch (period) {
    case JourneyPeriod.day:
      final ago = _daysBetween(day, today);
      return ago == 0
          ? 'Today'
          : ago == 1
          ? 'Yesterday'
          : formatDate(day);
    case JourneyPeriod.week:
      // Weeks start on Monday.
      DateTime monday(DateTime d) =>
          DateTime(d.year, d.month, d.day - (d.weekday - 1));
      final weeks = _daysBetween(monday(day), monday(today)) ~/ 7;
      return weeks == 0
          ? 'This week'
          : weeks == 1
          ? 'Last week'
          : 'Week of ${formatDate(monday(day))}';
    case JourneyPeriod.month:
      return time.year == now.year && time.month == now.month
          ? 'This month'
          : '${_months[time.month - 1]} ${time.year}';
  }
}

/// Whole days from [from] to [to], both at midnight, whatever the clocks did.
int _daysBetween(DateTime from, DateTime to) =>
    (to.difference(from).inHours / 24).round();

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// "2026-12-22".
String formatDate(DateTime time) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)}';
}

/// "13:33".
String formatHour(DateTime time) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(time.hour)}:${two(time.minute)}';
}

// ---- Properties

typedef PropertySection = ({String title, Map<String, Object?> values});

/// What is known of [replay]'s user, session, app, phone and network, as
/// labels and values. Null values are unknown: older SDKs do not send them,
/// and iOS does not tell apps the mobile network.
List<PropertySection> sessionProperties(
  ReplayItem replay,
  ProfileItem? profile,
) {
  final properties = profile?.properties ?? const {};
  final keys = properties.keys.toList()..sort();
  final country = replay.countryCode;
  return [
    (
      title: 'User',
      values: {
        'User ID': replay.identity ?? 'not signed in',
        'Anonymous ID': replay.anonId,
      },
    ),
    (
      title: 'Custom user properties',
      values: {for (final key in keys) key: _shown(properties[key])},
    ),
    (
      title: 'Session',
      values: {
        'Session': switch (replay.sessionNumber) {
          final n? => '#$n on this install',
          null => null,
        },
        'Started': replay.startedAt,
        'Duration': formatSpan(replay.durationMs),
        'Screens': replay.screens.length,
        'Recording ID': replay.id,
      },
    ),
    (
      title: 'App & environment',
      values: {
        'App version': replay.appVersionLabel,
        'Build': replay.buildMode,
        'Installed from': storeLabel(replay.store),
        'SDK version': switch (replay.sdkVersion) {
          final v? => 'Flutter $v',
          null => null,
        },
      },
    ),
    (
      title: 'Device',
      values: {
        'Model': switch ((replay.model, replay.brand)) {
          (final model?, final brand?)
              when !model.toLowerCase().contains(brand.toLowerCase()) =>
            '$brand $model',
          (final model?, _) => model,
          (null, final brand) => brand,
        },
        'OS': switch ((platformLabel(replay.platform), replay.osVersion)) {
          (final os?, final v?) => '$os $v',
          (final os, _) => os,
        },
        'Language': replay.language,
        'Time zone': replay.timeZone,
      },
    ),
    (
      title: 'Network & location',
      values: {
        'Network': networkLabel(replay.network),
        'Carrier': replay.carrier,
        'Country': switch (country) {
          final code? =>
            '${countryName(code) ?? code}'
                '${replay.countryFromTimeZone ? ' (from the time zone)' : ''}',
          null => null,
        },
      },
    ),
  ];
}

/// [sections], with only the rows whose label or value holds [query], case
/// aside. Sections left empty are left out.
List<PropertySection> searchProperties(
  List<PropertySection> sections,
  String query,
) {
  final wanted = query.trim().toLowerCase();
  if (wanted.isEmpty) return sections;
  return [
    for (final section in sections)
      if ({
            for (final MapEntry(:key, :value) in section.values.entries)
              if ('$key ${value is DateTime ? formatDate(value) : value ?? ''}'
                  .toLowerCase()
                  .contains(wanted))
                key: value,
          }
          case final values when values.isNotEmpty)
        (title: section.title, values: values),
  ];
}

String _shown(Object? value) => switch (value) {
  null => 'null',
  String text => text,
  _ => '$value',
};

/// "iOS" for `ios`.
String? platformLabel(String? platform) => switch (platform) {
  'ios' => 'iOS',
  'android' => 'Android',
  _ => platform,
};

/// "Wi-Fi" for `wifi`.
String? networkLabel(String? network) => switch (network) {
  'wifi' => 'Wi-Fi',
  'cellular' => 'Cellular',
  'ethernet' => 'Ethernet',
  'vpn' => 'VPN',
  'other' => 'Other',
  'none' => 'Offline',
  _ => network,
};

/// "Google Play" for `com.android.vending`. Another installer by its name.
String? storeLabel(String? store) => switch (store) {
  null => null,
  final store => _stores[store] ?? store,
};

const _stores = {
  'com.android.vending': 'Google Play',
  'com.huawei.appmarket': 'AppGallery',
  'com.sec.android.app.samsungapps': 'Galaxy Store',
  'com.amazon.venezia': 'Amazon Appstore',
  'testflight': 'TestFlight',
  'app_store': 'App Store',
};
