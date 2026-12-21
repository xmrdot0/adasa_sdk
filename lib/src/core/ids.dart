import 'dart:math';

final _random = Random.secure();

/// 128 random bits as 32 hex characters.
String randomHex() => List.generate(
  16,
  (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();
