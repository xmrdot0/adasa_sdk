import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../core/log.dart';
import 'masking.dart';
import 'native.dart';
import 'options.dart';
import 'segment.dart';
import 'surface.dart';

/// What hidden parts look like in a frame.
const maskColor = Color(0xFF9E9E9E);

/// Takes masked pictures of the screen.
class ScreenCapture {
  ScreenCapture({required this.native, MaskFinder? masks})
    : masks = masks ?? MaskFinder();

  final AdasaNative native;
  final MaskFinder masks;

  /// Call right after a frame, in a post-frame callback: the mask rectangles
  /// and the picture are then taken from the same frame, with no `await`
  /// between them, so scrolling cannot move a field out from under its mask.
  ///
  /// Null when there is nothing new, and when the frame is dropped: any
  /// problem while masking drops the whole frame.
  Future<CapturedFrame?> capture(
    CaptureSurface surface, {
    required int t,
    required int width,
    required int quality,
    required MaskLevel level,
    required bool fullScreen,
    String? previousHash,
  }) {
    final boundary = surface.boundary;
    final root = surface.rootElement;
    if (boundary == null ||
        root == null ||
        !boundary.attached ||
        !boundary.hasSize ||
        boundary.size.isEmpty) {
      return Future.value();
    }
    final size = boundary.size;
    final ratio = width / size.width;
    final w = (size.width * ratio).ceil();
    final h = (size.height * ratio).ceil();
    final MaskScan scan;
    Future<ui.Image>? shot;
    try {
      scan = fullScreen ? MaskScan.full : masks.scan(root, boundary, level);
      // Reads the layers now, before the first await inside toImage.
      if (!scan.fullScreen) shot = boundary.toImage(pixelRatio: ratio);
    } catch (error) {
      adasaDebug('Frame dropped while masking: $error');
      return Future.value();
    }
    return _finish(shot, scan, ratio, w, h, t, quality, previousHash);
  }

  Future<CapturedFrame?> _finish(
    Future<ui.Image>? shot,
    MaskScan scan,
    double ratio,
    int w,
    int h,
    int t,
    int quality,
    String? previousHash,
  ) async {
    ui.Image? raw;
    ui.Image? masked;
    try {
      raw = await shot;
      masked = paintMasks(raw, scan, ratio, w, h);
      final pixels = await masked.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (pixels == null) return null;
      final encoded = await native.encode(
        pixels.buffer.asUint8List(pixels.offsetInBytes, pixels.lengthInBytes),
        width: w,
        height: h,
        quality: quality,
        previousHash: previousHash,
        masked: scan.fullScreen,
      );
      if (encoded == null) return null;
      if (encoded.secure) {
        // A screen the app itself protects is hidden whole.
        return _finish(null, MaskScan.full, ratio, w, h, t, quality, null);
      }
      final data = encoded.data;
      if (data == null) return null; // Same as the frame before.
      return CapturedFrame(
        t: t,
        width: w,
        height: h,
        hash: encoded.hash,
        codec: encoded.codec,
        data: data,
      );
    } catch (error) {
      adasaDebug('Frame dropped: $error');
      return null;
    } finally {
      raw?.dispose();
      masked?.dispose();
    }
  }
}

/// [raw] with every rectangle of [scan] painted over, or a blank frame when
/// the whole screen is hidden or there is no picture.
@visibleForTesting
ui.Image paintMasks(ui.Image? raw, MaskScan scan, double ratio, int w, int h) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final paint = Paint()
    ..color = maskColor
    ..isAntiAlias = false;
  if (raw == null || scan.fullScreen) {
    canvas.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), paint);
  } else {
    canvas.drawImage(raw, Offset.zero, Paint());
    for (final r in scan.rects) {
      // Rounded outwards, and one pixel more, so no edge of a field shows.
      canvas.drawRect(
        Rect.fromLTRB(
          (r.left * ratio).floorToDouble() - 1,
          (r.top * ratio).floorToDouble() - 1,
          (r.right * ratio).ceilToDouble() + 1,
          (r.bottom * ratio).ceilToDouble() + 1,
        ),
        paint,
      );
    }
  }
  final picture = recorder.endRecording();
  try {
    return picture.toImageSync(w, h);
  } finally {
    picture.dispose();
  }
}

/// Ticks at the frame rate, and says each time whether Flutter drew anything
/// since the last capture, so a still screen costs nothing.
class FrameTicker {
  FrameTicker(this._onTick);

  final void Function(bool drawn) _onTick;
  static int _frames = 0;
  static int _appFrames = 0;
  static bool _forcing = false;
  static bool _counting = false;
  Timer? _timer;
  Duration? _interval;
  int _seen = -1;

  bool get isRunning => _timer != null;

  /// Frames the app drew, leaving out those only the SDK asked for to take a
  /// picture. Counted from the first [start].
  static int get appFrames => _appFrames;

  void start(Duration interval) {
    if (_timer != null && _interval == interval) return;
    _timer?.cancel();
    if (!_counting) {
      _counting = true;
      // Persistent callbacks cannot be removed, so there is only ever one.
      SchedulerBinding.instance.addPersistentFrameCallback((_) {
        _frames++;
        if (!_forcing) _appFrames++;
      });
    }
    _interval = interval;
    _timer = Timer.periodic(interval, (_) => _onTick(_frames != _seen));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Frames drawn until now have been captured.
  void markSeen() => _seen = _frames;

  /// Runs [action] right after the next frame, and asks for that frame.
  static void afterNextFrame(VoidCallback action) {
    final scheduler = SchedulerBinding.instance;
    // A frame the app had not asked for is only the SDK's.
    if (!scheduler.hasScheduledFrame) _forcing = true;
    scheduler.addPostFrameCallback((_) {
      _forcing = false;
      action();
    });
    scheduler.scheduleFrame();
  }
}
