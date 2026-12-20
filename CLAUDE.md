# InEarTime: project guide for Claude Code

Personal tool (never shipped to the App Store) that tracks how long Jash's AirPods Pro 2 (USB-C) are in his ears and out of the case, from a Mac and an iPhone, synced through Supabase, shown in a menu bar app, an iPhone app, iPhone Home/Lock Screen widgets and later a Live Activity.

The owner is an experienced web developer (Angular, NestJS, SQL) but has **never built an Apple app and has never used Xcode**. Explain Apple-specific steps in plain words when you ask him to do something, and do everything you can from the terminal yourself.

## Hardware and accounts

- MacBook Air M4, iPhone 16, AirPods Pro 2 (USB-C), model ID `0x2024`
- Free Apple ID (personal team). No paid developer account. Consequences:
  - iPhone builds expire after 7 days; rebuild and reinstall weekly
  - No push notifications, no CloudKit. Do not use them.
  - Do not depend on App Groups or shared keychain between app and widget. The widget authenticates with its own build-time token (see below).
- Mac stays at home. Office laptop is out of scope for v1.

## Repository layout (target)

```
InEarTime/
├─ CLAUDE.md                  this file
├─ project.yml                XcodeGen spec (source of truth for the Xcode project)
├─ Config/
│   ├─ Secrets.example.xcconfig
│   └─ Secrets.xcconfig       gitignored: team ID, Supabase URL/key, widget token
├─ Packages/EarCore/          shared Swift package (models, BLE parser, debouncer, Supabase service, offline queue)
├─ Apps/
│   ├─ InEarTimeMac/          macOS menu bar app (BLE scanner)
│   ├─ InEarTimeiOS/          iOS tracker app (headphone motion + audio route)
│   └─ InEarTimeWidget/       iOS WidgetKit extension (Home + Lock Screen)
├─ supabase/migrations/       already applied to the live project, do not re-run
├─ scripts/airpods_scan.swift working BLE scanner prototype (reference implementation)
└─ docs/BLE_PROTOCOL.md       decoded advertisement format, verified on the real device
```

Use **XcodeGen** (`brew install xcodegen`, then `xcodegen generate`). Never hand-edit `.pbxproj`. `InEarTime.xcodeproj` is generated and gitignored.

Swift 6 / SwiftUI, minimum macOS 14 and iOS 17. Dependency: `supabase-swift` via Swift Package Manager (declared in `project.yml` and `Packages/EarCore/Package.swift`).

## Backend contract (Supabase project `InEarTime`, ref `rwmziunboumgcevukuso`, region ap-south-1)

Already built and tested. Apps talk to it **only through these RPCs**; tables are read-only to clients via RLS and nothing writes tables directly.

| RPC | Who calls | Purpose |
|---|---|---|
| `report_state(p_device, p_source, p_state, p_buds_in_ear, p_buds_in_case, p_observed_at, p_event_id, p_meta)` | Mac + iPhone apps, signed in | Send a state. Returns today's summary JSON. |
| `today_summary(p_tz)` | apps, signed in | Today's totals (IST by default) |
| `daily_totals(p_days, p_tz)` | apps, signed in | History for charts |
| `widget_summary(p_token, p_tz)` | widget, anon key + personal token | Same JSON as `today_summary`, no login |

Values:
- `p_device`: `mac` | `iphone`
- `p_source`: `ble` | `motion` | `connection` | `manual`
- `p_state`: `in_ear` | `out_of_case` | `in_case` | `unknown`
- `p_event_id`: a new UUID made on the device for every **state change** (idempotent retries). Pass `null` for heartbeats.

Calling rules:
1. On every **debounced** state change: call `report_state` with a fresh `p_event_id`.
2. Every **60 s** while running: heartbeat = `report_state` with the current state and `p_event_id = null`.
3. A device's claim counts only if its last heartbeat is under 3 minutes old. Mac outranks iPhone. `unknown` never wins.
4. If offline, queue calls locally (SwiftData or a JSON file) and flush in order when back online. Known v1 limitation: events replayed more than 3 minutes late are kept as history but do not create sessions.

Summary JSON fields: `in_ear_seconds`, `out_of_case_seconds`, `estimated_in_ear_seconds`, `is_in_ear`, `is_out_of_case`, `current_in_ear_started_at`, `tracker_live`, `last_heartbeat`, `server_now`, `day_start`, `devices[]`.

Server side (already done, for your understanding): a merge function opens and closes `in_ear` and `out_of_case` sessions from the winning claim; a `pg_cron` job closes sessions with no evidence for 3 hours; Realtime is enabled on `device_presence` and `sessions`.

Auth: email/password via Supabase Auth, one user (Jash). Sign-ups are disabled. The apps show a one-time sign-in screen; `supabase-swift` keeps the session in the keychain.

## Tracking rules (v1)

