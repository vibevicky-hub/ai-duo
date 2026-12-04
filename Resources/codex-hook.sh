#!/bin/sh
# AI Duo hook for Codex (the ChatGPT app and Codex in a terminal).
# Codex runs it at the moment it stops to ask for your permission. It passes on one thing only:
# which conversation is waiting (its id). What Codex wants to run is neither read nor saved.
# Stays silent and always succeeds, so it never gets in Codex's way.
umask 077                                   # only you can read these files
pgrep -qx TouchPets || { cat >/dev/null; exit 0; }   # app not running: write nothing
dir="$HOME/.claude/touchpets/codex-events"
[ -d "$dir" ] || mkdir -p "$dir" 2>/dev/null
# Safety valve: if the app somehow stopped reading, don't pile files up.
[ "$(ls "$dir" 2>/dev/null | wc -l)" -lt 200 ] || { cat >/dev/null; exit 0; }
id=$(sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([0-9a-fA-F-]\{36\}\)".*/\1/p' 2>/dev/null | head -n 1)
[ -n "$id" ] || exit 0
f="$dir/$(date +%s)-$$"
printf '%s\n' "$id" > "$f.tmp" 2>/dev/null && mv "$f.tmp" "$f.txt" 2>/dev/null
exit 0
