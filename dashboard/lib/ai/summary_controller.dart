import 'package:flutter/foundation.dart';

import '../data/models.dart';
import '../data/replay_repository.dart';
import '../replay/adz.dart';
import 'ai_settings.dart';
import 'session_timeline.dart';
import 'summarizer.dart';

enum SummaryStage {
  /// Looking for a saved summary.
  loading,

  /// The app's owner has not agreed to AI summaries.
  off,

  /// Allowed, but the model takes a key and this admin has given none.
  needsKey,

  /// Reading the recording and waiting for the model.
  writing,
  ready,
  failed,
}

/// The AI summary of one recording. A saved one is shown. When there is none,
/// one is written as soon as it may be (the app allows it, and the admin gave
/// a key if the model takes one) and saved, so each recording is summarized
/// once.
class SummaryController extends ChangeNotifier {
  SummaryController({
    required this.repository,
    required this.replay,
    required this.settings,
    required this.model,
  }) {
    settings.addListener(_onSettings);
  }

  final ReplayRepository repository;
  final ReplayItem replay;
  final AiSettings settings;
  final SummaryModel model;

  SummaryStage _stage = SummaryStage.loading;
  SummaryItem? _summary;
  Object? _error;
  Object? _saveError;
  bool _disposed = false;

  SummaryStage get stage => _stage;
  SummaryItem? get summary => _summary;

  /// Why it could not be read or written.
  Object? get error => _error;

  /// Why a summary that was written could not be saved. It still shows.
  Object? get saveError => _saveError;

  /// Whether [write] can ask the model now, or must wait for a key.
  bool get canWrite => model is BackendModel || settings.apiKey != null;

  Future<void> load() async {
    try {
      final saved = await repository.summary(replay);
      if (saved != null) {
        _summary = saved;
        return _set(SummaryStage.ready);
      }
      if (!await repository.summariesAllowed(replay.accountId)) {
        return _set(SummaryStage.off);
      }
    } catch (error) {
      _error = error;
      return _set(SummaryStage.failed);
    }
    await write();
  }

  /// Writes a summary, in place of any earlier one.
  Future<void> write() async {
    final summarizer = model.summarizer(settings.apiKey);
    if (summarizer == null) return _set(SummaryStage.needsKey);
    _error = null;
    _saveError = null;
    _set(SummaryStage.writing);
    final language = settings.language;
    final SummaryItem summary;
    try {
      final events = await repository.replayEvents(replay);
      final segments = await repository.segments(replay);
      final named = segments.every((segment) => segment.gestures != null);
      final (touches, missing) = named
          ? (const <ReplayTouch>[], 0)
          : await _touches(segments);
      final text = await summarizer.summarize(
        sessionTimeline(
          replay,
          events,
          touches,
          missingParts: missing,
          gestures: named
              ? [for (final segment in segments) ...?segment.gestures]
              : null,
        ),
        language: language,
      );
      summary = SummaryItem(
        text: text,
        model: summarizer.model,
        language: language.code,
        createdAt: DateTime.now(),
      );
    } catch (error) {
      _error = error;
      return _set(SummaryStage.failed);
    }
    _summary = summary;
    _set(SummaryStage.ready);
    try {
      await repository.saveSummary(replay, summary);
    } catch (error) {
      _saveError = error;
      _set(SummaryStage.ready);
    }
  }

  /// Every tap [segments] hold, and how many could not be read. Only the
  /// touches are used: frames never leave the dashboard.
  Future<(List<ReplayTouch>, int)> _touches(List<SegmentItem> segments) async {
    final touches = <ReplayTouch>[];
    var missing = 0;
    for (final segment in segments) {
      try {
        final file = await repository.segmentFile(replay, segment);
        touches.addAll((await decodeSegment(file)).touches);
      } catch (_) {
        missing++;
      }
    }
    return (touches, missing);
  }

  void _onSettings() {
    if (_stage == SummaryStage.needsKey && canWrite) write();
  }

  void _set(SummaryStage stage) {
    if (_disposed) return;
    _stage = stage;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    settings.removeListener(_onSettings);
    super.dispose();
  }
}
