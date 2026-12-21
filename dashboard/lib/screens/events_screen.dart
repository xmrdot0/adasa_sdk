import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/replay_repository.dart';
import '../widgets/common.dart';
import 'player_screen.dart';
import 'user_screen.dart';

const _pageSize = 100;

/// One app's events as they arrive, newest first, as in Nabd.
class EventsScreen extends StatefulWidget {
  const EventsScreen({
    super.key,
    required this.repository,
    required this.accountId,
  });

  final ReplayRepository repository;
  final String accountId;

  @override
  State<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends State<EventsScreen> {
  String? _name;
  int _limit = _pageSize;
  late Stream<List<EventItem>> _events = _watch();

  Stream<List<EventItem>> _watch() => widget.repository.watchEvents(
    widget.accountId,
    name: _name,
    limit: _limit,
  );

  void _openUser(UserRef user) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UserScreen(repository: widget.repository, user: user),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.filter_alt),
              labelText: 'Exact event name, then Enter',
              helperText: 'Such as Screen Viewed, Error or Charged',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (value) => setState(() {
              _name = value.trim().isEmpty ? null : value.trim();
              _limit = _pageSize;
              _events = _watch();
            }),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<EventItem>>(
            stream: _events,
            builder: (context, snapshot) {
              // Keep the list while more rows load.
              if (!snapshot.hasData || snapshot.hasError) {
                return Loaded<List<EventItem>>(
                  snapshot: snapshot,
                  builder: (_) => const SizedBox(),
                );
              }
              final events = snapshot.data!;
              if (events.isEmpty) return const EmptyState('No events found.');
              final hasMore = events.length >= _limit;
              return ListView.builder(
                itemCount: events.length + (hasMore ? 1 : 0),
                itemBuilder: (context, i) {
                  if (i == events.length) {
                    return TextButton(
                      onPressed: () => setState(() {
                        _limit += _pageSize;
                        _events = _watch();
                      }),
                      child: const Text('Load more'),
                    );
                  }
                  final event = events[i];
                  final replayId = event.replayId;
                  final user = event.user;
                  return EventTile(
                    event,
                    onPlay: replayId == null
                        ? null
                        : () => openPlayer(
                            context,
                            widget.repository,
                            replayId: replayId,
                            startMs: event.replayMs ?? 0,
                          ),
                    onOpenUser: user == null ? null : () => _openUser(user),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
