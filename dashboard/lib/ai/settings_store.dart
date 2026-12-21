/// Where the AI settings are kept: this browser, or memory in tests.
library;

export 'browser_store_io.dart'
    if (dart.library.js_interop) 'browser_store_web.dart';

abstract interface class SettingsStore {
  String? read(String name);

  /// Null removes it.
  void write(String name, String? value);
}

class MemoryStore implements SettingsStore {
  final _values = <String, String>{};

  @override
  String? read(String name) => _values[name];

  @override
  void write(String name, String? value) {
    if (value == null) {
      _values.remove(name);
    } else {
      _values[name] = value;
    }
  }
}
