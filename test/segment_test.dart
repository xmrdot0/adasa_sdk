import 'dart:typed_data';
import 'dart:ui';

import 'package:adasa_sdk/src/core/segment_info.dart';
import 'package:adasa_sdk/src/replay/replay_config.dart';
import 'package:adasa_sdk/src/replay/options.dart';
import 'package:adasa_sdk/src/replay/segment.dart';
import 'package:flutter_test/flutter_test.dart';

const owner = (
  sessionId: 's-1',
  anonId: 'a-1',
  deviceId: 'd-1',
  identity: '42',
  platform: 'android',
  osVersion: '15',
  model: 'Pixel 9',
  appVersion: '1.2.0',
);

CapturedFrame frame(int t, List<int> data) => CapturedFrame(
  t: t,
  width: 360,
  height: 780,
  hash: 'h$t',
  codec: 'webp',
  data: Uint8List.fromList(data),
);

void main() {
  test('a segment round-trips through the .adz format', () {
    final builder =
        SegmentBuilder(
            replayId: 'r-1',
            seq: 2,
            replayStartTs: 1000000,
            startMs: 60000,
          )
          ..addFrame(frame(60000, [1, 2, 3]), logicalSize: const Size(390, 844))
          ..addFrame(frame(61000, [4, 5]), logicalSize: const Size(390, 844))
          ..addTouch(60500, 10.04, 20.06, 'down', 1)
          ..addScroll(60700, -120.55)
          ..addScreen('/home')
          ..addScreen('/home')
          ..markError();

    final built = builder.build(endMs: 90000, owner: owner);
    final adz = decodeAdz(built.bytes);
    final header = adz.header;

    expect(adz.frames, [1, 2, 3, 4, 5]);
    expect(header['v'], 1);
    expect(header['replayId'], 'r-1');
    expect(header['seq'], 2);
    expect(header['identity'], '42');
    expect(header['startTs'], 1060000);
    expect(header['endTs'], 1090000);
    expect(header['lw'], 390);
    expect(header['codec'], 'webp');
    expect(header['frames'], [
      {'t': 60000, 'off': 0, 'len': 3, 'hash': 'h60000', 'w': 360, 'h': 780, 'key': true},
      {'t': 61000, 'off': 3, 'len': 2, 'hash': 'h61000', 'w': 360, 'h': 780, 'key': true},
    ]);
    expect(header['touches'], [
      {'t': 60500, 'x': 10.0, 'y': 20.1, 'phase': 'down', 'pointer': 1},
    ]);
    expect(header['scroll'], [
      {'t': 60700, 'dy': -120.6},
    ]);

    final info = built.info;
    expect(info.frames, 2);
    expect(info.bytes, built.bytes.length);
    expect(info.screens, ['/home']);
    expect(info.errors, 1);
    expect(info.model, 'Pixel 9');
  });

  test('touches stop at 2000 per segment', () {
    final builder = SegmentBuilder(
      replayId: 'r',
      seq: 0,
      replayStartTs: 0,
      startMs: 0,
    );
    for (var i = 0; i < maxTouchesPerSegment + 50; i++) {
      builder.addTouch(i, 1, 1, 'move', 1);
    }
    final header = decodeAdz(builder.build(endMs: 1, owner: owner).bytes).header;
    expect((header['touches']! as List).length, maxTouchesPerSegment);
  });

  test('a file that is not .adz is rejected', () {
    expect(
      () => decodeAdz(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9])),
      throwsFormatException,
    );
  });

  test('segment info survives JSON, and bad JSON is refused', () {
    final built = SegmentBuilder(
      replayId: 'r-1',
      seq: 0,
      replayStartTs: 5,
      startMs: 0,
    ).build(endMs: 10, owner: owner);
    final again = AdasaSegmentInfo.fromJson(built.info.toJson())!;
    expect(again.toJson(), built.info.toJson());
    expect(AdasaSegmentInfo.fromJson({'replayId': 'r'}), isNull);
    expect(AdasaSegmentInfo.fromJson('x'), isNull);
  });

  group('ReplayConfig', () {
    test('defaults when nothing is set', () {
      final config = ReplayConfig.fromJson({});
      expect(config.record, isTrue);
      expect(config.kill, isFalse);
      expect(config.sampleRate, isNull);
      expect(config.maskLevel, isNull);
      expect(config.maxFps, 1);
      expect(config.width, 360);
      expect(config.quality, 30);
      expect(config.segmentSeconds, 30);
    });

    test('values out of range are clamped, wrong types ignored', () {
      final config = ReplayConfig.fromJson({
        'record': false,
        'kill': true,
        'sampleRate': 3,
        'maskLevel': 'strict',
        'maxFps': 10,
        'width': 100,
        'quality': '50',
        'segmentSec': 1000,
      });
      expect(config.record, isFalse);
      expect(config.kill, isTrue);
      expect(config.sampleRate, 1.0);
      expect(config.maskLevel, MaskLevel.strict);
      expect(config.maxFps, 2);
      expect(config.width, 240);
      expect(config.quality, 30);
      expect(config.segmentSeconds, 60);
    });
  });

  test('the server can make masking stricter, never looser', () {
    expect(stricterMaskLevel(MaskLevel.custom, MaskLevel.strict), MaskLevel.strict);
    expect(stricterMaskLevel(MaskLevel.strict, MaskLevel.custom), MaskLevel.strict);
    expect(
      stricterMaskLevel(MaskLevel.balanced, MaskLevel.custom),
      MaskLevel.balanced,
    );
  });
}
