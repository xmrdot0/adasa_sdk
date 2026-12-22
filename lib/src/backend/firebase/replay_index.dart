import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/segment_info.dart';
import '../../core/version.dart';
import 'firestore_backend.dart';

/// Recordings are deleted 30 days after they start: by Firestore TTL on
/// `expireAt`, and the bucket's lifecycle rule for files in Storage. Neither
/// runs on the free plan (DEVELOPMENT.md).
const replayLifetime = Duration(days: 30);

/// The index of one segment, whichever store holds its bytes:
/// `replays/{replayId}`, rewritten by every segment, and
/// `replays/{replayId}/segments/{seq}`. [where] says where the bytes are:
/// `{'path': ...}` in Storage, or `{'chunks': n}` in Firestore.
///
/// Written under fixed names, so a segment sent again replaces itself.
List<AdasaWrite> replayIndexWrites(
  AdasaSegmentInfo info, {
  required String accountId,
  required Map<String, Object> where,
}) {
  final expireAt = replayExpiry(info);
  return [
    (
      path: 'replays/${info.replayId}',
      data: {
        'accountId': accountId,
        'sessionId': info.sessionId,
        'anonId': info.anonId,
        'deviceId': info.deviceId,
        // Set by the first segment sent after the user signed in.
        'identity': ?info.identity,
        'startedAt': _at(info.replayStartTs),
        // Segments are sent in order, so the last one written wins.
        'endedAt': _at(info.endTs),
        'durationMs': info.endTs - info.replayStartTs,
        'lastSeq': info.seq,
        'sessionNumber': ?info.sessionNumber,
        'platform': info.platform,
        'osVersion': ?info.osVersion,
        'model': ?info.model,
        'brand': ?info.brand,
        'language': ?info.language,
        'appVersion': ?info.appVersion,
        'appBuild': ?info.appBuild,
        'buildMode': ?info.buildMode,
        'store': ?info.store,
        // What the phone said last: the network can change in a recording.
        'network': ?info.network,
        'carrier': ?info.carrier,
        'country': ?info.country,
        'timeZone': ?info.timeZone,
        'codec': info.codec,
        'sdk': {'name': 'flutter', 'v': adasaSdkVersion},
        if (info.screens.isNotEmpty)
          'screens': FieldValue.arrayUnion(info.screens),
        if (info.errors > 0) 'hasError': true,
        if (info.friction.isNotEmpty)
          'friction': FieldValue.arrayUnion(info.friction),
        'expireAt': expireAt,
        'updatedAt': FieldValue.serverTimestamp(),
      },
    ),
    (
      path: segmentDocPath(info),
      data: {
        'accountId': accountId,
        'seq': info.seq,
        ...where,
        'bytes': info.bytes,
        'frames': info.frames,
        'startTs': _at(info.startTs),
        'endTs': _at(info.endTs),
        'codec': info.codec,
        'w': info.width,
        'h': info.height,
        // Always written, so the dashboard knows the phone names gestures.
        'gestures': info.gestures,
        'expireAt': expireAt,
        'receivedAt': FieldValue.serverTimestamp(),
      },
    ),
  ];
}

String segmentDocPath(AdasaSegmentInfo info) =>
    'replays/${info.replayId}/segments/${info.seq}';

Timestamp replayExpiry(AdasaSegmentInfo info) =>
    _at(info.replayStartTs + replayLifetime.inMilliseconds);

Timestamp _at(int ms) => Timestamp.fromMillisecondsSinceEpoch(ms);

/// The dashboard page that plays [replayId] from [ms]. Null without one.
Uri? dashboardReplayUrl(String dashboardUrl, String replayId, int ms) =>
    dashboardUrl.isEmpty
    ? null
    : Uri.parse('$dashboardUrl/#/replays/$replayId?t=$ms');
