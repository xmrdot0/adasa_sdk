import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/replay_repository.dart';
import '../widgets/common.dart';
import 'player_screen.dart';

enum _Filter { all, errors, user, screen }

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
      _Filter.errors => const ReplaysWithErrors(),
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
                    value: _Filter.errors,
                    label: Text('With errors'),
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
                return ListView.builder(
                  itemCount: replays.length + (more ? 1 : 0),
                  itemBuilder: (context, i) {
                    if (i == replays.length) {
                      return Center(
                        child: TextButton(
                          onPressed: () => _reload(more: true),
                          child: const Text('Load more'),
                        ),
                      );
                    }
                    final replay = replays[i];
                    return ReplayTile(
                      replay,
                      onTap: () => openPlayer(
                        context,
                        widget.repository,
                        replayId: replay.id,
                        replay: replay,
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
