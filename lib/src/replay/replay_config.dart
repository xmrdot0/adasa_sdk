import 'options.dart';

/// The recording settings from the server: phase 1's `GET /v1/config`.
/// Anything missing or out of range falls back to the default.
class ReplayConfig {
  const ReplayConfig({
    this.record = true,
    this.kill = false,
    this.sampleRate,
    this.maskLevel,
    this.maxFps = 1,
    this.width = 360,
    this.quality = 30,
    this.segmentSeconds = 30,
    this.wifiOnly = false,
  });

  /// False stops recording for this app.
  final bool record;

  /// True stops recording at once, whatever else is set.
  final bool kill;

  /// Null when the server leaves it to the app's code.
  final double? sampleRate;
  final MaskLevel? maskLevel;

  /// Frames per second, at most. 1 or 2.
  final int maxFps;

  /// Width of a frame in pixels.
  final int width;

  /// Image quality, 10 to 90.
  final int quality;

  /// A segment closes after this long.
  final int segmentSeconds;

  /// Upload on Wi-Fi only. Read, but not applied before phase 1.
  final bool wifiOnly;

  factory ReplayConfig.fromJson(Map<String, Object?> json) {
    int whole(String key, int fallback, int min, int max) {
      final value = json[key];
      return value is num && value.isFinite
          ? value.round().clamp(min, max)
          : fallback;
    }

    final rate = json['sampleRate'];
    final level = json['maskLevel'];
    return ReplayConfig(
      record: json['record'] != false,
      kill: json['kill'] == true,
      sampleRate: rate is num && rate.isFinite
          ? rate.toDouble().clamp(0.0, 1.0)
          : null,
      maskLevel: MaskLevel.values.where((l) => l.name == level).firstOrNull,
      maxFps: whole('maxFps', 1, 1, 2),
      width: whole('width', 360, 240, 480),
      quality: whole('quality', 30, 10, 90),
      segmentSeconds: whole('segmentSec', 30, 5, 60),
      wifiOnly: json['wifiOnly'] == true,
    );
  }
}
