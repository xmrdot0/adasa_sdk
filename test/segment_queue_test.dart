import 'dart:io';
import 'dart:typed_data';

import 'package:adasa_sdk/src/replay/segment_queue.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late Directory folder;
  late DateTime now;

  DiskSegmentQueue queue({int maxBytes = maxQueueBytes}) => DiskSegmentQueue(
    Directory('${folder.path}/segments'),
    maxBytes: maxBytes,
    clock: () => now,
  );

  Uint8List bytes(int length) => Uint8List(length);

  setUp(() {
    folder = Directory.systemTemp.createTempSync('adasa_queue_');
    now = DateTime.utc(2026, 1, 1);
  });

  tearDown(() => folder.deleteSync(recursive: true));

  test('segments come out oldest first, and survive a restart', () async {
    final q = queue();
    await q.add(segmentInfo(seq: 0), bytes(3));
    now = now.add(const Duration(seconds: 1));
    await q.add(segmentInfo(seq: 1), bytes(4));

    final again = queue();
    final first = (await again.oldest())!;
    expect(first.info.seq, 0);
    expect((await first.read()).length, 3);

    await again.remove(first);
    expect((await again.oldest())!.info.seq, 1);
  });

  test('segments older than 7 days are dropped', () async {
    final q = queue();
    await q.add(segmentInfo(seq: 0), bytes(3));
    now = now.add(const Duration(days: 8));
    await q.add(segmentInfo(seq: 1), bytes(3));

    expect((await q.oldest())!.info.seq, 1);
  });

  test('the oldest segments go when the queue is full', () async {
    final q = queue(maxBytes: 10);
    for (var seq = 0; seq < 4; seq++) {
      now = now.add(const Duration(seconds: 1));
      await q.add(segmentInfo(seq: seq), bytes(4));
    }
    final left = <int>[];
    QueuedSegment? next;
    while ((next = await q.oldest()) != null) {
      left.add(next!.info.seq);
      await q.remove(next);
    }
    expect(left, [2, 3]);
  });

  test('half-written segments are cleaned up', () async {
    final q = queue();
    await q.add(segmentInfo(seq: 0), bytes(3));
    final dir = Directory('${folder.path}/segments');
    File('${dir.path}/000000000000001_r-x_0.adz').writeAsBytesSync([1]);
    File('${dir.path}/000000000000002_r-y_0.json').writeAsStringSync('{bad');

    await q.prune();
    expect((await q.oldest())!.info.seq, 0);
    final names = dir.listSync().map((e) => e.path.split('/').last).toList()
      ..sort();
    expect(names, hasLength(2));
    expect(names.every((n) => n.contains('r-1_0')), isTrue);
  });

  test('clear forgets everything', () async {
    final q = queue();
    await q.add(segmentInfo(), bytes(3));
    await q.clear();
    expect(await q.oldest(), isNull);
    await q.add(segmentInfo(seq: 5), bytes(1));
    expect((await q.oldest())!.info.seq, 5);
  });
}
