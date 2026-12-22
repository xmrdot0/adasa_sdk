import 'package:flutter/material.dart';

import '../data/models.dart';
import '../replay/player_controller.dart';
import '../replay/timeline.dart';
import 'common.dart';

/// The colours of the plan's player: white for screens, orange for events,
/// red for problems, and blue, as the touches, for gestures.
const _screenColor = Colors.white;
const _eventColor = Color(0xFFFF5A36);
const _problemColor = Color(0xFFE8251A);
const _infoColor = Color(0xFF9E9E9E);
const _touchColor = Color(0xFF2F6BFF);
const _background = Color(0xFF1E1E1E);

Color markColor(MarkKind kind) => switch (kind) {
  MarkKind.screen => _screenColor,
  MarkKind.event => _eventColor,
  MarkKind.problem => _problemColor,
  MarkKind.info => _infoColor,
  MarkKind.gesture => _touchColor,
};

/// The icon of a line on the timeline.
IconData markIcon(Mark mark) => switch (mark.kind) {
  MarkKind.problem => problemIcon(mark.problem ?? Problem.error),
  MarkKind.gesture => gestureIcon(mark.gesture),
  MarkKind.screen => Icons.smartphone,
  MarkKind.event => Icons.bolt,
  MarkKind.info => Icons.info_outline,
};

IconData gestureIcon(String? kind) => switch (kind) {
  'tap' => Icons.radio_button_checked,
  'double_tap' => Icons.ads_click,
  'long_press' => Icons.touch_app_outlined,
  'swipe_left' => Icons.west,
  'swipe_right' => Icons.east,
  'swipe_up' => Icons.north,
  'swipe_down' => Icons.south,
  'trail' => Icons.gesture,
  'pinch' => Icons.pinch_outlined,
  _ => Icons.pan_tool_alt_outlined,
};

/// The phone's screen at this moment, with its touches.
class ReplayView extends StatelessWidget {
  const ReplayView({super.key, required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final picture = controller.picture;
    final error = controller.segmentError;
    return ColoredBox(
      color: _background,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (picture != null)
            CustomPaint(painter: _ScreenPainter(picture, controller.touches))
          else if (!controller.buffering && error == null)
            const EmptyState('No picture yet.'),
          if (controller.buffering)
            const Center(child: CircularProgressIndicator()),
          if (error != null)
            Center(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      const Text(
                        'This part of the recording could not be read.',
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: SelectableText('$error'),
                      ),
                      TextButton(
                        onPressed: controller.retry,
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ScreenPainter extends CustomPainter {
  _ScreenPainter(this.picture, this.touches);

  final Picture picture;
  final List<VisibleTouch> touches;

  @override
  void paint(Canvas canvas, Size size) {
    final image = picture.image;
    final frame = picture.frame;
    final imageSize = Size(image.width.toDouble(), image.height.toDouble());
    final fitted = applyBoxFit(BoxFit.contain, imageSize, size);
    final screen = Alignment.center.inscribe(
      fitted.destination,
      Offset.zero & size,
    );
    canvas.drawImageRect(
      image,
      Offset.zero & imageSize,
      screen,
      Paint()..filterQuality = FilterQuality.medium,
    );
    // Touches are measured on the phone's screen, frames are smaller.
    final width = frame.logicalWidth > 0 ? frame.logicalWidth : imageSize.width;
    final height = frame.logicalHeight > 0
        ? frame.logicalHeight
        : imageSize.height;
    for (final (:touch, :fade, :rage) in touches) {
      final center = Offset(
        screen.left + touch.x / width * screen.width,
        screen.top + touch.y / height * screen.height,
      );
      final color = rage ? _problemColor : _touchColor;
      final radius = touch.phase == 'move' ? 6.0 : 10 + 10 * (1 - fade);
      canvas
        ..drawCircle(
          center,
          radius,
          Paint()..color = color.withValues(alpha: 0.45 * fade),
        )
        ..drawCircle(
          center,
          radius,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = color.withValues(alpha: 0.9 * fade),
        );
    }
  }

  @override
  bool shouldRepaint(_ScreenPainter old) =>
      !identical(old.picture.image, picture.image) || old.touches != touches;
}

/// The bar under the screen: where we are, and where things happened.
/// Click or drag anywhere on it to go there.
class TimelineBar extends StatelessWidget {
  const TimelineBar({
    super.key,
    required this.durationMs,
    required this.positionMs,
    required this.marks,
    required this.onSeek,
  });

  final int durationMs;
  final int positionMs;
  final List<Mark> marks;
  final ValueChanged<int> onSeek;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        void seekTo(double dx) {
          if (durationMs <= 0 || constraints.maxWidth <= 0) return;
          final at = (dx / constraints.maxWidth).clamp(0.0, 1.0);
          onSeek((at * durationMs).round());
        }

        return Semantics(
          slider: true,
          label: 'Position in the recording',
          value: '${formatClock(positionMs)} of ${formatClock(durationMs)}',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) => seekTo(details.localPosition.dx),
            onHorizontalDragUpdate: (details) =>
                seekTo(details.localPosition.dx),
            child: CustomPaint(
              size: Size(constraints.maxWidth, 28),
              painter: _BarPainter(durationMs, positionMs, marks),
            ),
          ),
        );
      },
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.durationMs, this.positionMs, this.marks);

  final int durationMs;
  final int positionMs;
  final List<Mark> marks;

  @override
  void paint(Canvas canvas, Size size) {
    final track = Rect.fromLTWH(0, 6, size.width, size.height - 12);
    canvas.drawRRect(
      RRect.fromRectAndRadius(track, const Radius.circular(4)),
      Paint()..color = const Color(0xFF2B2B2B),
    );
    if (durationMs <= 0) return;
    double x(int ms) => (ms / durationMs).clamp(0.0, 1.0) * size.width;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(0, track.top, x(positionMs), track.bottom),
        const Radius.circular(4),
      ),
      Paint()..color = const Color(0xFF55595F),
    );
    // Problems last, so nothing hides them. Gestures are too many to show.
    final ordered = [
      for (final mark in marks)
        if (mark.kind != MarkKind.gesture) mark,
    ]..sort((a, b) => a.kind.index.compareTo(b.kind.index));
    for (final mark in ordered) {
      canvas.drawRect(
        Rect.fromLTWH(x(mark.ms) - 1, track.top, 2.5, track.height),
        Paint()..color = markColor(mark.kind),
      );
    }
    canvas.drawCircle(
      Offset(x(positionMs), size.height / 2),
      7,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.durationMs != durationMs ||
      old.positionMs != positionMs ||
      old.marks != marks;
}
