# Replacing the backend (not published)

Phase 0 runs on Firebase. Phase 1 puts Adasa's own server in its place. This
says what any server must do for the SDK, so the switch touches one folder.

## What to change

1. Write a folder next to `lib/src/backend/firebase/` with the three
   interfaces of `lib/src/backend/adasa_backend.dart`.
2. Return them from `connectBackend` in `lib/src/backend/connect.dart`. That
   is the only place that chooses the server.
3. Delete the Firebase folder and its packages. `test/swap_backend_test.dart`
   shows the public API working on another backend.

## Events (`AdasaBackend`)

The same contract as Nabd's `NabdBackend`, so the two can share one server:

* `send` returns at once and never throws.
* A record survives being offline and the app being closed, and is delivered
  later, in the order it was sent.
* A record delivered twice is stored once, by its `id` (32 hex).

A record (`lib/src/core/record.dart`) is Nabd's, plus where it falls on a
recording: `replayId` and `replayMs` (milliseconds into it), when one was
running. The server stores events, profiles, identities and anonymous links
as Nabd's does (Nabd's BACKEND.md).

Events the SDK makes itself:

| Name | Properties |
|---|---|
| `App Launched` | none. Starts a visit; sent even with `setOptOut(true, true)` |
| `Screen Viewed` | `Screen Name` |
| `Replay Started` | `replay_id` |
| `Replay Stopped` | `replay_id`, `reason`: `stop`, `max`, `background`, `consent`, `optout`, `kill`, `sample`, `owner`, `unsupported` |
| `Consent Given`, `Consent Withdrawn` | `text_version` |
| `Error` | `type`, `message` (redacted), `stack_hash`, `screen` |
| `Background` | `background_ms` |
| `Rotation` | `orientation` |
| `Charged` | the order, and `items` |

## Recordings (`AdasaReplayStore`)

* `upload(info, bytes)` returns true once the file is stored and indexed.
  False means "try again later": the SDK keeps the file and waits 5 seconds,
  then twice as long each time, up to 30 minutes. It never throws.
* The same segment can arrive twice. Storing it must be idempotent on
  `replayId` and `seq`.
* If the server refuses a segment for good, return true. The queue sends the
  oldest first, so a refused segment that stays would hold up the rest.
* Segments of one recording arrive in order, but possibly days later: they
  wait on the phone for up to 7 days.
* `replayUrl(replayId, ms)` is the dashboard page that plays it from `ms`.

Who a recording belongs to (account, visit, anonymous ID, device) is fixed by
its first segment. `identity` can be added once, when the user logs in during
it. Delete recordings 30 days after they start.

Phase 0 has two: `FirebaseReplayStore` (files in Storage, needs the Blaze
plan) and `FirestoreReplayStore` (files cut in pieces of 800 KiB inside
Firestore, for the free plan). `adasaSegmentsInStorage` in
`firebase_config.dart` chooses. Phase 1, as planned: `POST
/v1/replay/segments` returns a signed upload URL, the SDK uploads to it, then
`POST .../complete`.

### A segment (`AdasaSegmentInfo`)

