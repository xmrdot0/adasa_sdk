import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/log.dart';
import '../core/segment_info.dart';

/// Kept on the device: at most this much, for at most this long.
const maxQueueBytes = 50 * 1024 * 1024;
const maxQueueAge = Duration(days: 7);

/// A finished segment waiting to be sent.
class QueuedSegment {
  const QueuedSegment(this.id, this.info, this._read);

  /// Unique in its queue. Oldest first when sorted.
  final String id;
  final AdasaSegmentInfo info;
  final Future<Uint8List> Function() _read;

  Future<Uint8List> read() => _read();
}

/// Segments waiting to be sent, oldest first. Survives the app closing.
abstract interface class SegmentQueue {
  Future<void> add(AdasaSegmentInfo info, Uint8List bytes);

  /// Null when nothing is waiting.
  Future<QueuedSegment?> oldest();
  Future<void> remove(QueuedSegment segment);

  /// Forgets everything waiting, such as after opt-out.
  Future<void> clear();
}

/// One `.adz` file and one `.json` file beside it per segment. The JSON is
/// written last, so a segment without one was cut off and is deleted.
///
/// Names start with the time they were queued, which gives the order and the
/// age without reading file dates.
class DiskSegmentQueue implements SegmentQueue {
  DiskSegmentQueue(
    this.directory, {
    this.maxBytes = maxQueueBytes,
    this.maxAge = maxQueueAge,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Directory directory;
  final int maxBytes;
  final Duration maxAge;
  final DateTime Function() _clock;
  Future<void> _last = Future.value();

  /// One change at a time, so a prune never races an add.
  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _last.then((_) => action());
    _last = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  Future<void> add(AdasaSegmentInfo info, Uint8List bytes) => _serial(() async {
    await directory.create(recursive: true);
    final name =
        '${_clock().millisecondsSinceEpoch.toString().padLeft(15, '0')}'
        '_${info.replayId}_${info.seq}';
    await File('${directory.path}/$name.adz').writeAsBytes(bytes, flush: true);
    await File(
      '${directory.path}/$name.json',
    ).writeAsString(jsonEncode(info.toJson()), flush: true);
    await _prune();
  });

  @override
  Future<QueuedSegment?> oldest() => _serial(() async {
    for (final name in await _names()) {
      final info = await _readInfo(name);
      if (info == null) {
        await _delete(name);
        continue;
      }
      final file = File('${directory.path}/$name.adz');
      return QueuedSegment(name, info, file.readAsBytes);
    }
    return null;
  });

  @override
  Future<void> remove(QueuedSegment segment) =>
      _serial(() => _delete(segment.id));

  @override
  Future<void> clear() => _serial(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  /// Removes what is too old, then the oldest until it fits, and files left
  /// half written.
  Future<void> prune() => _serial(_prune);

  Future<void> _prune() async {
    final names = await _names();
    final now = _clock().millisecondsSinceEpoch;
    final sizes = <String, int>{};
    for (final name in names) {
      final queuedAt = int.tryParse(name.split('_').first) ?? 0;
      final adz = File('${directory.path}/$name.adz');
      if (now - queuedAt > maxAge.inMilliseconds || !await adz.exists()) {
        await _delete(name);
      } else {
        sizes[name] = await adz.length();
      }
    }
    var total = sizes.values.fold(0, (a, b) => a + b);
    for (final name in sizes.keys) {
      if (total <= maxBytes) break;
      total -= sizes[name]!;
      adasaLog('Recording queue full: the oldest segment was dropped.');
      await _delete(name);
    }
    // .adz files whose .json never got written.
    if (await directory.exists()) {
      await for (final entry in directory.list()) {
        final path = entry.path;
        if (path.endsWith('.adz') &&
            !await File('${path.substring(0, path.length - 4)}.json')
                .exists()) {
          await entry.delete();
        }
      }
    }
  }

  /// Names without extension, oldest first.
  Future<List<String>> _names() async {
    if (!await directory.exists()) return [];
    final names = <String>[];
    await for (final entry in directory.list()) {
      final path = entry.path;
      if (entry is File && path.endsWith('.json')) {
        final file = path.substring(path.lastIndexOf('/') + 1);
        names.add(file.substring(0, file.length - 5));
      }
    }
    return names..sort();
  }

  Future<AdasaSegmentInfo?> _readInfo(String name) async {
    try {
      return AdasaSegmentInfo.fromJson(
        jsonDecode(await File('${directory.path}/$name.json').readAsString()),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _delete(String name) async {
    for (final ext in const ['json', 'adz']) {
      final file = File('${directory.path}/$name.$ext');
      if (await file.exists()) await file.delete();
    }
  }
}
