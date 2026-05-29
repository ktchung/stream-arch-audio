#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"

if [ ! -f "$ENV_FILE" ]; then
    echo "Error: .env not found. Copy .env.example to .env and fill in your values."
    exit 1
fi

source "$ENV_FILE"

RTP_SINK="rtp-iphone"
PIDFILE="/tmp/rtp-keepalive.pid"

confirm_home_network() {
    local current_ssid
    current_ssid=$(iw dev wlan0 link | grep SSID | sed 's/^[[:blank:]]SSID: //g' 2>/dev/null || true)
    if [ "$current_ssid" != "$HOME_SSID" ]; then
        read -r -p "Not on home network (current: ${current_ssid:-none}). Stream anyway? [y/N] " answer || answer=""
        case "$answer" in
            [yY]|[yY][eE][sS]) ;;
            *) echo "Aborted."; exit 0 ;;
        esac
    fi
}

start_keepalive() {
    if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
        return
    fi
    pacat --device="$RTP_SINK" --rate=48000 --channels=2 --format=s16ne /dev/zero >/dev/null 2>&1 &
    echo $! > "$PIDFILE"
}

stop_keepalive() {
    if [ -f "$PIDFILE" ]; then
        kill "$(cat "$PIDFILE")" 2>/dev/null || true
        rm -f "$PIDFILE"
    fi
    pkill -f "pacat.*device=$RTP_SINK" 2>/dev/null || true
}

move_streams() {
    pactl list short sink-inputs | awk '{print $1}' | while read -r id; do
        pactl move-sink-input "$id" "$1" 2>/dev/null || true
    done
}

current=$(pactl get-default-sink)

if [ "$current" = "$RTP_SINK" ]; then
    stop_keepalive
    move_streams "$BUILTIN_SINK"
    pactl set-default-sink "$BUILTIN_SINK"
    echo "→ Built-in speakers"
else
    confirm_home_network
    pactl set-default-sink "$RTP_SINK"
    move_streams "$RTP_SINK"
    start_keepalive
    echo "→ RTP to iPhone"
fi
