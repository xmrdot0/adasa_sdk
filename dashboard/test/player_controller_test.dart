@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:adasa_dashboard/data/models.dart';
import 'package:adasa_dashboard/data/replay_repository.dart';
import 'package:adasa_dashboard/replay/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'adz_writer.dart';
import 'fakes.dart';
import 'fixtures/sdk_segment.dart';

/// A recording of [files.length] segments of 30 seconds each.
class SegmentsRepository implements ReplayRepository {
  SegmentsRepository(this.files, {this.events = const []});

  final List<FutureOr<Uint8List> Function()> files;
  final List<EventItem> events;
  final asked = <int>[];
  Object? indexError;

  late final item = ReplayItem(
    id: fixtureReplayId,
    accountId: 'acc-1',
    anonId: 'a-1',
    startedAt: fixtureStart,
    durationMs: files.length * 30000,
  );

  @override
  Future<List<SegmentItem>> segments(ReplayItem replay) async {
    if (indexError case final error?) throw error;
    return [
      for (var i = 0; i < files.length; i++)
        SegmentItem(
          seq: i,
          chunks: 1,
          startTs: fixtureStart.add(Duration(seconds: 30 * i)),
          endTs: fixtureStart.add(Duration(seconds: 30 * (i + 1))),
        ),
    ];
  }

  @override
  Future<Uint8List> segmentFile(ReplayItem replay, SegmentItem segment) async {
    asked.add(segment.seq);
    return files[segment.seq]();
  }

  @override
  Future<List<EventItem>> replayEvents(ReplayItem replay) async => events;

  @override
  Future<Access?> access(String uid) => throw UnimplementedError();
  @override
  Future<List<Project>> projects(Access access) => throw UnimplementedError();
  @override
  Future<List<ReplayItem>> replays(
    String accountId, {
    ReplayFilter filter = const AllReplays(),
    int limit = 50,
  }) => throw UnimplementedError();
  @override
  Future<ReplayItem?> replay(String id) => throw UnimplementedError();
  @override
  Future<List<EventItem>> userEvents(UserRef user, {int limit = 100}) =>
      throw UnimplementedError();
  @override
  Stream<List<EventItem>> watchEvents(
    String accountId, {
    String? name,
    int limit = 100,
  }) => throw UnimplementedError();
  @override
  Future<bool> summariesAllowed(String accountId) => throw UnimplementedError();
  @override
  Future<SummaryItem?> summary(ReplayItem replay) => throw UnimplementedError();
  @override
  Future<void> saveSummary(ReplayItem replay, SummaryItem summary) =>
      throw UnimplementedError();
}

/// Frame `t` of segment `seq`: frames at its start and 10 s in.
Uint8List file(int seq) =>
    segmentFile(seq: seq, frameTimes: [seq * 30000, seq * 30000 + 10000]);

