import 'dart:typed_data';

import 'models.dart';

/// The recordings and events the SDK sent. Nobody changes collected data: the
/// only thing the dashboard writes is what an AI model said about a recording.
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

  /// What the app keeps about [user]. Null when it keeps nothing.
  Future<ProfileItem?> profile(UserRef user);

  /// The app's latest events, newest first, as they arrive. Only those named
  /// [name], when given.
  Stream<List<EventItem>> watchEvents(
    String accountId, {
    String? name,
    int limit = 100,
  });

  /// Whether the app's owner agreed to have its recordings summarized by an
  /// AI model. Off until they do.
  Future<bool> summariesAllowed(String accountId);

  /// What an AI model wrote about [replay]. Null when nothing yet.
  Future<SummaryItem?> summary(ReplayItem replay);

  /// Keeps [summary] for every admin of the app, in place of an earlier one.
  /// The backend refuses it unless [summariesAllowed].
  Future<void> saveSummary(ReplayItem replay, SummaryItem summary);
}
