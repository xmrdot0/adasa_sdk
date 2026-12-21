// Runs in the VM and in the browser (`--platform chrome`), which unzip
// differently.
import 'dart:typed_data';

import 'package:adasa_dashboard/replay/adz.dart';
import 'package:adasa_dashboard/replay/timeline.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures/sdk_segment.dart';

void main() {
  test('reads a segment the SDK made', () async {
    final segment = await decodeSegment(sdkSegment);

    expect(segment.seq, 0);
    expect([for (final frame in segment.frames) frame.t], [0, 1000]);
    final first = segment.frames.first;
    expect((first.logicalWidth, first.logicalHeight), (360, 780));
    // Each frame is the PNG the SDK was given.
    for (final frame in segment.frames) {
      expect(frame.bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
    }
    expect(segment.frames[0].bytes, isNot(segment.frames[1].bytes));

    expect(segment.touches, hasLength(9));
    final tap = segment.touches.first;
    expect(
      (tap.t, tap.x, tap.y, tap.phase, tap.pointer),
      (1200, 100.0, 200.0, 'down', 1),
    );
    final [rage] = findRageTaps(segment.touches);
    expect((rage.start, rage.end, rage.count), (1200, 1800, 3));
  });

  test('refuses what is not a recording', () async {
    Uint8List changed(int at, int value) =>
        Uint8List.fromList(sdkSegment)..[at] = value;

    for (final file in [
      Uint8List.fromList([1, 2, 3]),
      changed(0, 0x42), // not ADZ1
      Uint8List.sublistView(sdkSegment, 0, 20), // cut short
      changed(8, 0), // the gzipped header is broken
    ]) {
      await expectLater(decodeSegment(file), throwsFormatException);
    }
  });
}