### Mac (BLE, most accurate, only while the Mac is awake and nearby)
Parse Apple proximity-pairing advertisements (see `docs/BLE_PROTOCOL.md`). Only accept model `0x2024` with RSSI >= -65 dBm.
- `buds_in_ear = bit1 + bit3` of the status byte
- `buds_in_case = popcount((byte9 >> 4) & 0b11)` (per-bud charging flags)
- state: `in_ear` if buds_in_ear > 0; else `in_case` if buds_in_case == 2; else `out_of_case`
- Flat-case guard: if the case battery nibble reads 0 and buds_in_case == 0 with buds_in_ear == 0, treat as `in_case` (buds in a dead case do not charge).
- Debounce: a new state must hold 10 s before it is reported.
- Silence: no matching advert for 60 s means report `unknown` (case closed or out of range). The `in_case` that preceded a case-close was already reported, so sessions close correctly.
- Launch at login (`SMAppService.mainApp`). Menu bar title shows today's in-ear total, for example `5h 42m`, with a dot when in ear.

### iPhone (headphone motion, covers time away from the Mac)
Keep the app alive in the background with a silent looping audio player: `AVAudioSession` category `.playback` with option `.mixWithOthers`, `UIBackgroundModes = audio`. It must never interrupt music, reels or YouTube.
Verified on the real hardware on 20 Dec 2026, with the Mac's BLE log as
independent ground truth. The mapping below is what the device actually does,
not what we assumed. See `docs/PHASE4_FINDINGS.md` for the evidence.

- `CMHeadphoneMotionManager`: motion updates streaming means `in_ear`.
  Packets arrive at roughly 50/s whenever the buds are worn.
- Motion stopped (no packets for over 1 s) **and** no AirPods route means
  `unknown`. Taking the buds out disconnects them from the phone within about
  1.5 s, and it does so identically whether they go on a desk, into a pocket
  or into the case, so the phone cannot tell those three apart. Do not try to
  infer `in_case` here: `in_case` and `out_of_case` are the Mac's job.
- Route still present but motion stopped means `out_of_case`. Kept for
  completeness, but it was never once observed in testing; the route always
  vanished together with the motion.
- Route disappears while motion was still streaming means `unknown` (switched
  to another device; do not end the session).
- Known limitation: buds held in the hand can read as `in_ear` for a few
  seconds, because fingers over the skin sensors fool the ear detection. This
  self-corrects as soon as they are put down.
- Same 10 s debounce and 60 s heartbeat as the Mac.
- Subscribe to Supabase Realtime on `device_presence`; on any change, call `WidgetCenter.shared.reloadAllTimelines()`.

### Widget (iOS WidgetKit)
- Calls `widget_summary` over plain HTTPS (`POST {SUPABASE_URL}/rest/v1/rpc/widget_summary` with headers `apikey` and `Authorization: Bearer` set to the publishable key, body `{"p_token": "..."}`). Token, URL and key come from `Secrets.xcconfig` via Info.plist.
- When `is_in_ear && tracker_live`: show a self-ticking timer, `Text(timerInterval: start...Date.distantFuture, countsDown: false)` or `Text(start, style: .timer)`, with `start = Date() - in_ear_seconds`. No refresh is needed for ticking.
- When not live: static total plus "paused, last seen HH:mm".
- Show the out-of-case total as a secondary number; mark estimated time subtly.
- Timeline policy `.after(15 minutes)`; the iOS app also forces reloads on state changes.
- Families: systemSmall, systemMedium, accessoryCircular, accessoryRectangular, accessoryInline.

## Build phases (do them in order, stop at each checkpoint)

1. **Toolchain + skeleton**: XcodeGen project with the three targets plus EarCore, builds clean from the terminal (`xcodebuild`).
2. **EarCore**: models, BLE parser (port `scripts/airpods_scan.swift`), debouncer, Supabase service, offline queue. Unit tests for the parser using the real byte samples in `docs/BLE_PROTOCOL.md`.
3. **Mac app**: menu bar UI, sign-in, scanner, reporting, heartbeat, launch at login. Checkpoint: Jash wears the buds for 10 minutes and the totals match.
4. **iOS app**: sign-in, debug screen, background audio, motion and route detection, reporting, Realtime. Checkpoint: verify motion behaviour on the device.
5. **Widget**: Home and Lock Screen widgets with the ticking timer.
6. **Later (v1.1)**: Live Activity and Dynamic Island, history charts from `daily_totals`, HealthKit headphone audio exposure comparison.

## Conventions

- Keep the Supabase URL, keys, widget token and team ID out of git (`Config/Secrets.xcconfig` is gitignored). In `.xcconfig`, `//` starts a comment, so write URLs as `https:/$()/host`.
- Never use the service role key in any app.
- Small, focused commits with clear messages. Push to `origin main` at the end of each phase.
- Before asking Jash to click something in Xcode, say exactly where it is (menu, tab, button label) and why.
- Do not change the database schema without a new migration file in `supabase/migrations/` and Jash's go-ahead.
