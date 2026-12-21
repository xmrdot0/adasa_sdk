import 'dart:typed_data';

import 'package:adasa_sdk/src/replay/uploader.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late MemorySegmentQueue queue;
  late FakeReplayStore store;
  late FakeNative native;

  SegmentUploader uploader({Duration wait = const Duration(milliseconds: 5)}) =>
      SegmentUploader(
        queue: queue,
        store: store,
        native: native,
        backoff: (_) => wait,
      );

  Future<void> settle([int ms = 30]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  setUp(() {
    queue = MemorySegmentQueue();
    store = FakeReplayStore();
    native = FakeNative();
  });

  test('sends everything waiting, in order, and deletes it', () async {
    await queue.add(segmentInfo(seq: 0), Uint8List(1));
    await queue.add(segmentInfo(seq: 1), Uint8List(1));

    uploader().kick();
    await settle();

    expect(store.uploaded.map((i) => i.seq), [0, 1]);
    expect(queue.items, isEmpty);
    expect(native.backgroundWork, 0, reason: 'background work is ended');
  });

  test('a failure keeps the segment and tries again later', () async {
    await queue.add(segmentInfo(), Uint8List(1));
    store.answers.addAll([false, false]);

    final u = uploader(wait: const Duration(milliseconds: 20));
    u.kick();
    await settle(5);
    expect(store.attempts, 1);
    u.kick(); // Waits for its retry, it does not hammer the server.
    await settle(5);
    expect(store.attempts, 1);

    await settle(80);
    expect(store.attempts, 3);
    expect(queue.items, isEmpty);
  });

  test('nothing is sent while offline', () async {
    await queue.add(segmentInfo(), Uint8List(1));
    final u = uploader()..setOffline(true);
    u.kick();
    await settle();
    expect(store.attempts, 0);

    u.setOffline(false);
    await settle();
    expect(store.uploaded, hasLength(1));
  });

  test('a segment added while sending is sent too', () async {
    await queue.add(segmentInfo(seq: 0), Uint8List(1));
    final u = uploader()..kick();
    await queue.add(segmentInfo(seq: 1), Uint8List(1));
    u.kick();
    await settle();
    expect(store.uploaded.map((i) => i.seq), [0, 1]);
  });

  test('backoff doubles from 5 seconds up to 30 minutes', () {
    expect(uploadBackoff(1), const Duration(seconds: 5));
    expect(uploadBackoff(2), const Duration(seconds: 10));
    expect(uploadBackoff(4), const Duration(seconds: 40));
    expect(uploadBackoff(40), const Duration(minutes: 30));
  });
}
