import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'options.dart';
import 'sensitive_text.dart';

/// Painted over everything `AdasaMask` wraps.
class RenderAdasaMask extends RenderProxyBox {}

/// In [MaskLevel.custom], what this wraps is not masked, except password
/// fields, platform views and `AdasaMask`.
class RenderAdasaUnmask extends RenderProxyBox {}

/// What to paint over in one frame, in the coordinates of the captured area.
class MaskScan {
  const MaskScan(this.rects, {this.fullScreen = false});

  /// The whole screen is hidden: no picture of it is taken at all.
  static const full = MaskScan([], fullScreen: true);

  final List<Rect> rects;
  final bool fullScreen;

  bool sameAs(MaskScan? other) {
    if (other == null || other.fullScreen != fullScreen) return false;
    if (other.rects.length != rects.length) return false;
    for (var i = 0; i < rects.length; i++) {
      if (other.rects[i] != rects[i]) return false;
    }
    return true;
  }
}

/// Things that never show in `toImage`: web views, maps, video, native
/// payment screens. Their place is painted over so the frame doesn't look
/// empty there.
bool isPlatformView(Object target) =>
    target is PlatformViewRenderBox ||
    target is RenderAndroidView ||
    target is RenderDarwinPlatformView ||
    target is TextureBox;

/// Finds what must be hidden on screen.
///
/// Walks the elements that are on stage only: the routes under the top one,
/// the hidden tabs of an `IndexedStack` and list items scrolled out of view
/// are skipped, as `find.byType(skipOffstage: true)` does in tests. Throws on
/// anything unexpected, and the caller then drops the frame.
class MaskFinder {
  final _sensitive = Expando<bool>();

  MaskScan scan(Element root, RenderBox area, MaskLevel level) {
    final rects = <Rect>[];
    final bounds = Offset.zero & area.size;

    void add(RenderBox box) {
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(area),
        Offset.zero & box.size,
      ).intersect(bounds);
      if (!rect.isEmpty) rects.add(rect);
    }

    void visit(Element element, bool unmasked) {
      if (element is RenderObjectElement) {
        final object = element.renderObject;
        if (object is RenderBox && object.attached && object.hasSize) {
          if (object is RenderAdasaMask ||
              isPlatformView(object) ||
              (object is RenderEditable && object.obscureText)) {
            add(object);
            return; // Nothing inside needs checking.
          }
          if (object is RenderAdasaUnmask && level == MaskLevel.custom) {
            unmasked = true;
          }
          if (!unmasked && _hides(object, level)) {
            add(object);
            return;
          }
        }
      }
      element.debugVisitOnstageChildren((child) => visit(child, unmasked));
    }

    root.debugVisitOnstageChildren((child) => visit(child, false));
    return MaskScan(rects);
  }

  bool _hides(RenderBox object, MaskLevel level) {
    if (object is RenderEditable) return true; // Every text field.
    if (level == MaskLevel.strict) {
      return object is RenderParagraph ||
          object is RenderImage ||
          (object is RenderCustomPaint &&
              (object.painter != null || object.foregroundPainter != null)) ||
          (object is RenderDecoratedBox &&
              object.decoration is BoxDecoration &&
              (object.decoration as BoxDecoration).image != null);
    }
    return object is RenderParagraph && isSensitiveParagraph(object);
  }

  /// Remembered per text, so an unchanged screen isn't checked again.
  bool isSensitiveParagraph(RenderParagraph paragraph) {
    final span = paragraph.text;
    return _sensitive[span] ??= containsSensitiveText(
      span.toPlainText(includeSemanticsLabels: false),
    );
  }

  /// Whether a finger at [position] is on something hidden, or within
  /// [touchMargin] of it, so the touch is left out of the recording: taps on
  /// a hidden keypad would give the code away. True when it cannot tell.
  ///
  /// [MaskLevel.strict] counts as balanced here, so taps on ordinary text and
  /// buttons still show.
  bool isHiddenAt(
    Element root,
    RenderBox area,
    Offset position,
    MaskLevel level,
  ) {
    try {
      final rules = level == MaskLevel.strict ? MaskLevel.balanced : level;
      return scan(
        root,
        area,
        rules,
      ).rects.any((rect) => rect.inflate(touchMargin).contains(position));
    } catch (_) {
      return true;
    }
  }

  /// Logical pixels around a hidden thing where touches are left out too.
  static const touchMargin = 8.0;
}
