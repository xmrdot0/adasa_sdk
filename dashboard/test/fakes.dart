import 'dart:async';
import 'dart:typed_data';

import 'package:adasa_dashboard/ai/summarizer.dart';
import 'package:adasa_dashboard/data/auth.dart';
import 'package:adasa_dashboard/data/models.dart';
import 'package:adasa_dashboard/data/replay_repository.dart';

import 'fixtures/sdk_segment.dart';

const fixtureReplayId = 'r-0123456789abcdef0123456789abcdef';
final fixtureStart = DateTime.fromMillisecondsSinceEpoch(1766300000000);

class FakeAuth implements AdminAuth {
  FakeAuth([String? uid]) : _uid = uid;

  String? _uid;
  final _changes = StreamController<String?>.broadcast();

  @override
  Stream<String?> get userId async* {
    yield _uid;
    yield* _changes.stream;
  }

  @override
  Future<void> signIn(String email, String password) async {
    if (password != 'right') throw const AuthFailure('Wrong password.');
    _changes.add(_uid = 'uid-1');
  }

  @override
  Future<void> createAccount(String email, String password) =>
      signIn(email, password);

  @override
  Future<void> signOut() async => _changes.add(_uid = null);
}

/// One app, `acc-1`, with the recording in [sdkSegment].
class FakeRepository implements ReplayRepository {
  FakeRepository({
    this.admin = true,
    this.summariesOn = false,
    this.gestures,
    this.moreEvents = const [],
  });

  final bool admin;

  /// What the phone named in the segment. Null, as from an SDK that did not.
  final List<GestureItem>? gestures;

  /// Sent with [events] during the recording.
  final List<EventItem> moreEvents;

  /// How many segment files were downloaded.
  var filesRead = 0;
  final filters = <ReplayFilter>[];
  final askedUsers = <String>[];

  /// The event names the Events page asked for: null for all.
  final watchedNames = <String?>[];

  /// Whether `acc-1`'s owner agreed to AI summaries.
  bool summariesOn;

  /// The summary of the recording, once saved.
  SummaryItem? saved;
  Object? saveError;

  static final item = ReplayItem(
    id: fixtureReplayId,
    accountId: 'acc-1',
    anonId: _anonId,
    identity: 'user-1',
    sessionNumber: 3,
    startedAt: fixtureStart,
    durationMs: 3000,
    platform: 'android',
    osVersion: '15',
    model: 'Pixel 9',
    brand: 'Google',
    language: 'ar-EG',
    appVersion: '1.0.0',
    appBuild: '7',
    buildMode: 'release',
    store: 'com.android.vending',
    network: 'wifi',
    timeZone: 'Africa/Cairo',
    sdkVersion: '0.2.0',
    screens: const ['/home'],
    hasError: true,
    friction: const ['ui_freeze'],
  );

  static const profileItem = ProfileItem(
    properties: {'Plan': 'Gold', 'Total Orders': 0, 'Is Logged In': true},
  );

  static const _anonId = 'a-0123456789abcdef0123456789abcdef';
  static const _device = {'os': 'android', 'osv': '15', 'model': 'Pixel 9'};

  static const events = [
    EventItem(
      id: 'e1',
      type: 'event',
      name: 'Screen Viewed',
      replayId: fixtureReplayId,
      replayMs: 100,
      props: {'Screen Name': '/home'},
      accountId: 'acc-1',
      anonId: _anonId,
      identity: 'user-1',
      device: _device,
    ),
    EventItem(
      id: 'e2',
      type: 'event',
      name: 'Error',
      replayId: fixtureReplayId,
      replayMs: 2000,
      props: {'type': 'StateError', 'message': 'Bad state: no cart'},
      accountId: 'acc-1',
      anonId: _anonId,
      identity: 'user-1',
      device: _device,
    ),
    EventItem(
      id: 'e3',
      type: 'event',
      name: 'Added To Cart',
      replayId: fixtureReplayId,
      replayMs: 2500,
      props: {'Item': 'Tea'},
      accountId: 'acc-1',
      anonId: _anonId,
      identity: 'user-1',
      device: _device,
    ),
  ];

