import 'package:flutter/services.dart';

import '../core/log.dart';

/// A frame encoded by the platform, or what stopped it from being encoded.
class EncodedFrame {
  const EncodedFrame({
    required this.hash,
    required this.codec,
    this.data,
    this.secure = false,
  });

  /// Of the pixels that were sent, so an unchanged screen is kept once.
  final String hash;

  /// `webp` on Android, `jpeg` on iOS.
  final String codec;

  /// Null when the pixels are the same as the previous frame's.
  final Uint8List? data;

  /// The app protects this screen (Android's FLAG_SECURE): nothing was
  /// encoded.
  final bool secure;
}

/// What the phone says about where it is, read when a recording starts and
/// when the app comes back, since the network changes. None of it identifies
/// a person. Anything the phone does not say is null.
class PhoneContext {
  const PhoneContext({
    this.network,
    this.carrier,
    this.country,
    this.timeZone,
    this.store,
  });

  /// Keeps what makes sense of what the platform sent.
  factory PhoneContext.fromMap(Map<String, Object?> map) {
    String? text(String key) {
      final value = map[key];
      if (value is! String) return null;
      final trimmed = value.trim();
      if (trimmed.isEmpty) return null;
      return trimmed.length <= 64 ? trimmed : trimmed.substring(0, 64);
    }

    final network = text('network');
    final country = text('country')?.toUpperCase();
    return PhoneContext(
      network: networkKinds.contains(network) ? network : null,
      carrier: text('carrier'),
      country: country != null && RegExp(r'^[A-Z]{2}$').hasMatch(country)
          ? country
          : null,
      timeZone: text('timeZone'),
      store: text('store'),
    );
  }

  static const networkKinds = {
    'wifi',
    'cellular',
    'ethernet',
    'vpn',
    'other',
    'none',
  };

  /// One of [networkKinds]: `none` when offline.
  final String? network;

  /// The mobile network's name. Android only: iOS no longer tells apps.
  final String? carrier;

  /// ISO 3166 code of the mobile network's country, or else the SIM's.
  /// Android only.
  final String? country;

  /// IANA name, such as `Africa/Cairo`.
  final String? timeZone;

  /// Where the app was installed from: the store's package name on Android,
  /// such as `com.android.vending`; `testflight` or `app_store` on iOS.
  final String? store;
}

/// The small part done in Kotlin and Swift: image encoding off the UI thread,
/// a folder that is never backed up, time to finish uploads after the app
/// goes to the background, and the phone's network and time zone.
class AdasaNative {
  const AdasaNative();

  static const _channel = MethodChannel('io.adasa/sdk');
  static bool _warned = false;

  /// [rgba] is [width] × [height] pixels, 4 bytes each. Null on failure.
  ///
  /// [masked] says the frame is hidden whole already, so a protected screen
  /// needs no check.
  Future<EncodedFrame?> encode(
    Uint8List rgba, {
    required int width,
    required int height,
    required int quality,
    String? previousHash,
    bool masked = false,
  }) async {
    try {
      final result = await _channel.invokeMapMethod<String, Object?>(
        'encode',
        {
          'rgba': rgba,
          'width': width,
          'height': height,
          'quality': quality,
          'previousHash': previousHash,
          'masked': masked,
        },
      );
      if (result == null) return null;
      return EncodedFrame(
        hash: result['hash'] as String? ?? '',
        codec: result['codec'] as String? ?? 'webp',
        data: result['data'] as Uint8List?,
        secure: result['secure'] == true,
      );
    } catch (error) {
      if (!_warned) {
        _warned = true;
        adasaLog('Frames cannot be encoded on this device: $error');
      }
      return null;
    }
  }

  /// Where recordings wait to be sent. Null when there is none.
  Future<String?> storageDirectory() async {
    try {
      return await _channel.invokeMethod<String>('storageDirectory');
    } catch (error) {
      adasaLog('No folder for recordings, so none will be made: $error');
      return null;
    }
  }

  /// Null when the platform cannot say.
  Future<PhoneContext?> context() async {
    try {
      final result = await _channel.invokeMapMethod<String, Object?>(
        'context',
      );
      return result == null ? null : PhoneContext.fromMap(result);
    } catch (error) {
      adasaDebug('Network and time zone unavailable: $error');
      return null;
    }
  }

  Future<void> beginBackgroundWork() async {
    try {
      await _channel.invokeMethod<void>('beginBackgroundWork');
    } catch (_) {}
  }

  Future<void> endBackgroundWork() async {
    try {
      await _channel.invokeMethod<void>('endBackgroundWork');
    } catch (_) {}
  }
}
