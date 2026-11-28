#!/usr/bin/env bash
# 07 RIST — loopback streaming round-trip (rist protocol, librist).
#
# URL roles (librist udpsocket_parse_url): the SENDER (ffmpeg output) must
# LISTEN — a URL with the @ prefix binds the port (rist://@host:port); the
# RECEIVER (ffmpeg input) CONNECTS (rist://host:port) and retries its
# handshake until the listener is up. Both sides without @ are "connect"
# mode and can never find each other (silent deadlock — the pre-fix
# recipe). Start the receiver first: when the sender then starts, it
# streams from frame 0 (IDR first), so the receiver gets a clean stream
# start instead of a mid-GOP join.
#
# Docker variant: separate `docker run`s have separate netns, so both
# endpoints run in ONE container (lib.sh: dockerff).
set -u
VARIANT=${1:-${VARIANT:-release}}
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
banner "07 RIST (loopback streaming)"

PORT=1986
mktest in.mp4

if [ "$VARIANT" = docker ]; then
    # One container, one netns. The receiver exits by itself after -t 2 of
    # flowing stream; the watchdog caps a broken path so a dead RIST fails
    # instead of hanging.
    RC=0
    dockerff "set -u
        FF=/usr/local/bin/ffmpeg
        \$FF -hide_banner -loglevel error -i 'rist://127.0.0.1:$PORT' -t 2 -f null - 2>/w/rist.err &
        R=\$!
        sleep 2
        \$FF -hide_banner -loglevel error -re -stream_loop 5 -i /w/in.mp4 \
            -c:v libx264 -preset ultrafast -f mpegts 'rist://@127.0.0.1:$PORT' 2>/dev/null &
        S=\$!
        ( sleep 25; kill -9 \$R 2>/dev/null ) &
        WD=\$!
        wait \$R; RC=\$?
        kill \$S \$WD 2>/dev/null
        exit \$RC" || RC=$?
    if [ $RC -eq 0 ]; then
        ok "RIST loopback round-trip (receiver consumed 2 s of stream)"
    else
        bad "RIST loopback (rc=$RC)"
        tail -3 "$WH/rist.err" 2>/dev/null | sed 's/^/    /'
    fi
else
    # release: both processes on the host netns — same roles, same order.
    timeout 25 "$STAGE/ffmpeg" -hide_banner -loglevel error \
        -i "rist://127.0.0.1:$PORT" -t 2 -f null - 2>"$WH/rist.err" &
    RECEIVER=$!
    sleep 2
    timeout 30 "$STAGE/ffmpeg" -hide_banner -loglevel error \
        -re -stream_loop 5 -i "$W/in.mp4" \
        -c:v libx264 -preset ultrafast -f mpegts "rist://@127.0.0.1:$PORT" 2>/dev/null &
    SENDER=$!
    if wait "$RECEIVER" 2>/dev/null; then
        ok "RIST loopback round-trip (receiver consumed 2 s of stream)"
    else
        bad "RIST loopback"
        tail -5 "$WH/rist.err" 2>/dev/null | sed 's/^/    /'
    fi
    kill "$SENDER" 2>/dev/null
    wait "$SENDER" 2>/dev/null
fi
report "rist"
