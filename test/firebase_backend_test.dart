import 'dart:typed_data';

import 'package:adasa_sdk/src/backend/firebase/firebase_replay_store.dart';
import 'package:adasa_sdk/src/backend/firebase/firestore_replay_store.dart';
import 'package:adasa_sdk/src/backend/firebase/firestore_backend.dart';
import 'package:adasa_sdk/src/core/record.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

AdasaRecord record(
  AdasaRecordType type, {
  String? identity,
  Map<String, Object> props = const {},
  String? replayId,
}) => AdasaRecord(
  id: 'e1',
  type: type,
  ts: DateTime.utc(2026, 1, 1),
  anonId: 'a-1',
  deviceId: 'd-1',
  device: testDevice,
  identity: identity,
  name: type == AdasaRecordType.event ? 'Added' : null,
  props: props,
  session: 's-1',
  replayId: replayId,
  replayMs: replayId == null ? null : 1500,
);

void main() {
  group('FirestoreBackend.writesFor: the same documents as Nabd', () {
    test('an anonymous event', () {
      final writes = FirestoreBackend.writesFor(
        record(AdasaRecordType.event, replayId: 'r-1'),
        accountId: 'acc',
      );
      expect(writes.map((w) => w.path), ['events/e1', 'profiles/a-1']);
      final event = writes.first.data;
      expect(event['accountId'], 'acc');
      expect(event['profileId'], 'a-1');
      expect(event['replayId'], 'r-1');
      expect(event['replayMs'], 1500);
      expect(event['ts'], Timestamp.fromDate(DateTime.utc(2026, 1, 1)));
      expect(event['sdk'], {'name': 'flutter', 'v': isA<String>()});
      expect(event.containsKey('identity'), isFalse);
    });

    test('a login links the anonymous history', () {
      final writes = FirestoreBackend.writesFor(
        record(AdasaRecordType.login, identity: 'a/b', props: {'Plan': 'x'}),
        accountId: 'acc',
      );
      expect(writes.map((w) => w.path), [
        'events/e1',
        'profiles/u_acc:a%2Fb',
        'identities/u_acc:a%2Fb',
        'anon/a-1',
      ]);
      expect(writes[1].data['properties'], {'Plan': 'x'});
    });

    test('a profile change writes the profile only', () {
      final writes = FirestoreBackend.writesFor(
        record(AdasaRecordType.profile, identity: '42', props: {'City': 'x'}),
        accountId: 'acc',
      );
      expect(writes.map((w) => w.path), ['profiles/u_acc:42']);
    });
  });

  group('FirebaseReplayStore', () {
    test('a segment has a fixed file name, dated by the recording', () {
      expect(
        FirebaseReplayStore.objectPath(segmentInfo(seq: 3), accountId: 'acc'),
        'replays/acc/2026/01/01/r-1/3.adz',
      );
    });

    test('a segment is indexed under its recording', () {
      final writes = FirebaseReplayStore.writesFor(
        segmentInfo(seq: 1),
        accountId: 'acc',
        path: 'p',
      );
      expect(writes.map((w) => w.path), [
        'replays/r-1',
        'replays/r-1/segments/1',
      ]);
      final replay = writes.first.data;
      expect(replay['accountId'], 'acc');
      expect(replay['lastSeq'], 1);
      expect(replay['durationMs'], 60000);
      expect(
        replay['expireAt'],
        Timestamp.fromDate(DateTime.utc(2026, 1, 31)),
      );
      expect(replay.containsKey('hasError'), isFalse);
      expect(writes.last.data['path'], 'p');
      expect(writes.last.data['expireAt'], replay['expireAt']);
    });

    test('the index says where the file is', () {
      final writes = FirebaseReplayStore.writesFor(
        segmentInfo(),
        accountId: 'acc',
        path: 'p',
      );
      expect(writes.last.data.containsKey('chunks'), isFalse);
    });

    test('links to the dashboard need its address', () {
      final store = FirebaseReplayStore(
        _NoStorage(),
        _NoFirestore(),
        accountId: 'acc',
      );
      expect(store.replayUrl('r-1', 5), isNull);
    });
  });

  group('FirestoreReplayStore: files in pieces, for the free plan', () {
    Uint8List file(int length) =>
        Uint8List.fromList([for (var i = 0; i < length; i++) i % 251]);

    test('a small file is one piece', () {
      final writes = FirestoreReplayStore.writesFor(
        segmentInfo(seq: 2),
        file(1000),
        accountId: 'acc',
      );
      expect(writes.map((w) => w.path), [
        'replays/r-1',
        'replays/r-1/segments/2',
        'replays/r-1/segments/2/chunks/0',
      ]);
      expect(writes[1].data['chunks'], 1);
      expect(writes[1].data.containsKey('path'), isFalse);
      expect(writes[2].data['accountId'], 'acc');
      expect(writes[2].data['expireAt'], writes[0].data['expireAt']);
    });

    test('the pieces put back together are the file', () {
      final bytes = file(2 * FirestoreReplayStore.chunkBytes + 5);
      final writes = FirestoreReplayStore.writesFor(
        segmentInfo(),
        bytes,
        accountId: 'acc',
      );
      final pieces = [
        for (final w in writes.skip(2)) (w.data['data']! as Blob).bytes,
      ];
      expect(writes[1].data['chunks'], 3);
      expect(pieces.map((p) => p.length), [
        FirestoreReplayStore.chunkBytes,
        FirestoreReplayStore.chunkBytes,
        5,
      ]);
      expect([for (final p in pieces) ...p], bytes);
    });
  });
}

// Never touched: replayUrl reads neither.
class _NoStorage extends Fake implements FirebaseStorage {}

class _NoFirestore extends Fake implements FirebaseFirestore {}
