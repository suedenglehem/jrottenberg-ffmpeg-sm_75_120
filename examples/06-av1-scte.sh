#!/usr/bin/env bash
# 06 AV1 + SCTE-35 — the two halves of a broadcast AV1 transcode test.
#
# Capability notes for this build (verified against the source @ fdc95bc):
#  - FFmpeg has NO native SCTE-35 mux/demux/filter. Markers are injected at
#    the TS packet level by scte35_markers.py (standards-conformant
#    splice_insert on PID 0x47, CRC-32/MPEG-2). The test proves a marked
#    stream decodes intact — i.e. the pipeline tolerates real splice
#    markers. Native SCTE-35 support is a separate, later job.
#  - The mpegts muxer has no AV1 stream type: get_dvb_stream_type() maps
#    everything but the known list to private data (0x06), which reads
#    back as bin_data and cannot be decoded. So AV1-in-classic-TS is not a
#    supported round-trip here; AV1 is verified through the codec pair
#    itself (svtav1 encode -> dav1d decode) in MKV.
set -u
VARIANT=${1:-${VARIANT:-release}}
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
banner "06 AV1 + SCTE-35"

mktest in.mp4                       # 2 s 720p30 h264 -> 60 frames
FRAMES=60

# --- 1. AV1 codec round-trip (CPU: svtav1 encode -> dav1d decode) ----------
ff -hide_banner -loglevel error -i "$W/in.mp4" \
    -c:v libsvtav1 -preset 8 "$W/av1.mkv" \
    && ok "svtav1 encode (MKV)" || bad "svtav1 encode"
OUT=$(ff -hide_banner -i "$W/av1.mkv" -f null - 2>&1)
GOT=$(echo "$OUT" | tail -1 | grep -o 'frame= *[0-9]*' | grep -o '[0-9]*')
if [ "$GOT" = "$FRAMES" ]; then
    ok "dav1d decode $FRAMES/$FRAMES frames"
else
    bad "dav1d decode (expected $FRAMES frames, got ${GOT:-0})"
    echo "$OUT" | tail -2 | sed 's/^/    /'
fi

# --- 2. SCTE-35 splice markers inside an MPEG-TS ----------------------------
# (marker injection runs on the host — $WH — in both variants; the container
#  image is not guaranteed to carry python3)
ff -hide_banner -loglevel error -i "$W/in.mp4" \
    -c:v libx264 -preset ultrafast -an -f mpegts "$W/raw.ts" \
    || bad "TS mux (h264)"
MARK=$(python3 -I "$(dirname "$0")/scte35_markers.py" \
         "$WH/raw.ts" "$WH/marked.ts" 100 2>&1)
echo "$MARK" | sed 's/^/    /'
INS=$(echo "$MARK" | grep -o '[0-9]* markers inserted' | grep -o '[0-9]*')
FND=$(echo "$MARK" | grep -o '[0-9]* marker packets found' | grep -o '[0-9]*')
if [ -n "$INS" ] && [ "$INS" = "$FND" ]; then
    ok "SCTE-35 splice_insert markers injected ($INS, self-check ok)"
else
    bad "SCTE-35 marker injection (inserted=${INS:-?} found=${FND:-?})"
fi
OUT=$(ff -hide_banner -i "$W/marked.ts" -f null - 2>&1)
GOT=$(echo "$OUT" | tail -1 | grep -o 'frame= *[0-9]*' | grep -o '[0-9]*')
if [ "$GOT" = "$FRAMES" ]; then
    ok "marked TS decodes $FRAMES/$FRAMES frames (markers tolerated)"
else
    bad "marked TS decode (expected $FRAMES frames, got ${GOT:-0})"
    echo "$OUT" | tail -2 | sed 's/^/    /'
fi
report "av1-scte"
