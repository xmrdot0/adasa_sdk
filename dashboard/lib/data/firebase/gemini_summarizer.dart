import 'dart:async';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter/foundation.dart';

import '../../ai/summarizer.dart';
import '../../ai/summary_prompt.dart';

/// Gemini, through Firebase AI Logic and its Gemini Developer API. No admin
/// gives a key: Firebase answers for this project, and App Check, with the
/// key in firebase_options.dart, proves the call comes from this dashboard.
/// On the Spark plan this is Gemini's free tier.
class GeminiSummarizer implements Summarizer {
  GeminiSummarizer(this._ai);

  final FirebaseAI _ai;

  /// Stable, on the free tier (no billing), and Google's model for high
  /// volume. On 2026-12-21 the free tier's gemini-3.8-flash was overloaded
  /// or timed out, while this one answered in a second.
  @override
  String get model => 'gemini-3.5-flash-lite';

  @override
  Future<String> summarize(
    String timeline, {
    required SummaryLanguage language,
  }) async {
    final gemini = _ai.generativeModel(
      model: model,
      systemInstruction: Content.system(summaryInstructions(language)),
    );
    final GenerateContentResponse response;
    try {
      response = await gemini
          .generateContent([Content.text(summaryRequest(timeline))])
          .timeout(const Duration(seconds: 90));
    } catch (error) {
      throw geminiFailure(error);
    }
    return geminiText(response);
  }
}

/// The summary in [response], or why there is none.
@visibleForTesting
String geminiText(GenerateContentResponse response) {
  if (response.candidates.firstOrNull?.finishReason == FinishReason.maxTokens) {
    throw const SummaryFailure('The summary ran too long. Try again.');
  }
  final String? text;
  try {
    text = response.text?.trim();
  } on FirebaseAIException {
    // Blocked, by Google's safety filters or for recitation.
    throw const SummaryFailure('Gemini declined to summarize this recording.');
  }
  if (text == null || text.isEmpty) {
    throw const SummaryFailure('Gemini answered without a summary.');
  }
  return text;
}

/// What to tell the admin when the call fails.
@visibleForTesting
Object geminiFailure(Object error) => switch (error) {
  TimeoutException() => const SummaryFailure('Gemini took too long to answer.'),
  QuotaExceeded(:final message) => SummaryFailure(
    'This project\'s free Gemini quota is used up for now. Try again '
    'later. ($message)',
  ),
  UnsupportedUserLocation() => const SummaryFailure(
    'Gemini is not offered where this browser is.',
  ),
  ServiceApiNotEnabled() => const SummaryFailure(
    'Firebase AI Logic is not turned on for this project.',
  ),
  FirebaseAIException(:final message) when message.contains('App Check') =>
    SummaryFailure(
      'Firebase did not accept this dashboard\'s App Check token, so it '
      'refused to call Gemini. ($message)',
    ),
  FirebaseAIException(:final message) => SummaryFailure(
    'Gemini could not answer: $message',
  ),
  _ => error,
};
