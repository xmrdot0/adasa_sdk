import 'package:adasa_sdk/src/replay/sensitive_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('containsSensitiveText', () {
    test('card numbers, with or without spaces, by their check digit', () {
      expect(containsSensitiveText('4111 1111 1111 1111'), isTrue);
      expect(containsSensitiveText('4111-1111-1111-1111'), isTrue);
      expect(containsSensitiveText('Card: 5500005555555559'), isTrue);
      // An order number of the same length that fails the check digit.
      expect(containsSensitiveText('Order 4111111111111112'), isFalse);
    });

    test('Arabic-Indic digits are read as digits', () {
      expect(containsSensitiveText('٤١١١ ١١١١ ١١١١ ١١١١'), isTrue);
      expect(containsSensitiveText('۰۵۰۱۲۳۴۵۶۷'), isTrue);
    });

    test('Saudi and Egyptian mobiles', () {
      expect(containsSensitiveText('0501234567'), isTrue);
      expect(containsSensitiveText('+966 50 123 4567'), isTrue);
      expect(containsSensitiveText('00966501234567'), isTrue);
      expect(containsSensitiveText('01012345678'), isTrue);
      expect(containsSensitiveText('+20 100 123 4567'), isTrue);
    });

    test('emails, IBANs and IDs', () {
      expect(containsSensitiveText('sara@example.com'), isTrue);
      expect(containsSensitiveText('SA03 8000 0000 6080 1016 7519'), isTrue);
      expect(containsSensitiveText('ID 1012345678'), isTrue);
      expect(containsSensitiveText('Iqama 2012345678'), isTrue);
    });

    test('a short code only next to a word such as OTP', () {
      expect(containsSensitiveText('Your OTP is 4821'), isTrue);
      expect(containsSensitiveText('رمز التحقق ٤٨٢١٩٣'), isTrue);
      expect(containsSensitiveText('2026'), isFalse);
      expect(containsSensitiveText('Total 1250 SAR'), isFalse);
    });

    test('ordinary text is left alone', () {
      expect(containsSensitiveText(''), isFalse);
      expect(containsSensitiveText('Add to cart'), isFalse);
      expect(containsSensitiveText('أضف إلى السلة'), isFalse);
      expect(containsSensitiveText('3 items'), isFalse);
    });
  });

  test('redactText removes emails and numbers from error messages', () {
    expect(
      redactText('No user sara@example.com with phone 050 123 4567'),
      'No user [email] with phone [number]',
    );
    expect(redactText('Index 3 out of range'), 'Index 3 out of range');
  });

  test('screens named like payment screens are hidden whole', () {
    for (final name in ['/payment', 'CardDetails', 'otp', 'Wallet', 'PIN']) {
      expect(isSensitiveScreenName(name), isTrue, reason: name);
    }
    expect(isSensitiveScreenName('/home'), isFalse);
    expect(isSensitiveScreenName(null), isFalse);
  });
}
