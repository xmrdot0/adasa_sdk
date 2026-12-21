import 'package:adasa_sdk/src/replay/errors.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('errors are redacted and grouped by their stack', () {
    final reported = <Map<String, Object>>[];
    final reporter = ErrorReporter(reported.add);
    final stack = StackTrace.current;

    reporter.report(StateError('No user 0501234567'), stack);

    expect(reported.single['type'], 'StateError');
    expect(reported.single['message'], 'Bad state: No user [number]');
    expect(reported.single['stack_hash'], stackHash(StateError(''), stack));
  });

  test('the same error is reported 3 times at most', () {
    final reported = <Map<String, Object>>[];
    final reporter = ErrorReporter(reported.add);
    final stack = StackTrace.current;
    for (var i = 0; i < 10; i++) {
      reporter.report(StateError('again'), stack);
    }
    reporter.report(ArgumentError('other'), stack);
    expect(reported, hasLength(4));
  });

  test('long messages are cut', () {
    final reported = <Map<String, Object>>[];
    ErrorReporter(reported.add).report('x' * 5000, null);
    expect((reported.single['message']! as String).length, 1024);
  });
}
