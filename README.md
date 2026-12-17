# Lumio chat (mobile take-home)

A small Flutter chat client that stays correct when the network, the session
and the server misbehave. It runs against `lib/lumio_homework_server.dart`
(unchanged) with the **chaos** preset by default.

> Screen recording: [`docs/demo.mp4`](docs/demo.mp4) (about 3 minutes, chaos preset, stats line visible)

## How to run

```bash
flutter pub get
flutter run                                   # chaos preset (default)
flutter run --dart-define=LUMIO_PRESET=chaos
flutter test                                  # all tests, fake time, no real waits
```
[pubspec.lock](pubspec.lock)
Flutter stable 3.32 or newer (Dart 3.8+). Android or iOS. Each preset keeps
its own server state file and local database in the app documents folder, so
data survives the app being killed.

The **debug panel** sits at the bottom of every screen: the live
`server.stats` line (tap it to collapse the buttons), an online switch,
"Expire token", "Revoke refresh token", a conversation picker and "Peer sends
a message". It hides while the keyboard is open.

## Stack and why

| Choice | Why |
| --- | --- |
| `flutter_bloc` (Bloc for the chat screen, Cubits elsewhere) | Events make the chat screen's inputs explicit (scroll, send, retry, data changed) and `bloc_concurrency` transformers solve real races: `restartable` for reloads, `droppable` for paging. Cubits are enough for simpler screens. |
| `sqflite` | Plain SQL, no code generation, so every query is readable in one file. Transactions give atomic upserts. |
| `fake_async` + an in-memory store in tests | The whole data layer runs against the real fake server in fake time. |
| No DI package | One composition root (`app/bootstrap.dart`) plus `RepositoryProvider`. |

## Architecture

```
presentation/   Widgets + Blocs/Cubits. Depend only on domain.
    │
domain/         Entities, repository interfaces, use cases. Pure Dart.
    │  (implemented by)
data/           Repositories, SQLite store, AuthSession, SyncEngine, Outbox.
    │
lumio_homework_server.dart   (the "network")
```

Rule: **the UI only ever reads local storage.** The network writes into
storage; storage changes notify the UI.

```
           ┌──────────────── ChatRepositoryImpl ────────────────┐
 UI ──────▶│ sendMessage / markRead / messages / conversations   │
 (Blocs)   │                                                     │
   ▲       │   Outbox ──send()──┐          ┌── SyncEngine         │
   │       │                    ▼          ▼   connect/Ready/     │
   │       │              AuthSession.run()    catch-up/events    │
   │       │              (single-flight refresh)                 │
   │       │                    │                                 │
   │       │              ChatLocalDataSource (SQLite)            │
   └─changes stream──────────── ┘                                 │
           └─────────────────────────────────────────────────────┘
```

### Path of a message I send

1. `ChatBloc` gets `ChatMessageSubmitted` and calls the `SendMessage` use case.
2. `ChatRepositoryImpl.sendMessage` inserts a **pending** row with a new uuid
   `clientId` and the local time. The bubble appears at once with a clock icon.
