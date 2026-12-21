import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:adasa_sdk/adasa_sdk.dart';
import 'package:adasa_sdk/src/core/adasa_client.dart';
import 'package:adasa_sdk/src/core/storage.dart';
import 'package:adasa_sdk/src/replay/capture.dart';
import 'package:adasa_sdk/src/replay/masking.dart';
import 'package:adasa_sdk/src/replay/recorder.dart';
import 'package:adasa_sdk/src/replay/segment.dart';
import 'package:adasa_sdk/src/replay/surface.dart';
import 'package:adasa_sdk/src/replay/uploader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// Hands out a new small frame each time, and remembers how it was asked.
class FakeCapture extends ScreenCapture {
  FakeCapture() : super(native: FakeNative());

  final calls = <({MaskLevel level, bool fullScreen})>[];

  @override
  Future<CapturedFrame?> capture(
    CaptureSurface surface, {
    required int t,
    required int width,
    required int quality,
    required MaskLevel level,
    required bool fullScreen,
    String? previousHash,
  }) async {
    calls.add((level: level, fullScreen: fullScreen));
    return CapturedFrame(
      t: t,
      width: width,
      height: 300,
      hash: 'h${calls.length}',
      codec: 'webp',
      data: Uint8List.fromList([calls.length]),
    );
  }
}

class SpySurface implements CaptureSurface {
  SpySurface(this.real);

  final CaptureSurface real;
  final shown = <MaskScan?>[];

  @override
  get boundary => real.boundary;

  @override
  Element? get rootElement => real.rootElement;

  @override
  void showMasks(MaskScan? scan) {
    shown.add(scan);
    real.showMasks(scan);
  }
}

class Harness {
  Harness(
    this.tester, {
    this.options = const AdasaOptions(),
    bool consent = true,
    Map<String, Object?>? config = const {},
    this.withUploader = false,
  }) {
    if (consent) storage.write(PreferencesStorage.consentKey, 'granted');
    configSource.config = config;
  }

  final WidgetTester tester;
  final AdasaOptions options;
  final bool withUploader;
  final backend = RecordingBackend();
  final storage = MemoryStorage();
  final queue = MemorySegmentQueue();
  final store = FakeReplayStore();
  final capture = FakeCapture();
  final configSource = FakeConfigSource();
  late final AdasaClient client;
  late final ReplayRecorder recorder;

  DateTime now() => tester.binding.clock.now();

  Future<void> start({Widget? app}) async {
    await tester.pumpWidget(
      AdasaRoot(
        child: app ??
            const MaterialApp(
              home: Scaffold(
                body: Column(
                  children: [
                    SizedBox(height: 100, child: TextField()),
                    SizedBox(height: 300, child: Center(child: Text('Plain'))),
                  ],
                ),
              ),
            ),
      ),
    );
    client = AdasaClient(
      backend: backend,
      storage: storage,
      device: testDevice,
      clock: now,
    );
    recorder = ReplayRecorder(
      client: client,
      storage: storage,
      capture: capture,
      options: options,
      queue: queue,
      uploader: withUploader
          ? SegmentUploader(queue: queue, store: store, native: FakeNative())
          : null,
      replayUrl: store.replayUrl,
      random: Random(1),
      clock: now,
      monotonicMs: () => now().millisecondsSinceEpoch,
    );
    client
      ..onSessionStart = recorder.onSessionStart
      ..replayPosition = recorder.position;
    client.start();
    recorder.start(configSource);
    await tester.pump();
  }

