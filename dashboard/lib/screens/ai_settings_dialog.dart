import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ai/ai_settings.dart';
import '../ai/summarizer.dart';

/// Says which model writes summaries and what is sent to it, and takes the
/// summaries' language and, for a model that needs one, the admin's own key.
Future<void> showAiSettings(BuildContext context) async {
  final scope = AiScope.maybeOf(context);
  if (scope == null) return;
  await showDialog<void>(
    context: context,
    builder: (_) =>
        _AiSettingsDialog(settings: scope.settings, model: scope.model),
  );
}

class _AiSettingsDialog extends StatefulWidget {
  const _AiSettingsDialog({required this.settings, required this.model});

  final AiSettings settings;
  final SummaryModel model;

  @override
  State<_AiSettingsDialog> createState() => _AiSettingsDialogState();
}

class _AiSettingsDialogState extends State<_AiSettingsDialog> {
  final _key = TextEditingController();
  late SummaryLanguage _language = widget.settings.language;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  void _save() {
    widget.settings.save(
      // Left empty, the saved key stays.
      apiKey: _key.text.trim().isEmpty
          ? widget.settings.apiKey ?? ''
          : _key.text,
      language: _language,
    );
    Navigator.of(context).pop();
  }

  void _forget() {
    widget.settings.forgetKey();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final saved = widget.settings.apiKey;
    final dim = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.outline,
    );
    return AlertDialog(
      title: const Text('AI summaries'),
      // A set width: the dialog cannot measure a SegmentedButton.
      content: SizedBox(
        width: math.min(520, MediaQuery.sizeOf(context).width - 112),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text(
                '${model.name}, by ${model.company}, writes a few sentences '
                'about each recording you open: what the user wanted, where '
                'they stopped and what got in their way. It reads only the '
                'recording\'s timeline as text (screens, events, taps and '
                'errors), never its frames, user IDs or user properties, and '
                'emails and long numbers are hidden first. Each summary is '
                'saved for the app\'s admins.',
              ),
              Text(
                '${model.company} runs ${model.name} outside Saudi Arabia, so '
                'summaries are off for an app until its owner agrees. Then '
                'the app\'s document in projects gets aiSummaries: true.',
              ),
              if (model case OwnKeyModel(:final keyHint))
                TextField(
                  controller: _key,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'Your ${model.company} API key',
                    hintText: saved == null
                        ? keyHint
                        : 'Saved, ends in ${_tail(saved)}. Type to replace '
                              'it.',
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _save(),
                ),
              Text(model.terms, style: dim),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Write summaries in'),
                  SegmentedButton<SummaryLanguage>(
                    segments: [
                      for (final language in SummaryLanguage.values)
                        ButtonSegment(
                          value: language,
                          label: Text(language.label),
                        ),
                    ],
                    selected: {_language},
                    onSelectionChanged: (choice) =>
                        setState(() => _language = choice.single),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (model is OwnKeyModel && saved != null)
          TextButton(onPressed: _forget, child: const Text('Remove key')),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

/// The last four characters, which say which key without giving it away.
String _tail(String key) =>
    key.length <= 8 ? '…' : '…${key.substring(key.length - 4)}';