3. The `Outbox` lane for that conversation picks it up (only while the live
   connection is Ready; offline it stays pending, it doesn't burn retries).
4. `AuthSession.run(send)` calls the server with the **same clientId** on every
   try.
5. Success, or the echo `MessageEvent`, goes through `SyncEngine.ingest`, which
   upserts by `clientId`: the pending row becomes **sent** with its `seq`.
6. Ticks are computed from the conversation's receipt counters:
   `seq <= peerReadUpTo` is read, `seq <= deliveredUpTo` is delivered.

### Path of a message I receive

1. `MessageEvent` arrives on the live connection. Events are handled one at a
   time (a future chain) so writes stay ordered.
2. `ingest` upserts by `clientId` (a duplicate just overwrites itself), raises
   `lastSeq`, and advances `syncedUpTo` while seqs are gap-free.
3. If `lastSeq > syncedUpTo` there is a hole, so `syncTail` runs `fetchSince`.
4. The repository emits the conversation id; the list and chat reload from
   SQLite, ordered by `seq`.

## Sync and session handling

**Duplicates.** Every server message is keyed by `clientId` (the server sets it
to the server id for other people's messages). Live duplicates, the echo of my
own message, the send reply and catch-up results all collapse into one row.
Rows only move forward: a confirmed row can't become pending or failed again,
because those updates are written as `... WHERE seq IS NULL`.

**Ordering.** By `seq` only. Unconfirmed rows have no seq yet and sit at the
bottom by creation time. Server `sentAt` is display-only.

**Retries.** The outbox retries with exponential backoff and jitter (about 1 s,
2 s, 4 s, 8 s) and the same clientId. After 5 failed attempts while online the
message shows **failed, tap to retry**; tapping requeues the same row and
clientId. Pending rows are in SQLite, so they survive the app being killed and
resend on the next Ready.

**Reconnecting.** While offline, reconnect attempts back off up to 30 s. When
the network comes back (the debug panel's Online switch plays the part of a
connectivity listener) the remaining wait is skipped, and outbox lanes that
were sleeping between retries wake up, so pending messages go out within a few
seconds. Sending a message while waiting to reconnect also tries the
connection straight away.

**Catch-up after reconnecting.** After every `ReadyEvent`:
`fetchConversations` (lastSeq and my server-side read position) →
for each chat `fetchSince(syncedUpTo)` in pages → `fetchReceipts`. A chat that
was never opened gets only its newest page (`fetchBefore`), so the 5,000
message chat costs one request. Receipts are fetched, not just listened for,
so ticks are right even if a live `ReceiptEvent` was lost. Receipt counters are
max-merged, so a late event can't move a tick backwards.

**markRead.** Only called while the connection is Ready. The local read
position is saved immediately (badge clears at once). If the server's value
(from `fetchConversations`) is behind after a reconnect, it is sent again. The
chat reports only up to the end of the gap-free run of loaded messages, so a
hole is never marked read. `droppedEmits` stays at 0.

**Sign-in.** Retries up to 4 times with backoff, so one failed call under
chaos doesn't show an error. After sign-in the chat list shows a spinner until
the server's conversation list has arrived once, so "No conversations yet"
only appears when the list really is empty.

**Token refresh.** Every authenticated call goes through `AuthSession.run`. On
`AuthExpiredException` it refreshes once and retries. Concurrent callers share
one in-flight refresh future, because refresh tokens rotate and a second
refresh with the same token would be rejected. A call that failed with an old
token after someone else already refreshed just retries with the new one. New
tokens are saved before use. `NetworkException` during refresh keeps the
session (callers retry with backoff). Only `InvalidRefreshException` clears
tokens and shows the "You've been signed out / Sign in again" screen.

## Part B: B1, contact names

Why: it is the most self-contained track, it is easy to prove with unit tests,
and the trap ("numbers that only look like a match") is a real bug I have seen
in production apps that match on the last 7 to 9 digits.

* Every address-book number is normalised to E.164 with UAE as the home region
  (`+`, `00`, trunk `0`, spaces, dashes, brackets, `+971 (0)50…`).
* Matching is an exact map lookup on E.164, never a suffix match. So
  "Yousef (Riyadh)" `+966 50 555 0104` does not take the UAE peer
  `+971 50 555 0104` (that is "Yousef Ali").
* A trunk-0 number that isn't valid in the UAE is accepted as another
  country's local format only if exactly one known region says it is valid.
  That is how `01005550103` resolves to Egypt `+20 100 555 0103` (Nour Adel).
  This is a judgement call; ambiguous numbers are dropped rather than guessed.
* No name: the number is formatted per region (`+971 50 555 0105`).
* Reading and indexing 10,000 contacts runs in a background isolate
  (`Isolate.run`); the UI thread only does O(1) lookups.

The rules live in `data/contacts/phone_numbers.dart`. A production app would
use libphonenumber metadata instead of this small region table.

## Part C

**1. Android notifications arrive about 3 s later than iOS.**
First I'd check the FCM message priority. Normal-priority messages get batched
under Doze and App Standby; chat needs `priority: high`. Next, whether we send
a data-only message and then start the Flutter engine in the background and
fetch the message before showing anything: a cold engine start plus a network
call easily costs 2 to 3 s. I'd confirm with timestamps along the path: server
send time, FCM delivery (Firebase delivery data export), `onMessageReceived`
in logcat, and notification post time, on an idle device
(`adb shell dumpsys deviceidle force-idle`). Fix: high priority, put enough
content in the payload to show the notification natively without booting
Dart or calling the API, and check the channel importance is high.

**3. Stuck on "Connecting…" after an update, after one failed refresh.**
Most likely the refresh rotated on the server but the app didn't end up with
the new token: the write failed or went to a new storage key after the update,
or a failed refresh future was cached and every caller keeps awaiting or
rethrowing it. The app then treats the failure as retryable forever instead of
recovering or signing out. I'd confirm from server logs (reuse of an
already-rotated refresh token, or no refresh calls at all after the failure)
and by killing the app between the refresh reply and the token write. Fix:
persist new tokens before using them, always clear the in-flight refresh when
it completes (success or error), classify errors (invalid → sign-out screen,
network → backoff retry), and add a watchdog that forces a fresh refresh and
reports telemetry if "Connecting" lasts too long.

**4. Freeze for a few seconds after launch with large address books.**
Reproduce on a low-end Android device with 10k+ contacts in profile mode and
record a DevTools timeline. Look for long frames on the UI thread around the
contacts load: usually decoding a huge platform-channel result, normalising
every number, or matching inside `build`. Fix: read contacts after the first
frame, do normalisation and matching in a background isolate, keep a
normalised index cached in the database and update it incrementally, and only
resolve names for numbers actually on screen. Confirm with the same timeline:
no frames over 16 ms during startup.

## Nice to have

* **Platform channel (Kotlin and Swift):** `lumio/device_info` returns the
  device model and battery level, shown at the top of the debug panel. Dart:
  `lib/data/device/device_info_channel.dart` (returns null if the native side
  is missing, so it never crashes). Android: `MainActivity.kt`. iOS: inside
  `AppDelegate.swift`, so no Xcode project changes are needed. The Android side
  was built and run on real devices. I had no Mac, so the Swift side is written
  but not compiled or run.
* **Dark mode:** follows the system setting.
* **Arabic:** each message picks its own text direction, so Arabic reads right
  to left. The app itself isn't localised and the layout doesn't mirror.

## Trade-offs

* Unconfirmed messages are shown below all confirmed ones. If a retry is slow,
  a newer peer message can appear above my pending one until it gets its seq.
  That is the honest server order.
* One outbox lane per chat: a message stuck in retries delays the ones after
  it in the same chat, which keeps my own messages in send order.
* Reads re-query SQLite on each change instead of reactive queries; cheap at
  this size and simple to reason about, with bursts coalesced.
* Sign-out keeps local messages and pending sends (same user signs back in).
  A multi-account app would wipe them.
* The debug panel talks to `FakeChatServer` directly; it is debug-only.
* Small hand-written phone rules instead of libphonenumber.
* Jumping a very long offline gap pages through `fetchSince` from the last
  synced seq rather than jumping to the newest page and leaving a hole.

## With one more day

* Reactive queries (drift) and a list that keeps scroll position on inserts.
* Reply UI (B2) on top of the existing `replyToId` plumbing.
* Arabic localisation with a full RTL layout (bubbles already pick direction
  per message).
* Integration test on a device with the chaos preset, asserting
  `suspectedDuplicates == 0` and `droppedEmits == 0` after a few minutes.
* Structured logging of sync decisions for the debug panel.

## Time spent and AI use

**Time spent:** about 2 hours on implementation, testing and documentation

**AI tools:**  I used Claude (Anthropic) through Claude Code as an AI-assisted development tool.
I used AI to accelerate implementation, generate tests, review code and prepare documentation. I provided the technical direction and made the key implementation decisions, including BLoC, Clean Architecture, sqflite and the B1 track.
I worked iteratively, reviewing the generated changes in small commits, running the application on two Android devices using the chaos preset, and investigating issues discovered during testing. This included fixing sign-in failures under chaos conditions and a keyboard layout spacing issue.
I also used AI to help understand and review the implementation file by file. I can explain the architectural decisions, code flow and implementation details, and make changes independently..

## Tests

`flutter test` runs 54 tests, everything in fake time (`fake_async`), against the real
`FakeChatServer` with the `quiet` preset, wrapped by `test/helpers/test_server.dart`
for scripted faults (lost send reply, failing sends, failing refresh, a
hand-driven connection).

| Requirement | Test |
| --- | --- |
| Lost send reply | `outbox_test.dart`: lost reply, retried with the same clientId, stored once |
| Duplicate and out-of-order events | `sync_engine_test.dart`: duplicate and out-of-order events |
| Catch-up incl. missed receipt | `sync_engine_test.dart`: catch-up after reconnect fills messages and a missed receipt |
| Two concurrent AuthExpired, one refresh | `session_test.dart`: two calls hitting AuthExpired at once |
| Back online after a long outage | `outbox_test.dart`: back online after a long outage, sends go out right away; sending while waiting to reconnect tries the connection now |
| Widget test | `conversations_view_test.dart` (incl. spinner until the list syncs), `message_bubble_test.dart` |
| Also | platform channel (mocked), firstSync after the list fetch, offline send survives restart, fail then tap-to-retry, seq gap fill, markRead only after Ready, revoke signs out, 5,000-message paging, SQL semantics, phone matching, ChatBloc read reporting |
