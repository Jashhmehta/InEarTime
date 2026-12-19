# InEarTime: your checklist

Everything here needs you (your passwords, your devices, or a click only you can make). Claude Code does the rest. Tick items as you go.

## Already done for you

- [x] Supabase project **InEarTime** created (Mumbai region, free tier)
- [x] Database built and tested: event log, device presence, sessions, merge logic, 3-hour stale cap (cron), daily totals, widget access, realtime
- [x] Repo contents prepared: `CLAUDE.md` (architecture + rules), BLE protocol notes from your own tests, migrations, scanner script, secrets template
- [ ] GitHub repo: could not be created from Claude because GitHub isn't linked to this session. You'll make it in step 5 (two commands).

## 1. Free up space and install Xcode (about 1 to 2 hours, mostly download)

- [ ] Keep at least **40 GB free** on the Mac (Xcode plus the iOS components are big).
- [ ] Open the **App Store** app, search **Xcode**, click **Get**. It's free and comes from Apple.
- [ ] Open Xcode once. Accept the license. When it asks which platforms to install, tick **iOS** (macOS is included).
- [ ] In Xcode: menu **Xcode > Settings > Accounts > +** (bottom left) > **Apple ID**, and sign in with your normal Apple ID. This creates your free "Personal Team" for signing apps.
- [ ] Open **Terminal** and run: `sudo xcode-select -s /Applications/Xcode.app` (enter your Mac password; nothing shows while typing).

## 2. Install the command-line tools (10 minutes)

- [ ] Homebrew (the Mac package manager). Paste in Terminal and follow its prompts, including the 2 "Next steps" lines it prints at the end:
  `/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"`
- [ ] Then: `brew install xcodegen gh git`

## 3. Install Claude Code (5 minutes)

- [ ] `curl -fsSL https://claude.ai/install.sh | bash`
- [ ] Open a **new** Terminal window, run `claude --version`. You should see a version number.
- [ ] Run `claude` once and log in with your Claude account when asked.

## 4. Supabase: create your login and widget token (5 minutes)

Dashboard: https://supabase.com/dashboard/project/rwmziunboumgcevukuso

- [ ] **Authentication > Users > Add user > Create new user.** Use your email and a strong password, and tick **Auto Confirm User**. Remember the password: you'll type it once into the Mac app and once into the iPhone app.
- [ ] **Authentication > Sign In / Providers** (may be under Configuration): turn **off "Allow new users to sign up"**, so nobody else can create an account.
- [ ] **SQL Editor > New query**, run this with your email, and copy the long code it returns (that's your widget token):
  `select public.issue_widget_token('your@email.com');`
  If you lose it, run it again and use the new one.

## 5. Put the project on your Mac and GitHub (5 minutes)

- [ ] Download **InEarTime.zip** from the chat and unzip it into a folder you'll keep, for example `~/Projects/InEarTime`.
- [ ] In Terminal:
  ```
  cd ~/Projects/InEarTime
  cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig
  open -e Config/Secrets.xcconfig
  ```
  Paste your widget token after `WIDGET_TOKEN =`, then save. Leave `DEVELOPMENT_TEAM` for Claude Code to fill in.
- [ ] Create the private GitHub repo and push:
  ```
  gh auth login            # choose GitHub.com > HTTPS > Login with a web browser
  git init -b main && git add . && git commit -m "Initial InEarTime setup"
  gh repo create InEarTime --private --source=. --push
  ```

## 6. Prepare the iPhone (10 minutes, first time only)

- [ ] Plug the iPhone into the Mac with a USB-C cable. On the iPhone, tap **Trust** and enter your passcode.
- [ ] In Xcode: menu **Window > Devices and Simulators**. Wait until your iPhone shows up and finishes "preparing".
- [ ] On the iPhone: **Settings > Privacy & Security > Developer Mode > On**. The iPhone restarts; confirm **Turn On** afterwards. (This option only appears after the iPhone has been connected to Xcode.)

## 7. Build with Claude Code

- [ ] In Terminal: `cd ~/Projects/InEarTime && claude`
- [ ] Paste the whole of **CLAUDE_CODE_PROMPT.md** as your first message.
- [ ] Claude Code works in phases and stops when it needs you. Expect to:
  - Approve its terminal commands (or allow them for the session)
  - Click **Allow** when macOS asks if InEarTime can use **Bluetooth**
  - Sign in once in the Mac app with your Supabase email and password
  - After the first iPhone install: **Settings > General > VPN & Device Management > your Apple ID > Trust**
  - Allow **Motion & Fitness** on the iPhone, and sign in once in the iPhone app
  - Do the wearing tests it asks for (buds in/out, case open/close) and report what you see

## 8. Add the widget

- [ ] Long-press the Home Screen > **Edit > Add Widget**, search **InEarTime**, pick small or medium.
- [ ] Lock Screen: long-press the Lock Screen > **Customize > Lock Screen** > tap the widget area > InEarTime.

## Ongoing

- [ ] **Every 7 days:** the iPhone app and widget stop opening (free Apple ID limit). Plug in the iPhone, open Claude Code in the project and say "reinstall the iOS app", or in Xcode pick the iOS scheme and press **Run** (play button). The Mac app doesn't expire.
- [ ] **First week:** sanity check. Wear the buds for a timed 30 minutes and compare with the app. Tell Claude Code if it's off.
- [ ] Keep the Mac app running (it launches at login). It only tracks while the Mac is awake.

## Known limits of v1

- Office time on the ThinkPad isn't tracked (planned for v2).
- iPhone tracking relies on headphone motion. Claude Code verifies this on your phone in phase 4 before trusting it.
- If the Mac or iPhone is offline for more than a few minutes, those minutes are logged but not counted toward sessions.
