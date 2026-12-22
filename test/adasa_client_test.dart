import 'package:adasa_sdk/src/core/adasa_client.dart';
import 'package:adasa_sdk/src/core/record.dart';
import 'package:adasa_sdk/src/core/storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late RecordingBackend backend;
  late MemoryStorage storage;
  late DateTime now;

  AdasaClient client() => AdasaClient(
    backend: backend,
    storage: storage,
    device: testDevice,
    clock: () => now,
  );

  setUp(() {
    backend = RecordingBackend();
    storage = MemoryStorage();
    now = DateTime.utc(2026, 1, 1, 9);
  });

  test('a launch starts a visit with "App Launched"', () {
    final sessions = <String>[];
    final c = client()..onSessionStart = sessions.add;
    c.start();

    expect(backend.names, ['App Launched']);
    expect(sessions, [c.sessionId]);
    expect(backend.records.single.session, c.sessionId);
  });

  test('a visit ends after 20 idle minutes, as in Nabd', () {
    final c = client()..start();
    final first = c.sessionId;

    now = now.add(const Duration(minutes: 19));
    c.touch();
    expect(c.sessionId, first);

    now = now.add(const Duration(minutes: 21));
    c.touch();
    expect(c.sessionId, isNot(first));
    expect(backend.names, ['App Launched', 'App Launched']);
  });

  test('login keeps the anonymous history, another user does not', () {
    final c = client()..start();
    final anon = c.anonId;

    c.onUserLogin({'Identity': '42', 'Name': 'Sara'});
    expect(c.anonId, anon);
    expect(backend.records.last.type, AdasaRecordType.login);
    expect(backend.records.last.props, {'Name': 'Sara'});

    c.onUserLogin({'Identity': '43'});
    expect(c.anonId, isNot(anon));
    expect(c.identity, '43');
  });

  test('login without an identity is ignored', () {
    final c = client()..onUserLogin({'Name': 'x'});
    expect(backend.records, isEmpty);
    expect(c.identity, isNull);
  });

  test('logout starts a new anonymous profile and sends nothing', () {
    final c = client()..onUserLogin({'Identity': '42'});
    final anon = c.anonId;
    backend.records.clear();

    c.logout();
    expect(c.identity, isNull);
    expect(c.anonId, isNot(anon));
    expect(storage.read(PreferencesStorage.identityKey), isNull);
    expect(backend.records, isEmpty);
  });

  test('identity and IDs survive a restart', () {
    final c = client()..onUserLogin({'Identity': '42'});
    final again = client();
    expect(again.identity, '42');
    expect(again.anonId, c.anonId);
    expect(again.deviceId, c.deviceId);
  });

  test('invalid events and properties are dropped', () {
    final c = client()
      ..recordEvent(r'$bad')
      ..recordEvent('a.b')
      ..recordEvent('Added', {'ok': 1, '__x__': 2, 'list': <Object>[]});
    expect(backend.names, ['Added']);
    expect(backend.records.single.props, {'ok': 1});
    expect(c.recordScreenView('  '), isFalse);
  });

  test('charged events carry their items', () {
    client().recordChargedEvent(
      {'Amount': 25, 'Currency': 'SAR'},
      [
        {'Name': 'Tea', 'Price': 5},
      ],
    );
    final record = backend.records.single;
    expect(record.name, 'Charged');
    expect(record.items, [
      {'Name': 'Tea', 'Price': 5},
    ]);
  });

  test('records carry where they fall on the recording', () {
    final c = client()..replayPosition = () => (replayId: 'r-9', ms: 1500);
    c.recordEvent('Tapped');
    expect(backend.records.single.replayId, 'r-9');
    expect(backend.records.single.replayMs, 1500);
  });

  test('an SDK event known late is dated when it happened', () {
    final c = client()..replayPosition = () => (replayId: 'r-9', ms: 5000);
    c.recordSdkEvent('Rage Tap', {
      'count': 3,
    }, ago: const Duration(milliseconds: 1200));
    final record = backend.records.single;
    expect(record.replayMs, 3800);
    expect(record.ts, now.subtract(const Duration(milliseconds: 1200)));
    expect(record.props, {'count': 3});
  });

  test('visits are numbered on this install', () {
    final c = client()..start();
    expect(c.visitNumber, 1);
    now = now.add(const Duration(minutes: 30));
    c.touch();
    expect(c.visitNumber, 2);
  });

  test('opting out stops everything, or all but system events', () {
    final c = client()..setOptOut(true);
    c
      ..start()
      ..recordEvent('A');
    expect(backend.records, isEmpty);

    c.setOptOut(true, true);
    now = now.add(const Duration(hours: 1));
    c
      ..touch()
      ..recordEvent('B');
    expect(backend.names, ['App Launched']);

    c
      ..setOptOut(false)
      ..recordEvent('C');
    expect(backend.names, ['App Launched', 'C']);
    expect(client().isOptedOut, isFalse);
  });

  test('opt-out is remembered', () {
    client().setOptOut(true);
    expect(client().isOptedOut, isTrue);
  });
}
