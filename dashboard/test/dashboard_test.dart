@TestOn('vm')
library;

import 'package:adasa_dashboard/app.dart';
import 'package:adasa_dashboard/data/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late FakeRepository repository;

  setUp(() => repository = FakeRepository());

  Future<void> start(
    WidgetTester tester, {
    String? uid = 'uid-1',
    bool admin = true,
  }) async {
    tester.view
      ..physicalSize = const Size(1400, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    repository = FakeRepository(admin: admin);
    await tester.pumpWidget(
      DashboardApp(auth: FakeAuth(uid), repository: repository),
    );
    await tester.pumpAndSettle();
  }

  /// The time under the screen: "0:02 / 0:03".
  String clock(WidgetTester tester) =>
      tester.widget<Text>(find.textContaining(RegExp(r'^\d+:\d\d / '))).data!;

  Future<void> openRecording(WidgetTester tester) async {
    await tester.tap(find.text('user-1'));
    await tester.pumpAndSettle();
  }

  testWidgets('signing in, then the recordings', (tester) async {
    await start(tester, uid: null);
    expect(find.text('Adasa Dashboard'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'me@shop.sa');
    await tester.enterText(find.byType(TextField).last, 'wrong');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Wrong password.'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'right');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('user-1'), findsOneWidget);
  });

  testWidgets('an account that is not an admin is shown its ID', (
    tester,
  ) async {
    await start(tester, admin: false);
    expect(find.text('This account is not an admin yet.'), findsOneWidget);
    expect(find.text('uid-1'), findsOneWidget);
    expect(repository.filters, isEmpty);
  });

  testWidgets('lists the first app\'s recordings, one filter at a time', (
    tester,
  ) async {
    await start(tester);
    // The menu shows it in its field and in its list.
    expect(find.text('Shop app'), findsWidgets);
    expect(
      find.textContaining('0:03 · Pixel 9 · android 15 · app 1.0.0 · 1 screen'),
      findsOneWidget,
    );
    expect(repository.filters.single, isA<AllReplays>());

    await tester.tap(find.text('With errors'));
    await tester.pumpAndSettle();
    expect(repository.filters.last, isA<ReplaysWithErrors>());

    await tester.tap(find.text('User'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'User ID, exactly as the app sent it'),
      'someone-else',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(
      repository.filters.last,
      isA<ReplaysOfUser>().having(
        (f) => f.identity,
        'identity',
        'someone-else',
      ),
    );
    expect(find.text('No recordings match.'), findsOneWidget);

    await tester.tap(find.text('Screen'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Screen name, exactly'),
      '/home',
    );
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(
      repository.filters.last,
      isA<ReplaysWithScreen>().having((f) => f.screen, 'screen', '/home'),
    );
    expect(find.text('user-1'), findsOneWidget);
  });

  testWidgets('the player lists what happened, and goes to each moment', (
    tester,
  ) async {
    await start(tester);
    await openRecording(tester);

    expect(clock(tester), '0:00 / 0:03');
    // Events, and the rage tap found in the recording itself.
    for (final line in ['/home', 'Rage tap', 'Error: StateError']) {
      expect(find.text(line), findsOneWidget);
    }
    expect(find.text('0:02 · Bad state: no cart'), findsOneWidget);
    expect(find.text('0:02 · Item: Tea'), findsOneWidget);

    await tester.tap(find.text('Error: StateError'));
    await tester.pump();
    expect(clock(tester), '0:02 / 0:03');

    // The keyboard: left goes back 5 seconds, space plays and pauses.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(clock(tester), '0:00 / 0:03');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(clock(tester), '0:01 / 0:03');
    expect(find.byIcon(Icons.pause), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);

    // Back to the list.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('With errors'), findsOneWidget);
  });

  testWidgets('a link from a phone opens its moment once signed in', (
    tester,
  ) async {
    tester.platformDispatcher.defaultRouteNameTestValue =
        '/replays/$fixtureReplayId?t=1500';
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    await start(tester);

    expect(clock(tester), '0:01 / 0:03');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('With errors'), findsOneWidget);
  });

  testWidgets('a link to a recording nobody can see says so', (tester) async {
    tester.platformDispatcher.defaultRouteNameTestValue =
        '/replays/r-ffffffffffffffffffffffffffffffff';
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    await start(tester);

    expect(find.textContaining('does not exist'), findsOneWidget);
  });

  testWidgets('copies a link to the moment on screen', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await start(tester);
    await openRecording(tester);
    await tester.tap(find.text('Error: StateError'));
    await tester.pump();

    await tester.tap(find.byTooltip('Copy a link to this moment'));
    await tester.pump();
    expect(copied, endsWith('#/replays/$fixtureReplayId?t=2000'));
    expect(find.textContaining('Link to 0:02 copied'), findsOneWidget);
  });

  testWidgets('the user page has their recordings and events', (tester) async {
    await start(tester);
    await openRecording(tester);

    await tester.tap(find.text('User'));
    await tester.pumpAndSettle();

    expect(
      repository.filters.last,
      isA<ReplaysOfUser>().having((f) => f.identity, 'identity', 'user-1'),
    );
    expect(repository.askedUsers, ['u_acc-1:user-1']);
    expect(find.text('Recordings'), findsOneWidget);
    expect(find.text('Added To Cart'), findsOneWidget);

    // An event opens the recording at its moment.
    await tester.tap(find.byTooltip('Play this moment').first);
    await tester.pumpAndSettle();
    expect(clock(tester), '0:02 / 0:03');
  });
}
