import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../core/log.dart';
import '../../core/segment_info.dart';
import '../adasa_backend.dart';
import 'firestore_backend.dart';
import 'replay_index.dart';

/// Keeps segment files in Firestore itself, for the free plan, where Storage
/// is not available. A document holds at most 1 MiB, so each file is cut in
/// pieces: `replays/{replayId}/segments/{seq}/chunks/{0, 1...}`, field `data`.
/// Put back together in order, they are the `.adz` file.
///
/// Everything for a segment goes in one batch, under fixed names, so sending
/// it again replaces it instead of adding a copy.
class FirestoreReplayStore implements AdasaReplayStore {
  FirestoreReplayStore(
    this._firestore, {
    required this.accountId,
    this.dashboardUrl = '',
  });

  /// Under the 1 MiB limit of a document, with room for its other fields.
  static const chunkBytes = 800 * 1024;

  final FirebaseFirestore _firestore;
  final String accountId;
  final String dashboardUrl;

  @override
  Future<bool> upload(AdasaSegmentInfo info, Uint8List bytes) async {
    try {
      final batch = _firestore.batch();
      for (final write in writesFor(info, bytes, accountId: accountId)) {
        batch.set(
          _firestore.doc(write.path),
          write.data,
          SetOptions(merge: true),
        );
      }
      try {
        // Waits for the server while it can, which keeps an iOS app awake
        // for the upload after it was left.
        await batch.commit().timeout(const Duration(seconds: 20));
      } on TimeoutException {
        // Firestore keeps the batch on the phone and sends it when it can,
        // so it is handed over: sending it again would queue a second copy.
      }
      return true;
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') {
        // The rules refuse it, and always will: keeping it would hold up
        // every segment behind it.
        adasaLog('Segment refused by the server, dropped.');
        return true;
      }
      adasaLog('Segment upload failed, will retry: ${error.code}');
      return false;
    } catch (error) {
      adasaLog('Segment upload failed, will retry: $error');
      return false;
    }
  }

  @override
  Uri? replayUrl(String replayId, int ms) =>
      dashboardReplayUrl(dashboardUrl, replayId, ms);

  /// The index and the pieces of one segment. Pure, so it can be tested.
  @visibleForTesting
  static List<AdasaWrite> writesFor(
    AdasaSegmentInfo info,
    Uint8List bytes, {
    required String accountId,
  }) {
    final count = max(1, (bytes.length / chunkBytes).ceil());
    final segment = segmentDocPath(info);
    final expireAt = replayExpiry(info);
    return [
      ...replayIndexWrites(
        info,
        accountId: accountId,
        where: {'chunks': count},
      ),
      for (var i = 0; i < count; i++)
        (
          path: '$segment/chunks/$i',
          data: {
            'accountId': accountId,
            'data': Blob(
              Uint8List.sublistView(
                bytes,
                i * chunkBytes,
                min(bytes.length, (i + 1) * chunkBytes),
              ),
            ),
            'expireAt': expireAt,
          },
        ),
    ];
  }
}
