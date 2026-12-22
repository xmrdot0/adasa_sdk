import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/replay_repository.dart';
import '../widgets/common.dart';
import 'player_screen.dart';

enum _Filter { all, problems, user, screen }

/// The recordings of one app, newest first.
class ReplaysScreen extends StatefulWidget {
  const ReplaysScreen({
    super.key,
    required this.repository,
    required this.accountId,
  });

  final ReplayRepository repository;
  final String accountId;

  @override
  State<ReplaysScreen> createState() => _ReplaysScreenState();
}

class _ReplaysScreenState extends State<ReplaysScreen> {
  static const _page = 50;

  var _filter = _Filter.all;
  var _problem = Problem.error;
  final _text = TextEditingController();
  var _limit = _page;
  late Future<List<ReplayItem>> _replays = _load();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  ReplayFilter get _query {
    final text = _text.text.trim();
    return switch (_filter) {
      _Filter.all => const AllReplays(),
      _Filter.problems => replaysWith(_problem),
      _Filter.user when text.isNotEmpty => ReplaysOfUser(text),
      _Filter.screen when text.isNotEmpty => ReplaysWithScreen(text),
      _ => const AllReplays(),
    };
  }

  Future<List<ReplayItem>> _load() => widget.repository.replays(
    widget.accountId,
    filter: _query,
    limit: _limit,
  );

  void _reload({bool more = false}) => setState(() {
    _limit = more ? _limit + _page : _page;
    _replays = _load();
  });

  @override
  Widget build(BuildContext context) {
    final typed = _filter == _Filter.user || _filter == _Filter.screen;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<_Filter>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: _Filter.all, label: Text('All')),
                  ButtonSegment(
                    value: _Filter.problems,
                    label: Text('Problems'),
                  ),
                  ButtonSegment(value: _Filter.user, label: Text('User')),
                  ButtonSegment(value: _Filter.screen, label: Text('Screen')),
                ],
                selected: {_filter},
                onSelectionChanged: (selected) {
                  _filter = selected.first;
                  _text.clear();
                  _reload();
                },
              ),
              if (_filter == _Filter.problems)
                DropdownButton<Problem>(
                  value: _problem,
                  items: [
                    for (final problem in Problem.values)
                      DropdownMenuItem(
                        value: problem,
                        child: Tooltip(
                          message: problem.meaning,
                          child: Row(
                            spacing: 8,
                            children: [
                              Icon(problemIcon(problem), size: 18),
                              Text(problem.label),
                            ],
                          ),
                        ),
                      ),
                  ],
                  onChanged: (problem) {
                    if (problem == null) return;
                    _problem = problem;
                    _reload();
                  },
                ),
              if (typed)
                SizedBox(
                  width: 280,
                  child: TextField(
                    controller: _text,
                    autofocus: true,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: _filter == _Filter.user
                          ? 'User ID, exactly as the app sent it'
                          : 'Screen name, exactly',
                      suffixIcon: IconButton(
                        tooltip: 'Search',
                        onPressed: _reload,
                        icon: const Icon(Icons.search),
                      ),
                    ),
                    onSubmitted: (_) => _reload(),
                  ),
                ),
              IconButton(
                tooltip: 'Reload',
                onPressed: _reload,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<ReplayItem>>(
            future: _replays,
            builder: (context, snapshot) => Loaded(
              snapshot: snapshot,
              builder: (replays) {
                if (replays.isEmpty) {
                  return EmptyState(
                    _query is AllReplays
                        ? 'No recordings yet. A phone sends the first part of '
                              'a recording about 30 seconds into a session, '
                              'or when the app goes to the background.'
                        : 'No recordings match.',
                  );
                }
                final more = replays.length >= _limit;
                return ReplayList(
                  replays: replays,
                  onOpen: (replay) => openPlayer(
                    context,
                    widget.repository,
                    replayId: replay.id,
                    replay: replay,
                  ),
                  footer: more
                      ? Center(
                          child: TextButton(
                            onPressed: () => _reload(more: true),
                            child: const Text('Load more'),
                          ),
                        )
                      : null,
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
