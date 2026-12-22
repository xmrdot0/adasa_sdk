/// What the dashboard shows. Anyone holding an app's API key can write data,
/// so nothing here assumes a field exists or has the right type.
library;

import 'countries.dart';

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

/// What can go wrong in a recording, most serious first. The SDK tags a
/// recording with [tag] (`hasError` for errors, `friction` for the rest), and
/// sends an [event] at the moment it happened.
enum Problem {
  error(null, 'Error', 'Error', 'An error the app did not catch, or reported.'),
  uiFreeze(
    'ui_freeze',
    'UI Freeze',
    'UI freeze',
    'The app stopped answering for 0.7 seconds or more.',
  ),
  rageTap(
    'rage_tap',
    'Rage Tap',
    'Rage tap',
    '3 taps or more within a second, in one place.',
  ),
  rageQuit(
    'rage_quit',
    'Rage Quit',
    'Rage quit',
    'The app was left within 10 seconds of an error, a UI freeze or a rage '
        'tap.',
  ),
  deadTap(
    'dead_tap',
    'Dead Tap',
    'Dead tap',
    'A tap after which nothing on the screen changed for a second.',
  );

  const Problem(this.tag, this.event, this.label, this.meaning);

  /// What the SDK writes in `friction`. Null for errors.
  final String? tag;

  /// The name of the SDK's event (lib/src/core/validation.dart).
  final String event;
  final String label;

  /// What makes one, in a sentence.
  final String meaning;

  /// Null for anything but one of the SDK's problem events.
  static Problem? ofEvent(String? name) {
    for (final problem in values) {
      if (problem.event == name) return problem;
    }
    return null;
  }
}

/// One recording: `replays/{id}`, rewritten by every segment the phone sends.
class ReplayItem {
  const ReplayItem({
    required this.id,
    required this.accountId,
    required this.anonId,
    this.identity,
    this.sessionNumber,
    this.startedAt,
    this.durationMs = 0,
    this.platform,
    this.osVersion,
    this.model,
    this.brand,
    this.language,
    this.appVersion,
    this.appBuild,
    this.buildMode,
    this.store,
    this.network,
    this.carrier,
    this.country,
    this.timeZone,
    this.sdkVersion,
    this.screens = const [],
    this.hasError = false,
    this.friction = const [],
    this.expireAt,
  });

  factory ReplayItem.fromMap(String id, Map<String, dynamic> data) =>
      ReplayItem(
        id: id,
        accountId: asText(data['accountId']) ?? '',
        anonId: asText(data['anonId']) ?? '',
        identity: asText(data['identity']),
        sessionNumber: asInt(data['sessionNumber']),
        startedAt: asDate(data['startedAt']),
        durationMs: asInt(data['durationMs']) ?? 0,
        platform: asText(data['platform']),
        osVersion: asText(data['osVersion']),
        model: asText(data['model']),
        brand: asText(data['brand']),
        language: asText(data['language']),
        appVersion: asText(data['appVersion']),
        appBuild: asText(data['appBuild']),
        buildMode: asText(data['buildMode']),
        store: asText(data['store']),
        network: asText(data['network']),
        carrier: asText(data['carrier']),
        country: asText(data['country']),
        timeZone: asText(data['timeZone']),
        sdkVersion: asText(asMap(data['sdk'])['v']),
        screens: asTexts(data['screens']),
        hasError: data['hasError'] == true,
        friction: asTexts(data['friction']),
        expireAt: asDate(data['expireAt']),
      );

  final String id;
  final String accountId;
  final String anonId;

  /// Set once the user signed in during the recording.
  final String? identity;

  /// 1 for the first visit on the phone's install of the app, 2 for the
  /// next... Null from phones that do not say.
  final int? sessionNumber;

  /// On the phone's clock. Every time in the recording counts from here.
  final DateTime? startedAt;
  final int durationMs;
  final String? platform;
  final String? osVersion;
  final String? model;
  final String? brand;

  /// The phone's language, such as `ar-EG`.
  final String? language;
  final String? appVersion;
  final String? appBuild;

  /// `debug`, `profile` or `release`.
  final String? buildMode;

  /// Where the app was installed from: a store's Android package name, or
  /// `testflight` or `app_store`.
  final String? store;

  /// `wifi`, `cellular`, `ethernet`, `vpn`, `other`, or `none` when offline.
  final String? network;

  /// The mobile network. Android phones only say.
  final String? carrier;

