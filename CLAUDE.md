# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Personal operational config for streaming Arch Linux audio to an iPhone (VLC iOS) over RTP — not a codebase. Three deliverables that get installed on a live system. **`README.md` is the source of truth** for architecture, codec decisions, gotchas, and the rationale behind every non-obvious choice. Read it before changing anything; many of the obvious-seeming "improvements" have already been ruled out and the reasons are documented there.

## Where the files actually live

- `.env` → local-only (gitignored). All per-host values live here. Copy from `.env.example`.
- `10-rtp-iphone.conf.template` / `arch-audio.sdp.template` → checked in. `update-conf.sh` generates the actual `.conf` and `.sdp` from these + `.env`.
- `10-rtp-iphone.conf` (generated) → copied to `~/.config/pipewire/pipewire.conf.d/` by `update-conf.sh`. Changes require `systemctl --user restart pipewire pipewire-pulse`.
- `arch-audio.sdp` (generated) → transferred to the iPhone (local HTTP, KDE Connect, email). **VLC iOS caches the SDP** — re-transfer after any change or it keeps using the old codec/IP.
- `audio-toggle.sh` → invoked manually or via hotkey. Sources `.env` for `HOME_SSID` and `BUILTIN_SINK`.

## Per-host knobs

All per-host values are in `.env` (not checked in):

- `ARCH_IP` — this machine's LAN IP (used in SDP `o=` line).
- `IPHONE_IP` — iPhone's LAN IP (used in PipeWire `destination.ip` and SDP `c=` line).
- `HOME_SSID` — WiFi network name (used by `audio-toggle.sh` to warn when off-network).
- `BUILTIN_SINK` — default ALSA sink to fall back to (find via `pactl list short sinks`).

## Verifying changes took effect

PipeWire silently ignores unknown keys and chooses payload type / MIME from codec parameters. Always confirm the runtime state matches the config:

```bash
pw-dump | grep -A 30 rtp-iphone   # rtp.payload, rtp.mime, rtp.rate, rtp.destination.*
```

The SDP `a=rtpmap:N ...` payload number must match `rtp.payload` from `pw-dump` — the module chooses it, not the config.

## Diagnosing audio quality issues

Decode-side capture beats perceptual testing — it isolates encoder bugs from receiver bugs:

```bash
ffmpeg -protocol_whitelist file,udp,rtp -i arch-audio.sdp -t 5 capture.wav
ffmpeg -i capture.wav -af "astats=measure_perchannel=Peak_level+RMS_level:measure_overall=0" -f null -
```

Bit-identical L/R per-channel stats with peaks pinned at 0 dBFS = malformed encoder output (see README.md "Codec choice" for the stereo Opus precedent). For loopback testing, set `destination.ip="127.0.0.1"` in the conf and `c=IN IP4 0.0.0.0` in the SDP, then `ffplay -protocol_whitelist file,udp,rtp arch-audio.sdp`.
