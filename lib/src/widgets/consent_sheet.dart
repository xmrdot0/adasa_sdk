import 'dart:ui';

import 'package:flutter/material.dart';

/// Stored with the answer, so the app can prove which text was shown. Change
/// it when the text changes.
const defaultConsentTextVersion = 'adasa-default-1';

typedef _Text = ({String title, String message, String allow, String decline});

const _arabic = (
  title: 'ساعدنا في تحسين التطبيق',
  message:
      'نسجّل ما يظهر على الشاشة وأين تلمس أثناء استخدامك للتطبيق، لنفهم '
      'المشاكل ونصلحها. نُخفي الحقول وأرقام البطاقات والبيانات الحساسة على '
      'جهازك قبل إرسال أي شيء. يمكنك إيقاف ذلك في أي وقت.',
  allow: 'موافق',
  decline: 'لا، شكرًا',
);

const _english = (
  title: 'Help us improve the app',
  message:
      'We record what appears on screen and where you tap while you use the '
      'app, so we can find and fix problems. Fields, card numbers and other '
      'sensitive details are hidden on your device before anything is sent. '
      'You can turn this off at any time.',
  allow: 'Allow',
  decline: 'No thanks',
);

/// The ready-made consent sheet, in Arabic or English after the app's
/// language. True or false once the user answers.
Future<bool?> showAdasaConsentSheet(
  NavigatorState navigator, {
  String? title,
  String? message,
  String? allowLabel,
  String? declineLabel,
}) {
  final locale =
      Localizations.maybeLocaleOf(navigator.context) ??
      PlatformDispatcher.instance.locale;
  final arabic = locale.languageCode == 'ar';
  final _Text text = arabic ? _arabic : _english;
  return navigator.push<bool>(
    RawDialogRoute<bool>(
      barrierDismissible: false,
      barrierColor: const Color(0x8A000000),
      pageBuilder: (context, _, _) => Directionality(
        textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
        child: _ConsentSheet(
          title: title ?? text.title,
          message: message ?? text.message,
          allow: allowLabel ?? text.allow,
          decline: declineLabel ?? text.decline,
        ),
      ),
    ),
  );
}

class _ConsentSheet extends StatelessWidget {
  const _ConsentSheet({
    required this.title,
    required this.message,
    required this.allow,
    required this.decline,
  });

  final String title;
  final String message;
  final String allow;
  final String decline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Material(
            color: theme.colorScheme.surface,
            elevation: 6,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title, style: theme.textTheme.titleLarge),
                  const SizedBox(height: 12),
                  Text(message, style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: Text(decline),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: Text(allow),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
