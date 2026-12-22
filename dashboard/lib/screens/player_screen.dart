import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/ai_settings.dart';
import '../ai/summary_controller.dart';
import '../data/models.dart';
import '../data/replay_repository.dart';
import '../replay/player_controller.dart';
import '../replay/session_details.dart';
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

  /// Keep the summary, and any request for one, and the tab shown, when the
  /// layout changes.
  final _summaryKey = GlobalKey();
  final _sideKey = GlobalKey();

  // Read once, and only when their tab is shown.
  late final _profile = widget.repository.profile(widget.replay.user);
  late final _sessions = widget.repository.replays(
    widget.replay.accountId,
    filter: replaysOf(widget.replay.user),
    limit: 100,
  );
  late final _journeys = JourneyLoader(widget.repository);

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

  void _openOther(ReplayItem other, int ms) {
    _controller.pause();
    openPlayer(
      context,
      widget.repository,
      replayId: other.id,
      replay: other,
      startMs: ms,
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
                  key: _sideKey,
                  controller: _controller,
                  replay: replay,
                  summary: _SummaryCard(
                    key: _summaryKey,
                    repository: widget.repository,
                    replay: replay,
                  ),
                  journey: _JourneyTab(
                    controller: _controller,
                    replay: replay,
                    sessions: () => _sessions,
                    journeys: _journeys,
                    onOpen: _openOther,
                  ),
                  properties: _PropertiesTab(
                    replay: replay,
                    profile: () => _profile,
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

/// The AI summary, then what happened, the user's journey, and what is known
/// of them, the app and the phone.
class _SidePane extends StatelessWidget {
  const _SidePane({
    super.key,
    required this.controller,
    required this.replay,
    required this.summary,
    required this.journey,
    required this.properties,
  });

  final PlayerController controller;
  final ReplayItem replay;
  final Widget summary;
  final Widget journey;
  final Widget properties;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          summary,
          const TabBar(
            tabs: [
              Tab(text: 'Timeline'),
              Tab(text: 'Journey'),
              Tab(text: 'Properties'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _TimelineTab(controller: controller),
                journey,
                properties,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Everything that happened, in order. A line opens its moment.
class _TimelineTab extends StatelessWidget {
  const _TimelineTab({required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final marks = controller.marks;
    final eventsError = controller.eventsError;
    final dim = Theme.of(context).colorScheme.outline;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
                        markIcon(mark),
                        size: 18,
                        color:
                            mark.kind == MarkKind.screen ||
                                mark.kind == MarkKind.info
                            ? dim
                            : markColor(mark.kind),
                      ),
                      title: Text(
                        mark.label,
                        style: passed ? null : TextStyle(color: dim),
                      ),
                      subtitle: Text(
                        [formatMoment(mark.ms), ?mark.detail].join(' · '),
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

/// The user's sessions, by day, week or month, and this one screen by
/// screen. Another one opens to show its own.
class _JourneyTab extends StatefulWidget {
  const _JourneyTab({
    required this.controller,
    required this.replay,
    required this.sessions,
    required this.journeys,
    required this.onOpen,
  });

  final PlayerController controller;
  final ReplayItem replay;
  final Future<List<ReplayItem>> Function() sessions;
  final JourneyLoader journeys;

  /// Plays another session from a moment.
  final void Function(ReplayItem replay, int ms) onOpen;

  @override
  State<_JourneyTab> createState() => _JourneyTabState();
}

class _JourneyTabState extends State<_JourneyTab>
    with AutomaticKeepAliveClientMixin {
  var _period = JourneyPeriod.day;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final replay = widget.replay;
    return FutureBuilder<List<ReplayItem>>(
      future: widget.sessions(),
      builder: (context, snapshot) {
        final sessions = [
          replay,
          for (final other in snapshot.data ?? const <ReplayItem>[])
            if (other.id != replay.id) other,
        ];
        final now = DateTime.now();
        final theme = Theme.of(context);
        final dim = theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.outline,
        );
        return ListView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Active ${activeDays(sessions, now)} of 30 days',
                    style: theme.textTheme.titleSmall,
                  ),
                  SegmentedButton<JourneyPeriod>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: const [
                      ButtonSegment(
                        value: JourneyPeriod.day,
                        label: Text('Day'),
                      ),
                      ButtonSegment(
                        value: JourneyPeriod.week,
                        label: Text('Week'),
                      ),
                      ButtonSegment(
                        value: JourneyPeriod.month,
                        label: Text('Month'),
                      ),
                    ],
                    selected: {_period},
                    onSelectionChanged: (selected) =>
                        setState(() => _period = selected.first),
                  ),
                ],
              ),
            ),
            if (snapshot.connectionState == ConnectionState.waiting)
              const Padding(
                padding: EdgeInsets.all(16),
                child: LinearProgressIndicator(),
              ),
            if (snapshot.error case final error?)
              Padding(
                padding: const EdgeInsets.all(16),
                child: SelectableText(
                  'Could not load their other sessions: $error',
                ),
              ),
            for (final group in groupSessions(sessions, _period, now)) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text(group.title, style: dim),
              ),
              for (final session in group.sessions)
                _SessionJourney(
                  key: ValueKey(session.id),
                  session: session,
                  showDate: _period != JourneyPeriod.day,
                  current: session.id == replay.id ? widget.controller : null,
                  journeys: widget.journeys,
                  onOpen: widget.onOpen,
                ),
            ],
          ],
        );
      },
    );
  }
}

