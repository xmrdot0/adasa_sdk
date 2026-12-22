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
    this.sessionNumber,
    this.osVersion,
    this.model,
    this.brand,
    this.language,
    this.appVersion,
    this.appBuild,
    this.buildMode,
    this.store,
    this.network,
    this.carrier,
    this.country,
    this.timeZone,
    this.screens = const [],
    this.errors = 0,
    this.gestures = const [],
    this.friction = const [],
  });

  /// `r-` and 32 hex.
  final String replayId;

  /// 0, 1, 2... in the order the segments were recorded.
  final int seq;
  final String sessionId;

  /// 1 for the first visit on this install, 2 for the next...
  final int? sessionNumber;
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
  final String? brand;

  /// Language tag of the phone, such as `ar-SA`.
  final String? language;
  final String? appVersion;
  final String? appBuild;

  /// `debug`, `profile` or `release`.
  final String? buildMode;

  /// What the phone said when the segment closed: see `PhoneContext`.
  final String? store;
  final String? network;
  final String? carrier;
  final String? country;
  final String? timeZone;

  /// Screens shown during this segment.
  final List<String> screens;

  /// Errors recorded during this segment.
  final int errors;

  /// What the fingers did, as `Gesture.toJson` writes it.
  final List<Map<String, Object>> gestures;

  /// Problems in the recording so far: `rage_tap`, `dead_tap`, `ui_freeze`,
  /// `rage_quit`. Every segment carries all of them, so one that is lost
  /// takes none away.
  final List<String> friction;

  Map<String, Object?> toJson() => {
    'replayId': replayId,
    'seq': seq,
    'sessionId': sessionId,
    'anonId': anonId,
    'deviceId': deviceId,
    'identity': identity,
    'sessionNumber': sessionNumber,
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
    'brand': brand,
    'language': language,
    'appVersion': appVersion,
    'appBuild': appBuild,
    'buildMode': buildMode,
    'store': store,
    'network': network,
    'carrier': carrier,
    'country': country,
    'timeZone': timeZone,
    'screens': screens,
    'errors': errors,
    'gestures': gestures,
    'friction': friction,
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
        sessionNumber: json['sessionNumber'] as int?,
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
        brand: json['brand'] as String?,
        language: json['language'] as String?,
        appVersion: json['appVersion'] as String?,
        appBuild: json['appBuild'] as String?,
        buildMode: json['buildMode'] as String?,
        store: json['store'] as String?,
        network: json['network'] as String?,
        carrier: json['carrier'] as String?,
        country: json['country'] as String?,
        timeZone: json['timeZone'] as String?,
        screens: [...(json['screens'] as List? ?? const []).cast<String>()],
        errors: json['errors'] as int? ?? 0,
        // Segments queued by an older version have neither.
        gestures: [
          for (final gesture in json['gestures'] as List? ?? const [])
            Map<String, Object>.from(gesture as Map),
        ],
        friction: [...(json['friction'] as List? ?? const []).cast<String>()],
      );
    } catch (_) {
      return null;
    }
  }
}
