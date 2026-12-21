import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import '../../core/log.dart';
import '../../core/segment_info.dart';
import '../adasa_backend.dart';
import 'firestore_backend.dart';
import 'replay_index.dart';

/// Puts each segment file in Firebase Storage, then indexes it in Firestore
/// (`replayIndexWrites`). Needs the Blaze plan.
/// `FirestoreReplayStore` works on the free plan.
///
/// Both are written under fixed names, so sending a segment again replaces it
/// instead of adding a second copy.
class FirebaseReplayStore implements AdasaReplayStore {
  FirebaseReplayStore(
    this._storage,
    this._firestore, {
    required this.accountId,
    this.dashboardUrl = '',
  });

  final FirebaseStorage _storage;
  final FirebaseFirestore _firestore;
  final String accountId;
  final String dashboardUrl;

  @override
  Future<bool> upload(AdasaSegmentInfo info, Uint8List bytes) async {
    try {
      final path = objectPath(info, accountId: accountId);
      final task = _storage
          .ref(path)
          .putData(
            bytes,
            SettableMetadata(
              contentType: 'application/octet-stream',
              customMetadata: {
                'accountId': accountId,
                'replayId': info.replayId,
                'seq': '${info.seq}',
              },
            ),
          );
      try {
        await task.timeout(const Duration(minutes: 2));
      } on TimeoutException {
        unawaited(task.cancel().catchError((Object _) => false));
        return false;
      } on FirebaseException catch (error) {
        if (error.code != 'unauthorized') rethrow;
        // storage.rules refuse to replace a file after 10 minutes. The SDK
        // sends nothing else they refuse, so the file is there already: an
        // earlier try got through but its answer was lost. Sending it again
        // would hold up every segment behind it.
        adasaLog('Segment was stored already.');
      }
      final batch = _firestore.batch();
      for (final write in writesFor(info, accountId: accountId, path: path)) {
        batch.set(
          _firestore.doc(write.path),
          write.data,
          SetOptions(merge: true),
        );
      }
      // Firestore keeps the index write on disk until the server has it, so
      // the file can leave the phone now.
      batch.commit().catchError((Object error) {
        adasaLog('Recording index write rejected: $error');
      });
      return true;
    } on FirebaseException catch (error) {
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

  /// `replays/{account}/{yyyy}/{mm}/{dd}/{replayId}/{seq}.adz`, dated by the
  /// day the recording started, so all of it stays in one folder.
  static String objectPath(AdasaSegmentInfo info, {required String accountId}) {
    final day = DateTime.fromMillisecondsSinceEpoch(
      info.replayStartTs,
      isUtc: true,
    );
    String two(int n) => n.toString().padLeft(2, '0');
    return 'replays/$accountId/${day.year}/${two(day.month)}/${two(day.day)}/'
        '${info.replayId}/${info.seq}.adz';
  }

  /// The index documents for one segment. Pure, so it can be tested.
  @visibleForTesting
  static List<AdasaWrite> writesFor(
    AdasaSegmentInfo info, {
    required String accountId,
    required String path,
  }) => replayIndexWrites(info, accountId: accountId, where: {'path': path});
}