/// One session of a journey: open, its screens, and what happened on each.
class _SessionJourney extends StatelessWidget {
  const _SessionJourney({
    super.key,
    required this.session,
    required this.showDate,
    required this.current,
    required this.journeys,
    required this.onOpen,
  });

  final ReplayItem session;
  final bool showDate;

  /// Set for the session being played: its journey is the player's.
  final PlayerController? current;
  final JourneyLoader journeys;
  final void Function(ReplayItem replay, int ms) onOpen;

  @override
  Widget build(BuildContext context) {
    final current = this.current;
    final started = session.startedAt;
    final number = session.sessionNumber;
    return ExpansionTile(
      initiallyExpanded: current != null,
      dense: true,
      leading: Icon(
        current != null ? Icons.play_circle : Icons.play_circle_outline,
      ),
      title: Text(
        [
          if (started != null)
            showDate
                ? '${formatDate(started)} ${formatHour(started)}'
                : formatHour(started),
          'Session ${number == null ? '' : '#$number'}'.trim(),
        ].join(' · '),
      ),
      subtitle: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            [
              formatSpan(session.durationMs),
              if (current != null) 'playing',
            ].join(' · '),
          ),
          ProblemTags(session.problems),
        ],
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      children: [
        if (current != null)
          _Steps(current.journey, onTap: current.seek)
        else
          FutureBuilder<List<JourneyStep>>(
            future: journeys.of(session),
            builder: (context, snapshot) => Loaded(
              snapshot: snapshot,
              builder: (steps) =>
                  _Steps(steps, onTap: (ms) => onOpen(session, ms)),
            ),
          ),
      ],
    );
  }
}

/// Each screen as a card, with how long it was on, and what happened on it
/// under it. A line goes to its moment.
class _Steps extends StatelessWidget {
  const _Steps(this.steps, {required this.onTap});

  final List<JourneyStep> steps;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dim = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.outline,
    );
    if (steps.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(8),
        child: Text('No screens or events.'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        for (final step in steps) ...[
          Card.outlined(
            margin: EdgeInsets.zero,
            child: InkWell(
              onTap: () => onTap(step.ms),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  spacing: 8,
                  children: [
                    Icon(Icons.smartphone, size: 16, color: dim?.color),
                    Expanded(
                      child: Text(
                        step.screen ?? 'Before the first screen',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(formatSpan(step.durationMs), style: dim),
                  ],
                ),
              ),
            ),
          ),
          for (final mark in step.marks)
            InkWell(
              onTap: () => onTap(mark.ms),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
                child: Row(
                  spacing: 8,
                  children: [
                    SizedBox(
                      width: 52,
                      child: Text(
                        formatMoment(mark.ms),
                        style: dim?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    Icon(markIcon(mark), size: 14, color: markColor(mark.kind)),
                    Expanded(
                      child: Text(
                        mark.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// What is known of the user, the session, the app, the phone and its
/// network, with a search.
class _PropertiesTab extends StatefulWidget {
  const _PropertiesTab({required this.replay, required this.profile});

  final ReplayItem replay;
  final Future<ProfileItem?> Function() profile;

  @override
  State<_PropertiesTab> createState() => _PropertiesTabState();
}

class _PropertiesTabState extends State<_PropertiesTab>
    with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final dim = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.outline,
    );
    return FutureBuilder<ProfileItem?>(
      future: widget.profile(),
      builder: (context, snapshot) {
        final searching = _search.text.trim().isNotEmpty;
        final sections = searchProperties(
          sessionProperties(widget.replay, snapshot.data),
          _search.text,
        );
        final list = ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            if (searching && sections.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 24),
                child: Text('No property matches.'),
              ),
            for (final section in sections) ...[
              Padding(
                padding: const EdgeInsets.only(top: 20, bottom: 6),
                child: Text(section.title, style: theme.textTheme.titleSmall),
              ),
              if (section.values.isNotEmpty)
                KeyValues(section.values)
              else if (snapshot.connectionState == ConnectionState.waiting)
                const LinearProgressIndicator()
              else if (snapshot.error case final error?)
                SelectableText('Could not load them: $error')
              else
                Text(
                  'None. The app sets them with Adasa.onUserLogin and '
                  'Adasa.profileSet.',
                  style: dim,
                ),
            ],
          ],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                controller: _search,
                decoration: const InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search properties',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            Expanded(child: list),
          ],
        );
      },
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
