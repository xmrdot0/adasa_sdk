import 'package:flutter/widgets.dart';

import 'settings_store.dart';
import 'summarizer.dart';

/// The language summaries are written in and, for a model that takes one,
/// the admin's own API key. Kept in this browser only: the key is never sent
/// to the dashboard's server, only to the model's.
class AiSettings extends ChangeNotifier {
  AiSettings(this._store);

  final SettingsStore _store;

  static const _keyName = 'adasa.ai.apiKey';
  static const _languageName = 'adasa.ai.language';

  /// Null until the admin gives one.
  String? get apiKey {
    final key = _store.read(_keyName)?.trim();
    return key == null || key.isEmpty ? null : key;
  }

  SummaryLanguage get language =>
      SummaryLanguage.fromCode(_store.read(_languageName));

  /// An empty [apiKey] removes it.
  void save({required String apiKey, required SummaryLanguage language}) {
    final key = apiKey.trim();
    _store.write(_keyName, key.isEmpty ? null : key);
    _store.write(_languageName, language.code);
    notifyListeners();
  }

  void forgetKey() {
    if (apiKey == null) return;
    _store.write(_keyName, null);
    notifyListeners();
  }
}

/// Gives every page the AI settings, and the model to call with them. Without
/// one, the dashboard has no AI summaries.
class AiScope extends InheritedNotifier<AiSettings> {
  const AiScope({
    super.key,
    required AiSettings settings,
    required this.model,
    required super.child,
  }) : super(notifier: settings);

  final SummaryModel model;

  AiSettings get settings => notifier!;

  static AiScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AiScope>();
}
