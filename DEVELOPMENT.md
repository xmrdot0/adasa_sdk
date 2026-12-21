# Development notes (not published)

## Layout

| Path | What it holds |
|---|---|
| `lib/src/adasa.dart` | Public API |
| `lib/src/core/` | Identity, visits and validation: Nabd's rules, no Firebase |
| `lib/src/replay/` | Recording: when to record, masking, frames, segments, the queue, uploads |
| `lib/src/widgets/` | `AdasaRoot`, `AdasaMask`, the navigator observer, the consent sheet |
| `lib/src/backend/` | What the SDK needs from a server, and which one it uses |
| `lib/src/backend/firebase/` | The only SDK code that knows Firebase |
| `android/`, `ios/` | Image encoding, a folder that is not backed up, iOS background time |
| `firebase/` | Security rules, indexes, and their tests |
| `example/` | A small café app for trying the SDK |
| `dashboard/` | Plays the recordings (Flutter web), built like Nabd's dashboard |

Firebase is temporary. Add a feature to an interface first, then to the
Firebase version, and note in [BACKEND.md](BACKEND.md) what the next server
must do for it. `test/architecture_test.dart` fails if Firebase leaks out of
its folder, in the SDK and in the dashboard.

## How a frame is made

1. `FrameTicker` ticks once a second (`maxFps`), and only asks for a frame
   when Flutter drew something since the last one.
2. Right after a frame, in a post-frame callback, `MaskFinder` walks the
   elements on stage under `AdasaRoot` and lists what to hide, and
   `toImage` takes the picture. There is no `await` between the two, so both
   come from the same frame and scrolling cannot move a field from under its
   mask.
3. The masks are painted over the picture in Dart. Only masked pixels go to
   Kotlin or Swift, which encode them off the main thread: WebP on Android,
   JPEG on iOS (ImageIO cannot write WebP). An unchanged frame is not kept.
4. `SegmentBuilder` collects 30 seconds (or 1 MB) of frames, touches and
   scrolling into one `.adz` file. `DiskSegmentQueue` keeps it on disk until
   `SegmentUploader` has sent it.

Anything unexpected while masking drops the frame.

## Install without pub.dev

```yaml
dependencies:
  adasa_sdk:
    git:
      url: https://github.com/xmrdot0/adasa_sdk.git
      ref: main
```

Or, while changing the SDK and an app together: `path: ../adasa_sdk`.

## Publish

On pub.dev as `adasa_sdk`. A version can never be deleted there, only
retracted within 7 days or the whole package marked discontinued.
`.pubignore` keeps the dashboard, `firebase/` and these notes out of it.

1. Raise `version` in `pubspec.yaml` and add it to `CHANGELOG.md`.
2. `flutter analyze && flutter test`, then commit.
3. `flutter pub publish --dry-run`: no warnings, and only the SDK, its tests
   and `example/` listed.
4. `flutter pub publish`.

## Firebase (phase 0)

