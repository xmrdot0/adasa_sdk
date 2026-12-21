/// Writes a short summary of one recording from its timeline as text. Behind
/// this interface, so that the model, or where it runs, can change: on the
/// free plan the browser calls it, later a server can.
abstract interface class Summarizer {
  /// Kept with each summary, such as `claude-haiku-5-5`.
  String get model;

  /// [timeline] as [sessionTimeline] writes it. Throws a [SummaryFailure]
  /// that says what went wrong.
  Future<String> summarize(
    String timeline, {
    required SummaryLanguage language,
  });
}

/// The model the dashboard uses, how it is reached, and what the AI summaries
/// dialog tells admins about it.
sealed class SummaryModel {
  const SummaryModel({
    required this.name,
    required this.company,
    required this.terms,
  });

  /// As people know it, such as `Gemini`.
  final String name;

  /// Who makes and runs it, such as `Google`.
  final String company;

  /// What it costs, and what [company] may do with what is sent.
  final String terms;

  /// The model to call, or null while it waits for the admin's [apiKey].
  Summarizer? summarizer(String? apiKey);
}

/// A model the backend runs for every admin, who gives no key.
final class BackendModel extends SummaryModel {
  const BackendModel(
    this._summarizer, {
    required super.name,
    required super.company,
    required super.terms,
  });

  final Summarizer _summarizer;

  @override
  Summarizer summarizer(String? apiKey) => _summarizer;
}

/// A model each admin pays for with their own API key, kept in their browser.
final class OwnKeyModel extends SummaryModel {
  const OwnKeyModel(
    this._withKey, {
    required super.name,
    required super.company,
    required super.terms,
    required this.keyHint,
  });

  final Summarizer Function(String apiKey) _withKey;

  /// What a key looks like, such as `sk-ant-…`.
  final String keyHint;

  @override
  Summarizer? summarizer(String? apiKey) =>
      apiKey == null ? null : _withKey(apiKey);
}

/// The plan asks for Arabic. English is there for teams that read it.
enum SummaryLanguage {
  arabic('ar', 'Arabic', 'العربية'),
  english('en', 'English', 'English');

  const SummaryLanguage(this.code, this.englishName, this.label);

  /// Kept with each summary.
  final String code;

  /// What the model is asked to write in.
  final String englishName;

  /// What the menu shows.
  final String label;

  static SummaryLanguage fromCode(String? code) => values.firstWhere(
    (language) => language.code == code,
    orElse: () => arabic,
  );
}

class SummaryFailure implements Exception {
  const SummaryFailure(this.message);

  final String message;

  @override
  String toString() => message;
}
