import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../models.dart';
import '../replay_repository.dart';

/// The most storage.rules lets a segment file be.
const _maxFileBytes = 2 * 1024 * 1024;

/// The most pieces firestore.rules lets a segment be cut into.
const _maxChunks = 3;

/// Reads what the SDK's FirestoreReplayStore and FirebaseReplayStore wrote.
///
/// The security rules only let an admin read an app's data with a query that
/// names the app, so every query here filters by `accountId`. The queries
/// need the indexes in `firebase/firestore.indexes.json`.
class FirestoreReplayRepository implements ReplayRepository {
  FirestoreReplayRepository(this._db, {required this._storage});

  final FirebaseFirestore _db;

  /// Only asked for when a recording is in Cloud Storage.
  final FirebaseStorage Function() _storage;

  CollectionReference<Map<String, dynamic>> get _replays =>
      _db.collection('replays');
  CollectionReference<Map<String, dynamic>> get _events =>
      _db.collection('events');

  @override
  Future<Access?> access(String uid) async {
    final doc = await _db.doc('admins/$uid').get();
    return accessFrom(doc.data());
  }

  @override
  Future<List<Project>> projects(Access access) async {
    // A company admin may not list apps, only look up their own by ID.
    if (access.accounts case final accounts?) {
      final docs = await Future.wait([
        for (final id in accounts) _db.doc('projects/$id').get(),
      ]);
      return mergeProjects({
        for (final doc in docs) doc.id: asText(doc.data()?['name']),
      }, const []);
    }
    final (named, recent) = await (
      _db.collection('projects').get(),
      _replays.orderBy('startedAt', descending: true).limit(100).get(),
    ).wait;
    return mergeProjects(
      {for (final doc in named.docs) doc.id: asText(doc.data()['name'])},
      [for (final doc in recent.docs) asText(doc.data()['accountId'])],
    );
  }

  @override
  Future<List<ReplayItem>> replays(
    String accountId, {
    ReplayFilter filter = const AllReplays(),
    int limit = 50,
  }) async {
    final mine = _replays.where('accountId', isEqualTo: accountId);
    final query = switch (filter) {
      AllReplays() => mine,
      ReplaysWithErrors() => mine.where('hasError', isEqualTo: true),
      ReplaysOfUser(:final identity) => mine.where(
        'identity',
        isEqualTo: identity,
      ),
      ReplaysOfAnon(:final anonId) => mine.where('anonId', isEqualTo: anonId),
      ReplaysWithScreen(:final screen) => mine.where(
        'screens',
        arrayContains: screen,
      ),
    };
    final snapshot = await query
        .orderBy('startedAt', descending: true)
        .limit(limit)
        .get();
    return [
      for (final doc in snapshot.docs)
        ReplayItem.fromMap(doc.id, _plain(doc.data())),
    ];
  }

  @override
  Future<ReplayItem?> replay(String id) async {
    if (id.isEmpty || id.contains('/')) return null;
    try {
      final doc = await _replays.doc(id).get();
      final data = doc.data();
      return data == null ? null : ReplayItem.fromMap(doc.id, _plain(data));
    } on FirebaseException catch (error) {
      // Also what a recording that does not exist gives.
      if (error.code == 'permission-denied') return null;
      rethrow;
    }
  }

  @override
  Future<List<SegmentItem>> segments(ReplayItem replay) async {
    // No order in the query: that would need another index for every app.
    final snapshot = await _replays
        .doc(replay.id)
        .collection('segments')
        .where('accountId', isEqualTo: replay.accountId)
        .get();
    return [
      for (final doc in snapshot.docs) ?SegmentItem.fromMap(_plain(doc.data())),
    ]..sort((a, b) => a.seq.compareTo(b.seq));
  }

  @override
  Future<Uint8List> segmentFile(ReplayItem replay, SegmentItem segment) async {
    if (segment.path case final path?) {
      final bytes = await _storage().ref(path).getData(_maxFileBytes);
      if (bytes == null) throw StateError('Segment ${segment.seq} is empty.');
      return bytes;
    }
    final count = segment.chunks;
    if (count < 1 || count > _maxChunks) {
      throw FormatException('Segment ${segment.seq} has $count pieces.');
    }
    final pieces = await Future.wait([
      for (var i = 0; i < count; i++)
        _replays
            .doc(replay.id)
            .collection('segments')
            .doc('${segment.seq}')
            .collection('chunks')
            .doc('$i')
            .get(),
    ]);
    final file = BytesBuilder(copy: false);
    for (final piece in pieces) {
      final data = piece.data()?['data'];
      if (data is! Blob) {
        throw FormatException(
          'Piece ${piece.id} of segment ${segment.seq} is missing.',
        );
      }
      file.add(data.bytes);
    }
    return file.toBytes();
  }

  @override
  Future<List<EventItem>> replayEvents(ReplayItem replay) async {
    final snapshot = await _events
        .where('accountId', isEqualTo: replay.accountId)
        .where('replayId', isEqualTo: replay.id)
        .orderBy('ts')
        .limit(1000)
        .get();
    return [
      for (final doc in snapshot.docs)
        EventItem.fromMap(doc.id, _plain(doc.data())),
    ];
  }

  @override
  Future<List<EventItem>> userEvents(UserRef user, {int limit = 100}) async {
    final snapshot = await _events
        .where('accountId', isEqualTo: user.accountId)
        .where('profileId', isEqualTo: user.profileId)
        .orderBy('ts', descending: true)
        .limit(limit)
        .get();
    return [
      for (final doc in snapshot.docs)
        EventItem.fromMap(doc.id, _plain(doc.data())),
    ];
  }
}

/// Firestore's own types as plain Dart: times as [DateTime], bytes as
/// [Uint8List].
Map<String, dynamic> _plain(Map<String, dynamic> data) => {
  for (final MapEntry(:key, :value) in data.entries) key: _value(value),
};

Object? _value(Object? value) => switch (value) {
  Timestamp t => t.toDate(),
  Blob b => b.bytes,
  Map<String, dynamic> m => _plain(m),
  List<Object?> l => [for (final item in l) _value(item)],
  _ => value,
};
