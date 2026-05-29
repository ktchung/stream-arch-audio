# stream-arch-audio

Stream all audio from Arch Linux to an iPhone over the local network using PipeWire's RTP sink and VLC iOS as the receiver. The iPhone acts as a wireless speaker while keeping Siri Announce Notifications functional (Siri ducks/interrupts the stream).

## Why

iPhone is a Bluetooth audio *source*, not a sink -- there is no way to pair it as a speaker. AirPlay-to-iPhone isn't supported either. Network audio with a background-mode-capable receiver app (VLC iOS) is the only working path.

**Approaches that were ruled out:**

- **Bluetooth A2DP sink on iPhone** -- iOS doesn't implement A2DP sink.
- **AirPlay receiver on iPhone** -- iPhone isn't an AirPlay receiver natively; third-party apps that claim to be are unreliable.
- **AAP/AirPods impersonation on Linux** -- public reverse-engineering covers battery/state but not the auth handshake; no working impersonation exists.
- **KDE Connect notification mirroring** -- iOS sandbox blocks third-party apps from reading other apps' notifications. iOS KDE Connect can do file/clipboard share but not notification forwarding.
- **RustDesk and similar remote-desktop apps as audio bridges** -- they don't declare `UIBackgroundModes: audio` and get suspended by iOS on screen lock.

## How it works

```
[ apps + keep-alive pacat ] --> [ PipeWire rtp-iphone sink ]
                                        | L16 stereo, RTP unicast UDP
                                [ iPhone WiFi ]
                                        |
                                [ VLC iOS (reads SDP, decodes, plays) ]
```

Stereo L16 (uncompressed PCM, S16BE) at 48 kHz. ~1.5 Mbps, fine on LAN. A silent `pacat /dev/zero` keep-alive prevents RTP session resets when sources go idle (e.g. YouTube quality switches).

## Files

| File | Purpose |
|---|---|
| `10-rtp-iphone.conf.template` | PipeWire config template. Generated into `10-rtp-iphone.conf` by `update-conf.sh`. |
| `arch-audio.sdp.template` | SDP session description template. Generated into `arch-audio.sdp` by `update-conf.sh`. |
| `.env.example` | Example environment config. Copy to `.env` and fill in your values. |
| `audio-toggle.sh` | Toggle default sink between `rtp-iphone` and built-in speakers. Manages the keep-alive and migrates running streams. |
| `stream-start.sh` | Switch to `rtp-iphone`, start the keep-alive, and serve the SDP over HTTP (port 9009) for easy iPhone download. |
| `stream-stop.sh` | Stop the keep-alive and HTTP server, switch back to built-in speakers. |
| `update-conf.sh` | Generate configs from templates + `.env`, install PipeWire config, and restart PipeWire. |

## Setup

### Prerequisites

- Arch Linux with PipeWire and `pipewire-pulse`
- `gettext` (provides `envsubst`, used by `update-conf.sh`)
- iPhone with VLC iOS installed
- Both devices on the same LAN (no AP isolation)

### 1. Configure

```bash
cp .env.example .env
```

Edit `.env` with your actual LAN IPs, WiFi SSID, and default sink name.

### 2. Generate configs and install

```bash
./update-conf.sh
```

This generates `10-rtp-iphone.conf` and `arch-audio.sdp` from their templates using your `.env` values, copies the PipeWire config into place, and restarts PipeWire + WirePlumber.

### 3. Verify the sink exists

```bash
pw-dump | grep -A 30 rtp-iphone
```

Check that `rtp.payload`, `rtp.mime`, and `rtp.rate` match what the SDP describes. The payload type is chosen by the module (typically 127 for L16/48000/2) -- the SDP `a=rtpmap` line must use the same number.

### 4. Transfer the SDP to the iPhone

Start the HTTP server and point Safari on the iPhone to `http://<arch-ip>:9009/arch-audio.sdp`:

```bash
./stream-start.sh
```

Or transfer the file via KDE Connect / email. VLC iOS caches the SDP -- re-transfer after any change.

### 5. Open in VLC iOS

Open the downloaded `.sdp` file with VLC iOS. Grant VLC **Local Network** permission in iOS Settings > Privacy & Security > Local Network, or iOS will silently drop all packets.

### 6. That's it

`audio-toggle.sh`, `stream-start.sh`, and `stream-stop.sh` all read from `.env` automatically. No per-script editing needed.

## Usage

```bash
# Full start: switch sink, keep-alive, HTTP server for SDP
./stream-start.sh

# Full stop: kill keep-alive + HTTP, switch back to speakers
./stream-stop.sh

# Quick toggle between RTP and built-in (no HTTP server)
./audio-toggle.sh
```

## Codec choice

- **Stereo L16 (PCM)** is the working setup. The session-reset issues on YouTube quality switches that originally ruled it out are prevented by the keep-alive `pacat /dev/zero` -- continuous feed pins SSRC and timestamp continuity through source restarts. Bandwidth is ~1.5 Mbps but fine on LAN.
- **Stereo Opus on PipeWire 1.6.4 is broken at the encoder.** Confirmed by capturing the RTP stream with `ffmpeg ... arch-audio.sdp -t 5 capture.wav` and inspecting: both channels bit-identical (Peak 0.000265 dB, RMS -14.009673 dB matching to six decimals), pinned at 0 dBFS, audibly just buzz. Reference ffmpeg decoder produces the same garbage VLC iOS does -- so it's not a receiver bug. SDP-level fixes (RFC 7587 mandates `opus/48000/2` rtpmap with `a=fmtp:N sprop-stereo=1; stereo=1`) and ptime tuning (10/20 ms vs 5/10 ms) didn't help -- the encoder output itself is malformed.
- **Mono Opus** works cleanly but loses stereo separation. Use it if WiFi is congested and the ~1.5 Mbps L16 stream causes packet loss.

