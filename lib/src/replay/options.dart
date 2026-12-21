/// How much of the screen is hidden before a frame leaves the phone.
enum MaskLevel {
  /// Every text, image and field. The screen shows as blocks, colours and
  /// taps. Used until the app's settings have been downloaded once.
  strict,

  /// Every field, platform view (web views, maps, video, native payment
  /// screens), text that looks like a card, phone, email, IBAN, ID or code,
  /// and whole screens named like payment or OTP screens. The default.
  balanced,

  /// Like [balanced], but `AdasaUnmask` shows what it wraps. Only after a
  /// review of every unmasked screen.
  custom,
}

/// The stricter of two levels: settings can make masking stricter than the
/// code asks for, never looser.
MaskLevel stricterMaskLevel(MaskLevel a, MaskLevel b) =>
    a.index <= b.index ? a : b;

/// How the app wants recording to behave. The dashboard's settings can
/// tighten these, never loosen them.
class AdasaOptions {
  const AdasaOptions({
    this.requireConsent = true,
    this.maskLevel = MaskLevel.balanced,
    this.sampleRate = 1.0,
    this.showRecordingIndicator = false,
  });

  /// Nothing is recorded before `Adasa.setConsent(true)`. Turn off only when
  /// your app has a legal basis other than consent, and says so.
  final bool requireConsent;
  final MaskLevel maskLevel;

  /// Share of sessions recorded, 0 to 1, until the dashboard sets one. Events
  /// are sent for every session.
  final double sampleRate;

  /// A small red dot while recording.
  final bool showRecordingIndicator;
}