void main() {
  late ui.Image image;
  final decoded = <String>[];

  setUp(() {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawPaint(ui.Paint());
    image = recorder.endRecording().toImageSync(1, 1);
    decoded.clear();
  });

  Future<ui.Image> decode(Uint8List bytes) async {
    decoded.add(utf8.decode(bytes));
    return image.clone();
  }

  PlayerController player(SegmentsRepository repository, {int startMs = 0}) {
    final controller = PlayerController(
      repository: repository,
      replay: repository.item,
      startMs: startMs,
      decode: decode,
    );
    addTearDown(controller.dispose);
    return controller;
  }

  testWidgets('shows the frame of each moment, and plays on', (tester) async {
    final repository = SegmentsRepository([() => file(0), () => file(1)]);
    final controller = player(repository)..load();
    await tester.pump();

    expect(controller.durationMs, 60000);
    expect(controller.picture?.frame.t, 0);
    expect(decoded, ['frame 0']);

    controller.seek(15000);
    await tester.pump();
    expect(controller.picture?.frame.t, 10000);

    controller.play();
    await tester.pump(const Duration(seconds: 1));
    expect(controller.positionMs, 16000);
    controller.pause();
    await tester.pump(const Duration(seconds: 1));
    expect(controller.positionMs, 16000);

    controller.seek(45000);
    await tester.pump();
    expect(controller.picture?.frame.t, 40000);
  });

  testWidgets('fetches the next segment early, and forgets far ones', (
    tester,
  ) async {
    final repository = SegmentsRepository([
      for (var i = 0; i < 8; i++) () => file(i),
    ]);
    final controller = player(repository)..load();
    await tester.pump();
    expect(repository.asked, [0, 1]);

    controller.seek(5 * 30000 + 100);
    await tester.pump();
    expect(repository.asked, [0, 1, 5, 6]);

    // 0 and 1 were let go: more than 2 behind.
    controller.seek(0);
    await tester.pump();
    expect(repository.asked, [0, 1, 5, 6, 0, 1]);
  });

  testWidgets('waits for a segment before playing into it', (tester) async {
    final second = Completer<Uint8List>();
    final repository = SegmentsRepository([() => file(0), () => second.future]);
    final controller = player(repository, startMs: 29500)..load();
    await tester.pump();

    controller.play();
    await tester.pump(const Duration(seconds: 2));
    expect(controller.positionMs, 30000);
    expect(controller.buffering, isTrue);

    second.complete(file(1));
    await tester.pump();
    expect(controller.buffering, isFalse);
    expect(controller.picture?.frame.t, 30000);
    await tester.pump(const Duration(seconds: 1));
    expect(controller.positionMs, 31000);
    controller.pause();
  });

  testWidgets('a part that cannot be read is skipped, and can be retried', (
    tester,
  ) async {
    var broken = true;
    final repository = SegmentsRepository([
      () => broken ? Uint8List.fromList([1, 2, 3]) : file(0),
      () => file(1),
    ]);
    final controller = player(repository)..load();
    await tester.pump();

    expect(controller.segmentError, isA<FormatException>());
    expect(controller.buffering, isFalse);
    controller.play();
    await tester.pump(const Duration(seconds: 1));
    expect(controller.positionMs, 1000);
    controller.pause();

    broken = false;
    controller.retry();
    await tester.pump();
    expect(controller.segmentError, isNull);
    expect(controller.picture?.frame.t, 0);
  });

  testWidgets('stops at the end, and plays again from the start', (
    tester,
  ) async {
    final repository = SegmentsRepository([() => file(0)]);
    final controller = player(repository, startMs: 29800)..load();
    await tester.pump();

    controller.play();
    await tester.pump(const Duration(seconds: 1));
    expect(controller.positionMs, 30000);
    expect(controller.playing, isFalse);

    controller.play();
    expect(controller.positionMs, 0);
    controller.pause();
  });

  testWidgets('marks events, and rage taps once their segment is read', (
    tester,
  ) async {
    final repository = SegmentsRepository(
      [() => sdkSegment],
      events: const [
        EventItem(
          id: '1',
          type: 'event',
          name: 'Error',
          replayMs: 2000,
          props: {'type': 'StateError'},
        ),
      ],
    );
    final controller = player(repository, startMs: 1300)..load();
    await tester.pump();

    expect(
      [for (final mark in controller.marks) (mark.ms, mark.label)],
      [(1200, 'Rage tap'), (2000, 'Error: StateError')],
    );
    // The first tap of the rage, and its finger lifting.
    expect(
      [for (final shown in controller.touches) (shown.touch.t, shown.rage)],
      [(1200, true), (1250, true)],
    );
  });

  testWidgets('says when the recording cannot be read, or has nothing yet', (
    tester,
  ) async {
    final failing = SegmentsRepository([() => file(0)])
      ..indexError = StateError('offline');
    final controller = player(failing)..load();
    await tester.pump();
    expect(controller.loadingIndex, isFalse);
    expect(controller.error, isA<StateError>());

    final empty = player(SegmentsRepository([]))..load();
    await tester.pump();
    expect(empty.isEmpty, isTrue);
    expect(empty.durationMs, 0);
    empty.play();
    expect(empty.playing, isFalse);
  });
}
