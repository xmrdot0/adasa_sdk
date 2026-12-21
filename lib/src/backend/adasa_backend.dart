import 'dart:typed_data';

import '../core/record.dart';
import '../core/segment_info.dart';

/// Where events go. Phase 0 is Firestore, phase 1 is `POST /v1/batch`.
///
/// The SDK relies on an implementation for all of this:
/// * [send] returns at once and never throws;
/// * a record survives being offline and the app being closed, and is
///   delivered later;
/// * records arrive in the order they were sent;
/// * a record delivered twice is stored once, by its [AdasaRecord.id].
abstract interface class AdasaBackend {
  /// Hands over a record without waiting for the network.
  void send(AdasaRecord record);

  /// While offline, records are kept on the device and sent once back online.
  void setOffline(bool offline);
}

/// Where finished pieces of recordings go. Phase 0 is Firebase Storage with
/// an index in Firestore, phase 1 is a signed upload URL from
/// `POST /v1/replay/segments` and then `.../complete`.
///
/// The SDK keeps each segment on disk until [upload] says it is stored, and
/// may send the same segment again after a failure, so storing it must be
/// idempotent on [AdasaSegmentInfo.replayId] and [AdasaSegmentInfo.seq].
abstract interface class AdasaReplayStore {
  /// True once the file is stored and the server will know about it, and
  /// also when the server refuses it for good, so the segment is dropped
  /// instead of holding up the queue. False when it should be tried again
  /// later. Never throws.
  Future<bool> upload(AdasaSegmentInfo info, Uint8List bytes);

  /// The dashboard page that plays [replayId] from [ms], or null if there is
  /// none.
  Uri? replayUrl(String replayId, int ms);
}

/// The recording settings the dashboard sets for this app: the `/v1/config`
/// of phase 1.
abstract interface class AdasaConfigSource {
  /// An empty map when nothing is set, null when the settings could not be
  /// read (offline, for example). Never throws.
  Future<Map<String, Object?>?> fetchReplayConfig();
}

/// The three things the SDK needs from a server.
class AdasaConnection {
  const AdasaConnection({
    required this.backend,
    required this.replays,
    required this.config,
  });

  final AdasaBackend backend;
  final AdasaReplayStore replays;
  final AdasaConfigSource config;
}
