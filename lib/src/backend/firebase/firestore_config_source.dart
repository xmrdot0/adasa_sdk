import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/log.dart';
import '../adasa_backend.dart';

/// Reads the `replay` map of `config/{accountId}`, which the dashboard (or
/// the console, in phase 0) writes. Anyone with the app's key can read it, so
/// it never holds anything private.
class FirestoreConfigSource implements AdasaConfigSource {
  FirestoreConfigSource(this._firestore, {required this.accountId});

  final FirebaseFirestore _firestore;
  final String accountId;

  @override
  Future<Map<String, Object?>?> fetchReplayConfig() async {
    try {
      final snapshot = await _firestore
          .doc('config/$accountId')
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 10));
      final replay = snapshot.data()?['replay'];
      return replay is Map ? Map<String, Object?>.from(replay) : const {};
    } catch (error) {
      adasaLog('Recording settings unavailable for now: $error');
      return null;
    }
  }
}
