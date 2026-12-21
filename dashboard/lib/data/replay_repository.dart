import 'dart:typed_data';

import 'models.dart';

/// The recordings and events the SDK sent. Read only: nobody changes
/// collected data.
abstract interface class ReplayRepository {
  /// What this signed-in account may see. Null if it is not an admin.
  Future<Access?> access(String uid);

  /// The apps to choose between.
  Future<List<Project>> projects(Access access);

  /// Newest first.
  Future<List<ReplayItem>> replays(
    String accountId, {
    ReplayFilter filter = const AllReplays(),
    int limit = 50,
  });

  /// Null when it does not exist, or this account may not see it.
  Future<ReplayItem?> replay(String id);

  /// In recording order. A segment that never arrived is missing, and those
  /// of a recording still running keep coming.
  Future<List<SegmentItem>> segments(ReplayItem replay);

  /// The `.adz` file of [segment].
  Future<Uint8List> segmentFile(ReplayItem replay, SegmentItem segment);

  /// What happened while [replay] ran, oldest first.
  Future<List<EventItem>> replayEvents(ReplayItem replay);

  /// The user's latest events, newest first.
  Future<List<EventItem>> userEvents(UserRef user, {int limit = 100});
}
