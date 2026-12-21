import 'dart:async';
import 'dart:math';

import '../backend/adasa_backend.dart';
import '../core/log.dart';
import 'native.dart';
import 'segment_queue.dart';

/// Waits 5 seconds after a failure, then twice as long each time, up to 30
/// minutes.
Duration uploadBackoff(int failures) => Duration(
  seconds: min(30 * 60, 5 * pow(2, max(0, failures - 1)).toInt()),
);

/// Sends queued segments one at a time, oldest first, and deletes each once
/// the store has it.
class SegmentUploader {
  SegmentUploader({
    required this.queue,
    required this.store,
    required this.native,
    this._backoff = uploadBackoff,
  });

  final SegmentQueue queue;
  final AdasaReplayStore store;
  final AdasaNative native;
  final Duration Function(int failures) _backoff;

  bool _running = false;
  bool _again = false;
  bool _offline = false;
  int _failures = 0;
  Timer? _retry;

  /// Sends what is waiting, unless a send is already going on or a retry is
  /// waiting for its time.
  void kick() {
    if (_offline || _retry != null) return;
    if (_running) {
      _again = true;
      return;
    }
    unawaited(_drain());
  }

  void setOffline(bool offline) {
    _offline = offline;
    if (!offline) kick();
  }

  /// Stops retrying, such as after opt-out. [kick] starts again.
  void cancel() {
    _retry?.cancel();
    _retry = null;
    _failures = 0;
  }

  Future<void> _drain() async {
    _running = true;
    // On iOS the app gets about 30 seconds after going to the background.
    await native.beginBackgroundWork();
    try {
      do {
        _again = false;
        while (!_offline && _retry == null) {
          final next = await queue.oldest();
          if (next == null) break;
          final bytes = await next.read();
          if (await store.upload(next.info, bytes)) {
            await queue.remove(next);
            _failures = 0;
          } else {
            _failures++;
            final wait = _backoff(_failures);
            adasaDebug('Segment upload failed, next try in $wait.');
            _retry = Timer(wait, () {
              _retry = null;
              kick();
            });
          }
        }
      } while (_again && !_offline && _retry == null);
    } catch (error) {
      adasaLog('Segment upload stopped: $error');
    } finally {
      _running = false;
      await native.endBackgroundWork();
    }
  }
}
