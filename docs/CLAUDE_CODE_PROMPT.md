I'm building **InEarTime**, a personal app (never going to the App Store) that tracks how long my AirPods Pro 2 are in my ears, on my Mac and iPhone, with an iPhone widget. Read `CLAUDE.md` fully before doing anything. It has the architecture, the backend contract, the tracking rules and the build phases. Also read `docs/BLE_PROTOCOL.md` and `scripts/airpods_scan.swift` (a working BLE scanner I already ran successfully on this Mac).

About me: I'm a professional web developer (Angular, NestJS, SQL Server, Supabase), but I have **never built a Mac or iPhone app and never used Xcode**. Xcode is installed and my Apple ID is added under Xcode > Settings > Accounts (free Personal Team). Homebrew, XcodeGen, git and gh are installed. The repo is pushed to my private GitHub repo `InEarTime`.

Already done, don't redo:
- Supabase project `InEarTime` (ref `rwmziunboumgcevukuso`) is live with all migrations in `supabase/migrations/` applied and tested. Use the RPCs exactly as described in `CLAUDE.md`. Don't change the schema without asking me.
- I created my Supabase user and turned off sign-ups. My widget token is in `Config/Secrets.xcconfig` (gitignored). The Supabase URL and publishable key are already in it.

How I want you to work:
1. **Do everything you can from the terminal yourself**: generate the project with XcodeGen, build with `xcodebuild`, run tests, launch the Mac app, install on my iPhone with `xcrun devicectl`, commit and push. Only ask me for things you can't do (clicks in Xcode or on the iPhone, permission prompts, wearing tests, passwords).
2. When you need me to do something, tell me **exactly** where to click (menu > item > button) and why, in plain words. Assume I don't know Apple terminology. When you use a new Apple concept (entitlements, Info.plist, signing, App Groups, schemes, provisioning), explain it in one or two sentences the first time, because I want to learn.
3. Work **phase by phase** as listed in `CLAUDE.md`. At the end of each phase, summarise what was built, what I should test, commit with a clear message, push to `origin main`, and **wait for my go-ahead** before the next phase.
4. Before Phase 1, check the toolchain (`xcodebuild -version`, `xcodegen --version`, Swift version, signed-in team) and fix what's missing. Find my Personal Team ID (for example with `security find-identity -v -p codesigning` or by reading Xcode's account data) and write it into `Config/Secrets.xcconfig` as `DEVELOPMENT_TEAM`. If you can't find it, tell me exactly where to look in Xcode.
5. Keep secrets out of git. Never use a Supabase service role key.
6. If something in `CLAUDE.md` turns out to be wrong on the real hardware (especially the iPhone headphone motion behaviour in Phase 4), stop, show me the evidence from the debug logs, propose the fix, and update `CLAUDE.md` once I agree.
7. Prefer simple, readable SwiftUI and Swift concurrency over clever abstractions. This is also a learning project for me, so add short comments where Apple-specific behaviour isn't obvious.

Phase checkpoints I care about:
- **Phase 3 (Mac):** I wear the buds for about 10 minutes, take them out, put them in the case, and the menu bar total plus the Supabase `today_summary` match what I did, within about 30 seconds.
- **Phase 4 (iPhone):** first build only the debug screen and prove with me, on my real iPhone, what `CMHeadphoneMotionManager` and the audio route do when a bud leaves my ear, when both go in the case, and when the AirPods switch to the Mac. Then implement the state mapping based on what we actually saw. Confirm background audio doesn't interrupt YouTube or Instagram reels.
- **Phase 5 (widget):** the small widget shows today's in-ear time ticking live while I'm wearing the buds, and stops ticking within about a minute of them going back in the case.

Start by confirming you've read the docs, then give me a short plan for Phase 1 and the toolchain check, then begin.
