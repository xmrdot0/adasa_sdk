@TestOn('vm')
library;

import 'package:adasa_dashboard/replay/adz.dart';
import 'package:flutter_test/flutter_test.dart';

import 'adz_writer.dart';

void main() {
  test('leaves out frames and touches that make no sense', () async {
    final file = encodeAdz(
      {
        'v': 1,
        'seq': 4,
        'lw': 360,
        'lh': 780,
        'frames': [
          {'t': 900, 'off': 3, 'len': 3},
          {'t': 100, 'off': 0, 'len': 3},
          {'t': 200, 'off': 4, 'len': 9}, // past the end
          {'t': -1, 'off': 0, 'len': 1},
          {'t': '300', 'off': 0, 'len': 1},
          'frame',
        ],
        'touches': [
          {'t': 50, 'x': 1, 'y': 2.5, 'phase': 'down', 'pointer': 1},
          {'t': 60, 'x': 1, 'y': 2, 'phase': 'press'},
          {'t': 70, 'x': null, 'y': 2, 'phase': 'up'},
        ],
      },
      [1, 2, 3, 4, 5, 6],
    );

    final segment = await decodeSegment(file);

    expect(segment.seq, 4);
    expect([for (final frame in segment.frames) frame.t], [100, 900]);
    expect(segment.frames.first.bytes, [1, 2, 3]);
    expect(segment.frames.last.bytes, [4, 5, 6]);
    expect([for (final touch in segment.touches) touch.y], [2.5]);
  });

  test('a header without lists is an empty segment', () async {
    final segment = await decodeSegment(encodeAdz({'v': 1}, const []));
    expect(segment.frames, isEmpty);
    expect(segment.touches, isEmpty);
  });

  test('refuses a format it does not know', () async {
    await expectLater(
      decodeSegment(encodeAdz({'v': 2, 'frames': []}, const [])),
      throwsFormatException,
    );
    await expectLater(
      decodeSegment(encodeAdz({}, const [])),
      throwsFormatException,
    );
  });
}