## Latency

End-to-end ~250--450 ms with `sess.min-ptime=5`, `sess.max-ptime=10`, and VLC iOS network caching set to its lowest value. Hard floor is dominated by VLC iOS's minimum buffer + WiFi jitter; the PipeWire side contributes ~20--30 ms (L16 has no encoder buffering, so smaller than the old Opus path). Lip sync against video has a noticeable offset; for music and notification audio it's fine.

Things that help:

- **Disable WiFi power save**: `sudo iw dev wlan0 set power_save off` (persist via NetworkManager `wifi.powersave=2`). Single biggest no-equipment win.
- **Use 5 GHz** on both devices -- 2.4 GHz is far more congested and produces noticeably more jitter. Verify with `iw dev wlan0 link`.
- **Stay close to the AP**, line-of-sight where possible.
- **Set VLC iOS network caching** to its minimum value.
- **Pause other heavy WiFi traffic** during streaming.

## Gotchas

1. **`sess.payload` is not accepted by `libpipewire-module-rtp-sink` (1.6.4).** The module's usage line doesn't list it -- it's silently ignored. The module picks the dynamic PT itself based on codec/rate/channels. For this config it picks **PT 127** for L16-48k-stereo, Opus-48k-mono, and Opus-48k-stereo. The SDP must match whatever `rtp.payload` shows in `pw-dump`, not whatever is documented on the wire.

2. **VLC desktop doesn't have a standalone SDP file demuxer.** Opening `arch-audio.sdp` directly routes through the MPEG-PS demuxer (auto-fallback) which fails. SDP support comes via the live555/RTSP plugin or SAP multicast -- neither activates for plain `.sdp` files. Use `ffplay -protocol_whitelist file,udp,rtp file.sdp` for desktop loopback verification. **VLC iOS does handle SDP files** -- different plugin set.

3. **iOS "Local Network" permission must be granted to VLC** (Settings > Privacy & Security > Local Network). Without it iOS silently drops packets to the app even though they reach the device. Symptom: tcpdump shows packets leaving Arch but VLC iOS receives nothing.

4. **PipeWire's RTP sink stops emitting when no source is feeding it.** When the only source (e.g. YouTube) goes idle or restarts (quality switch), the RTP session resets -- VLC iOS jitter buffer rejects the discontinuity, often permanently. Fix: keep a silent stream feeding the sink at all times via `pacat /dev/zero --device=rtp-iphone --channels=2 --rate=48000 --format=s16ne`. The scripts manage this lifecycle.

5. **`audio-toggle.sh` order of operations matters.** When switching *to* built-in: stop keep-alive *before* moving sink-inputs (otherwise pacat gets moved off rtp-iphone, defeating the purpose). When switching *to* rtp-iphone: set default first, move streams, then start keep-alive.

6. **Wiremix breaks the audio path while open.** Launching wiremix creates ~40 monitor-port links across the graph for its level meters. This restructures the graph in a way that stops audio reaching the rtp-sink encoder, even though sink-inputs and routing remain unchanged (packets continue, but they encode silence). Workarounds: wiremix's meters-disable flag, or use `pavucontrol` / `pulsemixer`.

## Troubleshooting

```bash
# Verify packets are leaving Arch
sudo tcpdump -i any -n udp port 5004

# For L16, packet length should be steady (~200 B at 10 ms ptime, stereo 48k);
# large variation suggests a different codec or config mismatch
sudo tcpdump -i any -n -v udp port 5004 -c 20

# Confirm routing
pactl get-default-sink
pactl list short sink-inputs

# Verify actual RTP parameters
pw-dump | grep -A 30 rtp-iphone

# Capture and inspect decoded audio (isolates encoder vs receiver bugs)
ffmpeg -protocol_whitelist file,udp,rtp -i arch-audio.sdp -t 5 capture.wav
ffmpeg -i capture.wav -af volumedetect -f null -

# Desktop loopback test (set destination.ip="127.0.0.1" and c=IN IP4 0.0.0.0 first)
ffplay -protocol_whitelist file,udp,rtp arch-audio.sdp

# Watch PipeWire graph health
pw-top

# Detect graph reshuffles from misbehaving clients
pw-cli ls Link | wc -l

# Check for AP isolation on the WiFi router
ping <iphone-ip>
```

**Common issues:**

- **VLC iOS receives nothing** -- check iOS Local Network permission for VLC, and check for AP isolation on the router.
- **Audio cuts out on source changes** -- the keep-alive `pacat` should be running. Check with `ps aux | grep pacat`.
- **Wiremix breaks audio** -- its monitor-port links disrupt the graph. Use `pavucontrol` or `pulsemixer` instead.
- **Identical per-channel stats with peak at 0 dBFS** -- encoder emitting garbage (this is how the stereo Opus bug was confirmed).
