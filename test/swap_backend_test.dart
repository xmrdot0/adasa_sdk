import 'package:adasa_sdk/adasa_sdk.dart';
import 'package:adasa_sdk/src/backend/adasa_backend.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late RecordingBackend backend;
  late FakeReplayStore store;
  late MemorySegmentQueue queue;
  String? askedFor;

  setUp(() {
    backend = RecordingBackend();
    store = FakeReplayStore();
    queue = MemorySegmentQueue();
    askedFor = null;
    Adasa.connectorForTesting =
        ({required accountId, required token, required region}) async {
          askedFor = '$accountId $token ${region.name}';
          return AdasaConnection(
            backend: backend,
            replays: store,
            config: FakeConfigSource(),
          );
        };
    Adasa.storageForTesting = MemoryStorage();
    Adasa.nativeForTesting = FakeNative();
    Adasa.queueForTesting = queue;
    Adasa.deviceForTesting = testDevice;
    Adasa.installErrorHandlers = false;
  });

  tearDown(() {
    Adasa.connectorForTesting = null;
    Adasa.storageForTesting = null;
    Adasa.nativeForTesting = null;
    Adasa.queueForTesting = null;
    Adasa.deviceForTesting = null;
    Adasa.installErrorHandlers = true;
  });

  Widget app() => AdasaRoot(
    child: MaterialApp(
      navigatorObservers: [Adasa.navigatorObserver],
      routes: {
        '/': (_) => const Scaffold(body: Text('Home')),
        '/payment': (_) => const Scaffold(body: TextField()),
      },
    ),
  );

  testWidgets('the public API runs on any backend, without Firebase', (
    tester,
  ) async {
    // Calls made before init finishes wait for it.
    final ready = Adasa.init(accountId: 'acc-1', token: 't');
    final early = Adasa.recordEvent('Early');
    await tester.pumpWidget(app());
    await ready;
    await early;

    expect(askedFor, 'acc-1 t ksa');
    expect(backend.names, ['App Launched', 'Early', 'Screen Viewed']);
    expect(backend.named('Screen Viewed').props, {'Screen Name': '/'});
    expect(await Adasa.getConsent(), isNull);
    expect(await Adasa.getReplayId(), isNull, reason: 'no consent yet');

    await Adasa.setConsent(true, textVersion: 'v2');
    await tester.pump();
    final replayId = await Adasa.getReplayId();
    expect(replayId, startsWith('r-'));
    expect(await Adasa.getConsent(), isTrue);
    expect(
      await Adasa.getReplayUrl(),
      startsWith('https://dash.test/#/replays/$replayId?t='),
    );

    await Adasa.onUserLogin({'Identity': '42', 'Plan': 'Gold'});
    await Adasa.pushProfile({'City': 'Riyadh'});
    await Adasa.recordEvent('Added', {'Item': 'Tea'});
    await Adasa.recordChargedEvent({'Amount': 5}, [
      {'Item': 'Tea'},
    ]);
    await Adasa.recordError(StateError('boom'), StackTrace.current);
    await Adasa.setOffline(true);

    expect(backend.records.last.name, 'Error');
    expect(backend.named('Added').identity, '42');
    expect(backend.named('Added').replayId, replayId);
    expect(backend.offline, isTrue);

    tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/payment');
    await tester.pumpAndSettle();
    expect(backend.named('Screen Viewed').props, {'Screen Name': '/payment'});

    await Adasa.setOptOut(true);
    expect(await Adasa.getReplayId(), isNull);
    final sent = backend.records.length;
    await Adasa.recordEvent('Ignored');
    expect(backend.records.length, sent);

    await Adasa.resetForTesting();
  });

  testWidgets('the consent sheet records the answer', (tester) async {
    await Adasa.init(accountId: 'acc-1', token: 't');
    await tester.pumpWidget(app());

    final answer = Adasa.showConsentSheet();
    await tester.pumpAndSettle();
    expect(find.text('Help us improve the app'), findsOneWidget);

    await tester.tap(find.text('Allow'));
    await tester.pumpAndSettle();
    expect(await answer, isTrue);
    expect(await Adasa.getConsent(), isTrue);
    expect(
      backend.named('Consent Given').props,
      {'text_version': 'adasa-default-1'},
    );
    await Adasa.resetForTesting();
  });

  testWidgets('deleteLocalData forgets consent and what waits', (
    tester,
  ) async {
    await Adasa.init(accountId: 'acc-1', token: 't');
    await tester.pumpWidget(app());
    await Adasa.setConsent(true);
    await tester.pump();

    await Adasa.deleteLocalData();
    expect(await Adasa.getConsent(), isNull);
    expect(await Adasa.getReplayId(), isNull);
    expect(queue.clears, greaterThan(0));
    await Adasa.resetForTesting();
  });

  testWidgets('a recording belongs to one person', (tester) async {
    await Adasa.init(accountId: 'acc-1', token: 't');
    await tester.pumpWidget(app());
    await Adasa.setConsent(true);
    await tester.pump();
    final anonymous = await Adasa.getReplayId();

    // Signing in keeps the recording: it was this person all along.
    await Adasa.onUserLogin({'Identity': '42'});
    expect(await Adasa.getReplayId(), anonymous);

    // Someone else signing in starts a new one.
    await Adasa.onUserLogin({'Identity': '43'});
    final second = await Adasa.getReplayId();
    expect(second, isNot(anonymous));
    final stopped = backend.named('Replay Stopped');
    expect(stopped.props, {'replay_id': anonymous, 'reason': 'owner'});
    expect(stopped.identity, '42', reason: 'sent before the change');

    await Adasa.logout();
    expect(await Adasa.getReplayId(), isNot(second));
    expect(backend.named('Replay Started').identity, isNull);
    await Adasa.resetForTesting();
  });

  testWidgets('a bad account ID records nothing and throws nothing', (
    tester,
  ) async {
    await Adasa.init(accountId: 'bad id!', token: 't');
    await Adasa.recordEvent('X');
    await Adasa.setConsent(true);
    expect(await Adasa.getReplayId(), isNull);
    expect(askedFor, isNull);
    await Adasa.resetForTesting();
  });

  testWidgets('calls before init are ignored', (tester) async {
    await Adasa.recordEvent('X');
    expect(await Adasa.getReplayUrl(), isNull);
    expect(backend.records, isEmpty);
  });
}
