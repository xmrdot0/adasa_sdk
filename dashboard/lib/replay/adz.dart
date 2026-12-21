/// Reads `.adz` files, the pieces of a recording. The SDK writes them in
/// `lib/src/replay/segment.dart`:
///
/// | Bytes | Holds |
/// |---|---|
/// | 0-3 | `ADZ1` |
/// | 4-7 | N, the length of the header, unsigned big-endian |
/// | 8 to 8+N | The header: JSON, gzipped |
/// | After | The frames, one after the other. `off` in the header counts from here |
///
/// Anyone with an app's key can write one, so every value is checked, and a
/// frame or touch that makes no sense is left out.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../data/models.dart';
import 'gunzip.dart';

/// One picture of the screen, already masked on the phone.
class ReplayFrame {
  const ReplayFrame({
    required this.t,
    required this.bytes,
    required this.logicalWidth,
    required this.logicalHeight,
  });

  /// Milliseconds into the recording.
  final int t;

  /// WebP from Android, JPEG from iOS.
  final Uint8List bytes;

  /// The size of the screen the touches are measured in.
  final double logicalWidth;
  final double logicalHeight;
}

class ReplayTouch {
  const ReplayTouch({
    required this.t,
    required this.x,
    required this.y,
    required this.phase,
    required this.pointer,
  });

  /// Milliseconds into the recording.
  final int t;

  /// In logical pixels of the screen.
  final double x;
  final double y;

  /// `down`, `move`, `up` or `cancel`.
  final String phase;
  final int pointer;
}

/// Up to 30 seconds of a recording.
class SegmentData {
  const SegmentData({
    required this.seq,
    required this.frames,
    required this.touches,
  });

  final int seq;

  /// In time order.
  final List<ReplayFrame> frames;

  /// In time order.
  final List<ReplayTouch> touches;
}

const _phases = {'down', 'move', 'up', 'cancel'};

/// Throws a [FormatException] when [file] is not a `.adz` file.
Future<SegmentData> decodeSegment(Uint8List file) async {
  if (file.length < 8 ||
      ascii.decode(file.sublist(0, 4), allowInvalid: true) != 'ADZ1') {
    throw const FormatException('Not a recording file');
  }
  final length = ByteData.sublistView(file, 4, 8).getUint32(0);
  if (8 + length > file.length) {
    throw const FormatException('The recording file is cut short');
  }
  final Object? header;
  try {
    final json = await gunzip(Uint8List.sublistView(file, 8, 8 + length));
    header = jsonDecode(utf8.decode(json));
  } catch (_) {
    throw const FormatException('The recording file has a broken header');
  }
  if (header is! Map) {
    throw const FormatException('The recording file has a broken header');
  }
  if (header['v'] != 1) {
    throw FormatException('Unknown recording format ${header['v']}');
  }
  final logicalWidth = asDouble(header['lw']) ?? 0;
  final logicalHeight = asDouble(header['lh']) ?? 0;
  final blob = Uint8List.sublistView(file, 8 + length);

  final frames = <ReplayFrame>[];
  for (final frame
      in header['frames'] is List ? header['frames'] as List : []) {
    if (frame is! Map) continue;
    final t = asInt(frame['t']);
    final off = asInt(frame['off']);
    final len = asInt(frame['len']);
    if (t == null || off == null || len == null) continue;
    if (t < 0 || off < 0 || len <= 0 || off + len > blob.length) continue;
    frames.add(
      ReplayFrame(
        t: t,
        bytes: Uint8List.sublistView(blob, off, off + len),
        logicalWidth: logicalWidth,
        logicalHeight: logicalHeight,
      ),
    );
  }

  final touches = <ReplayTouch>[];
  for (final touch
      in header['touches'] is List ? header['touches'] as List : []) {
    if (touch is! Map) continue;
    final t = asInt(touch['t']);
    final x = asDouble(touch['x']);
    final y = asDouble(touch['y']);
    final phase = touch['phase'];
    if (t == null || x == null || y == null || !_phases.contains(phase)) {
      continue;
    }
    touches.add(
      ReplayTouch(
        t: t,
        x: x,
        y: y,
        phase: phase as String,
        pointer: asInt(touch['pointer']) ?? 0,
      ),
    );
  }

  return SegmentData(
    seq: asInt(header['seq']) ?? 0,
    frames: frames..sort((a, b) => a.t.compareTo(b.t)),
    touches: touches..sort((a, b) => a.t.compareTo(b.t)),
  );
}
