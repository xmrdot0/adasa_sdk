# adasa_sdk

Session replay for Flutter: see what your users saw and where they tapped,
with fields, card numbers and other private data hidden on the phone before
anything leaves it.

> **Phase 0 test version.** It sends data to a test backend. Don't record real
> customers yet. The package is proprietary: see the license.

Supports Android (minSdk 24) and iOS (15.0+). Events also work on other
platforms. Recording is Android and iOS only.

## Install

```sh
flutter pub add adasa_sdk
```

## Set up

```dart
import 'package:adasa_sdk/adasa_sdk.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Adasa.init(accountId: 'your-app', token: 'sdk_...');
  runApp(
    AdasaRoot(
      child: MaterialApp(
        navigatorObservers: [Adasa.navigatorObserver],
        // ...
      ),
    ),
  );
}
```

* `AdasaRoot` marks what is recorded. Wrap the whole app, once.
* `Adasa.navigatorObserver` names screens after their routes. Routes need a
  name (`RouteSettings.name`, named routes, or go_router's route names). For
  others, call `Adasa.tagScreen('Checkout')`.
* No method of `Adasa` ever throws. Problems are printed in debug builds,
  with `[Adasa]` in front.

## Consent comes first

Nothing is recorded until the user agrees:

```dart
// The ready-made sheet, in Arabic or English after the app's language:
await Adasa.showConsentSheet();

// Or your own screen. Name the text the user saw, to prove it later:
await Adasa.setConsent(true, textVersion: 'privacy-2026-01');
```

`Adasa.getConsent()` is null until the user answers. `setConsent(false)`
stops recording and deletes what waits on the phone. Turn off
`AdasaOptions(requireConsent: false)` only when your app has another legal
basis, and says so in its privacy policy.

## What is hidden

| `MaskLevel` | Hidden |
|---|---|
| `strict` | All text, images, drawings and fields. The screen shows as blocks, colours and taps |
| `balanced` (default) | Every field; text that looks like a card number, phone number, email, IBAN, national ID, or a code next to "OTP" or "رمز"; and whole screens named like `pay`, `card`, `otp`, `cvv`, `wallet`, `bank`, `pin` or `password` |
| `custom` | Like `balanced`, but `AdasaUnmask` shows what it wraps. Password fields stay hidden |

Always hidden too: web views, maps, video and other platform views, screens
the app protects (Android's `FLAG_SECURE`), and taps on anything hidden.

```dart
AdasaMask(child: Text(user.address));   // Hidden at every level.
AdasaUnmask(child: Text(order.total));  // Shown, with MaskLevel.custom only.
Adasa.maskScreen(true);                 // The whole screen, until false.
```

Masking fails closed: if the SDK cannot tell what is on screen, the frame is
dropped. The level the dashboard sets can make masking stricter than your code
asks for, never looser. Until the app has downloaded its settings once, every
frame is `strict`.

**Check every screen before release.** In a debug build:

```dart
Adasa.showMaskOverlay(true);  // Paints what is hidden in red. Never recorded.
```

## Users and events

The same calls as Nabd, so an app with both learns one set of rules:

```dart
// On login or sign-up. "Identity" is your own ID for the user.
Adasa.onUserLogin({'Identity': '42', 'Plan': 'Gold'});
Adasa.pushProfile({'City': 'Riyadh'});
Adasa.recordEvent('Added to Cart', {'Product': 'tea', 'Price': 6});
Adasa.recordChargedEvent({'Amount': 30, 'Currency': 'SAR'}, [
  {'Product': 'tea', 'Quantity': 5},
]);
Adasa.logout();
```

Events show on the recording's timeline. A recording belongs to one person:
logging out, or another user logging in, ends it and starts a new one.

## Recording

```dart
Adasa.pauseRecording();    // No frames until resumeRecording().
Adasa.resumeRecording();
Adasa.stopRecording();     // Ends this recording. resumeRecording() starts another.

Adasa.setOptOut(true);     // Nothing is recorded or sent, remembered between launches.
Adasa.deleteLocalData();   // Deletes what waits on the phone and asks for consent again.
Adasa.setOffline(true);    // Keeps everything on the phone until false.
```

For a support ticket or a crash report:

```dart
final link = await Adasa.getReplayUrl();  // The dashboard, at this moment.
final id = await Adasa.getReplayId();
```

## Errors

Uncaught Flutter errors are recorded on the timeline. Your own error tools,
such as Crashlytics or Sentry, keep working: call `Adasa.init` after setting
them up. For errors you catch:

```dart
Adasa.recordError(error, stackTrace);
```

Messages are cut to 1024 characters, with numbers and emails removed. The
same error is recorded 3 times at most.

## Gestures and problems

Nothing to call. Every touch is named on the phone, and shows on the
recording's timeline: single tap, double tap, long press, swipe left, right,
up or down, trail (a slower drag) and pinch.

Problems are sent as events, at the moment they happened, and tag the
recording, so the dashboard can list the recordings that had one:

| Event | When |
|---|---|
| `Rage Tap` | 3 taps or more within a second, within 44 points of the first |
| `Dead Tap` | A tap after which nothing on the screen changed for a second |
| `UI Freeze` | The app's UI thread was stuck for 0.7 seconds or more |
| `Rage Quit` | The app went to the background within 10 seconds of an error, a UI freeze or a rage tap |

A tap on a button is not dead: its ripple changes the screen. A tap on plain
text, or on a disabled button, is.

## Options

```dart
Adasa.init(
  accountId: 'your-app',
  token: 'sdk_...',
  region: AdasaRegion.ksa,
  options: const AdasaOptions(
    requireConsent: true,
    maskLevel: MaskLevel.balanced,
    sampleRate: 1.0,               // Share of visits recorded, until the dashboard sets one.
    showRecordingIndicator: false, // A small red dot while recording.
  ),
);
Adasa.setDebug(true);  // Prints what is recorded, in debug builds.
```

## What is collected

* Pictures of the screen, masked on the phone: 1 per second at most, 360
  pixels wide, only when something changed.
* Taps and scrolling, except on hidden things, and what they were: taps,
  swipes and the like.
* Screen names, your events, errors, the problems above, and when the app
  went to the background or rotated.
* Phone brand and model, OS, language and time zone. App version and build,
  whether it is a debug or release build, and where it was installed from
  (Google Play, the App Store, TestFlight...). Which visit this is on the
  install.
* The network type: Wi-Fi, cellular or none. On Android, only when your app
  has the `ACCESS_NETWORK_STATE` permission: the SDK asks for none. Also on
  Android, the mobile network's name and country. iOS tells apps neither.
* A random ID for the install and one for the user until they log in. No
  advertising ID, no GPS location, no contacts.

## Limits

| What | Limit |
|---|---|
| A recording | 60 minutes. Then a new one starts |
| Background | Over 5 minutes ends the recording |
| A visit | Ends after 20 minutes without activity |
| Shortest recording kept | 3 seconds |
| Waiting on the phone | 50 MB and 7 days, oldest dropped first |
| Kept on the server | 30 days. Not yet enforced on the test project |
| Touches | 2000 per 30-second piece |
| Gestures | 300 per 30-second piece |
| Problem events | 30 of each a recording. The recording keeps its tag |
