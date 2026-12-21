import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../core/log.dart';
import '../replay/masking.dart';
import '../replay/surface.dart';

/// Wrap your whole app in this, around `MaterialApp`, so it can be recorded:
///
/// ```dart
/// runApp(AdasaRoot(child: MaterialApp(...)));
/// ```
///
/// Inside `MaterialApp.builder` works too. Only what is inside is recorded;
/// the debug mask overlay and the recording indicator are drawn outside it,
/// so they never show in a recording. Use one.
class AdasaRoot extends StatefulWidget {
  const AdasaRoot({super.key, required this.child});

  final Widget child;

  @override
  State<AdasaRoot> createState() => _AdasaRootState();
}

class _AdasaRootState extends State<AdasaRoot> implements CaptureSurface {
  final _boundaryKey = GlobalKey();
  final _masks = ValueNotifier<MaskScan?>(null);
  bool _attached = false;

  @override
  void initState() {
    super.initState();
    // After the first frame: the recorder may react at once, and nothing may
    // change while this frame is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = adasaSurface.value;
      if (current != null && current != this) {
        adasaLog('More than one AdasaRoot: only the first is recorded.');
        return;
      }
      _attached = true;
      adasaSurface.value = this;
    });
  }

  @override
  void dispose() {
    if (_attached && adasaSurface.value == this) adasaSurface.value = null;
    _masks.dispose();
    super.dispose();
  }

  @override
  RenderRepaintBoundary? get boundary {
    final object = _boundaryKey.currentContext?.findRenderObject();
    return object is RenderRepaintBoundary ? object : null;
  }

  @override
  Element? get rootElement => _boundaryKey.currentContext as Element?;

  @override
  void showMasks(MaskScan? scan) => _masks.value = scan;

  @override
  Widget build(BuildContext context) {
    // runApp puts a MediaQuery above everything, so this works outside
    // MaterialApp too.
    final top = MediaQuery.maybePaddingOf(context)?.top ?? 0;
    return Stack(
      textDirection: TextDirection.ltr,
      fit: StackFit.passthrough,
      children: [
        RepaintBoundary(
          key: _boundaryKey,
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (notification) {
              adasaScrollListener?.call(notification);
              return false;
            },
            child: widget.child,
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _OverlayPainter(_masks, adasaIndicator, top),
            ),
          ),
        ),
      ],
    );
  }
}

/// The debug overlay and the recording indicator. Repaints on its own, so
/// nothing is rebuilt when they change.
class _OverlayPainter extends CustomPainter {
  _OverlayPainter(this.masks, this.indicator, this.top)
    : super(repaint: Listenable.merge([masks, indicator]));

  final ValueNotifier<MaskScan?> masks;
  final ValueNotifier<bool> indicator;
  final double top;

  @override
  void paint(Canvas canvas, Size size) {
    final scan = masks.value;
    if (scan != null) {
      final fill = Paint()..color = const Color(0x66FF1744);
      final edge = Paint()
        ..color = const Color(0xFFFF1744)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      final rects = scan.fullScreen ? [Offset.zero & size] : scan.rects;
      for (final rect in rects) {
        canvas
          ..drawRect(rect, fill)
          ..drawRect(rect, edge);
      }
    }
    if (indicator.value) {
      canvas.drawCircle(
        Offset(size.width - 14, top + 14),
        5,
        Paint()..color = const Color(0xFFE53935),
      );
    }
  }

  @override
  bool shouldRepaint(_OverlayPainter oldDelegate) =>
      oldDelegate.masks != masks ||
      oldDelegate.indicator != indicator ||
      oldDelegate.top != top;
}