Sent beside each file: `replayId` (`r-` and 32 hex), `seq` (0, 1, 2...),
`sessionId`, `anonId`, `deviceId`, `identity` (optional), `replayStartTs`,
`startTs`, `endTs` (ms since 1970, the phone's clock), `frames`, `bytes`,
`codec` (`webp`, `jpeg`, or `none` without frames), `w`, `h` (frame pixels),
`platform`, `osVersion`, `model`, `appVersion`, `screens` [names], `errors`
(count).

About the phone, each one optional (null when unknown): `sessionNumber` (this
install's nth visit), `brand`, `language`, `appBuild`, `buildMode` (`debug`,
`profile` or `release`), `store` (an Android installer's package name, or
`testflight` or `app_store`), `network` (`wifi`, `cellular`, `ethernet`,
`vpn`, `other`, `none`), `carrier`, `country` (ISO 3166 code of the mobile
network), `timeZone` (IANA). Only Android tells apps `carrier` and `country`.

`gestures`: what the fingers did in this segment, [{`t` (ms into the
recording), `k` (`tap`, `double_tap`, `long_press`, `swipe_left`,
`swipe_right`, `swipe_up`, `swipe_down`, `trail`, `pinch`), `x`, `y` (where
it began, logical pixels), `ms` (how long)}], 300 at most. Not in the `.adz`
file: kept beside it, the timeline is read without the files.

`friction`: the problems of the whole recording so far (`rage_tap`,
`dead_tap`, `ui_freeze`, `rage_quit`), every segment with all of them, so
adding them to the recording's tags is idempotent. Errors are `errors`, as
before. The problems themselves arrive as events (`Rage Tap`, `Dead Tap`,
`UI Freeze`, `Rage Quit`), dated when they happened.

### The `.adz` file, version 1

| Bytes | Holds |
|---|---|
| 0-3 | `ADZ1` |
| 4-7 | N, the length of the header, unsigned big-endian |
| 8 to 8+N | The header: JSON, gzipped |
| After | The frames, one after the other |

The header:

| Key | Holds |
|---|---|
| `v` | 1 |
| `replayId`, `seq`, `sessionId`, `anonId`, `identity` | As above |
| `replayStartTs`, `startTs`, `endTs` | As above |
| `w`, `h` | Frame size in pixels |
| `lw`, `lh` | Size of the recorded area in logical pixels. Touches use these |
| `codec`, `sdk` | `webp` or `jpeg`; `{name, v}` |
| `frames` | [{`t` (ms into the recording), `off`, `len` (where in the frame bytes), `hash`, `w`, `h`, `key`}]. Every frame is a whole picture |
| `touches` | [{`t`, `x`, `y` (logical pixels), `phase` (`down`, `move`, `up`, `cancel`), `pointer`}] |
| `scroll` | [{`t`, `dy`}] |

`decodeAdz` in `lib/src/replay/segment.dart` reads it back.

## The dashboard (`dashboard/lib/data/replay_repository.dart`)

What the next server must give the dashboard, to an admin of the app only:

* An app's recordings, newest first, 50 at a time: all, with errors, with
  one friction tag, of one identity, of one anonymous ID, or that showed one
  screen. Up to 100 of one user, for their journey.
* A user's profile (`profileId`): the properties the app set.
* One recording by ID, or nothing when it is missing or not theirs.
* A recording's segments in order, with their gestures, and each one's
  `.adz` file. Phase 1, as planned: short-lived read URLs, and a log of who
  watched what.
* The events of a recording (`replayId`, oldest first), and a user's latest
  events (`profileId`, newest first).
* An app's latest events as they arrive, newest first, all or of one name.
* Whether the app's owner agreed to AI summaries, and a recording's summary:
  read it, and save one (text, model, language), refused unless they agreed.
  The writer and the time come from the server, and it is deleted with the
  recording.
* The AI model that writes summaries. On Firebase, Gemini through Firebase
  AI Logic, which App Check limits to the dashboard's own pages, though not
  to its admins. A server should let only admins of an app that agreed call
  it.

## Settings (`AdasaConfigSource`)

A map, empty when nothing is set, null when it could not be read: `record`,
`kill` (booleans), `sampleRate` (0 to 1), `maskLevel` (`strict`, `balanced`,
`custom`), `maxFps` (1 to 2), `width` (240 to 480), `quality` (10 to 90),
`segmentSec` (5 to 60), `wifiOnly`. Values out of range are clamped. A mask
level can only make masking stricter than the app's. Anyone with the app's
key can read them, so nothing private goes in.

## Don't copy these from the MVP

* Writes without authentication. Check the token passed to `init`.
* Trusting the phone's clock: phase 0 accepts 2 days of skew.
* Settings and the Firebase project baked into the SDK.