  @override
  Future<Access?> access(String uid) async =>
      admin ? const Access.owner() : null;

  @override
  Future<List<Project>> projects(Access access) async => const [
    Project(id: 'acc-1', name: 'Shop app'),
    Project(id: 'acc-2', name: 'Food app'),
  ];

  @override
  Future<List<ReplayItem>> replays(
    String accountId, {
    ReplayFilter filter = const AllReplays(),
    int limit = 50,
  }) async {
    filters.add(filter);
    if (accountId != item.accountId) return const [];
    final matches = switch (filter) {
      AllReplays() || ReplaysWithErrors() => true,
      ReplaysWithFriction(:final tag) => item.friction.contains(tag),
      ReplaysOfUser(:final identity) => identity == item.identity,
      ReplaysOfAnon(:final anonId) => anonId == item.anonId,
      ReplaysWithScreen(:final screen) => item.screens.contains(screen),
    };
    return matches ? [item] : const [];
  }

  @override
  Future<ReplayItem?> replay(String id) async =>
      id == fixtureReplayId ? item : null;

  @override
  Future<List<SegmentItem>> segments(ReplayItem replay) async => [
    SegmentItem(
      seq: 0,
      chunks: 1,
      startTs: fixtureStart,
      endTs: fixtureStart.add(const Duration(seconds: 3)),
      gestures: gestures,
    ),
  ];

  @override
  Future<Uint8List> segmentFile(ReplayItem replay, SegmentItem segment) async {
    filesRead++;
    return sdkSegment;
  }

  @override
  Future<List<EventItem>> replayEvents(ReplayItem replay) async => [
    ...events,
    ...moreEvents,
  ];

  @override
  Future<List<EventItem>> userEvents(UserRef user, {int limit = 100}) async {
    askedUsers.add(user.profileId);
    return events.reversed.toList();
  }

  @override
  Future<ProfileItem?> profile(UserRef user) async =>
      user.profileId == item.user.profileId ? profileItem : null;

  @override
  Stream<List<EventItem>> watchEvents(
    String accountId, {
    String? name,
    int limit = 100,
  }) {
    watchedNames.add(name);
    return Stream.value([
      if (accountId == item.accountId)
        for (final event in events.reversed)
          if (name == null || event.name == name) event,
    ]);
  }

  @override
  Future<bool> summariesAllowed(String accountId) async =>
      summariesOn && accountId == item.accountId;

  @override
  Future<SummaryItem?> summary(ReplayItem replay) async => saved;

  @override
  Future<void> saveSummary(ReplayItem replay, SummaryItem summary) async {
    if (saveError case final error?) throw error;
    saved = summary;
  }
}

/// Answers with [text], and keeps what it was sent.
class FakeSummarizer implements Summarizer {
  FakeSummarizer({this.text = 'They added tea, then hit an error at 0:02.'});

  final String text;
  final timelines = <String>[];
  final languages = <SummaryLanguage>[];
  Object? failure;

  @override
  String get model => 'fake-model';

  @override
  Future<String> summarize(
    String timeline, {
    required SummaryLanguage language,
  }) async {
    timelines.add(timeline);
    languages.add(language);
    if (failure case final failure?) throw failure;
    return text;
  }
}

/// [model] behind a key each admin gives, as Claude is. [keys] gets every key
/// it is called with.
OwnKeyModel ownKeyModel(FakeSummarizer model, {List<String>? keys}) =>
    OwnKeyModel(
      (key) {
        keys?.add(key);
        return model;
      },
      name: 'Claude',
      company: 'Anthropic',
      keyHint: 'sk-ant-…',
      terms: 'Billed to your key.',
    );

/// [model] run by the backend for everyone, as Gemini is: no key.
BackendModel backendModel(FakeSummarizer model) => BackendModel(
  model,
  name: 'Gemini',
  company: 'Google',
  terms: 'Free tier: test recordings only.',
);