  /// Lets [duration] pass, a second at a time, drawing frames as it goes.
  Future<void> wait(Duration duration) async {
    for (var s = 0; s < duration.inSeconds; s++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  List<int> get queuedSeqs => [for (final item in queue.items) item.$1.seq];

  Map<String, Object?> header(int index) =>
      decodeAdz(queue.items[index].$2).header;

  Future<void> finish() async {
    recorder.dispose();
    await tester.pumpWidget(const SizedBox());
  }
}

void main() {
  testWidgets('nothing is recorded before consent', (tester) async {
    final h = Harness(tester, consent: false);
    await h.start();
    await h.wait(const Duration(seconds: 5));

    expect(h.recorder.replayId, isNull);
    expect(h.capture.calls, isEmpty);
    expect(h.backend.names, ['App Launched']);

    h.recorder.setConsent(true, 'v1');
    await h.wait(const Duration(seconds: 2));

    expect(h.recorder.replayId, startsWith('r-'));
    expect(h.capture.calls, isNotEmpty);
    expect(h.backend.names, ['App Launched', 'Consent Given', 'Replay Started']);
    expect(h.backend.named('Consent Given').props, {'text_version': 'v1'});
    await h.finish();
  });

  testWidgets('consent is not needed when the app says so', (tester) async {
    final h = Harness(
      tester,
      consent: false,
      options: const AdasaOptions(requireConsent: false),
    );
    await h.start();
    expect(h.recorder.replayId, isNotNull);

    // But a "no" is still a no.
    h.recorder.setConsent(false, null);
    expect(h.recorder.replayId, isNull);
    await h.finish();
  });

  testWidgets('segments close every 30 seconds and carry their owner', (
    tester,
  ) async {
    final h = Harness(tester);
    await h.start();
    await h.wait(const Duration(seconds: 65));

    expect(h.queuedSeqs, [0, 1]);
    final info = h.queue.items.first.$1;
    expect(info.replayId, h.recorder.replayId);
    expect(info.sessionId, h.client.sessionId);
    expect(info.anonId, h.client.anonId);
    expect(info.model, 'Pixel 9');
    expect(info.endTs - info.startTs, inInclusiveRange(30000, 31000));
    expect(info.frames, greaterThan(0));

    h.recorder.stop();
    expect(h.queuedSeqs, [0, 1, 2]);
    expect(h.backend.named('Replay Stopped').props['reason'], 'stop');
    expect(h.recorder.replayId, isNull);

    h.recorder.resume();
    expect(h.recorder.replayId, isNotNull, reason: 'a new recording');
    await h.finish();
  });

  testWidgets('a still screen is captured once per segment', (tester) async {
    final h = Harness(tester);
    await h.start();
    await h.wait(const Duration(seconds: 10));
    expect(h.capture.calls, hasLength(1));
    await h.finish();
  });

  testWidgets('recordings under 3 seconds are not kept', (tester) async {
    final h = Harness(tester);
    await h.start();
    await h.wait(const Duration(seconds: 2));
    h.recorder.stop();
    await tester.pump();

    expect(h.capture.calls, isNotEmpty);
    expect(h.queue.items, isEmpty);
    await h.finish();
  });

  testWidgets('withdrawing consent stops and deletes what waits', (
    tester,
  ) async {
    final h = Harness(tester);
    await h.start();
    await h.wait(const Duration(seconds: 35));
    expect(h.queuedSeqs, [0]);

    h.recorder.setConsent(false, null);
    await tester.pump();

    expect(h.queue.items, isEmpty);
    expect(h.recorder.replayId, isNull);
    expect(h.backend.named('Replay Stopped').props['reason'], 'consent');
    expect(h.storage.read(PreferencesStorage.consentKey), 'denied');
    await h.finish();
  });

  testWidgets('opting out stops and deletes what waits', (tester) async {
    final h = Harness(tester);
    await h.start();
    await h.wait(const Duration(seconds: 35));

    expect(h.recorder.replayId, isNotNull);
    h.client.setOptOut(true);
    h.recorder.optOutChanged();
    await tester.pump();

    expect(h.recorder.replayId, isNull);
    expect(h.queue.items, isEmpty);
    await h.finish();
  });

  testWidgets('the server can switch recording off', (tester) async {
    final h = Harness(tester, config: {'kill': true});
    await h.start();
    await h.wait(const Duration(seconds: 3));
    expect(h.recorder.replayId, isNull);
    expect(h.capture.calls, isEmpty);
    await h.finish();
  });

  testWidgets('sessions outside the sample are not recorded', (tester) async {
    final h = Harness(tester, config: {'sampleRate': 0});
    // As left by an earlier launch.
    h.storage.write(PreferencesStorage.configKey, '{"sampleRate":0}');
    await h.start();
    await h.wait(const Duration(seconds: 3));
    expect(h.recorder.replayId, isNull);
    expect(h.backend.names, ['App Launched'], reason: 'events still go');
    await h.finish();
  });

  testWidgets('a sample rate from the server applies to the running visit', (
    tester,
  ) async {
    final settings = Completer<Map<String, Object?>?>();
    final h = Harness(tester);
    h.configSource.next = settings.future;
    await h.start();
    await h.wait(const Duration(seconds: 1));
    expect(h.recorder.replayId, isNotNull);

    settings.complete({'sampleRate': 0});
    await tester.pump();
    expect(h.recorder.replayId, isNull);
    expect(h.backend.named('Replay Stopped').props['reason'], 'sample');
    expect(h.queue.items, isEmpty, reason: 'under 3 seconds');
    await h.finish();
  });

  testWidgets('masking is strict until the settings are known', (
    tester,
  ) async {
    final h = Harness(tester, config: null); // Could not be read.
    await h.start();
    await h.wait(const Duration(seconds: 2));
    expect(h.recorder.maskLevel, MaskLevel.strict);
    expect(h.capture.calls.first.level, MaskLevel.strict);

    // Settings cached by an earlier launch count.
    h.storage.write(PreferencesStorage.configKey, '{"maskLevel":"balanced"}');
    final again = ReplayRecorder(
      client: h.client,
      storage: h.storage,
      capture: h.capture,
      options: const AdasaOptions(maskLevel: MaskLevel.custom),
      queue: h.queue,
    );
    expect(again.maskLevel, MaskLevel.balanced);
    await h.finish();
  });

  testWidgets('payment screens are hidden whole', (tester) async {
    final h = Harness(tester);
    await h.start();
    h.recorder.setScreen('/payment');
    await h.wait(const Duration(seconds: 31));

    expect(h.capture.calls.last.fullScreen, isTrue);
    expect(h.queue.items.first.$1.screens, ['/payment']);

    h.recorder.setScreen('/home');
    h.recorder.maskScreen = true;
    await h.wait(const Duration(seconds: 31));
    expect(h.capture.calls.last.fullScreen, isTrue);
    await h.finish();
  });

  testWidgets('touches are kept, except on hidden things', (tester) async {
    final h = Harness(tester);
    await h.start();
    await h.wait(const Duration(seconds: 1));

    await tester.tap(find.text('Plain'));
    await tester.tapAt(tester.getCenter(find.byType(EditableText)));
    await h.wait(const Duration(seconds: 4));
    h.recorder.stop();

    final touches = h.header(0)['touches']! as List;
    final phases = [for (final t in touches) (t as Map)['phase']];
    expect(phases, ['down', 'up'], reason: 'only the tap on plain text');
    final down = touches.first as Map;
    final plain = tester.getCenter(find.text('Plain'));
    expect(down['x'], closeTo(plain.dx, 0.1));
    expect(down['y'], closeTo(plain.dy, 0.1));
    await h.finish();
  });

  testWidgets('a long time in the background ends the recording', (
    tester,
  ) async {
    final h = Harness(tester);
    await h.start();
    await h.wait(const Duration(seconds: 5));
    final first = h.recorder.replayId;

    h.recorder.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(h.queuedSeqs, [0], reason: 'the segment closes on leaving');
    await tester.pump(const Duration(minutes: 2));
    h.recorder.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(h.recorder.replayId, first, reason: 'a short break continues');
    expect(h.backend.named('Background').props['background_ms'], 120000);

    h.recorder.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 6));
    h.recorder.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(h.recorder.replayId, isNot(first));
    expect(h.backend.named('Replay Stopped').props['reason'], 'background');
    await h.finish();
  });

