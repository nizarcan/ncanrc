#!/bin/sh

BATT="$(pmset -g batt)"
PERCENTAGE="$(echo "$BATT" | grep -Eo "\d+%" | cut -d% -f1)"
ON_AC="$(echo "$BATT" | grep 'AC Power')"

if [ "$PERCENTAGE" = "" ]; then
  exit 0
fi

case "${PERCENTAGE}" in
  9[0-9]|100) ICON="󰁹"
  ;;
  [6-8][0-9]) ICON="󰂀"
  ;;
  [3-5][0-9]) ICON="󰁾"
  ;;
  [1-2][0-9]) ICON="󰁼"
  ;;
  *) ICON="󰁺"
esac

if [ -n "$ON_AC" ]; then
  # Fully charged and plugged in — nothing worth showing
  if [ "$PERCENTAGE" = "100" ]; then
    sketchybar --set "$NAME" drawing=off
    exit 0
  fi
  # Actively charging gets the bolt. Plugged in but held (charge limit /
  # optimized charging, "not charging") is the normal desk state, so the
  # percentage is just noise — show a lone plug.
  if echo "$BATT" | grep -Eq '; (charging|finishing charge);'; then
    ICON="󰂄"
  else
    sketchybar --set "$NAME" drawing=on icon="󰚥" label.drawing=off
    exit 0
  fi
fi

# The item invoking this script (name $NAME) will get its icon and label
# updated with the current battery status
sketchybar --set "$NAME" drawing=on icon="$ICON" label="${PERCENTAGE}%" label.drawing=on
