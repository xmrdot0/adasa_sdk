import 'dart:typed_data';

import 'package:adasa_sdk/adasa_sdk.dart';
import 'package:adasa_sdk/src/replay/capture.dart';
import 'package:adasa_sdk/src/replay/surface.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const white = Color(0xFFFFFFFF);
const red = Color(0xFFFF0000);

/// 800 × 600 test screen: white, with a red box at (0, 0, 200, 100) wrapped
/// in AdasaMask, and a red box at (400, 300, 200, 100) that is not.
Widget screen() => const AdasaRoot(
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: ColoredBox(
      color: white,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            width: 200,
            height: 100,
            child: AdasaMask(child: ColoredBox(color: red)),
          ),
          Positioned(
            left: 400,
            top: 300,
            width: 200,
            height: 100,
            child: ColoredBox(color: red),
          ),
        ],
      ),
    ),
  ),
);

/// The colour at logical point ([x], [y]) of a frame captured at half size.
Color pixel(({Uint8List rgba, int width, int height, bool masked}) f, int x, int y) {
  final i = ((y ~/ 2) * f.width + (x ~/ 2)) * 4;
  return Color.fromARGB(f.rgba[i + 3], f.rgba[i], f.rgba[i + 1], f.rgba[i + 2]);
}

void main() {
  late FakeNative native;
  late ScreenCapture capture;

  setUp(() {
    native = FakeNative();
    capture = ScreenCapture(native: native);
  });

  Future<dynamic> take(
    WidgetTester tester, {
    bool fullScreen = false,
    String? previousHash,
  }) => tester.runAsync(
    () => capture.capture(
      adasaSurface.value!,
      t: 1200,
      width: 400,
      quality: 30,
      level: MaskLevel.balanced,
      fullScreen: fullScreen,
      previousHash: previousHash,
    ),
  );

  testWidgets('masked parts are painted over before encoding', (tester) async {
    await tester.pumpWidget(screen());

    final frame = await take(tester);

    expect(frame, isNotNull);
    expect(frame.t, 1200);
    expect(frame.width, 400);
    expect(frame.height, 300);
    final sent = native.frames.single;
    expect(sent.masked, isFalse);
    expect(pixel(sent, 100, 50), maskColor, reason: 'inside AdasaMask');
    expect(pixel(sent, 500, 350), red, reason: 'not masked');
    expect(pixel(sent, 700, 50), white);
  });

  testWidgets('a hidden screen is one grey frame', (tester) async {
    await tester.pumpWidget(screen());

    await take(tester, fullScreen: true);

    final sent = native.frames.single;
    expect(sent.masked, isTrue);
    expect(pixel(sent, 500, 350), maskColor);
    expect(pixel(sent, 700, 50), maskColor);
  });

  testWidgets('a screen the app protects is hidden whole', (tester) async {
    native.secure = true;
    await tester.pumpWidget(screen());

    final frame = await take(tester);

    expect(frame, isNotNull);
    expect(native.frames, hasLength(2));
    expect(native.frames.last.masked, isTrue);
    expect(pixel(native.frames.last, 500, 350), maskColor);
  });

  testWidgets('an unchanged screen gives no new frame', (tester) async {
    await tester.pumpWidget(screen());

    final first = await take(tester);
    final second = await take(tester, previousHash: first.hash as String);

    expect(second, isNull);
  });
}
