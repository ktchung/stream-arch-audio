#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"

if [ ! -f "$ENV_FILE" ]; then
    echo "Error: .env not found. Copy .env.example to .env and fill in your values."
    exit 1
fi

set -a
source "$ENV_FILE"
set +a

envsubst < "$SCRIPT_DIR/10-rtp-iphone.conf.template" > "$SCRIPT_DIR/10-rtp-iphone.conf"
envsubst < "$SCRIPT_DIR/arch-audio.sdp.template" > "$SCRIPT_DIR/arch-audio.sdp"

mkdir -p ~/.config/pipewire/pipewire.conf.d
cp "$SCRIPT_DIR/10-rtp-iphone.conf" ~/.config/pipewire/pipewire.conf.d/10-rtp-iphone.conf

echo "Generated 10-rtp-iphone.conf and arch-audio.sdp from templates"
systemctl --user restart pipewire pipewire-pulse wireplumber
echo "PipeWire restarted"
