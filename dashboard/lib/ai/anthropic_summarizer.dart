import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'summarizer.dart';
import 'summary_prompt.dart';

/// Claude, paid for by each admin with their own Anthropic API key. To use it
/// in place of the backend's model, pass this to the dashboard in main.dart.
OwnKeyModel claudeWithOwnKey() => OwnKeyModel(
  (apiKey) => AnthropicSummarizer(apiKey: apiKey),
  name: 'Claude',
  company: 'Anthropic',
  keyHint: 'sk-ant-…',
  terms:
      'The key stays in this browser only, until you remove it or sign out. '
      'It is never saved on the dashboard\'s server. Summaries are billed to '
      'it, at less than a cent each.',
);

/// Claude, through Anthropic's Messages API, with the admin's own API key.
///
/// The free plan has no server to keep a key on, so the browser calls the API
/// itself. Anthropic accepts that only with the
/// `anthropic-dangerous-direct-browser-access` header, meant for keys that
/// belong to the person using the page, as here. Dart has no Anthropic SDK,
/// so this is plain HTTP.
class AnthropicSummarizer implements Summarizer {
  AnthropicSummarizer({required this.apiKey, http.Client? client})
    : _client = client ?? http.Client();

  final String apiKey;
  final http.Client _client;

  static final _endpoint = Uri.parse('https://api.anthropic.com/v1/messages');

  /// The plan's choice: a paragraph costs a fraction of a cent.
  @override
  String get model => 'claude-haiku-5-5';

  @override
  Future<String> summarize(
    String timeline, {
    required SummaryLanguage language,
  }) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            _endpoint,
            headers: {
              'content-type': 'application/json',
              'x-api-key': apiKey,
              'anthropic-version': '2026-10-21',
              'anthropic-dangerous-direct-browser-access': 'true',
            },
            body: jsonEncode({
              'model': model,
              // Room for the model's thinking as well as the paragraph.
              'max_tokens': 8000,
              'thinking': {'type': 'adaptive'},
              // Summing up a timeline needs little thought.
              'output_config': {'effort': 'low'},
              'system': summaryInstructions(language),
              'messages': [
                {'role': 'user', 'content': summaryRequest(timeline)},
              ],
            }),
          )
          .timeout(const Duration(seconds: 90));
    } on TimeoutException {
      throw const SummaryFailure('Anthropic took too long to answer.');
    } on http.ClientException catch (error) {
      throw SummaryFailure('Could not reach Anthropic: ${error.message}');
    }

    final body = _json(response.body);
    if (response.statusCode != 200) {
      throw SummaryFailure(_explain(response.statusCode, body));
    }
    switch (body?['stop_reason']) {
      case 'refusal':
        throw const SummaryFailure(
          'Claude declined to summarize this recording.',
        );
      case 'max_tokens':
        throw const SummaryFailure('The summary ran too long. Try again.');
    }
    final content = body?['content'];
    final text = [
      if (content is List)
        for (final block in content)
          if (block is Map &&
              block['type'] == 'text' &&
              block['text'] is String)
            block['text'] as String,
    ].join('\n').trim();
    if (text.isEmpty) {
      throw const SummaryFailure('Claude answered without a summary.');
    }
    return text;
  }
}

Map<String, dynamic>? _json(String body) {
  try {
    final value = jsonDecode(body);
    return value is Map<String, dynamic> ? value : null;
  } on FormatException {
    return null;
  }
}

/// A reason to show for an answer that is not a summary.
String _explain(int status, Map<String, dynamic>? body) {
  final error = body?['error'];
  final message = error is Map && error['message'] is String
      ? error['message'] as String
      : 'no details';
  return switch (status) {
    401 => 'Anthropic refused the API key. Check it in AI summaries.',
    403 => 'This API key may not do that: $message',
    429 =>
      'Too many requests for this API key, or its spending limit was '
          'reached: $message',
    529 || 503 => 'Anthropic is busy. Try again in a minute.',
    _ => 'Anthropic answered $status: $message',
  };
}
