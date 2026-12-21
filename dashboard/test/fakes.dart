import 'dart:async';
import 'dart:typed_data';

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
  FakeRepository({this.admin = true});

  final bool admin;
  final filters = <ReplayFilter>[];
  final askedUsers = <String>[];

  static final item = ReplayItem(
    id: fixtureReplayId,
    accountId: 'acc-1',
    anonId: 'a-0123456789abcdef0123456789abcdef',
    identity: 'user-1',
    startedAt: fixtureStart,
    durationMs: 3000,
    platform: 'android',
    osVersion: '15',
    model: 'Pixel 9',
    appVersion: '1.0.0',
    screens: const ['/home'],
    hasError: true,
  );

  static const events = [
    EventItem(
      id: 'e1',
      type: 'event',
      name: 'Screen Viewed',
      replayId: fixtureReplayId,
      replayMs: 100,
      props: {'Screen Name': '/home'},
    ),
    EventItem(
      id: 'e2',
      type: 'event',
      name: 'Error',
      replayId: fixtureReplayId,
      replayMs: 2000,
      props: {'type': 'StateError', 'message': 'Bad state: no cart'},
    ),
    EventItem(
      id: 'e3',
      type: 'event',
      name: 'Added To Cart',
      replayId: fixtureReplayId,
      replayMs: 2500,
      props: {'Item': 'Tea'},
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
    ),
  ];

  @override
  Future<Uint8List> segmentFile(ReplayItem replay, SegmentItem segment) async =>
      sdkSegment;

  @override
  Future<List<EventItem>> replayEvents(ReplayItem replay) async => events;

  @override
  Future<List<EventItem>> userEvents(UserRef user, {int limit = 100}) async {
    askedUsers.add(user.profileId);
    return events.reversed.toList();
  }
}