The project is `adasa-phase0` (console:
<https://console.firebase.google.com/project/adasa-phase0>), on the free
Spark plan. Its apps "Adasa SDK (Android)" and "Adasa SDK (iOS)" are
registered as `io.adasa.sdk`, and their values are in
`lib/src/backend/firebase/firebase_config.dart`. "Adasa Dashboard (Web)" is
in `dashboard/lib/data/firebase/firebase_options.dart`. None are secrets: the
rules protect the data.

| Part | State |
|---|---|
| Firestore, in **me-central2** (Dammam), delete protection on | Created |
| `firestore.rules`, `firestore.indexes.json` | Deployed |
| Sign-in with email and password, for the dashboard | On |
| The dashboard site (Hosting, free) | Live at <https://adasa-phase0.web.app> |
| Segment files | In Firestore, in pieces (`adasaSegmentsInStorage = false`) |
| Deleting recordings after 30 days | **Off**: TTL needs the Blaze plan |
| Storage, `storage.rules` | Not used: Storage needs the Blaze plan |

### The free plan

Storage needs Blaze, so each segment file goes into Firestore itself, cut in
pieces of 800 KiB at most (a document holds 1 MiB):
`replays/{replayId}/segments/{seq}/chunks/{0, 1, 2}`, field `data`. Put back
together in order, they are the `.adz` file. The index documents are the same
as with Storage, with `chunks` (how many pieces) instead of `path`.

Free limits, for the whole project: 1 GiB stored, 20,000 writes and 50,000
reads a day. A busy 5-minute session is about 5 MB and 50 writes. When a
limit is reached, writes fail until the next day (or until data is deleted):
the phones keep what they could not send.

Nothing is deleted automatically. To delete every recording, and only
recordings:

```sh
cd firebase
firebase firestore:delete replays --recursive --project adasa-phase0
```

Events stay too; `firebase firestore:delete events --recursive` deletes
them.

### Moving to Blaze

1. Upgrade the project in the console (Usage and billing).
2. Turn on TTL: in `firestore.indexes.json`, add to `fieldOverrides`, then
   deploy with `firebase deploy --only firestore`:

   ```json
   { "collectionGroup": "replays", "fieldPath": "expireAt", "ttl": true, "indexes": [] },
   { "collectionGroup": "segments", "fieldPath": "expireAt", "ttl": true, "indexes": [] },
   { "collectionGroup": "chunks", "fieldPath": "expireAt", "ttl": true, "indexes": [] },
   { "collectionGroup": "summaries", "fieldPath": "expireAt", "ttl": true, "indexes": [] }
   ```

3. To keep files in Storage instead, which costs less per GB: in the
   console, Storage, Get started, location **me-central2**; then
   `firebase deploy --only storage` (say yes when it asks to let Storage
   read Firestore: the rules check `admins/` there); set the bucket to delete
   files 30 days old (Cloud console, the bucket, Lifecycle, or
   `gcloud storage buckets update gs://adasa-phase0.firebasestorage.app
   --lifecycle-file=storage-lifecycle.json`); let the dashboard's site
   download from the bucket (`gcloud storage buckets update
   gs://adasa-phase0.firebasestorage.app --cors-file=cors.json`, with
   `[{"origin": ["https://adasa-phase0.web.app"], "method": ["GET"],
   "maxAgeSeconds": 3600}]`); and set `adasaSegmentsInStorage = true`. The
   dashboard plays both kinds, so recordings made before the move still
   play.

### Access and settings

* Dashboard access is given by hand: in the `admins` collection, add a
  document named after the account's Firebase Auth ID with `owner: true`
  (every app) or `accounts: ['your-app']` (those apps only). The dashboard
  shows that ID to an account without access.
* An app's name in the dashboard: `projects/<accountId>`, field `name`.
  Without one, the dashboard shows the account ID.
* AI summaries for an app: `projects/<accountId>`, field `aiSummaries: true`
  (a boolean), once the app's owner agreed (see "AI summaries"). Without it,
  the rules refuse to save a summary and the dashboard sends nothing.
* Settings for an app go in `config/<accountId>`, field `replay`: `record`,
  `kill`, `sampleRate`, `maskLevel`, `maxFps`, `width`, `quality`,
  `segmentSec`, `wifiOnly`. They are read at launch and when the app comes
  back after an hour. Anyone with the app's key can read them.

## Dashboard

`dashboard/` is a Flutter web app, made the way Nabd's dashboard is: sign in
with email and password, an admin check, then one app's recordings and
events.

| Page | What it does |
|---|---|
| Recordings | Newest first. All, with errors, of one user, or with one screen: one filter at a time, as each has its own index |
| Events | As in Nabd: the app's events as they arrive, newest first, or only those with one exact name. One opens to show its props, phone and IDs, and to play its moment or open its user |
| Player | The frames in order, each kept until the next. Touches as fading circles, rage taps (3 in a second in one place) in red. The bar and the list: screens white, events orange, problems red; a line or a click on the bar goes to its moment. Space plays, ← and → move 5 seconds. A button copies a link to the moment. Above the list, the AI summary |
| User | Their recordings and latest events. Someone who never signed in is known by one install's anonymous ID |

### AI summaries

The plan's session summary (phase 5): a model writes three to five sentences
about a recording (what the user wanted, where they stopped, and what got in
their way), in Arabic, or English if the admin chooses. Gemini 3.5
Flash-Lite writes them, through Firebase AI Logic, on Gemini's free tier
(Gemini 3.8 Flash, also free, was overloaded or timed out when tried). Claude
Haiku 5.5, with each admin's own key, is the other choice (below).

* **What is sent:** the recording's timeline as text
  (`dashboard/lib/ai/session_timeline.dart`): its length, the phone, whether
  someone was signed in, and in time order the screens with their tap
  counts, events with their props, errors and rage taps. Never the frames,
  user IDs or user properties. Emails, and numbers of nine digits or more,
  become `[email]` and `[number]` first. Custom props may still hold personal
  data the app put there.
* **Off by default:** Google runs Gemini (and Anthropic, Claude) outside
  Saudi Arabia, so an app gets summaries only once its owner agreed,
  recorded as `aiSummaries: true` on `projects/<accountId>`. The rules check
  it before a summary is saved, and the dashboard sends nothing for an app
  without it.
* **Free tier, test recordings only:** on the Spark plan, Firebase AI Logic
  uses the Gemini Developer API's free tier: no key, no bill, and limits
  Google may change. On that tier Google uses what is sent, and what Gemini
  answers, to improve its products, and people at Google may read it; its
  terms ask that no personal information is sent. So summarize test
  recordings only until the project is on Blaze, where Google does not use
  them. The dashboard's "AI summaries" dialog (the sparkles button) says so.
* **App Check:** Firebase refuses calls to Gemini that App Check has not
  vouched for (enforced in every project since November 2026). The dashboard
  gets its tokens from reCAPTCHA Enterprise, free up to 10,000 checks a
  month, with the site key in `adasaRecaptchaSiteKey`
  (`dashboard/lib/data/firebase/firebase_options.dart`). It is not secret.
  To make one, once:
  1. [Google Cloud console, reCAPTCHA](https://console.cloud.google.com/security/recaptcha?project=adasa-phase0):
     enable the API if asked, then create a key of type Web for the domains
     `adasa-phase0.web.app` and `adasa-phase0.firebaseapp.com`, without the
     checkbox challenge. Never add `localhost`.
  2. [Firebase console, App Check, Apps](https://console.firebase.google.com/project/adasa-phase0/appcheck/apps):
     register the web app with reCAPTCHA Enterprise and that key.
  3. Put the key in `adasaRecaptchaSiteKey` and publish the dashboard.

  Until then every summary fails with an App Check error. On `localhost`
  reCAPTCHA does not vouch for the page: summaries there need App Check's
  debug provider, which is not set up.
* **Once per recording:** opening a recording that has no summary writes one
  and saves it in `summaries/{replayId}`, for every admin of the app. The
  refresh button writes it again, for a recording that grew since. To build
  the timeline the dashboard downloads all of the recording's segments, but
  uses only their touches.

Firebase AI Logic was turned on once for the project's web app (`firebase
init ailogic`). The model is `GeminiSummarizer`
(`dashboard/lib/data/firebase/gemini_summarizer.dart`), and both models get
the same instructions (`dashboard/lib/ai/summary_prompt.dart`).

Claude instead: pass `claudeWithOwnKey()`
(`dashboard/lib/ai/anthropic_summarizer.dart`) as the model in
`dashboard/lib/main.dart`. Each admin then gives their own Anthropic API key
in "AI summaries". It stays in that browser's local storage until they
remove it or sign out, and goes only to Anthropic: the browser calls the API
itself, with the `anthropic-dangerous-direct-browser-access` header that
allows a person's own key in a page. The plan estimates under $1 for 1,000
summaries, billed to the key's owner.

Another backend implements `Summarizer` (`dashboard/lib/ai/summarizer.dart`)
for the model it runs, and returns it from `dashboard/lib/data/connect.dart`.

The player fetches the segment it needs and the next one, and keeps only a few
around the current moment, so long recordings do not fill the browser.
`#/replays/{id}?t={ms}` opens a recording at a moment, after signing in.
That is the link `Adasa.getReplayUrl()` gives: `adasaDashboardUrl` in
`lib/src/backend/firebase/firebase_config.dart` points at the live site.

It is live at <https://adasa-phase0.web.app> (Hosting, free on Spark). The
first time: "Create account", copy the ID it shows, and add
`admins/<that ID>` with `owner: true` in the console (see "Access and
settings").

To publish a change:

```sh
cd dashboard && flutter build web --output=../firebase/hosting
cd ../firebase && firebase deploy --only hosting
```

After adding a package with web code (a Firebase plugin, say), run `flutter
clean` in `dashboard/` first. The build for `../firebase/hosting` keeps its
own list of web plugins and may not notice the new one, which then silently
does nothing: App Check went missing this way once.

To work on it, from `dashboard/`, against the same project:

```sh
flutter run -d chrome
```

Against the emulators instead: `flutter run -d chrome
--dart-define=USE_EMULATOR=true`, with `firebase emulators:start --only
auth,firestore,storage --project demo-adasa` in `firebase/`.

Not in it yet: a picture of each recording in the list, filters by device or
version, speeds and skipping idle time (phase 2 in the plan), recording
settings, which are set in the console for now, and the summary in the list
of recordings.

## Test

```sh
flutter analyze && flutter test
cd example && flutter test
cd dashboard && flutter analyze && flutter test
```

The dashboard reads recordings with the browser's own gzip. That part runs in
a browser too (any Chromium; here, Brave):

```sh
cd dashboard
CHROME_EXECUTABLE="/Applications/Brave Browser.app/Contents/MacOS/Brave Browser" \
  flutter test --platform chrome test/adz_test.dart test/timeline_test.dart \
  test/session_timeline_test.dart test/anthropic_summarizer_test.dart \
  test/gemini_summarizer_test.dart
```

The tests never call a model: `anthropic_summarizer_test.dart` checks the
request and each kind of answer against a mock client, and
`gemini_summarizer_test.dart` each kind of Gemini answer and failure.

`dashboard/test/fixtures/sdk_segment.dart` is a segment made by the SDK's own
`SegmentBuilder`. If the `.adz` format changes, make it again.

The rules, on the emulators (needs Java 21; Android Studio has one):

```sh
cd firebase
JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home" npm test
```

That runs in a `demo-adasa` project, which exists only in the emulators.

Before a release, check on real phones: the mask overlay on every example
screen, an Android screen with `FLAG_SECURE`, uploads after leaving the app on
iOS, and a 30-minute recording for battery and data use.

## Before real users

Phase 0 has the limits of Nabd's phase 0, and more, because recordings show
people's screens:

* Anyone with an app's API key can write data for that app, and upload files
  that look like segments. The token passed to `init` is not checked.
* Firebase must be in me-central2, and the lawyers must approve the consent
  text, before anyone records a real person (PDPL).
* The dashboard keeps no record of who watched which recording (the plan's
  view log, phase 1), and anyone can create an account on it: access comes
  only from `admins/`, which only the console can write.
* Nothing deletes recordings after 30 days on the free plan.
* AI summaries use Gemini's free tier, where Google may use what is sent:
  test recordings only. And App Check stops other sites from using the
  project's Gemini, not someone on the dashboard's own page, who needs no
  admin rights to call it. Real recordings need a paid model, the call on
  the server (phase 1), and the customer's consent in the contract before
  `aiSummaries` is set.
* Masking has unit tests, not the OCR check over real screens that the plan
  asks for. That test needs a control: a frame with masking off must be
  readable, or a pass means nothing.
