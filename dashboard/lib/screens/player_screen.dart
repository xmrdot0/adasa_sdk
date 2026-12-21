import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/ai_settings.dart';
import '../ai/summary_controller.dart';
import '../data/models.dart';
import '../data/replay_repository.dart';
import '../replay/player_controller.dart';
import '../replay/timeline.dart';
import '../widgets/common.dart';
import '../widgets/replay_view.dart';
import 'ai_settings_dialog.dart';
import 'user_screen.dart';

/// Opens the player over the current page. The browser's address shows the
/// recording, so the back button closes it.
Future<void> openPlayer(
  BuildContext context,
  ReplayRepository repository, {
  required String replayId,
  ReplayItem? replay,
  int startMs = 0,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    settings: RouteSettings(name: ReplayLink(replayId, startMs).route),
    builder: (_) => PlayerScreen(
      repository: repository,
      replayId: replayId,
      replay: replay,
      startMs: startMs,
    ),
  ),
);

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.repository,
    required this.replayId,
    this.replay,
    this.startMs = 0,
    this.decode = decodeFrame,
  });

  final ReplayRepository repository;
  final String replayId;

  /// Already read, from a list. Read again by ID when null.
  final ReplayItem? replay;
  final int startMs;
  final FrameDecoder decode;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final Future<ReplayItem?> _replay = switch (widget.replay) {
    final replay? => Future.value(replay),
    null => widget.repository.replay(widget.replayId),
  };

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ReplayItem?>(
      future: _replay,
      builder: (context, snapshot) {
        final replay = snapshot.data;
        if (replay != null) {
          return _Player(
            repository: widget.repository,
            replay: replay,
            startMs: widget.startMs,
            decode: widget.decode,
          );
        }
        return Scaffold(
          appBar: AppBar(title: const Text('Recording')),
          body: Loaded(
            snapshot: snapshot,
            builder: (_) => const EmptyState(
              'This recording does not exist, or this account may not see '
              'it.',
            ),
          ),
        );
      },
    );
  }
}

class _Player extends StatefulWidget {
  const _Player({
    required this.repository,
    required this.replay,
    required this.startMs,
    required this.decode,
  });

  final ReplayRepository repository;
  final ReplayItem replay;
  final int startMs;
  final FrameDecoder decode;

  @override
  State<_Player> createState() => _PlayerState();
}

class _PlayerState extends State<_Player> {
  late final _controller = PlayerController(
    repository: widget.repository,
    replay: widget.replay,
    startMs: widget.startMs,
    decode: widget.decode,
  )..load();

  /// Keeps the summary, and any request for one, when the layout changes.
  final _summaryKey = GlobalKey();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _copyLink() async {
    final link = ReplayLink(widget.replay.id, _controller.positionMs);
    await Clipboard.setData(ClipboardData(text: link.on(Uri.base).toString()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Link to ${formatClock(link.ms)} copied. It opens for admins of '
          'this app only.',
        ),
      ),
    );
  }

  void _openUser() {
    _controller.pause();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            UserScreen(repository: widget.repository, user: widget.replay.user),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final replay = widget.replay;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${replay.identity ?? 'Anonymous'} · ${formatTime(replay.startedAt)}',
        ),
        actions: [
          TextButton.icon(
            onPressed: _openUser,
            icon: const Icon(Icons.person_outline),
            label: const Text('User'),
          ),
          IconButton(
            tooltip: 'Copy a link to this moment',
            onPressed: _copyLink,
            icon: const Icon(Icons.link),
          ),
        ],
      ),
      body: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.space): _controller.toggle,
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              _controller.skip(const Duration(seconds: -5)),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              _controller.skip(const Duration(seconds: 5)),
        },
        child: Focus(
          autofocus: true,
          child: ListenableBuilder(
            listenable: _controller,
            builder: (context, _) => LayoutBuilder(
              builder: (context, constraints) {
                final player = _PlayerPane(controller: _controller);
                final side = _SidePane(
                  controller: _controller,
                  replay: replay,
                  summary: _SummaryCard(
                    key: _summaryKey,
                    repository: widget.repository,
                    replay: replay,
                  ),
                );
                if (constraints.maxWidth >= 900) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: player),
                      const VerticalDivider(width: 1),
                      SizedBox(width: 360, child: side),
                    ],
                  );
                }
                return Column(
                  children: [
                    Expanded(flex: 3, child: player),
                    const Divider(height: 1),
                    Expanded(flex: 2, child: side),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayerPane extends StatelessWidget {
  const _PlayerPane({required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final Widget screen;
    if (controller.loadingIndex) {
      screen = const Center(child: CircularProgressIndicator());
    } else if (controller.error case final error?) {
      screen = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: SelectableText('Could not load the recording: $error'),
        ),
      );
    } else if (controller.isEmpty) {
      screen = const EmptyState(
        'No part of this recording has arrived yet. Phones send each part '
        'after it ends, and wait for a connection.',
      );
    } else {
      screen = ReplayView(controller: controller);
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        spacing: 8,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: screen,
            ),
          ),
          Row(
            children: [
              IconButton.filled(
                tooltip: controller.playing ? 'Pause (space)' : 'Play (space)',
                onPressed: controller.durationMs > 0 ? controller.toggle : null,
                icon: Icon(controller.playing ? Icons.pause : Icons.play_arrow),
              ),
              IconButton(
                tooltip: 'Back 5 seconds (←)',
                onPressed: () => controller.skip(const Duration(seconds: -5)),
                icon: const Icon(Icons.replay_5),
              ),
              const SizedBox(width: 8),
              Text(
                '${formatClock(controller.positionMs)} / '
                '${formatClock(controller.durationMs)}',
                style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          TimelineBar(
            durationMs: controller.durationMs,
            positionMs: controller.positionMs,
            marks: controller.marks,
            onSeek: controller.seek,
          ),
        ],
      ),
    );
  }
}

