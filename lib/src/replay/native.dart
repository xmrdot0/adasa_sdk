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

/// The small part done in Kotlin and Swift: image encoding off the UI thread,
/// a folder that is never backed up, and time to finish uploads after the
/// app goes to the background.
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
