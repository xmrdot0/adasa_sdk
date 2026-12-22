import 'package:flutter/material.dart';

import '../data/countries.dart';
import '../data/models.dart';
import '../replay/session_details.dart' show platformLabel;
import '../replay/timeline.dart' show formatClock, formatSpan;

export '../replay/timeline.dart' show formatClock;

/// The icon of each problem, wherever it shows.
IconData problemIcon(Problem problem) => switch (problem) {
  Problem.error => Icons.bug_report_outlined,
  Problem.uiFreeze => Icons.ac_unit,
  Problem.rageTap => Icons.touch_app,
  Problem.rageQuit => Icons.exit_to_app,
  Problem.deadTap => Icons.do_not_touch_outlined,
};

/// The icon of an event in a list: red for a problem.
Widget eventIcon(BuildContext context, EventItem event) {
  if (event.problem case final problem?) {
    return Icon(
      problemIcon(problem),
      color: Theme.of(context).colorScheme.error,
    );
  }
  return Icon(event.type == 'login' ? Icons.login : Icons.bolt);
}

String formatTime(DateTime? time) {
  if (time == null) return '—';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}

/// Shows loading and error states, then the data.
class Loaded<T> extends StatelessWidget {
  const Loaded({super.key, required this.snapshot, required this.builder});

  final AsyncSnapshot<T> snapshot;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) {
    if (snapshot.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          // Selectable: Firestore puts "create index" links in its errors.
          child: SelectableText('Could not load: ${snapshot.error}'),
        ),
      );
    }
    if (snapshot.connectionState == ConnectionState.waiting) {
      return const Center(child: CircularProgressIndicator());
    }
    return builder(snapshot.data as T);
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(message, textAlign: TextAlign.center),
    ),
  );
}

/// Label and value rows. Values can be selected and copied.
class KeyValues extends StatelessWidget {
  const KeyValues(this.values, {super.key});

  final Map<String, Object?> values;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final MapEntry(:key, :value) in values.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 110,
                  child: Text(
                    key,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.outline,
                    ),
                  ),
                ),
                Expanded(
                  child: SelectableText(
                    value is DateTime ? formatTime(value) : '${value ?? '—'}',
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A recording's problems as tags, the first [max] of them by name.
class ProblemTags extends StatelessWidget {
  const ProblemTags(this.problems, {super.key, this.max = 2});

  final List<Problem> problems;
  final int max;

  @override
  Widget build(BuildContext context) {
    if (problems.isEmpty) return const SizedBox.shrink();
    final rest = problems.skip(max).toList();
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final problem in problems.take(max))
          Tooltip(
            message: problem.meaning,
            child: _Tag(icon: problemIcon(problem), label: problem.label),
          ),
        if (rest.isNotEmpty)
          Tooltip(
            message: [for (final problem in rest) problem.label].join(', '),
            child: _Tag(label: '+${rest.length}'),
          ),
      ],
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(
      context,
    ).textTheme.labelSmall?.copyWith(color: scheme.onErrorContainer);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 3,
          children: [
            if (icon case final icon?)
              Icon(icon, size: 12, color: scheme.onErrorContainer),
            Text(label, style: style),
          ],
        ),
      ),
    );
  }
}

/// Recordings: a table when there is room for one, else a list. [footer]
/// goes after the last.
class ReplayList extends StatelessWidget {
  const ReplayList({
    super.key,
    required this.replays,
    required this.onOpen,
    this.footer,
  });

  final List<ReplayItem> replays;
  final ValueChanged<ReplayItem> onOpen;
  final Widget? footer;

  /// The narrowest a table is shown in.
  static const tableWidth = 960.0;

