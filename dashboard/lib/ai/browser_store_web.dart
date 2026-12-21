import 'package:web/web.dart' as web;

import 'settings_store.dart';

/// This browser's local storage, which only pages of this site can read.
/// Memory when the browser refuses storage, as some private windows do.
SettingsStore browserStore() {
  try {
    final storage = web.window.localStorage;
    storage.length;
    return _LocalStore(storage);
  } catch (_) {
    return MemoryStore();
  }
}

class _LocalStore implements SettingsStore {
  _LocalStore(this._storage);

  final web.Storage _storage;

  @override
  String? read(String name) => _storage.getItem(name);

  @override
  void write(String name, String? value) {
    if (value == null) {
      _storage.removeItem(name);
    } else {
      _storage.setItem(name, value);
    }
  }
}
