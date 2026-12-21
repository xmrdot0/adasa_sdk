/// Finding personal data in text on the phone, before a frame is made.
///
/// Errs towards hiding: an order number that looks like an ID is hidden too.
library;

final _separatorsBetweenDigits = RegExp(r'(?<=\d)[\s\-–.()]+(?=\d)');
final _email = RegExp(r'[^\s@]+@[^\s@]+\.[^\s@]{2,}');
final _digitRun = RegExp(r'\d{13,19}');
final _saudiMobile = RegExp(r'(?<!\d)(?:(?:\+|00)?9665\d{8}|05\d{8})(?!\d)');
final _egyptMobile = RegExp(
  r'(?<!\d)(?:(?:\+|00)?201[0125]\d{8}|01[0125]\d{8})(?!\d)',
);
final _saudiIban = RegExp(r'SA\d{22}', caseSensitive: false);
final _nationalId = RegExp(r'(?<!\d)[12]\d{9}(?!\d)');
final _codeWord = RegExp(
  r'otp|code|pin|passcode|verification|رمز|كود|الرمز|تحقق',
  caseSensitive: false,
);
final _shortCode = RegExp(r'(?<!\d)\d{4,6}(?!\d)');

/// Arabic-Indic (٠١٢) and Eastern Arabic-Indic (۰۱۲) digits as 0-9.
String normalizeDigits(String text) {
  final out = StringBuffer();
  for (final rune in text.runes) {
    if (rune >= 0x0660 && rune <= 0x0669) {
      out.writeCharCode(0x30 + rune - 0x0660);
    } else if (rune >= 0x06F0 && rune <= 0x06F9) {
      out.writeCharCode(0x30 + rune - 0x06F0);
    } else {
      out.writeCharCode(rune);
    }
  }
  return out.toString();
}

/// True when [text] holds a card number, a Saudi or Egyptian mobile, an
/// email, a Saudi IBAN, a national or residence ID, or a code next to a word
/// such as OTP or رمز.
bool containsSensitiveText(String text) {
  if (text.isEmpty) return false;
  final normal = normalizeDigits(text);
  if (_email.hasMatch(normal)) return true;
  // "0501 234 567" and "4111-1111-1111-1111" are checked without separators.
  final compact = normal.replaceAll(_separatorsBetweenDigits, '');
  if (_digitRun.allMatches(compact).any((m) => _passesLuhn(m[0]!))) {
    return true;
  }
  if (_saudiMobile.hasMatch(compact) || _egyptMobile.hasMatch(compact)) {
    return true;
  }
  if (_saudiIban.hasMatch(compact.replaceAll(' ', ''))) return true;
  if (_nationalId.hasMatch(compact)) return true;
  return _codeWord.hasMatch(normal) && _shortCode.hasMatch(compact);
}

/// [text] with emails and every run of 4 or more digits replaced, for error
/// messages that leave the phone.
String redactText(String text) {
  final normal = normalizeDigits(text).replaceAll(_email, '[email]');
  return normal.replaceAll(RegExp(r'\d[\d\s\-–.()]{2,}\d'), '[number]');
}

/// The check digit of card numbers, so long order numbers are not hidden.
bool _passesLuhn(String digits) {
  var sum = 0;
  var double = false;
  for (var i = digits.length - 1; i >= 0; i--) {
    var d = digits.codeUnitAt(i) - 0x30;
    if (double) {
      d *= 2;
      if (d > 9) d -= 9;
    }
    sum += d;
    double = !double;
  }
  return sum % 10 == 0;
}

/// Screens hidden whole in [MaskLevel.balanced], by the name the app gives
/// them.
final _sensitiveScreen = RegExp(
  r'pay|card|otp|cvv|wallet|bank|pin|passcode|password',
  caseSensitive: false,
);

bool isSensitiveScreenName(String? name) =>
    name != null && _sensitiveScreen.hasMatch(name);