  @override
  Widget build(BuildContext context) {
    final footer = this.footer;
    final count = replays.length + (footer == null ? 0 : 1);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < tableWidth) {
          return ListView.builder(
            itemCount: count,
            itemBuilder: (context, i) => i == replays.length
                ? footer!
                : ReplayTile(replays[i], onTap: () => onOpen(replays[i])),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _ReplayRow.header(),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                itemCount: count,
                itemBuilder: (context, i) => i == replays.length
                    ? footer!
                    : _ReplayRow(replays[i], onTap: () => onOpen(replays[i])),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A line of the table of recordings, or its header.
class _ReplayRow extends StatelessWidget {
  const _ReplayRow(ReplayItem this.replay, {required VoidCallback this.onTap});

  const _ReplayRow.header() : replay = null, onTap = null;

  final ReplayItem? replay;
  final VoidCallback? onTap;

  static const _columns = [
    ('User', 3),
    ('Session #', 1),
    ('Duration', 1),
    ('Recorded', 2),
    ('Country', 2),
    ('Platform', 2),
    ('App version', 2),
    ('Friction tags', 3),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final replay = this.replay;
    final List<Widget> cells;
    if (replay == null) {
      final style = theme.textTheme.labelMedium?.copyWith(
        color: theme.colorScheme.outline,
      );
      cells = [for (final (name, _) in _columns) Text(name, style: style)];
    } else {
      Widget text(String? value, {String? tooltip}) {
        final cell = Text(
          value ?? '—',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
        return tooltip == null ? cell : Tooltip(message: tooltip, child: cell);
      }

      final country = replay.countryCode;
      cells = [
        text(replay.identity ?? 'Anonymous', tooltip: replay.anonId),
        text(switch (replay.sessionNumber) {
          final n? => '#$n',
          null => null,
        }),
        text(formatSpan(replay.durationMs)),
        text(formatTime(replay.startedAt)),
        text(
          country == null ? null : countryName(country) ?? country,
          tooltip: replay.countryFromTimeZone ? 'From the time zone' : null,
        ),
        text(
          [?platformLabel(replay.platform), ?replay.osVersion].join(' '),
          tooltip: replay.model,
        ),
        text(replay.appVersionLabel),
        ProblemTags(replay.problems),
      ];
    }
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        spacing: 12,
        children: [
          for (final (i, cell) in cells.indexed)
            Expanded(
              flex: _columns[i].$2,
              child: Align(alignment: Alignment.centerLeft, child: cell),
            ),
        ],
      ),
    );
    return replay == null ? row : InkWell(onTap: onTap, child: row);
  }
}

/// One recording in a list.
class ReplayTile extends StatelessWidget {
  const ReplayTile(this.replay, {super.key, required this.onTap});

  final ReplayItem replay;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final screens = replay.screens.length;
    final problems = replay.problems;
    return ListTile(
      leading: const Icon(Icons.play_circle_outline),
      title: Text(replay.identity ?? 'Anonymous'),
      subtitle: Text(
        [
          formatTime(replay.startedAt),
          formatClock(replay.durationMs),
          replay.deviceLabel,
          if (replay.appVersionLabel case final version?) 'app $version',
          '$screens ${screens == 1 ? 'screen' : 'screens'}',
        ].join(' · '),
      ),
      trailing: problems.isEmpty
          ? null
          : ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: ProblemTags(problems),
            ),
      onTap: onTap,
    );
  }
}

/// One event in a list. Opens to show everything it carried.
class EventTile extends StatelessWidget {
  const EventTile(this.event, {super.key, this.onPlay, this.onOpenUser});

  final EventItem event;

  /// Null when no recording was running.
  final VoidCallback? onPlay;
  final VoidCallback? onOpenUser;

  @override
  Widget build(BuildContext context) {
    final play = onPlay;
    final openUser = onOpenUser;
    return ExpansionTile(
      key: ValueKey(event.id),
      leading: eventIcon(context, event),
      title: Text(event.title),
      subtitle: Text(
        [
          event.identity ?? 'Anonymous',
          event.deviceLabel,
          formatTime(event.ts),
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      childrenPadding: const EdgeInsets.fromLTRB(56, 0, 16, 16),
      children: [
        KeyValues({
          for (final MapEntry(:key, :value) in event.props.entries)
            'props.$key': value,
          for (final MapEntry(:key, :value) in event.device.entries)
            'device.$key': value,
          for (final MapEntry(:key, :value) in event.app.entries)
            'app.$key': value,
          'user': event.identity ?? 'not signed in',
          'anonymous ID': event.anonId,
          'recording': event.replayId,
          'event': event.id,
        }),
        if (play != null || openUser != null)
          Wrap(
            spacing: 8,
            children: [
              if (play != null)
                TextButton.icon(
                  onPressed: play,
                  icon: const Icon(Icons.play_circle_outline),
                  label: const Text('Play this moment'),
                ),
              if (openUser != null)
                TextButton.icon(
                  onPressed: openUser,
                  icon: const Icon(Icons.person_outline),
                  label: const Text('Open user'),
                ),
            ],
          ),
      ],
    );
  }
}
