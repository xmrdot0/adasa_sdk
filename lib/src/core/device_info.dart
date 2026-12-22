import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'log.dart';

const _maxLength = 64;

/// How the app was built: `debug`, `profile` or `release`.
const currentBuildMode = kReleaseMode
    ? 'release'
    : kProfileMode
    ? 'profile'
    : 'debug';

/// What is known about the phone and the app, read once at startup.
/// None of it identifies a person. The random install ID is kept apart.
class AdasaDeviceInfo {
  const AdasaDeviceInfo({
    required this.os,
    this.osVersion,
    this.model,
    this.brand,
    this.isPhysical,
    this.language,
    this.timezoneName,
    this.timezoneOffsetMinutes,
    this.appVersion,
    this.appBuild,
    this.appId,
    this.buildMode = currentBuildMode,
  });

  /// `android`, `iOS` or `web`, as Flutter names the platform.
  final String os;
  final String? osVersion;

  /// Android: the model, such as `SM-S921B`. iOS: the hardware code, such as
  /// `iPhone17,1`.
  final String? model;
  final String? brand;

  /// False on simulators and emulators.
  final bool? isPhysical;

  /// Language tag of the device, such as `ar-SA`.
  final String? language;
  final String? timezoneName;
  final int? timezoneOffsetMinutes;
  final String? appVersion;
  final String? appBuild;

  /// Package name on Android, bundle ID on iOS.
  final String? appId;

  /// `debug`, `profile` or `release`.
  final String buildMode;
}

/// Reads the device and app details. Never throws: what cannot be read is
/// left out.
Future<AdasaDeviceInfo> readDeviceInfo() async {
  String? osVersion, model, brand;
  bool? isPhysical;
  try {
    final plugin = DeviceInfoPlugin();
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        final info = await plugin.androidInfo.timeout(
          const Duration(seconds: 5),
        );
        osVersion = info.version.release;
        model = info.model;
        brand = info.manufacturer;
        isPhysical = info.isPhysicalDevice;
      case TargetPlatform.iOS:
        final info = await plugin.iosInfo.timeout(const Duration(seconds: 5));
        osVersion = info.systemVersion;
        model = info.utsname.machine;
        brand = 'Apple';
        isPhysical = info.isPhysicalDevice;
      default:
        break;
    }
  } catch (error) {
    adasaLog('Device details unavailable: $error');
  }

  String? appVersion, appBuild, appId;
  try {
    final app = await PackageInfo.fromPlatform().timeout(
      const Duration(seconds: 5),
    );
    appVersion = app.version;
    appBuild = app.buildNumber;
    appId = app.packageName;
  } catch (error) {
    adasaLog('App details unavailable: $error');
  }

  final now = DateTime.now();
  return AdasaDeviceInfo(
    os: kIsWeb ? 'web' : defaultTargetPlatform.name,
    osVersion: _clean(osVersion),
    model: _clean(model),
    brand: _clean(brand),
    isPhysical: isPhysical,
    language: _clean(PlatformDispatcher.instance.locale.toLanguageTag()),
    timezoneName: _clean(now.timeZoneName),
    timezoneOffsetMinutes: now.timeZoneOffset.inMinutes,
    appVersion: _clean(appVersion),
    appBuild: _clean(appBuild),
    appId: _clean(appId),
  );
}

/// Empty becomes null, and long values are cut to what the rules accept.
String? _clean(String? value) {
  final text = value?.trim();
  if (text == null || text.isEmpty) return null;
  return text.length <= _maxLength ? text : text.substring(0, _maxLength);
}
