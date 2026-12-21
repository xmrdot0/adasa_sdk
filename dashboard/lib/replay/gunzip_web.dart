import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// The browser's own gzip (DecompressionStream), so no package is needed.
Future<Uint8List> gunzip(Uint8List bytes) async {
  final unzip = web.DecompressionStream('gzip');
  final unzipped = web.Blob([bytes.toJS].toJS).stream().pipeThrough(
    web.ReadableWritablePair(
      readable: unzip.readable,
      writable: unzip.writable,
    ),
  );
  final buffer = await web.Response(unzipped).arrayBuffer().toDart;
  return buffer.toDart.asUint8List();
}
