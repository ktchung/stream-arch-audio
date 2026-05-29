#!/bin/bash
set -e

RTP_SINK="rtp-iphone"
KEEPALIVE_PID="/tmp/rtp-keepalive.pid"
HTTP_PID="/tmp/sdp-http.pid"
HTTP_PORT=9009
SERVE_DIR="$(cd "$(dirname "$0")" && pwd)"

start_keepalive() {
    if [ -f "$KEEPALIVE_PID" ] && kill -0 "$(cat "$KEEPALIVE_PID")" 2>/dev/null; then
        return
    fi
    setsid pacat --device="$RTP_SINK" --rate=48000 --channels=2 --format=s16ne /dev/zero \
        </dev/null >/dev/null 2>&1 &
    echo $! > "$KEEPALIVE_PID"
}

move_streams() {
    pactl list short sink-inputs | awk '{print $1}' | while read -r id; do
        pactl move-sink-input "$id" "$1" 2>/dev/null || true
    done
}

start_http() {
    if [ -f "$HTTP_PID" ] && kill -0 "$(cat "$HTTP_PID")" 2>/dev/null; then
        echo "HTTP server already running (pid $(cat "$HTTP_PID"))"
        return
    fi
    # Adopt orphan from a prior run whose pidfile got cleaned up
    existing=$(pgrep -f "http.server $HTTP_PORT" || true)
    if [ -n "$existing" ]; then
        echo "$existing" > "$HTTP_PID"
        echo "Adopted existing HTTP server (pid $existing)"
        return
    fi
    rm -f "$HTTP_PID"
    cd "$SERVE_DIR"
    setsid python3 -m http.server "$HTTP_PORT" --bind 0.0.0.0 \
        </dev/null >/dev/null 2>&1 &
    echo $! > "$HTTP_PID"
    echo "HTTP server started on :$HTTP_PORT (pid $!) serving $SERVE_DIR"
}

current=$(pactl get-default-sink)
if [ "$current" != "$RTP_SINK" ]; then
    pactl set-default-sink "$RTP_SINK"
    move_streams "$RTP_SINK"
    echo "→ Default sink: $RTP_SINK"
else
    echo "Default sink already $RTP_SINK"
fi
start_keepalive
start_http
