import 'dart:typed_data';
import 'dart:ui';

import 'package:adasa_sdk/src/core/device_info.dart';
import 'package:adasa_sdk/src/core/segment_info.dart';
import 'package:adasa_sdk/src/replay/gestures.dart';
import 'package:adasa_sdk/src/replay/native.dart';
import 'package:adasa_sdk/src/replay/replay_config.dart';
import 'package:adasa_sdk/src/replay/options.dart';
import 'package:adasa_sdk/src/replay/segment.dart';
import 'package:flutter_test/flutter_test.dart';

const owner = (
  sessionId: 's-1',
  sessionNumber: 3,
  anonId: 'a-1',
  deviceId: 'd-1',
  identity: '42',
  device: AdasaDeviceInfo(
    os: 'android',
    osVersion: '15',
    model: 'Pixel 9',
    brand: 'Google',
    language: 'ar-EG',
    appVersion: '1.2.0',
    appBuild: '7',
    buildMode: 'release',
  ),
  phone: PhoneContext(
    network: 'wifi',
    carrier: 'Vodafone EG',
    country: 'EG',
    timeZone: 'Africa/Cairo',
    store: 'com.android.vending',
  ),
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
          ..addGesture(
            const Gesture(t: 61200, kind: 'swipe_left', x: 300.4, y: 400, ms: 180),
          )
          ..addGesture(
            const Gesture(t: 60500, kind: 'tap', x: 10.04, y: 20.06, ms: 90),
          )
          ..markError();

    final built = builder.build(
      endMs: 90000,
      owner: owner,
      friction: {'rage_tap', 'ui_freeze'},
    );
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
    expect(info.platform, 'android');
    expect(info.sessionNumber, 3);
    expect(info.appBuild, '7');
    expect(info.buildMode, 'release');
    expect(info.language, 'ar-EG');
    expect(info.network, 'wifi');
    expect(info.carrier, 'Vodafone EG');
    expect(info.country, 'EG');
    expect(info.timeZone, 'Africa/Cairo');
    expect(info.store, 'com.android.vending');
    expect(info.friction, ['rage_tap', 'ui_freeze']);
    expect(info.gestures, [
      {'t': 60500, 'k': 'tap', 'x': 10, 'y': 20, 'ms': 90},
      {'t': 61200, 'k': 'swipe_left', 'x': 300, 'y': 400, 'ms': 180},
    ], reason: 'in time order, in whole pixels');
    expect(header.containsKey('gestures'), isFalse, reason: 'not in the file');
  });

  test('gestures stop at 300 per segment', () {
    final builder = SegmentBuilder(
      replayId: 'r',
      seq: 0,
      replayStartTs: 0,
      startMs: 0,
    );
    for (var i = 0; i < maxGesturesPerSegment + 5; i++) {
      builder.addGesture(Gesture(t: i, kind: 'tap', x: 1, y: 1, ms: 50));
    }
    expect(
      builder.build(endMs: 1, owner: owner).info.gestures,
      hasLength(maxGesturesPerSegment),
    );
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
    final built =
        (SegmentBuilder(replayId: 'r-1', seq: 0, replayStartTs: 5, startMs: 0)
              ..addGesture(
                const Gesture(t: 1, kind: 'trail', x: 1, y: 2, ms: 900),
              ))
            .build(endMs: 10, owner: owner, friction: {'dead_tap'});
    final again = AdasaSegmentInfo.fromJson(built.info.toJson())!;
    expect(again.toJson(), built.info.toJson());
    expect(AdasaSegmentInfo.fromJson({'replayId': 'r'}), isNull);
    expect(AdasaSegmentInfo.fromJson('x'), isNull);
  });

  test('segments queued by an older version still read', () {
    final old = built().info.toJson()
      ..remove('gestures')
      ..remove('friction')
      ..remove('network')
      ..remove('sessionNumber');
    final again = AdasaSegmentInfo.fromJson(old)!;
    expect(again.gestures, isEmpty);
    expect(again.friction, isEmpty);
    expect(again.network, isNull);
    expect(again.sessionNumber, isNull);
  });

  test('what the phone says is cleaned', () {
    final phone = PhoneContext.fromMap({
      'network': 'satellite',
      'carrier': '  Zain SA  ',
      'country': 'sa',
      'timeZone': 'Asia/Riyadh',
      'store': '',
    });
    expect(phone.network, isNull, reason: 'not a kind the SDK knows');
    expect(phone.carrier, 'Zain SA');
    expect(phone.country, 'SA');
    expect(phone.timeZone, 'Asia/Riyadh');
    expect(phone.store, isNull);
    expect(PhoneContext.fromMap({'country': 'Egypt'}).country, isNull);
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

({AdasaSegmentInfo info, Uint8List bytes}) built() => SegmentBuilder(
  replayId: 'r-1',
  seq: 0,
  replayStartTs: 5,
  startMs: 0,
).build(endMs: 10, owner: owner);
