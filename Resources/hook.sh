#!/bin/sh
# AI Duo hook for Claude Code.
# Saves each hook event (JSON from stdin) as a file the AI Duo app picks up within half a second.
# Stays silent and always succeeds, so it never gets in Claude's way.
umask 077                                   # only you can read these files
pgrep -qx TouchPets || { cat >/dev/null; exit 0; }   # app not running: write nothing
dir="$HOME/.claude/touchpets/events"
[ -d "$dir" ] || mkdir -p "$dir" 2>/dev/null
# Safety valve: if the app somehow stopped reading, don't pile files up.
[ "$(ls "$dir" 2>/dev/null | wc -l)" -lt 500 ] || { cat >/dev/null; exit 0; }
f="$dir/$(date +%s)-$$"
{
  printf '{"host":"%s","term":"%s","payload":' "${__CFBundleIdentifier:-}" "${TERM_PROGRAM:-}"
  cat
  printf '}\n'
} > "$f.tmp" 2>/dev/null && mv "$f.tmp" "$f.json" 2>/dev/null
exit 0