  testWidgets('a recording ends after 60 minutes', (tester) async {
    final h = Harness(tester);
    await h.start();
    final first = h.recorder.replayId;
    for (var minute = 0; minute < 61; minute++) {
      await tester.pump(const Duration(minutes: 1));
    }
    await tester.pump(const Duration(seconds: 1));

    expect(h.backend.named('Replay Stopped').props['reason'], 'max');
    expect(h.recorder.replayId, isNot(first));
    // A frame is drawn once per pump here, so about one segment a minute.
    expect(h.queuedSeqs.length, greaterThan(50));
    await h.finish();
  });

  testWidgets('events land on the recording timeline', (tester) async {
    final h = Harness(tester);
    await h.start();
    await h.wait(const Duration(seconds: 3));
    h.client.recordEvent('Added');

    final event = h.backend.named('Added');
    expect(event.replayId, h.recorder.replayId);
    expect(event.replayMs, inInclusiveRange(3000, 3100));
    expect(
      h.recorder.replayLink().toString(),
      startsWith('https://dash.test/#/replays/${h.recorder.replayId}?t='),
    );
    await h.finish();
  });

  testWidgets('finished segments are uploaded and removed', (tester) async {
    final h = Harness(tester, withUploader: true);
    await h.start();
    await h.wait(const Duration(seconds: 35));
    h.recorder.stop();
    await tester.pump();

    expect(h.store.uploaded.map((i) => i.seq), [0, 1]);
    expect(h.queue.items, isEmpty);
    await h.finish();
  });

  testWidgets('the debug overlay shows what is hidden', (tester) async {
    final h = Harness(tester);
    await h.start();
    final real = adasaSurface.value!;
    final spy = SpySurface(real);
    adasaSurface.value = spy;
    addTearDown(() => adasaSurface.value = real);

    h.recorder.showMaskOverlay = true;
    expect(spy.shown, isEmpty, reason: 'never scans while a frame is built');
    await tester.pump(const Duration(milliseconds: 200));
    expect(spy.shown.last!.rects, hasLength(1), reason: 'the text field');

    h.recorder.showMaskOverlay = false;
    expect(spy.shown.last, isNull);
    adasaSurface.value = real;
    await h.finish();
  });
}
