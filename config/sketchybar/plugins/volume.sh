#!/bin/sh

# Runs on volume_change and audio_output_change (cycled device).
# Icon identifies the output device, label is just the volume. On a device
# switch the full name is shown briefly, then collapses back to the volume.
# Query the system directly so the result is correct regardless of sender.

REVEAL_SECONDS=2
TOKEN_FILE="${TMPDIR:-/tmp}/sketchybar_volume_reveal"

DEVICE_JSON=$(SwitchAudioSource -c -t output -f json 2>/dev/null)
DEVICE_NAME=$(printf '%s' "$DEVICE_JSON" | sed -n 's/.*"name": "\([^"]*\)".*/\1/p')
DEVICE_UID=$(printf '%s' "$DEVICE_JSON" | sed -n 's/.*"uid": "\([^"]*\)".*/\1/p')

# Volume is "missing value" for devices without software volume (e.g. DisplayPort).
SETTINGS=$(osascript -e 'set s to get volume settings' \
                     -e 'return (output volume of s as text) & "|" & (output muted of s as text)' 2>/dev/null)
VOLUME=${SETTINGS%%|*}
MUTED=${SETTINGS##*|}

# Known devices by UID (stable; names can be renamed in Audio MIDI Setup),
# then by name, then a fallback based on the transport encoded in the UID.
case "$DEVICE_UID" in
  BuiltInSpeakerDevice)                 ICON="󰌢" ;;  # MacBook Pro speakers
  BuiltInHeadphoneOutputDevice)         ICON="󰋋" ;;  # 3.5mm jack
  *"KZ Acoustics C04"*)                 ICON="󱡏" ;;  # KZ IEMs via USB DAC
  *"USB PnP Audio Device"*)             ICON="󰋎" ;;  # USB headset dongle
  4C2DF272-0000-0000-0820-0104B5512378) ICON="󰍹" ;;  # Odyssey G85SB (DisplayPort)
  *)
    case "$DEVICE_NAME" in
      *AirPods*) ICON="󰥰" ;;  # Bluetooth UID is a MAC address, so match by name
      *)
        case "$DEVICE_UID" in
          [0-9A-Fa-f][0-9A-Fa-f]-[0-9A-Fa-f][0-9A-Fa-f]-*:output) ICON="󰥰" ;;  # other Bluetooth
          *) ICON="󰓃" ;;
        esac
    esac
esac

COLOR=0xffffffff
case "$VOLUME" in
  ''|*[!0-9]*) VOLUME_LABEL="" ;;  # no software volume
  *)
    if [ "$MUTED" = "true" ] || [ "$VOLUME" -eq 0 ]; then
      VOLUME_LABEL="mute"; COLOR=0x80ffffff
    else
      VOLUME_LABEL="$VOLUME%"
    fi
esac

if [ "$SENDER" = "audio_output_change" ] && [ -n "$DEVICE_NAME" ]; then
  LABEL=$(printf '%s' "$DEVICE_NAME" | tr '[:upper:]' '[:lower:]')
  # Token guards against an older reveal collapsing a newer one mid-cycle.
  TOKEN="$$.$(date +%s)"
  echo "$TOKEN" > "$TOKEN_FILE"
  (
    sleep "$REVEAL_SECONDS"
    [ "$(cat "$TOKEN_FILE" 2>/dev/null)" = "$TOKEN" ] && NAME="$NAME" SENDER=reveal_done "$0"
  ) >/dev/null 2>&1 &
else
  LABEL="$VOLUME_LABEL"
fi

if [ -n "$LABEL" ]; then
  sketchybar --set "$NAME" icon="$ICON" icon.color="$COLOR" \
                           label="$LABEL" label.color="$COLOR" label.drawing=on
else
  sketchybar --set "$NAME" icon="$ICON" icon.color="$COLOR" label.drawing=off
fi
