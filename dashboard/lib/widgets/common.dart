import 'package:flutter/material.dart';

import '../data/models.dart';

String formatTime(DateTime? time) {
  if (time == null) return '—';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}

/// "1:05", or "1:02:05" past an hour.
String formatClock(int ms) {
  final seconds = (ms / 1000).floor();
  String two(int n) => n.toString().padLeft(2, '0');
  final h = seconds ~/ 3600;
  final m = seconds ~/ 60 % 60;
  final s = seconds % 60;
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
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

/// One recording in a list.
class ReplayTile extends StatelessWidget {
  const ReplayTile(this.replay, {super.key, required this.onTap});

  final ReplayItem replay;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    final screens = replay.screens.length;
    return ListTile(
      leading: const Icon(Icons.play_circle_outline),
      title: Text(replay.identity ?? 'Anonymous'),
      subtitle: Text(
        [
          formatTime(replay.startedAt),
          formatClock(replay.durationMs),
          replay.deviceLabel,
          if (replay.appVersion != null) 'app ${replay.appVersion}',
          '$screens ${screens == 1 ? 'screen' : 'screens'}',
        ].join(' · '),
      ),
      trailing: replay.hasError
          ? Tooltip(
              message: 'Has errors',
              child: Icon(Icons.bug_report_outlined, color: error),
            )
          : null,
      onTap: onTap,
    );
  }
}
