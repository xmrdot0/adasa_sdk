import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import '../core/segment_info.dart';
import '../core/version.dart';

/// A segment closes at this size, even before its time is up.
const maxSegmentBytes = 1024 * 1024;

/// At most this many touches are kept in one segment.
const maxTouchesPerSegment = 2000;

/// One encoded picture of the screen, already masked.
class CapturedFrame {
  const CapturedFrame({
    required this.t,
    required this.width,
    required this.height,
    required this.hash,
    required this.codec,
    required this.data,
  });

  /// Milliseconds since the recording started.
  final int t;
  final int width;
  final int height;

  /// Of the masked pixels, so an unchanged screen is not kept twice.
  final String hash;

  /// `webp` on Android, `jpeg` on iOS.
  final String codec;
  final Uint8List data;
}

/// Who and what a segment belongs to, known when it closes.
typedef SegmentOwner = ({
  String sessionId,
  String anonId,
  String deviceId,
  String? identity,
  String platform,
  String? osVersion,
  String? model,
  String? appVersion,
});

/// Collects up to 30 seconds of one recording in memory: frames, touches and
/// scrolling. [build] turns it into a `.adz` file.
class SegmentBuilder {
  SegmentBuilder({
    required this.replayId,
    required this.seq,
    required this.replayStartTs,
    required this.startMs,
  });

  final String replayId;
  final int seq;

  /// Milliseconds since 1970 when the recording began.
  final int replayStartTs;

  /// Milliseconds into the recording when this segment began.
  final int startMs;

  final _data = BytesBuilder(copy: false);
  final _frames = <Map<String, Object>>[];
  final _touches = <Map<String, Object>>[];
  final _scrolls = <Map<String, Object>>[];
  final _screens = <String>{};
  int _errors = 0;
  String? _codec;
  int _width = 0, _height = 0;
  double _logicalWidth = 0, _logicalHeight = 0;

  int get byteCount => _data.length;
  int get frameCount => _frames.length;

  void addFrame(CapturedFrame frame, {required Size logicalSize}) {
    _codec ??= frame.codec;
    if (_frames.isEmpty) {
      _width = frame.width;
      _height = frame.height;
      _logicalWidth = logicalSize.width;
      _logicalHeight = logicalSize.height;
    }
    _frames.add({
      't': frame.t,
      'off': _data.length,
      'len': frame.data.length,
      'hash': frame.hash,
      'w': frame.width,
      'h': frame.height,
      'key': true, // Every frame is a whole picture. Room for video later.
    });
    _data.add(frame.data);
  }

  /// [x] and [y] in logical pixels of the captured area.
  void addTouch(int t, double x, double y, String phase, int pointer) {
    if (_touches.length >= maxTouchesPerSegment) return;
    _touches.add({
      't': t,
      'x': _round(x),
      'y': _round(y),
      'phase': phase,
      'pointer': pointer,
    });
  }

  void addScroll(int t, double dy) => _scrolls.add({'t': t, 'dy': _round(dy)});

  void addScreen(String name) => _screens.add(name);

  void markError() => _errors++;

  static double _round(double v) => (v * 10).roundToDouble() / 10;

  ({AdasaSegmentInfo info, Uint8List bytes}) build({
    required int endMs,
    required SegmentOwner owner,
  }) {
    final codec = _codec ?? 'none';
    final header = {
      'v': 1,
      'replayId': replayId,
      'seq': seq,
      'sessionId': owner.sessionId,
      'anonId': owner.anonId,
      'identity': ?owner.identity,
      'replayStartTs': replayStartTs,
      'startTs': replayStartTs + startMs,
      'endTs': replayStartTs + endMs,
      'w': _width,
      'h': _height,
      'lw': _logicalWidth,
      'lh': _logicalHeight,
      'codec': codec,
      'sdk': {'name': 'flutter', 'v': adasaSdkVersion},
      'frames': _frames,
      'touches': _touches,
      'scroll': _scrolls,
    };
    final bytes = encodeAdz(header, _data.toBytes());
    return (
      info: AdasaSegmentInfo(
        replayId: replayId,
        seq: seq,
        sessionId: owner.sessionId,
        anonId: owner.anonId,
        deviceId: owner.deviceId,
        identity: owner.identity,
        replayStartTs: replayStartTs,
        startTs: replayStartTs + startMs,
        endTs: replayStartTs + endMs,
        frames: _frames.length,
        bytes: bytes.length,
        codec: codec,
        width: _width,
        height: _height,
        platform: owner.platform,
        osVersion: owner.osVersion,
        model: owner.model,
        appVersion: owner.appVersion,
        screens: [..._screens],
        errors: _errors,
      ),
      bytes: bytes,
    );
  }
}

/// `.adz`, version 1:
///
/// | Bytes | Holds |
/// |---|---|
/// | 0-3 | `ADZ1` |
/// | 4-7 | N, the length of the header, unsigned big-endian |
/// | 8 to 8+N | The header: JSON, gzipped |
/// | After | The frames, one after the other. `off` in the header counts from here |
Uint8List encodeAdz(Map<String, Object?> header, Uint8List frames) {
  final head = gzip.encode(utf8.encode(jsonEncode(header)));
  final out = BytesBuilder(copy: false)
    ..add(ascii.encode('ADZ1'))
    ..add(
      (ByteData(4)..setUint32(0, head.length)).buffer.asUint8List(),
    )
    ..add(head)
    ..add(frames);
  return out.toBytes();
}

/// Reads a `.adz` file back. Throws [FormatException] when it isn't one.
({Map<String, Object?> header, Uint8List frames}) decodeAdz(Uint8List file) {
  if (file.length < 8 || ascii.decode(file.sublist(0, 4)) != 'ADZ1') {
    throw const FormatException('Not a .adz file');
  }
  final length = ByteData.sublistView(file, 4, 8).getUint32(0);
  if (8 + length > file.length) {
    throw const FormatException('Truncated .adz header');
  }
  final header = jsonDecode(
    utf8.decode(gzip.decode(file.sublist(8, 8 + length))),
  );
  if (header is! Map<String, Object?>) {
    throw const FormatException('Bad .adz header');
  }
  return (header: header, frames: file.sublist(8 + length));
}
