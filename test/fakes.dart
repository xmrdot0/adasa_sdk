import 'dart:typed_data';

import 'package:adasa_sdk/src/backend/adasa_backend.dart';
import 'package:adasa_sdk/src/core/device_info.dart';
import 'package:adasa_sdk/src/core/record.dart';
import 'package:adasa_sdk/src/core/segment_info.dart';
import 'package:adasa_sdk/src/core/storage.dart';
import 'package:adasa_sdk/src/replay/native.dart';
import 'package:adasa_sdk/src/replay/segment_queue.dart';

const testDevice = AdasaDeviceInfo(
  os: 'android',
  osVersion: '15',
  model: 'Pixel 9',
  appVersion: '1.2.0',
);

class MemoryStorage implements AdasaStorage {
  final values = <String, String>{};

  @override
  String? read(String key) => values[key];

  @override
  void write(String key, String? value) =>
      value == null ? values.remove(key) : values[key] = value;
}

class RecordingBackend implements AdasaBackend {
  final records = <AdasaRecord>[];
  bool offline = false;

  List<String?> get names => [for (final r in records) r.name];

  AdasaRecord named(String name) => records.lastWhere((r) => r.name == name);

  @override
  void send(AdasaRecord record) => records.add(record);

  @override
  void setOffline(bool value) => offline = value;
}

class FakeReplayStore implements AdasaReplayStore {
  /// Answers in turn; true once they run out.
  final answers = <bool>[];
  final uploaded = <AdasaSegmentInfo>[];
  int attempts = 0;

  @override
  Future<bool> upload(AdasaSegmentInfo info, Uint8List bytes) async {
    attempts++;
    final ok = answers.isEmpty || answers.removeAt(0);
    if (ok) uploaded.add(info);
    return ok;
  }

  @override
  Uri? replayUrl(String replayId, int ms) =>
      Uri.parse('https://dash.test/#/replays/$replayId?t=$ms');
}

class FakeConfigSource implements AdasaConfigSource {
  FakeConfigSource([this.config = const {}]);

  Map<String, Object?>? config;
  int fetches = 0;

  /// Answers the next fetch instead of [config], when set.
  Future<Map<String, Object?>?>? next;

  @override
  Future<Map<String, Object?>?> fetchReplayConfig() async {
    fetches++;
    final pending = next;
    next = null;
    return pending == null ? config : await pending;
  }
}

/// Real file IO never completes inside `testWidgets`, so widget tests use this.
class MemorySegmentQueue implements SegmentQueue {
  final items = <(AdasaSegmentInfo, Uint8List)>[];
  int clears = 0;

  @override
  Future<void> add(AdasaSegmentInfo info, Uint8List bytes) async =>
      items.add((info, bytes));

  @override
  Future<QueuedSegment?> oldest() async {
    if (items.isEmpty) return null;
    final (info, bytes) = items.first;
    return QueuedSegment('${info.replayId}_${info.seq}', info, () async => bytes);
  }

  @override
  Future<void> remove(QueuedSegment segment) async => items.removeWhere(
    (item) => '${item.$1.replayId}_${item.$1.seq}' == segment.id,
  );

  @override
  Future<void> clear() async {
    clears++;
    items.clear();
  }
}

/// Encodes nothing: keeps the pixels it is given, and hashes them simply.
class FakeNative extends AdasaNative {
  FakeNative({this.secure = false, this.directory});

  bool secure;
  final String? directory;
  final frames = <({Uint8List rgba, int width, int height, bool masked})>[];
  int backgroundWork = 0;

  PhoneContext? phone = const PhoneContext(
    network: 'wifi',
    timeZone: 'Asia/Riyadh',
  );

  @override
  Future<PhoneContext?> context() async => phone;

  @override
  Future<EncodedFrame?> encode(
    Uint8List rgba, {
    required int width,
    required int height,
    required int quality,
    String? previousHash,
    bool masked = false,
  }) async {
    frames.add((
      rgba: Uint8List.fromList(rgba),
      width: width,
      height: height,
      masked: masked,
    ));
    if (secure && !masked) {
      return const EncodedFrame(hash: '', codec: 'webp', secure: true);
    }
    var hash = 0;
    for (final byte in rgba) {
      hash = (hash * 31 + byte) & 0x7fffffff;
    }
    final key = '$hash';
    return EncodedFrame(
      hash: key,
      codec: 'webp',
      data: key == previousHash ? null : Uint8List.fromList([1, 2, 3]),
    );
  }

  @override
  Future<String?> storageDirectory() async => directory;

  @override
  Future<void> beginBackgroundWork() async => backgroundWork++;

  @override
  Future<void> endBackgroundWork() async => backgroundWork--;
}

AdasaSegmentInfo segmentInfo({
  String replayId = 'r-1',
  int seq = 0,
  int bytes = 10,
}) => AdasaSegmentInfo(
  replayId: replayId,
  seq: seq,
  sessionId: 's-1',
  anonId: 'a-1',
  deviceId: 'd-1',
  replayStartTs: 1767225600000, // 2026-01-01T00:00:00Z
  startTs: 1767225600000 + seq * 30000,
  endTs: 1767225600000 + seq * 30000 + 30000,
  frames: 3,
  bytes: bytes,
  codec: 'webp',
  width: 360,
  height: 780,
  platform: 'android',
);
