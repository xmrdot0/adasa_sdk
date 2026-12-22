/// What an AI model reads about one recording: the plan's "text timeline" of
/// screens, events, taps and errors. Never the frames, the user's ID or the
/// properties the app keeps about them, and what looks like an email, a phone
/// number or another long number is hidden first.
library;

import '../data/models.dart';
import '../replay/adz.dart';
import '../replay/timeline.dart';

/// The most of one event's details that is sent.
const _maxDetail = 200;

/// [events] and [touches] of [replay], in any order. [missingParts] is how
/// many segments could not be read, so their taps are not counted.
///
/// From a phone that names [gestures], the taps are its taps, and the rage
/// taps are among the events: [touches] are not needed.
String sessionTimeline(
  ReplayItem replay,
  List<EventItem> events,
  List<ReplayTouch> touches, {
  int missingParts = 0,
  List<GestureItem>? gestures,
}) {
  final ordered = [...touches]..sort((a, b) => a.t.compareTo(b.t));
  final taps = gestures == null
      ? [
          for (final touch in ordered)
            if (touch.phase == 'down') touch.t,
        ]
      : [
          for (final gesture in gestures)
            if (_tapKinds.contains(gesture.kind)) gesture.t,
        ];
  // Rage taps among the events, an event first when both happen at once.
  final marks =
      [
        for (final mark in eventMarks(replay, events)) (mark, 0),
        if (gestures == null)
          for (final rage in findRageTaps(ordered)) (rage.mark, 1),
      ]..sort((a, b) {
        final byTime = a.$1.ms.compareTo(b.$1.ms);
        return byTime != 0 ? byTime : a.$2.compareTo(b.$2);
      });

  final screens = [
    for (final (mark, _) in marks)
      if (mark.kind == MarkKind.screen) mark.ms,
  ];
  int tapsFrom(int start) {
    final next = screens.firstWhere((ms) => ms > start, orElse: () => -1);
    return taps.where((t) => t >= start && (next < 0 || t < next)).length;
  }

  String line(Mark mark) {
    if (mark.kind == MarkKind.screen) {
      final count = tapsFrom(mark.ms);
      return 'Screen ${mark.label} ($count ${count == 1 ? 'tap' : 'taps'})';
    }
    final detail = mark.detail;
    if (detail == null || detail.isEmpty) return mark.label;
    final short = detail.length <= _maxDetail
        ? detail
        : '${detail.substring(0, _maxDetail - 1)}…';
    return '${mark.label}: $short';
  }

  final version = replay.appVersion;
  return [
    'Recording: ${formatClock(replay.durationMs)} long.',
    'Phone: ${replay.deviceLabel}'
        '${version == null ? '' : ', app $version'}.',
    'Signed in: ${replay.identity == null ? 'no' : 'yes'}.',
    'Taps: ${taps.length}'
        '${missingParts > 0 ? ' (some parts of the recording could not be '
                  'read, so their taps are missing)' : ''}.',
    '',
    'Timeline, in minutes:seconds into the recording:',
    if (marks.isEmpty) 'Nothing was recorded on the timeline.',
    for (final (mark, _) in marks)
      '${formatClock(mark.ms)} ${hidePersonal(line(mark))}',
  ].join('\n');
}

/// The gestures of one finger on one place.
const _tapKinds = {'tap', 'double_tap', 'long_press'};

final _email = RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}');

/// Nine digits or more, maybe with spaces or dashes: phone, ID and card
/// numbers. Dates and prices are shorter.
final _longNumber = RegExp(r'\+?\d(?:[ -]?\d){8,}');

/// [text] with emails and long numbers replaced by `[email]` and `[number]`.
String hidePersonal(String text) =>
    text.replaceAll(_email, '[email]').replaceAll(_longNumber, '[number]');
