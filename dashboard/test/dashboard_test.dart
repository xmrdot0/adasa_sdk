@TestOn('vm')
library;

import 'package:adasa_dashboard/ai/ai_settings.dart';
import 'package:adasa_dashboard/ai/settings_store.dart';
import 'package:adasa_dashboard/ai/summarizer.dart';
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
    bool summariesOn = false,
    AiSetup? ai,
    List<GestureItem>? gestures,
    List<EventItem> moreEvents = const [],
    Size size = const Size(1400, 900),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    repository = FakeRepository(
      admin: admin,
      summariesOn: summariesOn,
      gestures: gestures,
      moreEvents: moreEvents,
    );
    await tester.pumpWidget(
      DashboardApp(auth: FakeAuth(uid), repository: repository, ai: ai),
    );
    await tester.pumpAndSettle();
  }

  /// AI summaries by [model] behind an admin's own key, and [apiKey] already
  /// given.
  AiSetup aiWith(FakeSummarizer model, {String? apiKey}) {
    final settings = AiSettings(MemoryStore());
    if (apiKey != null) {
      settings.save(apiKey: apiKey, language: SummaryLanguage.arabic);
    }
    return (settings: settings, model: ownKeyModel(model));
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
    // A table, with room for one.
    for (final cell in [
      'Friction tags',
      'user-1',
      '#3',
      '3s',
      'Egypt',
      'Android 15',
      '1.0.0 (7)',
      'Error',
      'UI freeze',
    ]) {
      expect(find.text(cell), findsOneWidget, reason: cell);
    }
    expect(find.byTooltip('From the time zone'), findsOneWidget);
    expect(repository.filters.single, isA<AllReplays>());

    // By problem: errors first.
    await tester.tap(find.text('Problems'));
    await tester.pumpAndSettle();
    expect(repository.filters.last, isA<ReplaysWithErrors>());
    await tester.tap(find.byType(DropdownButton<Problem>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dead tap').last);
    await tester.pumpAndSettle();
    expect(
      repository.filters.last,
      isA<ReplaysWithFriction>().having((f) => f.tag, 'tag', 'dead_tap'),
    );
    expect(find.text('No recordings match.'), findsOneWidget);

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

  testWidgets('a narrow window lists recordings, with their problems', (
    tester,
  ) async {
    await start(tester, size: const Size(800, 900));
    expect(
      find.textContaining(
        '0:03 · Pixel 9 · android 15 · app 1.0.0 (7) · 1 screen',
      ),
      findsOneWidget,
    );
    expect(find.text('Friction tags'), findsNothing);
    expect(find.text('UI freeze'), findsOneWidget);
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
    expect(find.text('0:02.0 · Bad state: no cart'), findsOneWidget);
    expect(find.text('0:02.5 · Item: Tea'), findsOneWidget);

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
    expect(find.text('Problems'), findsOneWidget);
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
    expect(find.text('Problems'), findsOneWidget);
  });

  testWidgets('the gestures a phone named are on the timeline', (tester) async {
    await start(
      tester,
      gestures: const [
        GestureItem(t: 400, kind: 'tap', x: 10, y: 10, ms: 60),
        GestureItem(t: 2600, kind: 'swipe_left', x: 300, y: 400, ms: 200),
      ],
      moreEvents: const [
        EventItem(
          id: 'f1',
          type: 'event',
          name: 'UI Freeze',
          replayMs: 2100,
          props: {'ms': 1500, 'screen': '/home'},
        ),
      ],
    );
    await openRecording(tester);

    expect(find.text('Single tap'), findsOneWidget);
    expect(find.text('0:00.4'), findsOneWidget);
    expect(find.text('Swipe left'), findsOneWidget);
    expect(find.text('0:02.1 · Stopped answering for 1.5 s'), findsOneWidget);
    // Such a phone finds rage taps itself: none was sent here.
    expect(find.text('Rage tap'), findsNothing);

    await tester.tap(find.text('Swipe left'));
    await tester.pump();
    expect(clock(tester), '0:02 / 0:03');
  });

  testWidgets('the journey goes screen by screen, and to each moment', (
    tester,
  ) async {
    await start(tester);
    await openRecording(tester);
    await tester.tap(find.text('Journey'));
    await tester.pumpAndSettle();

    expect(find.textContaining(' of 30 days'), findsOneWidget);
    expect(find.textContaining('Session #3'), findsOneWidget);
    expect(find.text('3s · playing'), findsOneWidget);
    // Its one screen, how long it was on, and what happened on it.
    expect(find.text('/home'), findsOneWidget);
    expect(find.text('2s'), findsOneWidget);
    for (final line in ['Rage tap', 'Error: StateError', 'Added To Cart']) {
      expect(find.text(line), findsOneWidget, reason: line);
    }
    expect(
      repository.filters.last,
      isA<ReplaysOfUser>().having((f) => f.identity, 'identity', 'user-1'),
    );

    await tester.tap(find.text('Added To Cart'));
    await tester.pump();
    expect(clock(tester), '0:02 / 0:03');

    // By month: the same session.
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    expect(find.text('/home'), findsOneWidget);
  });

  testWidgets('the properties of a session, and a search through them', (
    tester,
  ) async {
    await start(tester);
    await openRecording(tester);
    await tester.tap(find.text('Properties'));
    await tester.pumpAndSettle();

    final list = find
        .descendant(
          of: find.byType(TabBarView),
          matching: find.byType(Scrollable),
        )
        .last;
    for (final value in [
      'user-1',
      'Gold',
      '#3 on this install',
      '1.0.0 (7)',
      'release',
      'Google Play',
      'Flutter 0.2.0',
      'Google Pixel 9',
      'Android 15',
      'ar-EG',
      'Africa/Cairo',
      'Wi-Fi',
      'Egypt (from the time zone)',
    ]) {
      await tester.scrollUntilVisible(find.text(value), 100, scrollable: list);
      expect(find.text(value), findsOneWidget, reason: value);
    }
    expect(find.text('Network & location'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Search properties'),
      'gold',
    );
    await tester.pump();
    expect(find.text('Plan'), findsOneWidget);
    expect(find.text('Custom user properties'), findsOneWidget);
    expect(find.text('Network & location'), findsNothing);

    // Kept while another tab shows.
    await tester.tap(find.text('Timeline'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Properties'));
    await tester.pumpAndSettle();
    expect(find.text('Network & location'), findsNothing);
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

  testWidgets('the events page lists events, by name, and plays a moment', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.text('Events'));
    await tester.pumpAndSettle();

    expect(repository.watchedNames, [null]);
    for (final name in ['Screen Viewed', 'Error', 'Added To Cart']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(
      find.textContaining('user-1 · Pixel 9 · android 15'),
      findsNWidgets(3),
    );

    await tester.enterText(
      find.widgetWithText(TextField, 'Exact event name, then Enter'),
      ' Error ',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(repository.watchedNames.last, 'Error');
    expect(find.text('Added To Cart'), findsNothing);

    // Opened, it shows what the event carried, and goes to its moment.
    await tester.tap(find.text('Error'));
    await tester.pumpAndSettle();
    expect(find.text('Bad state: no cart'), findsOneWidget);
    await tester.tap(find.text('Play this moment'));
    await tester.pumpAndSettle();
    expect(clock(tester), '0:02 / 0:03');
  });

  testWidgets('the player summarizes a recording once, and keeps it', (
    tester,
  ) async {
    final model = FakeSummarizer();
    await start(tester, summariesOn: true, ai: aiWith(model, apiKey: 'sk-1'));
    await openRecording(tester);

    expect(find.text('AI summary'), findsOneWidget);
    expect(find.text(model.text), findsOneWidget);
    expect(model.timelines, hasLength(1));
    expect(repository.saved?.text, model.text);

    // Opened again, the saved one shows.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await openRecording(tester);
    expect(find.text(model.text), findsOneWidget);
    expect(model.timelines, hasLength(1));
  });

  testWidgets('no summary for an app whose owner has not agreed', (
    tester,
  ) async {
    final model = FakeSummarizer();
    await start(tester, ai: aiWith(model, apiKey: 'sk-1'));
    await openRecording(tester);

    expect(find.text('AI summaries are off for this app.'), findsOneWidget);
    expect(model.timelines, isEmpty);
  });

  testWidgets('the key is given in AI summaries, and goes on sign out', (
    tester,
  ) async {
    final model = FakeSummarizer();
    final ai = aiWith(model);
    await start(tester, summariesOn: true, ai: ai);
    await openRecording(tester);
    expect(find.textContaining('Add your Anthropic API key'), findsOneWidget);

    await tester.tap(find.text('Set up'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Your Anthropic API key'),
      'sk-ant-secret-1234',
    );
    await tester.tap(find.text('English'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(ai.settings.apiKey, 'sk-ant-secret-1234');
    expect(find.text(model.text), findsOneWidget);
    expect(model.languages, [SummaryLanguage.english]);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sign out'));
    await tester.pumpAndSettle();
    expect(ai.settings.apiKey, isNull);
  });

  testWidgets('the backend\'s model summarizes with no key to give', (
    tester,
  ) async {
    final model = FakeSummarizer();
    final ai = (
      settings: AiSettings(MemoryStore()),
      model: backendModel(model),
    );
    await start(tester, summariesOn: true, ai: ai);
    await openRecording(tester);

    expect(find.text(model.text), findsOneWidget);
    expect(find.byTooltip('Summarize again'), findsOneWidget);

    // The settings name the model and its terms, and ask for no key.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('AI summaries'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Gemini, by Google'), findsOneWidget);
    expect(find.text('Free tier: test recordings only.'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      findsNothing,
    );
    expect(find.text('Remove key'), findsNothing);

    await tester.tap(find.text('English'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(ai.settings.language, SummaryLanguage.english);
  });
}