  /// From the mobile network, on Android. See [countryCode].
  final String? country;

  /// IANA, such as `Africa/Cairo`.
  final String? timeZone;
  final String? sdkVersion;

  /// Every screen shown, in no particular order.
  final List<String> screens;
  final bool hasError;

  /// The problems the SDK tagged it with, as it wrote them.
  final List<String> friction;

  /// When the recording is deleted. What is written about it goes too.
  final DateTime? expireAt;

  UserRef get user =>
      UserRef(accountId: accountId, identity: identity, anonId: anonId);

  /// Its problems, most serious first. Tags a later SDK may add are left
  /// out.
  List<Problem> get problems {
    final tags = friction.toSet();
    return [
      for (final problem in Problem.values)
        if (problem == Problem.error ? hasError : tags.contains(problem.tag))
          problem,
    ];
  }

  /// Where the phone was: its mobile network's country, or else its time
  /// zone's. Null when neither says.
  String? get countryCode => switch (country) {
    final code? when countryName(code) != null => code,
    _ => countryOfTimeZone(timeZone),
  };

  /// Says where [countryCode] comes from.
  bool get countryFromTimeZone => countryCode != null && countryCode != country;

  /// "1.0.0 (183)".
  String? get appVersionLabel => switch ((appVersion, appBuild)) {
    (final v?, final b?) => '$v ($b)',
    (final v?, null) => v,
    (null, final b?) => 'build $b',
    _ => null,
  };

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
    this.gestures,
  });

  /// Null when [data] is not a segment.
  static SegmentItem? fromMap(Map<String, dynamic> data) {
    final seq = asInt(data['seq']);
    if (seq == null || seq < 0) return null;
    final gestures = data['gestures'];
    return SegmentItem(
      seq: seq,
      path: asText(data['path']),
      chunks: asInt(data['chunks']) ?? 0,
      startTs: asDate(data['startTs']),
      endTs: asDate(data['endTs']),
      gestures: gestures is List
          ? [
              for (final gesture in gestures)
                if (gesture is Map) ?GestureItem.fromMap(asMap(gesture)),
            ]
          : null,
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

  /// What the fingers did, as the phone named it. Null from phones that do
  /// not name gestures: the dashboard then finds rage taps in the touches.
  final List<GestureItem>? gestures;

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

/// One gesture of a segment, as the phone named it.
class GestureItem {
  const GestureItem({
    required this.t,
    required this.kind,
    this.x,
    this.y,
    this.ms = 0,
  });

  /// Null when [data] is not a gesture.
  static GestureItem? fromMap(Map<String, dynamic> data) {
    final t = asInt(data['t']);
    final kind = asText(data['k']);
    if (t == null || t < 0 || kind == null) return null;
    return GestureItem(
      t: t,
      kind: kind,
      x: asDouble(data['x']),
      y: asDouble(data['y']),
      ms: asInt(data['ms']) ?? 0,
    );
  }

  /// Milliseconds into the recording.
  final int t;

  /// `tap`, `double_tap`, `long_press`, `swipe_left`, `swipe_right`,
  /// `swipe_up`, `swipe_down`, `trail` or `pinch`.
  final String kind;

  /// Where it began, in logical pixels of the phone's screen.
  final double? x;
  final double? y;

  /// How long it lasted.
  final int ms;
}

/// What the app keeps about a user: `profiles/{profileId}`.
class ProfileItem {
  const ProfileItem({this.properties = const {}, this.lastSeen});

  factory ProfileItem.fromMap(Map<String, dynamic> data) => ProfileItem(
    properties: asMap(data['properties']),
    lastSeen: asDate(data['lastSeen']),
  );

  /// As the app set them, with `Adasa.onUserLogin` or `profileSet`.
  final Map<String, dynamic> properties;
  final DateTime? lastSeen;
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

  /// The problem this event reports, if the SDK sent it for one.
  Problem? get problem => type == 'event' ? Problem.ofEvent(name) : null;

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

/// Recordings the SDK tagged with [tag], such as `rage_tap`.
class ReplaysWithFriction extends ReplayFilter {
  const ReplaysWithFriction(this.tag);
  final String tag;
}

/// The filter that lists recordings with [problem].
ReplayFilter replaysWith(Problem problem) => switch (problem.tag) {
  final tag? => ReplaysWithFriction(tag),
  null => const ReplaysWithErrors(),
};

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
