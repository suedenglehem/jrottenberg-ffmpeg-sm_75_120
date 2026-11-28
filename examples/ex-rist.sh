#!/usr/bin/env bash
# Example: RIST — loopback streaming round-trip (librist).
#
# URL roles (librist udpsocket_parse_url): the SENDER (ffmpeg output) must
# LISTEN — a URL with the @ prefix binds the port (rist://@host:port); the
# RECEIVER (ffmpeg input) CONNECTS (rist://host:port) and retries its
# handshake until the listener is up. Both sides without @ = both "connect"
# mode = silent deadlock. Start the receiver first: the sender then
# streams from frame 0 (IDR first) and the receiver gets a clean start.
#
# The raw commands (run in two terminals):
#   terminal 1 (receiver first):
#     build/static/ffmpeg -hide_banner -i "rist://127.0.0.1:1986" -t 2 -f null -
#   terminal 2 (sender — the @ binds the port):
#     build/static/ffmpeg -hide_banner -re -stream_loop 5 -i in.mp4 \
#       -c:v libx264 -preset ultrafast -f mpegts "rist://@127.0.0.1:1986"
#   docker: both endpoints in ONE container (separate `docker run`s have
#     separate netns) — see 07-rist.sh for the single-container script:
#     docker run --rm --gpus all -v $PWD:/w -w /w --entrypoint bash \
#       boris271142/ffmpeg-sm_75_120:latest -c '<the two commands above,
#       backgrounded, with /usr/local/bin/ffmpeg and /w paths>'
set -u
VARIANT=${1:-${VARIANT:-release}}
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
echo "== RIST (loopback streaming) [$VARIANT]"

PORT=1986
mktest in.mp4

if [ "$VARIANT" = docker ]; then
    # One container, one netns — both endpoints together.
    dockerff "set -u
        FF=/usr/local/bin/ffmpeg
        \$FF -hide_banner -loglevel error -i 'rist://127.0.0.1:$PORT' -t 2 -f null - 2>&1 | tail -1 &
        R=\$!
        sleep 2
        \$FF -hide_banner -loglevel error -re -stream_loop 5 -i /w/in.mp4 \
            -c:v libx264 -preset ultrafast -f mpegts 'rist://@127.0.0.1:$PORT' 2>/dev/null &
        S=\$!
        wait \$R
        kill \$S 2>/dev/null
        echo '    (receiver consumed 2 s of the RIST stream)'"
else
    # Both processes on the host netns — receiver first, then sender.
    "$STAGE/ffmpeg" -hide_banner -i "rist://127.0.0.1:$PORT" -t 2 -f null - 2>&1 \
        | grep -o 'frame= *[0-9]*' | tail -1 | sed 's/^/    receiver: /' &
    RECEIVER=$!
    sleep 2
    "$STAGE/ffmpeg" -hide_banner -loglevel error -re -stream_loop 5 -i "$W/in.mp4" \
        -c:v libx264 -preset ultrafast -f mpegts "rist://@127.0.0.1:$PORT" 2>/dev/null &
    SENDER=$!
    wait "$RECEIVER" 2>/dev/null
    kill "$SENDER" 2>/dev/null; wait "$SENDER" 2>/dev/null
fi