/// Who and what, the AI summary, then everything that happened, in order. A
/// line opens its moment.
class _SidePane extends StatelessWidget {
  const _SidePane({
    required this.controller,
    required this.replay,
    required this.summary,
  });

  final PlayerController controller;
  final ReplayItem replay;
  final Widget summary;

  @override
  Widget build(BuildContext context) {
    final marks = controller.marks;
    final eventsError = controller.eventsError;
    final dim = Theme.of(context).colorScheme.outline;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: KeyValues({
            'user': replay.identity ?? 'not signed in',
            'device': replay.deviceLabel,
            'app version': replay.appVersion,
            'started': replay.startedAt,
            'recording': replay.id,
          }),
        ),
        summary,
        const Divider(height: 1),
        if (eventsError != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: SelectableText('Could not load the events: $eventsError'),
          ),
        Expanded(
          child: marks.isEmpty
              ? EmptyState(
                  eventsError == null
                      ? 'Nothing happened on the timeline.'
                      : '',
                )
              : ListView.builder(
                  itemCount: marks.length,
                  itemBuilder: (context, i) {
                    final mark = marks[i];
                    final passed = mark.ms <= controller.positionMs;
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        Icons.circle,
                        size: 12,
                        color: mark.kind == MarkKind.screen
                            ? dim
                            : markColor(mark.kind),
                      ),
                      title: Text(
                        mark.label,
                        style: passed ? null : TextStyle(color: dim),
                      ),
                      subtitle: Text(
                        [formatClock(mark.ms), ?mark.detail].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => controller.seek(mark.ms),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// What an AI model wrote about the recording. Nothing without an [AiScope].
class _SummaryCard extends StatefulWidget {
  const _SummaryCard({
    super.key,
    required this.repository,
    required this.replay,
  });

  final ReplayRepository repository;
  final ReplayItem replay;

  @override
  State<_SummaryCard> createState() => _SummaryCardState();
}

class _SummaryCardState extends State<_SummaryCard> {
  SummaryController? _summary;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_summary != null) return;
    if (AiScope.maybeOf(context) case final scope?) {
      _summary = SummaryController(
        repository: widget.repository,
        replay: widget.replay,
        settings: scope.settings,
        model: scope.model,
      )..load();
    }
  }

  @override
  void dispose() {
    _summary?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    if (summary == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: summary,
      builder: (context, _) {
        final theme = Theme.of(context);
        final dim = theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.outline,
        );
        final again = IconButton(
          tooltip: 'Summarize again',
          visualDensity: VisualDensity.compact,
          onPressed: summary.write,
          icon: const Icon(Icons.refresh, size: 18),
        );
        final Widget body = switch (summary.stage) {
          SummaryStage.loading || SummaryStage.writing => Row(
            spacing: 12,
            children: [
              const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              Text(
                summary.stage == SummaryStage.writing
                    ? 'Summarizing…'
                    : 'Looking for a summary…',
                style: dim,
              ),
            ],
          ),
          SummaryStage.off => Text(
            'AI summaries are off for this app.',
            style: dim,
          ),
          SummaryStage.needsKey => Row(
            children: [
              Expanded(
                child: Text(
                  'Add your ${summary.model.company} API key to summarize '
                  'recordings.',
                  style: dim,
                ),
              ),
              TextButton(
                onPressed: () => showAiSettings(context),
                child: const Text('Set up'),
              ),
            ],
          ),
          SummaryStage.failed => Row(
            children: [
              Expanded(
                child: SelectableText(
                  'Could not summarize: ${summary.error}',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
              TextButton(
                onPressed: summary.write,
                child: const Text('Try again'),
              ),
            ],
          ),
          SummaryStage.ready => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: SingleChildScrollView(
                  child: SelectableText(
                    summary.summary!.text,
                    textDirection: summary.summary!.language == 'ar'
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        summary.summary!.model,
                        formatTime(summary.summary!.createdAt),
                      ].join(' · '),
                      style: dim,
                    ),
                  ),
                  if (summary.canWrite) again,
                ],
              ),
              if (summary.saveError case final error?)
                SelectableText(
                  'Not saved: $error',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
            ],
          ),
        };
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              Row(
                spacing: 6,
                children: [
                  Icon(
                    Icons.auto_awesome_outlined,
                    size: 16,
                    color: theme.colorScheme.primary,
                  ),
                  Text('AI summary', style: theme.textTheme.titleSmall),
                ],
              ),
              body,
            ],
          ),
        );
      },
    );
  }
}
