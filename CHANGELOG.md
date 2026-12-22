## 0.2.0

* Gestures, named on the phone: single and double tap, long press, swipes,
  trails and pinches, on the recording's timeline.
* Problems found on the phone, as events and as tags on the recording: rage
  taps, dead taps, UI freezes (0.7 seconds or more) and rage quits.
* Each recording says more about the phone and the app: brand, language, app
  build, build mode, where the app was installed from, network type, and on
  Android the mobile network and its country. And which visit it is on the
  install.
* Nothing to change in your code. More is collected, though: see "What is
  collected" in the README, and check your app's privacy answers on Google
  Play and the App Store.

## 0.1.1

* The package links to its source on GitHub. Nothing changes for your app.

## 0.1.0

* First version, for testing (phase 0).
* Session replay on Android and iOS: masked frames, taps and scrolling, in
  30-second pieces kept on the phone until sent.
* Masking on the phone: `MaskLevel.strict`, `balanced` and `custom`,
  `AdasaMask`, `AdasaUnmask`, `Adasa.maskScreen`, and a debug overlay.
* Consent before anything is recorded, with a ready-made sheet in Arabic and
  English. Opt-out, pause, stop and deletion on the phone.
* Users and events with the same calls as Nabd, on the recording's timeline.
* Flutter errors on the timeline. Links to a moment of a recording.
