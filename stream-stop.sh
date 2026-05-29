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
KEEPALIVE_PID="/tmp/rtp-keepalive.pid"
HTTP_PID="/tmp/sdp-http.pid"
HTTP_PORT=9009

stop_keepalive() {
    if [ -f "$KEEPALIVE_PID" ]; then
        kill "$(cat "$KEEPALIVE_PID")" 2>/dev/null || true
        rm -f "$KEEPALIVE_PID"
    fi
    pkill -f "pacat.*device=$RTP_SINK" 2>/dev/null || true
}

stop_http() {
    if [ -f "$HTTP_PID" ] && kill -0 "$(cat "$HTTP_PID")" 2>/dev/null; then
        kill "$(cat "$HTTP_PID")" 2>/dev/null || true
        rm -f "$HTTP_PID"
        echo "HTTP server stopped"
        return
    fi
    rm -f "$HTTP_PID"
    # Catch any orphan
    if pkill -f "http.server $HTTP_PORT" 2>/dev/null; then
        echo "Killed orphan HTTP server"
    else
        echo "No HTTP server running"
    fi
}

move_streams() {
    pactl list short sink-inputs | awk '{print $1}' | while read -r id; do
        pactl move-sink-input "$id" "$1" 2>/dev/null || true
    done
}

stop_http
stop_keepalive

current=$(pactl get-default-sink)
if [ "$current" = "$RTP_SINK" ]; then
    move_streams "$BUILTIN_SINK"
    pactl set-default-sink "$BUILTIN_SINK"
    echo "→ Default sink: $BUILTIN_SINK"
else
    echo "Default sink already $current"
fi
