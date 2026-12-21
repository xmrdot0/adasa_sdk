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

The repository is private: the machine needs access to it. Or, while
changing the SDK and an app together: `path: ../adasa_sdk`.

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
   { "collectionGroup": "chunks", "fieldPath": "expireAt", "ttl": true, "indexes": [] }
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
* Settings for an app go in `config/<accountId>`, field `replay`: `record`,
  `kill`, `sampleRate`, `maskLevel`, `maxFps`, `width`, `quality`,
  `segmentSec`, `wifiOnly`. They are read at launch and when the app comes
  back after an hour. Anyone with the app's key can read them.

## Dashboard

`dashboard/` is a Flutter web app, made the way Nabd's dashboard is: sign in
with email and password, an admin check, then the recordings of one app.

| Page | What it does |
|---|---|
| Recordings | Newest first. All, with errors, of one user, or with one screen: one filter at a time, as each has its own index |
| Player | The frames in order, each kept until the next. Touches as fading circles, rage taps (3 in a second in one place) in red. The bar and the list: screens white, events orange, problems red; a line or a click on the bar goes to its moment. Space plays, ← and → move 5 seconds. A button copies a link to the moment |
| User | Their recordings and latest events. Someone who never signed in is known by one install's anonymous ID |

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

To work on it, from `dashboard/`, against the same project:

```sh
flutter run -d chrome
```

Against the emulators instead: `flutter run -d chrome
--dart-define=USE_EMULATOR=true`, with `firebase emulators:start --only
auth,firestore,storage --project demo-adasa` in `firebase/`.

Not in it yet: a picture of each recording in the list, filters by device or
version, speeds and skipping idle time (phase 2 in the plan), and recording
settings, which are set in the console for now.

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
  flutter test --platform chrome test/adz_test.dart test/timeline_test.dart
```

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
* Masking has unit tests, not the OCR check over real screens that the plan
  asks for. That test needs a control: a frame with masking off must be
  readable, or a pass means nothing.
