/// Writes `.adz` files as the SDK does (lib/src/replay/segment.dart), to make
/// recordings of any shape. Needs dart:io, so only for tests in the VM.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

Uint8List encodeAdz(Map<String, Object?> header, List<int> frames) {
  final head = gzip.encode(utf8.encode(jsonEncode(header)));
  return (BytesBuilder(copy: false)
        ..add(ascii.encode('ADZ1'))
        ..add((ByteData(4)..setUint32(0, head.length)).buffer.asUint8List())
        ..add(head)
        ..add(frames))
      .toBytes();
}

/// A segment whose frame at `t` holds the text `frame t`.
Uint8List segmentFile({
  required int seq,
  required List<int> frameTimes,
  List<Map<String, Object>> touches = const [],
}) {
  final data = BytesBuilder();
  final frames = <Map<String, Object>>[];
  for (final t in frameTimes) {
    final bytes = utf8.encode('frame $t');
    frames.add({'t': t, 'off': data.length, 'len': bytes.length, 'w': 4});
    data.add(bytes);
  }
  return encodeAdz({
    'v': 1,
    'seq': seq,
    'lw': 360,
    'lh': 780,
    'frames': frames,
    'touches': touches,
  }, data.toBytes());
}
