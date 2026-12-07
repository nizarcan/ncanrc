#!/usr/bin/env bash

# Shows "artist - track" for whichever player is currently playing.
# Navifast is checked first, then Spotify.

# sketchybar runs plugins with a trimmed PATH, so reference navifast by its
# absolute Homebrew path.
NAVIFAST_BIN="/opt/homebrew/bin/navifast"

show() {
    local label
    label=$(printf '%s - %s' "$1" "$2" | tr '[:upper:]' '[:lower:]')
    sketchybar --set "$NAME" label="$label" drawing=on
    exit 0
}

if [ -x "$NAVIFAST_BIN" ] && pgrep -x "Navifast" >/dev/null 2>&1; then
    # --raw: state, title, artists, album, position_ms, duration_ms, ...
    RAW=$("$NAVIFAST_BIN" now-playing --raw 2>/dev/null)
    if [[ "$(cut -f1 <<<"$RAW")" == "playing" ]]; then
        show "$(cut -f3 <<<"$RAW")" "$(cut -f2 <<<"$RAW")"
    fi
fi

if pgrep -x "Spotify" >/dev/null 2>&1; then
    PLAYER_STATE=$(osascript -e 'tell application "Spotify" to player state as string' 2>/dev/null)
    if [[ "$PLAYER_STATE" == "playing" ]]; then
        TRACK=$(osascript -e 'tell application "Spotify" to name of current track as string' 2>/dev/null)
        ARTIST=$(osascript -e 'tell application "Spotify" to artist of current track as string' 2>/dev/null)
        show "$ARTIST" "$TRACK"
    fi
fi

sketchybar --set "$NAME" drawing=off
