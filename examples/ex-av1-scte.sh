#!/usr/bin/env bash
# Example: AV1 + SCTE-35 — the two halves of a broadcast AV1 transcode.
#
#  1. AV1 encode/decode: svtav1 (CPU) -> MKV -> dav1d decode. AV1-in-
#     classic-TS is not supported by this build's mpegts muxer (no AV1
#     stream type; it lands as private data 0x06), so the codec is
#     exercised in MKV.
#  2. SCTE-35 splice markers: this build has no native SCTE-35 mux/demux,
#     so scte35_markers.py injects conformant splice_insert sections at
#     the TS packet level (PID 0x47, CRC-32/MPEG-2) into a live h264 TS;
#     the marked stream then decodes intact.
#
# The raw commands (CPU only — no GPU involved; $STAGE = build/static):
#   release:
#     build/static/ffmpeg -hide_banner -loglevel error -i in.mp4 \
#       -c:v libsvtav1 -preset 8 av1.mkv
#     build/static/ffmpeg -hide_banner -i av1.mkv -f null -
#     build/static/ffmpeg -hide_banner -loglevel error -i in.mp4 \
#       -c:v libx264 -preset ultrafast -an -f mpegts raw.ts
#     python3 -I examples/scte35_markers.py raw.ts marked.ts 100
#     build/static/ffmpeg -hide_banner -i marked.ts -f null -
#   docker: same, via
#     docker run --rm -v $PWD:/w -w /w --entrypoint /usr/local/bin/ffmpeg \
#       boris271142/ffmpeg-sm_75_120:latest <args with /w paths>
#     (the marker injection runs on the host — the image has no python3)
set -u
VARIANT=${1:-${VARIANT:-release}}
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
echo "== AV1 + SCTE-35 [$VARIANT]"

mktest in.mp4

echo "  AV1: svtav1 encode -> MKV, dav1d decode"
ff -hide_banner -loglevel error -i "$W/in.mp4" -c:v libsvtav1 -preset 8 "$W/av1.mkv"
echo "    $(ff -hide_banner -i "$W/av1.mkv" -f null - 2>&1 | tail -1 | grep -o 'frame= *[0-9]*')"

echo "  SCTE-35: splice_insert markers into a live h264 TS, then decode it"
ff -hide_banner -loglevel error -i "$W/in.mp4" \
    -c:v libx264 -preset ultrafast -an -f mpegts "$W/raw.ts"
python3 -I "$(dirname "$0")/scte35_markers.py" "$WH/raw.ts" "$WH/marked.ts" 100 \
    | sed 's/^/    /'
echo "    $(ff -hide_banner -i "$W/marked.ts" -f null - 2>&1 | tail -1 | grep -o 'frame= *[0-9]*') (marked TS, markers tolerated)"
