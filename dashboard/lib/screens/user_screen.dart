import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/replay_repository.dart';
import '../replay/timeline.dart';
import '../widgets/common.dart';
import 'player_screen.dart';

/// One user's recordings and latest events. Someone who never signed in is
/// known only by the anonymous ID of one install.
class UserScreen extends StatefulWidget {
  const UserScreen({super.key, required this.repository, required this.user});

  final ReplayRepository repository;
  final UserRef user;

  @override
  State<UserScreen> createState() => _UserScreenState();
}

class _UserScreenState extends State<UserScreen> {
  late final _replays = widget.repository.replays(
    widget.user.accountId,
    filter: replaysOf(widget.user),
  );
  late final _events = widget.repository.userEvents(widget.user);

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final heading = Theme.of(context).textTheme.titleMedium;
    return Scaffold(
      appBar: AppBar(title: Text(user.label)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: KeyValues({
              'user': user.identity ?? 'not signed in',
              if (user.identity == null) 'anonymous ID': user.anonId,
              'project': user.accountId,
            }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
            child: Text('Recordings', style: heading),
          ),
          FutureBuilder(
            future: _replays,
            builder: (context, snapshot) => Loaded(
              snapshot: snapshot,
              builder: (replays) => replays.isEmpty
                  ? const EmptyState('No recordings.')
                  : Column(
                      children: [
                        for (final replay in replays)
                          ReplayTile(
                            replay,
                            onTap: () => openPlayer(
                              context,
                              widget.repository,
                              replayId: replay.id,
                              replay: replay,
                            ),
                          ),
                      ],
                    ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
            child: Text('Latest events', style: heading),
          ),
          FutureBuilder(
            future: _events,
            builder: (context, snapshot) => Loaded(
              snapshot: snapshot,
              builder: (events) => events.isEmpty
                  ? const EmptyState('No events.')
                  : Column(
                      children: [
                        for (final event in events) _event(context, event),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _event(BuildContext context, EventItem event) {
    final replayId = event.replayId;
    return ListTile(
      dense: true,
      leading: Icon(event.type == 'login' ? Icons.login : Icons.bolt),
      title: Text(event.title),
      subtitle: Text(
        [formatTime(event.ts), ?propsSummary(event.props)].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: replayId == null
          ? null
          : IconButton(
              tooltip: 'Play this moment',
              onPressed: () => openPlayer(
                context,
                widget.repository,
                replayId: replayId,
                startMs: event.replayMs ?? 0,
              ),
              icon: const Icon(Icons.play_circle_outline),
            ),
    );
  }
}
