/// What the dashboard shows. Anyone holding an app's API key can write data,
/// so nothing here assumes a field exists or has the right type.
library;

class Project {
  const Project({required this.id, required this.name});

  /// The `accountId` the app passes to `Adasa.init`.
  final String id;
  final String name;
}

/// Who may see what. The security rules enforce it, not the dashboard.
class Access {
  /// Every app.
  const Access.owner() : accounts = null;

  /// Only these apps.
  const Access.company(List<String> this.accounts);

  /// Null for the owner.
  final List<String>? accounts;

  bool get isOwner => accounts == null;
}

/// Reads an `admins` record. Null means this account is not an admin.
Access? accessFrom(Map<String, dynamic>? record) {
  if (record == null) return null;
  if (record['owner'] == true) return const Access.owner();
  final accounts = record['accounts'];
  return Access.company([
    if (accounts is List)
      for (final id in accounts)
        if (id is String && id.isNotEmpty) id,
  ]);
}

/// Named projects, plus account IDs seen in the data that have no name yet.
List<Project> mergeProjects(
  Map<String, String?> named,
  Iterable<String?> seenIds,
) {
  final names = {
    for (final MapEntry(:key, :value) in named.entries) key: value ?? key,
  };
  for (final id in seenIds) {
    if (id != null && id.isNotEmpty) names.putIfAbsent(id, () => id);
  }
  return [
    for (final MapEntry(:key, :value) in names.entries)
      Project(id: key, name: value),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

/// One recording: `replays/{id}`, rewritten by every segment the phone sends.
class ReplayItem {
  const ReplayItem({
    required this.id,
    required this.accountId,
    required this.anonId,
    this.identity,
    this.startedAt,
    this.durationMs = 0,
    this.platform,
    this.osVersion,
    this.model,
    this.appVersion,
    this.screens = const [],
    this.hasError = false,
    this.expireAt,
  });

  factory ReplayItem.fromMap(String id, Map<String, dynamic> data) =>
      ReplayItem(
        id: id,
        accountId: asText(data['accountId']) ?? '',
        anonId: asText(data['anonId']) ?? '',
        identity: asText(data['identity']),
        startedAt: asDate(data['startedAt']),
        durationMs: asInt(data['durationMs']) ?? 0,
        platform: asText(data['platform']),
        osVersion: asText(data['osVersion']),
        model: asText(data['model']),
        appVersion: asText(data['appVersion']),
        screens: asTexts(data['screens']),
        hasError: data['hasError'] == true,
        expireAt: asDate(data['expireAt']),
      );

  final String id;
  final String accountId;
  final String anonId;

  /// Set once the user signed in during the recording.
  final String? identity;

  /// On the phone's clock. Every time in the recording counts from here.
  final DateTime? startedAt;
  final int durationMs;
  final String? platform;
  final String? osVersion;
  final String? model;
  final String? appVersion;

  /// Every screen shown, in no particular order.
  final List<String> screens;
  final bool hasError;

  /// When the recording is deleted. What is written about it goes too.
  final DateTime? expireAt;

  UserRef get user =>
      UserRef(accountId: accountId, identity: identity, anonId: anonId);

  /// "Pixel 9 · android 15".
  String get deviceLabel {
    final os = platform == null
        ? null
        : osVersion == null
        ? platform
        : '$platform $osVersion';
    final parts = [?model, ?os];
    return parts.isEmpty ? '?' : parts.join(' · ');
  }
}

/// Where one piece of a recording is: `replays/{id}/segments/{seq}`.
class SegmentItem {
  const SegmentItem({
    required this.seq,
    this.path,
    this.chunks = 0,
    this.startTs,
    this.endTs,
  });

  /// Null when [data] is not a segment.
  static SegmentItem? fromMap(Map<String, dynamic> data) {
    final seq = asInt(data['seq']);
    if (seq == null || seq < 0) return null;
    return SegmentItem(
      seq: seq,
      path: asText(data['path']),
      chunks: asInt(data['chunks']) ?? 0,
      startTs: asDate(data['startTs']),
      endTs: asDate(data['endTs']),
    );
  }

  /// 0, 1, 2... in the order they were recorded.
  final int seq;

  /// The file in Cloud Storage. Null when it is kept in Firestore, in
  /// [chunks] pieces.
  final String? path;
  final int chunks;
  final DateTime? startTs;
  final DateTime? endTs;

  /// Milliseconds into [replay] when this segment begins and ends.
  ({int start, int end})? spanIn(ReplayItem replay) {
    final origin = replay.startedAt;
    final start = startTs;
    final end = endTs;
    if (origin == null || start == null || end == null) return null;
    return (
      start: start.difference(origin).inMilliseconds,
      end: end.difference(origin).inMilliseconds,
    );
  }
}

/// Something the SDK sent: an event, a screen, an error, a sign-in.
class EventItem {
  const EventItem({
    required this.id,
    required this.type,
    this.name,
    this.ts,
    this.replayId,
    this.replayMs,
    this.props = const {},
    this.accountId,
    this.anonId,
    this.identity,
    this.device = const {},
    this.app = const {},
  });

  factory EventItem.fromMap(String id, Map<String, dynamic> data) => EventItem(
    id: id,
    type: asText(data['type']) ?? 'event',
    name: asText(data['name']),
    ts: asDate(data['ts']),
    replayId: asText(data['replayId']),
    replayMs: asInt(data['replayMs']),
    props: asMap(data['props']),
    accountId: asText(data['accountId']),
    anonId: asText(data['anonId']),
    identity: asText(data['identity']),
    device: asMap(data['device']),
    app: asMap(data['app']),
  );

  final String id;

  /// `event` or `login`.
  final String type;
  final String? name;
  final DateTime? ts;

  /// The recording that was running, and how far into it.
  final String? replayId;
  final int? replayMs;
  final Map<String, dynamic> props;

  /// Who sent it: the app, the install, and the user once signed in.
  final String? accountId;
  final String? anonId;
  final String? identity;

  /// The phone (os, osv, model, brand...) and the app (v, build).
  final Map<String, dynamic> device;
  final Map<String, dynamic> app;

  String get title => type == 'login' ? 'Signed in' : name ?? '?';

  /// Null when the event does not say who sent it.
  UserRef? get user => switch ((accountId, anonId)) {
    (final accountId?, final anonId?) => UserRef(
      accountId: accountId,
      anonId: anonId,
      identity: identity,
    ),
    _ => null,
  };

  /// "Pixel 9 · android 15 · app 1.0.0".
  String get deviceLabel {
    final model = asText(device['model']);
    final os = asText(device['os']);
    final osv = asText(device['osv']);
    final version = asText(app['v']);
    final parts = [
      ?model,
      if (os != null) osv == null ? os : '$os $osv',
      if (version != null) 'app $version',
    ];
    return parts.isEmpty ? '?' : parts.join(' · ');
  }
}

/// What an AI model wrote about one recording: `summaries/{replayId}`.
class SummaryItem {
  const SummaryItem({
    required this.text,
    required this.model,
    required this.language,
    this.createdAt,
  });

  /// Null when [data] holds no summary.
  static SummaryItem? fromMap(Map<String, dynamic> data) {
    final text = asText(data['text']);
    if (text == null || text.trim().isEmpty) return null;
    return SummaryItem(
      text: text,
      model: asText(data['model']) ?? '?',
      language: asText(data['language']) ?? '?',
      createdAt: asDate(data['createdAt']),
    );
  }

  final String text;

  /// The model's ID, such as `claude-haiku-5-5`.
  final String model;

  /// `ar` or `en`.
  final String language;
  final DateTime? createdAt;
}

/// The person a user page is about: signed in, or only known by the
/// anonymous ID of one install.
class UserRef {
  const UserRef({required this.accountId, required this.anonId, this.identity});

  final String accountId;
  final String anonId;
  final String? identity;

  /// The profile the SDK files their events under.
  String get profileId => switch (identity) {
    final identity? => 'u_$accountId:${Uri.encodeComponent(identity)}',
    null => anonId,
  };

  String get label => identity ?? 'Anonymous ($anonId)';
}

/// Narrows the list of recordings. One at a time: each has its own index in
/// `firebase/firestore.indexes.json`.
sealed class ReplayFilter {
  const ReplayFilter();
}

class AllReplays extends ReplayFilter {
  const AllReplays();
}

class ReplaysWithErrors extends ReplayFilter {
  const ReplaysWithErrors();
}

/// A signed-in user, by the identity the app gave `Adasa.onUserLogin`.
class ReplaysOfUser extends ReplayFilter {
  const ReplaysOfUser(this.identity);
  final String identity;
}

/// One install whose user never signed in.
class ReplaysOfAnon extends ReplayFilter {
  const ReplaysOfAnon(this.anonId);
  final String anonId;
}

/// Recordings that showed this screen.
class ReplaysWithScreen extends ReplayFilter {
  const ReplaysWithScreen(this.screen);
  final String screen;
}

/// The filter that lists [user]'s recordings.
ReplayFilter replaysOf(UserRef user) => switch (user.identity) {
  final identity? => ReplaysOfUser(identity),
  null => ReplaysOfAnon(user.anonId),
};

String? asText(Object? value) => value is String ? value : null;

int? asInt(Object? value) => switch (value) {
  int v => v,
  double v when v.isFinite && v == v.roundToDouble() => v.toInt(),
  _ => null,
};

double? asDouble(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;

DateTime? asDate(Object? value) => value is DateTime ? value.toLocal() : null;

Map<String, dynamic> asMap(Object? value) =>
    value is Map ? value.map((k, v) => MapEntry('$k', v)) : const {};

List<String> asTexts(Object? value) => [
  if (value is List)
    for (final item in value)
      if (item is String) item,
];
