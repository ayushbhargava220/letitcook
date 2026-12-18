#!/bin/sh
# letitcook hook for Claude Code.
# Usage (set up automatically by the app in ~/.claude/settings.json):
#   letitcook-hook.sh working|waiting|idle|end
# Claude Code passes a JSON payload on stdin; we only read session_id and cwd.
# Writes one tiny file per session that the letitcook app watches. Never fails the hook.

state="$1"
case "$state" in working|waiting|idle|end) ;; *) exit 0 ;; esac

umask 077   # session files are private to this user
dir="$HOME/Library/Application Support/LetItCook/sessions"
mkdir -p -m 700 "$dir" 2>/dev/null || exit 0

input=$(cat)
sid=$(printf '%s' "$input" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
cwd=$(printf '%s' "$input" | sed -n 's/.*"cwd"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)

# Keep filenames safe no matter what arrives on stdin.
sid=$(printf '%s' "${sid:-default}" | tr -cd 'A-Za-z0-9_-' | cut -c1-64)
[ -z "$sid" ] && sid="default"
cwd=$(printf '%s' "$cwd" | tr -d '\n\r' | cut -c1-300)

tmp="$dir/.$sid.tmp"
printf '%s %s %s\n' "$state" "$(date +%s)" "$cwd" > "$tmp" 2>/dev/null && mv -f "$tmp" "$dir/$sid" 2>/dev/null
exit 0
