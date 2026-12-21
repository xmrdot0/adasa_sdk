import 'package:adasa_sdk/adasa_sdk.dart';
import 'package:adasa_sdk/src/replay/masking.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _area = GlobalKey();

/// The test screen is 800 × 600, and the captured area fills it, so rects
/// from the scan and from the tester are in the same coordinates.
Future<void> show(WidgetTester tester, Widget body) => tester.pumpWidget(
  RepaintBoundary(
    key: _area,
    child: MaterialApp(home: Scaffold(body: body)),
  ),
);

MaskScan scan(MaskLevel level) => MaskFinder().scan(
  _area.currentContext! as Element,
  _area.currentContext!.findRenderObject()! as RenderBox,
  level,
);

bool covers(MaskScan scan, Finder finder, WidgetTester tester) {
  final target = tester.getRect(finder);
  return scan.rects.any(
    (r) => r.contains(target.center) && r.overlaps(target),
  );
}

const card = '4111 1111 1111 1111';

void main() {
  testWidgets('text fields are always hidden', (tester) async {
    await show(tester, const Column(children: [TextField(), Text('Hello')]));

    for (final level in MaskLevel.values) {
      final result = scan(level);
      expect(covers(result, find.byType(EditableText), tester), isTrue);
    }
    expect(scan(MaskLevel.balanced).rects, hasLength(1));
  });

  testWidgets('balanced hides sensitive text and leaves the rest', (
    tester,
  ) async {
    await show(
      tester,
      const Column(children: [Text('Add to cart'), Text('Card $card')]),
    );

    final result = scan(MaskLevel.balanced);
    expect(result.rects, hasLength(1));
    expect(covers(result, find.text('Card $card'), tester), isTrue);
  });

  testWidgets('strict hides all text, images and drawings', (tester) async {
    await show(
      tester,
      const Column(
        children: [
          Text('Add to cart'),
          SizedBox(
            width: 50,
            height: 50,
            child: CustomPaint(painter: _Dot()),
          ),
        ],
      ),
    );

    final result = scan(MaskLevel.strict);
    expect(covers(result, find.text('Add to cart'), tester), isTrue);
    expect(covers(result, find.byType(CustomPaint).last, tester), isTrue);
  });

  testWidgets('AdasaMask hides anything, at every level', (tester) async {
    await show(
      tester,
      const Center(
        child: AdasaMask(child: SizedBox(width: 100, height: 40)),
      ),
    );

    for (final level in MaskLevel.values) {
      expect(covers(scan(level), find.byType(AdasaMask), tester), isTrue);
    }
  });

  testWidgets('AdasaUnmask shows what it wraps in custom only', (tester) async {
    await show(
      tester,
      const Column(
        children: [
          AdasaUnmask(
            child: Column(
              children: [
                Text(card),
                TextField(),
                TextField(obscureText: true),
                AdasaMask(child: SizedBox(width: 10, height: 10)),
              ],
            ),
          ),
        ],
      ),
    );

    final custom = scan(MaskLevel.custom);
    expect(covers(custom, find.text(card), tester), isFalse);
    expect(covers(custom, find.byType(EditableText).first, tester), isFalse);
    // Passwords and AdasaMask stay hidden.
    expect(covers(custom, find.byType(EditableText).last, tester), isTrue);
    expect(covers(custom, find.byType(AdasaMask), tester), isTrue);

    final balanced = scan(MaskLevel.balanced);
    expect(covers(balanced, find.text(card), tester), isTrue);
    expect(covers(balanced, find.byType(EditableText).first, tester), isTrue);
  });

  testWidgets('platform views and textures are hidden', (tester) async {
    await show(
      tester,
      const Center(
        child: SizedBox(width: 200, height: 100, child: Texture(textureId: 1)),
      ),
    );

    expect(covers(scan(MaskLevel.balanced), find.byType(Texture), tester), isTrue);
  });

  testWidgets('routes under the top one are not scanned', (tester) async {
    await tester.pumpWidget(
      RepaintBoundary(
        key: _area,
        child: MaterialApp(
          home: const Scaffold(body: TextField()),
          routes: {'/next': (_) => const Scaffold(body: Text('Next'))},
        ),
      ),
    );
    expect(scan(MaskLevel.balanced).rects, hasLength(1));

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/next');
    await tester.pumpAndSettle();

    expect(scan(MaskLevel.balanced).rects, isEmpty);
  });

  testWidgets('hidden tabs of an IndexedStack are not scanned', (tester) async {
    await show(
      tester,
      const IndexedStack(children: [Text('Tab one'), TextField()]),
    );

    expect(scan(MaskLevel.balanced).rects, isEmpty);
  });

  testWidgets('masks stay inside the captured area', (tester) async {
    await show(
      tester,
      ListView(
        children: [
          for (var i = 0; i < 40; i++)
            const SizedBox(height: 100, child: TextField()),
        ],
      ),
    );

    final rects = scan(MaskLevel.balanced).rects;
    expect(rects.length, inInclusiveRange(6, 8));
    const bounds = Rect.fromLTWH(0, 0, 800, 600);
    expect(rects.every((r) => bounds.intersect(r) == r), isTrue);
  });

  testWidgets('touches on hidden things are known', (tester) async {
    await show(
      tester,
      const Column(
        children: [
          TextField(),
          Text('Plain'),
          AdasaMask(child: SizedBox(width: 100, height: 40)),
          Text('OTP 4821'),
        ],
      ),
    );
    final root = _area.currentContext! as Element;
    final area = _area.currentContext!.findRenderObject()! as RenderBox;
    final masks = MaskFinder();

    bool hidden(Finder finder, [MaskLevel level = MaskLevel.balanced]) =>
        masks.isHiddenAt(root, area, tester.getCenter(finder), level);
    expect(hidden(find.byType(EditableText)), isTrue);
    expect(hidden(find.text('Plain')), isFalse);
    expect(hidden(find.byType(AdasaMask)), isTrue);
    expect(hidden(find.text('OTP 4821')), isTrue);
    // Strict hides all text in frames, but taps on plain text still show.
    expect(hidden(find.text('Plain'), MaskLevel.strict), isFalse);
    // Next to a field counts as on it.
    final field = tester.getRect(find.byType(EditableText));
    expect(
      masks.isHiddenAt(
        root,
        area,
        field.bottomCenter + const Offset(0, 4),
        MaskLevel.balanced,
      ),
      isTrue,
    );
  });

  test('two scans with the same rects are the same', () {
    const a = MaskScan([Rect.fromLTWH(0, 0, 1, 1)]);
    const b = MaskScan([Rect.fromLTWH(0, 0, 1, 1)]);
    expect(a.sameAs(b), isTrue);
    expect(a.sameAs(MaskScan.full), isFalse);
    expect(a.sameAs(null), isFalse);
  });
}

class _Dot extends CustomPainter {
  const _Dot();

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawCircle(size.center(Offset.zero), 10, Paint());

  @override
  bool shouldRepaint(_Dot oldDelegate) => false;
}
