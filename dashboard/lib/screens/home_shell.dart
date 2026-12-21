import 'package:flutter/material.dart';

import '../ai/ai_settings.dart';
import '../data/models.dart';
import '../data/replay_repository.dart';
import '../replay/timeline.dart';
import '../widgets/common.dart';
import 'ai_settings_dialog.dart';
import 'events_screen.dart';
import 'player_screen.dart';
import 'replays_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.repository,
    required this.access,
    required this.onSignOut,
    this.link,
  });

  final ReplayRepository repository;
  final Access access;
  final VoidCallback onSignOut;

  /// Opened at once, over the list.
  final ReplayLink? link;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  /// Recordings or Events.
  int _index = 0;
  String? _accountId;
  late Future<List<Project>> _projects = _loadProjects();

  Future<List<Project>> _loadProjects() =>
      widget.repository.projects(widget.access);

  @override
  void initState() {
    super.initState();
    if (widget.link case final link?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        openPlayer(
          context,
          widget.repository,
          replayId: link.replayId,
          startMs: link.ms,
        );
      });
    }
  }

  void _signOut() {
    // The next person at this browser does not get the key.
    AiScope.maybeOf(context)?.settings.forgetKey();
    widget.onSignOut();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Adasa'),
        actions: [
          if (AiScope.maybeOf(context) != null)
            IconButton(
              tooltip: 'AI summaries',
              onPressed: () => showAiSettings(context),
              icon: const Icon(Icons.auto_awesome_outlined),
            ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: _signOut,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            labelType: NavigationRailLabelType.all,
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.play_circle_outline),
                label: Text('Recordings'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.bolt),
                label: Text('Events'),
              ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: FutureBuilder<List<Project>>(
              future: _projects,
              builder: (context, snapshot) => Loaded(
                snapshot: snapshot,
                builder: (projects) {
                  if (projects.isEmpty) {
                    return const EmptyState(
                      'No recordings yet. A phone sends the first part of a '
                      'recording about 30 seconds into a session, or when '
                      'the app goes to the background.',
                    );
                  }
                  final accountId =
                      projects.any((project) => project.id == _accountId)
                      ? _accountId!
                      : projects.first.id;
                  return Column(
                    children: [
                      _ProjectPicker(
                        projects: projects,
                        selected: accountId,
                        onSelected: (id) => setState(() => _accountId = id),
                        onRefresh: () => setState(() {
                          _projects = _loadProjects();
                        }),
                      ),
                      Expanded(
                        // A new key restarts the page's queries.
                        child: KeyedSubtree(
                          key: ValueKey((_index, accountId)),
                          child: switch (_index) {
                            0 => ReplaysScreen(
                              repository: widget.repository,
                              accountId: accountId,
                            ),
                            _ => EventsScreen(
                              repository: widget.repository,
                              accountId: accountId,
                            ),
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProjectPicker extends StatelessWidget {
  const _ProjectPicker({
    required this.projects,
    required this.selected,
    required this.onSelected,
    required this.onRefresh,
  });

  final List<Project> projects;
  final String selected;
  final ValueChanged<String> onSelected;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        children: [
          DropdownMenu<String>(
            // The menu only reads the selected one's name when it is created.
            key: ValueKey(projects.map((p) => p.id).join('\n')),
            width: 300,
            label: const Text('Project'),
            initialSelection: selected,
            requestFocusOnTap: true,
            enableFilter: true,
            onSelected: (id) {
              if (id != null) onSelected(id);
            },
            dropdownMenuEntries: [
              for (final project in projects)
                DropdownMenuEntry(value: project.id, label: project.name),
            ],
          ),
          IconButton(
            tooltip: 'Reload projects',
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
    );
  }
}
