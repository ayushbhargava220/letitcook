# letitcook — macOS app (v0.1)

**Install:** `curl -fsSL https://letitcook.app/install.sh | bash` · **Security:** see [SECURITY.md](SECURITY.md)


A menu bar app that keeps your Mac awake **with the lid closed** while an AI coding agent
(Claude Code, Codex, Cursor's agent) is working — then notifies you and lets the Mac sleep.

## How it works

```
LetItCook.app  (menu bar UI, runs as you)
 ├─ AgentMonitor    is an agent working?  ← Claude Code hooks (exact) + process watch (fallback)
 ├─ SystemMonitor   battery · charger · thermals · lid state
 ├─ CookController  every 5s: decide hold / release, safety cutoffs, notifications
 └─ HelperClient ──XPC──▶ LetItCookHelper  (launchd daemon, root)
                            only: holdAwake(lease) · release · status · version
                            runs only: /usr/bin/pmset -a disablesleep 1|0
```

**Security model**
- The helper accepts connections **only** from the letitcook app signed by your Team ID
  (checked by the OS using the caller's audit token), and the app only talks to a helper
  signed by your Team ID.
- Four fixed operations. No strings, paths or commands cross the XPC boundary.
- Every "keep awake" is a **90-second lease** the app renews every 30s. If the app crashes
  or is force-quit, the helper restores normal sleep by itself.
- The helper resets sleep to normal every time it starts (including every boot).
- Quitting the app releases sleep before exiting.
- The app never reads code, prompts or terminal output. The Claude hook records only
  the session ID, the state and the working directory.

**Agent detection**
- *Claude Code (recommended):* "Connect Claude Code" adds hooks to `~/.claude/settings.json`
  (backup saved as `settings.letitcook-backup.json`). Claude then reports `working`
  (prompt submitted / tool use), `waiting` (needs your input), `idle` (stopped) and `end`.
- *Codex / Cursor agent / Claude without hooks:* a matching process that used CPU in the
  last 5 minutes counts as working. Agents idle at ~0% CPU while waiting on the model,
  so the grace window prevents false "finished" events.

**Safety cutoffs** (Settings): stop below N% battery (default 20%), stop after N hours
(default 8), stop when the Mac is hot, optional charger-only mode, display off when
the lid closes.

## Releasing (free, no Apple account)

1. Push this folder to a **public** GitHub repo named `letitcook-app`.
2. Tag a version: `git tag v0.1.0 && git push origin v0.1.0`.
3. GitHub Actions builds a universal app, publishes `LetItCook.zip` + `.sha256` + a build attestation.
4. Users install with the one-line command above (the website serves `install.sh`).

## Build and run

Requirements: macOS 14+, Xcode 15+. **No paid Apple Developer account needed for the beta.**

```bash
brew install xcodegen
cd letitcook-app
xcodegen
open LetItCook.xcodeproj
```

1. Paste the licence **public key** (from `npm run keys` in letitcook-site) into
   `App/LicenseManager.swift` › `publicKeyBase64`.
2. In Xcode choose the **LetItCook** scheme and press ⌘B.
3. Copy the app to /Applications and open it:
   ```bash
   cp -R ~/Library/Developer/Xcode/DerivedData/LetItCook-*/Build/Products/Debug/LetItCook.app /Applications/
   open /Applications/LetItCook.app
   ```
4. Menu bar icon › **Set up** › enter your Mac password once › **Connect Claude Code**.

### Two setup modes

| | Beta (default) | Developer ID (after paying $99) |
|---|---|---|
| Signing | Ad-hoc | Developer ID + notarized |
| First launch for users | System Settings › Privacy & Security › **Open Anyway** (once) | Opens normally |
| Keep-awake permission | `/etc/sudoers.d/letitcook`: allows only `pmset -a disablesleep 0` and `1`, installed with one admin-password prompt | launchd helper over XPC (approve in Login Items) |
| Crash safety | LaunchAgent restores sleep within 60 s if the app isn't running; app restores on launch | Helper lease expires after 90 s; helper resets on boot |

Switching to Developer ID: see the comments at the top of `project.yml`.

### Phone alerts (optional)

Settings › **Phone**: turn on, install the free [ntfy](https://ntfy.sh) app, subscribe to the
private topic shown (or scan the QR code), and send a test. Alerts are sent when an agent
finishes (with run time and battery used), needs your input, has been quiet for 30 minutes,
or a safety limit stops it. They never contain code, prompts or files, and the project folder
only if you turn that on. You can point it at your own ntfy server.

## Test checklist (do these on a real MacBook)

1. **Setup:** beta mode: `sudo -n -l /usr/bin/pmset -a disablesleep 1` prints the command (allowed).
   Developer ID mode: `sudo launchctl print system/com.letitcook.helper` shows the helper running.
2. **Hold:** start `claude` and give it a long task → menu shows *Keeping Mac awake*;
   `pmset -g | grep SleepDisabled` prints `1`.
3. **Lid:** close the lid for 5 minutes, reopen → the task kept running, screen was locked.
4. **Done:** when Claude finishes → notification, and `SleepDisabled` goes back to `0`.
5. **Crash safety:** while holding, `killall -9 LetItCook` → within ~60–90 s `SleepDisabled` is `0`.
6. **Quit:** while holding, Quit from the menu → `SleepDisabled` is `0` immediately.
7. **Reboot:** after a reboot, `SleepDisabled` is `0`.
8. **Battery cutoff:** set the cutoff above your current battery level → it stops and notifies.
9. **Cool-down:** with the lid open, when Claude finishes the menu shows *Done · staying awake
   briefly* for the cool-down time, then `SleepDisabled` goes back to `0`. Closing the lid ends it at once.
10. **Phone:** Settings › Phone › Send a test alert arrives in the ntfy app; a finished task sends
   "claude finished" with run time and battery.
11. **Signatures (Developer ID builds):** `codesign -dv --verbose=2 /Applications/LetItCook.app/Contents/MacOS/LetItCookHelper`
   shows `Identifier=com.letitcook.helper` and your Team ID.

Debug logs: `log stream --predicate 'process == "LetItCookHelper" OR process == "LetItCook"'`

## Shipping

**Beta (no Developer ID):**
1. Product › Archive › Distribute App › **Copy App**.
2. Make a disk image: `hdiutil create -volname letitcook -srcfolder LetItCook.app -ov -format UDZO letitcook.dmg`
3. Upload to GitHub Releases and set `PUBLIC_DOWNLOAD_URL` on the website.
4. On the download page, show users the one-time step: open the app → "Apple could not verify…" →
   System Settings › Privacy & Security › **Open Anyway**.

**Later, with Developer ID ($99):** Archive › Distribute App › **Developer ID** › notarize, staple,
then make the `.dmg` the same way. Add a Homebrew cask and Sparkle auto-updates.

Not on the Mac App Store: its sandbox doesn't allow changing system sleep settings.

## Roadmap

- v0.2: update notice in the app, Homebrew uninstall fix
- v0.3: phone alerts (ntfy), cool-down after a task, session summary, "seems stuck" alert
- Next: more agents (Gemini CLI, OpenCode, Aider, Copilot CLI), a `letitcook` command-line tool
