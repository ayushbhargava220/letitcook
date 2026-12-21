# letitcook security

letitcook keeps a Mac awake with the lid closed while an AI agent works. That needs one
system setting, so here is everything it does to your Mac, and how to check it yourself.

## What gets installed

| What | Where | Purpose |
|---|---|---|
| The app | `/Applications/LetItCook.app` | Menu bar app; runs as you, not as admin |
| One sudo rule | `/etc/sudoers.d/letitcook` | Allows **only** `pmset -a disablesleep 0` and `pmset -a disablesleep 1` |
| Crash safety check | `~/Library/LaunchAgents/com.letitcook.watchdog.plist` | Every 60 s: if the app isn't running, restore normal sleep |
| Claude Code hooks (optional) | 5 entries in `~/.claude/settings.json`, script in `~/.letitcook/` (mode 700) | Tell the app when Claude starts, waits and stops |
| Session files | `~/Library/Application Support/LetItCook/sessions/` (mode 700) | One word per session: working / waiting / idle |

The sudo rule is the whole of letitcook's admin access. sudo matches arguments literally, so
it can't be used to run `pmset` with other settings or any other command. You see the exact
line in the app before you enter your password, and it's validated with `visudo` before it's
saved.

Check it yourself:
```bash
sudo cat /etc/sudoers.d/letitcook
sudo -n -l /usr/bin/pmset -a disablesleep 1   # allowed
sudo -n -l /usr/bin/pmset -a hibernatemode 0  # refused
```

## What it never does

- Read your code, prompts, terminal output, files or API keys
- Send anything about you or your Mac over the network (no accounts, analytics or telemetry). Its only requests are a once-a-day check of the latest GitHub release (Settings › General) and, only if you turn them on, short status alerts to your ntfy phone topic (Settings › Phone). Phone alerts contain the agent name, duration, battery and stop reason, never code, prompts or files
- Keep your Mac awake when no agent is working, below your battery limit, when the Mac is hot, or past your time limit
- Stop your Mac from locking: the display turns off when the lid closes

## Known limitation of the beta (no Apple Developer ID)

Because the rule is granted to your user account, any program running as you could also run
those two exact commands. The worst it could do is keep your Mac awake or let it sleep. It
can't read data or gain other admin rights. Builds signed with a Developer ID will replace
this with a helper that only accepts the signed letitcook app.

## Verify a download

Releases are built from this repo by GitHub Actions (`.github/workflows/release.yml`):
```bash
shasum -a 256 LetItCook.zip          # compare with LetItCook.zip.sha256 on the release
gh attestation verify LetItCook.zip -R ayushbhargava220/letitcook
```
The installer (`scripts/install.sh`) refuses to install if the checksum or code signature doesn't match.

## Remove everything

letitcook › Settings › Privacy & Security › **Remove everything**, then delete the app. Or by hand:
```bash
sudo pmset -a disablesleep 0
sudo rm /etc/sudoers.d/letitcook
launchctl bootout gui/$(id -u) ~/Library/LaunchAgents/com.letitcook.watchdog.plist
rm ~/Library/LaunchAgents/com.letitcook.watchdog.plist
rm -rf ~/.letitcook ~/Library/Application\ Support/LetItCook
# then remove the letitcook-hook.sh entries from ~/.claude/settings.json
```

## Reporting a problem

Email ayushbhargava2205@gmail.com. Please don't open a public issue for security problems.
