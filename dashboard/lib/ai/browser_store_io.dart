import 'settings_store.dart';

/// Off the web (tests), nothing outlives the app.
SettingsStore browserStore() => MemoryStore();
