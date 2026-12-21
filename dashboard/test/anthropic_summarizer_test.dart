import 'dart:convert';

import 'package:adasa_dashboard/ai/anthropic_summarizer.dart';
import 'package:adasa_dashboard/ai/summarizer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late List<http.Request> sent;

  AnthropicSummarizer answering(int status, Object body) {
    sent = [];
    return AnthropicSummarizer(
      apiKey: 'sk-ant-test',
      client: MockClient((request) async {
        sent.add(request);
        return http.Response(
          jsonEncode(body),
          status,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  }

  Map<String, Object?> message(List<Object> content, {String? stop}) => {
    'type': 'message',
    'role': 'assistant',
    'content': content,
    'stop_reason': stop ?? 'end_turn',
  };

  Matcher failsWith(String text) => throwsA(
    isA<SummaryFailure>().having((f) => f.message, 'message', contains(text)),
  );

  test(
    'asks Claude Haiku with the timeline, and keeps only its text',
    () async {
      final summarizer = answering(
        200,
        message([
          {'type': 'thinking', 'thinking': '', 'signature': 'x'},
          {'type': 'text', 'text': 'أضاف المستخدم شاي ثم ظهر خطأ عند 0:02.'},
        ]),
      );

      final text = await summarizer.summarize(
        '0:02 Error: StateError',
        language: SummaryLanguage.arabic,
      );

      expect(text, 'أضاف المستخدم شاي ثم ظهر خطأ عند 0:02.');
      final request = sent.single;
      expect(request.url.toString(), 'https://api.anthropic.com/v1/messages');
      expect(request.headers['x-api-key'], 'sk-ant-test');
      expect(request.headers['anthropic-version'], '2026-10-21');
      expect(
        request.headers['anthropic-dangerous-direct-browser-access'],
        'true',
      );
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['model'], 'claude-haiku-5-5');
      expect(body['thinking'], {'type': 'adaptive'});
      expect(body['system'], contains('in Arabic'));
      expect(body['messages'], [
        {
          'role': 'user',
          'content': '<timeline>\n0:02 Error: StateError\n</timeline>',
        },
      ]);
      // Sampling settings are refused by the API version it names.
      expect(body.keys, isNot(contains('temperature')));
    },
  );

  test('English when asked', () async {
    final summarizer = answering(
      200,
      message([
        {'type': 'text', 'text': 'Done.'},
      ]),
    );
    await summarizer.summarize('x', language: SummaryLanguage.english);
    expect(jsonDecode(sent.single.body)['system'], contains('in English'));
  });

  test('says why when there is no summary', () async {
    final cases = <(int, Object), String>{
      (
        401,
        {
          'type': 'error',
          'error': {
            'type': 'authentication_error',
            'message': 'invalid x-api-key',
          },
        },
      ): 'refused the API key',
      (
        429,
        {
          'type': 'error',
          'error': {'type': 'rate_limit_error', 'message': 'slow down'},
        },
      ): 'slow down',
      (
        529,
        {
          'type': 'error',
          'error': {'type': 'overloaded_error', 'message': 'busy'},
        },
      ): 'Anthropic is busy',
      (200, message(const [], stop: 'refusal')): 'declined',
      (200, message(const [])): 'without a summary',
      (
        200,
        message([
          {'type': 'text', 'text': 'cut'},
        ], stop: 'max_tokens'),
      ): 'ran too long',
    };
    for (final MapEntry(key: (status, body), value: reason) in cases.entries) {
      expect(
        answering(
          status,
          body,
        ).summarize('x', language: SummaryLanguage.english),
        failsWith(reason),
        reason: '$status $body',
      );
    }
  });

  test('a network failure', () async {
    final summarizer = AnthropicSummarizer(
      apiKey: 'k',
      client: MockClient((_) async => throw http.ClientException('offline')),
    );
    expect(
      summarizer.summarize('x', language: SummaryLanguage.english),
      failsWith('Could not reach Anthropic: offline'),
    );
  });
}
