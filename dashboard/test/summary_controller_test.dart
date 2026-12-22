@TestOn('vm')
library;

import 'package:adasa_dashboard/ai/ai_settings.dart';
import 'package:adasa_dashboard/ai/settings_store.dart';
import 'package:adasa_dashboard/ai/summarizer.dart';
import 'package:adasa_dashboard/ai/summary_controller.dart';
import 'package:adasa_dashboard/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late FakeRepository repository;
  late FakeSummarizer model;
  late AiSettings settings;
  final keys = <String>[];

  setUp(() {
    repository = FakeRepository(summariesOn: true);
    model = FakeSummarizer();
    settings = AiSettings(MemoryStore());
    keys.clear();
  });

  /// Claude-like, with the admin's key, unless [summaries] says otherwise.
  SummaryController controller({SummaryModel? summaries}) {
    final summary = SummaryController(
      repository: repository,
      replay: FakeRepository.item,
      settings: settings,
      model: summaries ?? ownKeyModel(model, keys: keys),
    );
    addTearDown(summary.dispose);
    return summary;
  }

  test('shows a saved summary without asking the model', () async {
    repository.saved = const SummaryItem(
      text: 'Saved before.',
      model: 'claude-haiku-5-5',
      language: 'ar',
    );
    settings.save(apiKey: 'sk-1', language: SummaryLanguage.arabic);
    final summary = controller();
    await summary.load();

    expect(summary.stage, SummaryStage.ready);
    expect(summary.summary!.text, 'Saved before.');
    expect(model.timelines, isEmpty);
  });

  test('reads no file from a phone that names gestures', () async {
    repository = FakeRepository(
      summariesOn: true,
      gestures: const [
        GestureItem(t: 300, kind: 'tap'),
        GestureItem(t: 800, kind: 'swipe_left'),
      ],
    );
    settings.save(apiKey: 'sk-1', language: SummaryLanguage.english);
    final summary = controller();
    await summary.load();

    expect(summary.stage, SummaryStage.ready);
    expect(model.timelines.single, contains('Taps: 1.'));
    expect(repository.filesRead, 0);
  });

  test('sends nothing for an app whose owner has not agreed', () async {
    repository.summariesOn = false;
    settings.save(apiKey: 'sk-1', language: SummaryLanguage.arabic);
    final summary = controller();
    await summary.load();

    expect(summary.stage, SummaryStage.off);
    expect(model.timelines, isEmpty);
    expect(keys, isEmpty);
  });

  test('waits for a key, then writes once and saves it', () async {
    final summary = controller();
    await summary.load();
    expect(summary.stage, SummaryStage.needsKey);

    settings.save(apiKey: ' sk-ant-1 ', language: SummaryLanguage.english);
    await pumpEventQueue();

    expect(summary.stage, SummaryStage.ready);
    expect(keys, ['sk-ant-1']);
    expect(model.languages, [SummaryLanguage.english]);
    expect(repository.saved?.text, model.text);
    expect(repository.saved?.model, 'fake-model');
    expect(repository.saved?.language, 'en');

    // The timeline has the recording's own taps, not only the events.
    final timeline = model.timelines.single;
    expect(timeline, contains('Screen /home ('));
    expect(timeline, contains('Rage tap'));
    expect(timeline, contains('Error: StateError: Bad state: no cart'));
    expect(timeline, isNot(contains('user-1')));
  });

  test('a model the backend runs writes without any key', () async {
    final summary = controller(summaries: backendModel(model));
    expect(summary.canWrite, isTrue);
    await summary.load();

    expect(summary.stage, SummaryStage.ready);
    expect(settings.apiKey, isNull);
    expect(model.languages, [SummaryLanguage.arabic]);
    expect(repository.saved?.text, model.text);
  });

  test('a model that fails can be tried again', () async {
    settings.save(apiKey: 'sk-1', language: SummaryLanguage.arabic);
    model.failure = const SummaryFailure('Anthropic is busy.');
    final summary = controller();
    await summary.load();

    expect(summary.stage, SummaryStage.failed);
    expect('${summary.error}', 'Anthropic is busy.');
    expect(repository.saved, isNull);

    model.failure = null;
    await summary.write();
    expect(summary.stage, SummaryStage.ready);
    expect(repository.saved, isNotNull);
  });

  test('a summary that could not be saved still shows', () async {
    settings.save(apiKey: 'sk-1', language: SummaryLanguage.arabic);
    repository.saveError = StateError('permission-denied');
    final summary = controller();
    await summary.load();

    expect(summary.stage, SummaryStage.ready);
    expect(summary.summary!.text, model.text);
    expect('${summary.saveError}', contains('permission-denied'));
  });
}
