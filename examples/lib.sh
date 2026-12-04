#!/usr/bin/env bash
# Shared helpers for the examples/ test scripts. Sourced by each test.
#
# Usage in a test script:
#   VARIANT=${1:-${VARIANT:-release}}
#   source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
#   banner "..."
#   mktest in.mp4
#   ... ff -i $W/in.mp4 ... ; ok/bad ...
#   report "name"
#
# $VARIANT:
#   release — run the staged static binary (build/static/ffmpeg)
#   docker  — run the boris271142/ffmpeg-sm_75_120 image
# $W: the test-file directory as seen by ffmpeg ($TMP locally, /w in docker).
# $WH: the same directory as seen from the HOST (always $TMP) — use $WH in
# post-run file checks ([ -s ], cmp, head, ...) which run on the host.

set -u

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
STAGE=${STAGE:-$REPO_ROOT/build/static}
IMAGE=${FFMPEG_IMAGE:-boris271142/ffmpeg-sm_75_120:latest}
# The RTX 3080 Ti — this machine's ffmpeg GPU. Host rule: pin by UUID,
# never by device ordinal (the 3090s run other tenants).
GPU_UUID=${GPU_UUID:-GPU-4fccb0bc-ead6-3306-6d15-b1d1cb6f8f9c}
TMP=$(mktemp -d /tmp/ffxmp.XXXXXX)
WH=$TMP
trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
ok()   { echo "  PASS: $1"; pass=$((pass+1)); }
bad()  { echo "  FAIL: $1"; fail=$((fail+1)); }
banner() { echo; echo "=== $1 [$VARIANT] ==="; }
report() {
    echo
    echo "== $1: $pass passed, $fail failed =="
    [ "$fail" -eq 0 ]
}

if [ "$VARIANT" = docker ]; then
    W=/w
    # Input/output files live in $TMP on the host, mounted at /w in the image.
    # ffmpeg in the sm_75_120 image is /usr/local/bin/ffmpeg.
    ff() { docker run --rm --gpus all \
                -e CUDA_VISIBLE_DEVICES="$GPU_UUID" \
                -v "$TMP:/w" -w /w \
                --entrypoint /usr/local/bin/ffmpeg \
                "$IMAGE" "$@"; }
    # Probing needs no GPU.
    info() { docker run --rm -v "$TMP:/w" --entrypoint bash "$IMAGE" -c \
                "ffmpeg -hide_banner -i $1 2>&1" | sed -n 's/^[[:space:]]*//; /^Stream #/p'; }
    # Multi-process tests (RIST loopback): both endpoints must live in ONE
    # container — separate `docker run`s have separate netns and 127.0.0.1
    # does not reach across them. Runs a bash script inside a single
    # container with /w mounted and the GPU pinned.
    dockerff() { docker run --rm --gpus all \
                    -e CUDA_VISIBLE_DEVICES="$GPU_UUID" \
                    -v "$TMP:/w" -w /w \
                    --entrypoint bash "$IMAGE" -c "$1"; }
else
    # release: the staged static binary.
    # Bare-metal GPU driver selection: the staged lib/libcuda.so.1 is the CUDA
    # 12.8 *compat* driver — on a host with a newer driver, point the loader
    # at the host driver or cuInit fails with
    # CUDA_ERROR_SYSTEM_DRIVER_MISMATCH (build/static/README.md, "GPU driver
    # selection"). No-op inside a container.
    [ -x "$STAGE/ffmpeg" ] || { echo "FATAL: $STAGE/ffmpeg missing — extract this repo's latest release zip (releases/latest/download/ffmpeg-static-x86_64-linux-gnu.zip) into build/static/, or set STAGE=/path/to/the/staged/files" >&2; exit 2; }
    W=$TMP
    export LD_LIBRARY_PATH=/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}
    ff() { CUDA_VISIBLE_DEVICES="$GPU_UUID" "$STAGE/ffmpeg" "$@"; }
    info() { "$STAGE/ffmpeg" -hide_banner -i "$1" 2>&1 | sed -n 's/^[[:space:]]*//; /^Stream #/p'; }
fi

# mktest <name> — 2 s 1280x720p30 testsrc2, h264, yuv420p (the workhorse input)
mktest() {
    ff -hide_banner -loglevel error -f lavfi -i "testsrc2=duration=2:size=1280x720:rate=30" \
        -c:v libx264 -preset veryfast -pix_fmt yuv420p "$W/$1" \
        || { echo "FATAL: could not generate test source $1" >&2; exit 2; }
}
