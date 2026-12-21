import 'package:shared_preferences/shared_preferences.dart';

/// The little the SDK has to remember between app launches. Recordings are
/// kept apart, in files (`SegmentQueue`).
abstract interface class AdasaStorage {
  String? read(String key);

  /// A null [value] removes the key. Later reads see the change immediately.
  void write(String key, String? value);
}

class PreferencesStorage implements AdasaStorage {
  PreferencesStorage._(this._preferences);

  static const anonIdKey = 'adasa.anonId';
  static const identityKey = 'adasa.identity';
  static const deviceIdKey = 'adasa.deviceId';
  static const optOutKey = 'adasa.optOut'; // 'all' or 'system'
  static const statsKey = 'adasa.stats';
  static const consentKey = 'adasa.consent'; // 'granted' or 'denied'
  static const configKey = 'adasa.config';
  static const configFetchedKey = 'adasa.configFetched';

  static Future<PreferencesStorage> load() async {
    return PreferencesStorage._(
      await SharedPreferencesWithCache.create(
        cacheOptions: const SharedPreferencesWithCacheOptions(
          allowList: {
            anonIdKey,
            identityKey,
            deviceIdKey,
            optOutKey,
            statsKey,
            consentKey,
            configKey,
            configFetchedKey,
          },
        ),
      ),
    );
  }

  final SharedPreferencesWithCache _preferences;

  @override
  String? read(String key) => _preferences.getString(key);

  @override
  void write(String key, String? value) {
    if (value == null) {
      _preferences.remove(key);
    } else {
      _preferences.setString(key, value);
    }
  }
}
