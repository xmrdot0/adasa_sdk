import 'dart:async';

import 'package:adasa_dashboard/ai/summarizer.dart';
import 'package:adasa_dashboard/data/firebase/gemini_summarizer.dart';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter_test/flutter_test.dart';

/// What Gemini answers is turned into a summary, or a reason for the admin.
void main() {
  GenerateContentResponse answer(
    List<String> texts, {
    FinishReason finish = FinishReason.stop,
  }) => GenerateContentResponse([
    Candidate(
      Content('model', [for (final text in texts) TextPart(text)]),
      null,
      null,
      finish,
      null,
    ),
  ], null);

  Matcher failsWith(String text) => throwsA(
    isA<SummaryFailure>().having((f) => f.message, 'message', contains(text)),
  );

  test('the text parts are the summary', () {
    expect(
      geminiText(answer([' They added tea', ', then left. '])),
      'They added tea, then left.',
    );
  });

  test('a blocked, cut off or empty answer says why', () {
    expect(
      () => geminiText(answer(['x'], finish: FinishReason.safety)),
      failsWith('declined'),
    );
    expect(
      () => geminiText(
        GenerateContentResponse(
          [],
          PromptFeedback(BlockReason.safety, null, []),
        ),
      ),
      failsWith('declined'),
    );
    expect(
      () => geminiText(answer(['They added'], finish: FinishReason.maxTokens)),
      failsWith('ran too long'),
    );
    expect(() => geminiText(answer(['  '])), failsWith('without a summary'));
  });

  test('a failed call says what to do about it', () {
    SummaryFailure failure(Object error) =>
        geminiFailure(error) as SummaryFailure;

    expect(
      failure(TimeoutException('slow')).message,
      contains('took too long'),
    );
    expect(
      failure(QuotaExceeded('Quota exceeded for requests per day')).message,
      contains('free Gemini quota is used up'),
    );
    expect(
      failure(ServerException('Firebase App Check token is invalid.')).message,
      contains('App Check'),
    );
    expect(
      failure(UnsupportedUserLocation()).message,
      contains('not offered where this browser is'),
    );
    expect(
      failure(ServerException('Internal error')).message,
      'Gemini could not answer: Internal error',
    );
    // Anything else is shown as it came.
    final other = StateError('no app');
    expect(geminiFailure(other), same(other));
  });
}
