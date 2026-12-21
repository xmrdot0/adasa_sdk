/// What the backend is told about one finished piece of a recording, beside
/// the `.adz` file itself. Kept next to the file while it waits to be sent.
class AdasaSegmentInfo {
  const AdasaSegmentInfo({
    required this.replayId,
    required this.seq,
    required this.sessionId,
    required this.anonId,
    required this.deviceId,
    required this.replayStartTs,
    required this.startTs,
    required this.endTs,
    required this.frames,
    required this.bytes,
    required this.codec,
    required this.width,
    required this.height,
    required this.platform,
    this.identity,
    this.osVersion,
    this.model,
    this.appVersion,
    this.screens = const [],
    this.errors = 0,
  });

  /// `r-` and 32 hex.
  final String replayId;

  /// 0, 1, 2... in the order the segments were recorded.
  final int seq;
  final String sessionId;
  final String anonId;
  final String deviceId;
  final String? identity;

  /// Milliseconds since 1970 on the phone's clock: when the recording began,
  /// and the first and last moment of this segment.
  final int replayStartTs;
  final int startTs;
  final int endTs;
  final int frames;

  /// Size of the `.adz` file.
  final int bytes;

  /// `webp` or `jpeg`.
  final String codec;

  /// Size of the frames in pixels.
  final int width;
  final int height;
  final String platform;
  final String? osVersion;
  final String? model;
  final String? appVersion;

  /// Screens shown during this segment.
  final List<String> screens;

  /// Errors recorded during this segment.
  final int errors;

  Map<String, Object?> toJson() => {
    'replayId': replayId,
    'seq': seq,
    'sessionId': sessionId,
    'anonId': anonId,
    'deviceId': deviceId,
    'identity': identity,
    'replayStartTs': replayStartTs,
    'startTs': startTs,
    'endTs': endTs,
    'frames': frames,
    'bytes': bytes,
    'codec': codec,
    'w': width,
    'h': height,
    'platform': platform,
    'osVersion': osVersion,
    'model': model,
    'appVersion': appVersion,
    'screens': screens,
    'errors': errors,
  };

  /// Null when [json] is not a segment written by this SDK.
  static AdasaSegmentInfo? fromJson(Object? json) {
    if (json is! Map) return null;
    try {
      return AdasaSegmentInfo(
        replayId: json['replayId'] as String,
        seq: json['seq'] as int,
        sessionId: json['sessionId'] as String,
        anonId: json['anonId'] as String,
        deviceId: json['deviceId'] as String,
        identity: json['identity'] as String?,
        replayStartTs: json['replayStartTs'] as int,
        startTs: json['startTs'] as int,
        endTs: json['endTs'] as int,
        frames: json['frames'] as int,
        bytes: json['bytes'] as int,
        codec: json['codec'] as String,
        width: json['w'] as int,
        height: json['h'] as int,
        platform: json['platform'] as String,
        osVersion: json['osVersion'] as String?,
        model: json['model'] as String?,
        appVersion: json['appVersion'] as String?,
        screens: [...(json['screens'] as List? ?? const []).cast<String>()],
        errors: json['errors'] as int? ?? 0,
      );
    } catch (_) {
      return null;
    }
  }
}
