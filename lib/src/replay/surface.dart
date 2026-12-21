import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'masking.dart';

/// What `AdasaRoot` gives the recorder: the area to capture, and a place to
/// show what is hidden.
abstract interface class CaptureSurface {
  RenderRepaintBoundary? get boundary;

  /// The element of [boundary]. Masking walks the elements under it.
  Element? get rootElement;

  /// Paints what is hidden in red, for `Adasa.showMaskOverlay`. Null clears.
  void showMasks(MaskScan? scan);
}

/// The `AdasaRoot` on screen. Only one is recorded.
final adasaSurface = ValueNotifier<CaptureSurface?>(null);

/// True while the recording indicator should show.
final adasaIndicator = ValueNotifier<bool>(false);

/// Scrolling seen by `AdasaRoot`.
void Function(ScrollUpdateNotification notification)? adasaScrollListener;

/// Screens named by `AdasaNavigatorObserver`.
void Function(String screenName)? adasaScreenListener;
