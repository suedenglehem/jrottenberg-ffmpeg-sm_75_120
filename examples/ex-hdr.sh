#!/usr/bin/env bash
# Example: HDR transcode — build an HDR10 source (hevc_nvenc, p010le,
# BT.2020, PQ) and tone-map it to SDR with zscale + tonemap. The color
# metadata changes end to end (smpte2084 -> bt709), which proves the
# whole color pipeline ran.
#
# The raw commands, by variant (files in $PWD):
#   release:
#     build/static/ffmpeg -hide_banner -loglevel error -f lavfi \
#       -i "testsrc2=duration=2:size=1920x1080:rate=30" -c:v hevc_nvenc -pix_fmt p010le \
#       -colorspace bt2020nc -color_primaries bt2020 -color_trc smpte2084 -color_range tv \
#       hdr10.mp4
#     build/static/ffmpeg -hide_banner -loglevel error -i hdr10.mp4 \
#       -vf "zscale=t=linear:npl=100,tonemap=tonemap=hable:desat=0,zscale=t=709:m=709:r=tv,format=yuv420p" \
#       -c:v libx264 -preset veryfast sdr.mp4
#   docker:
#     docker run --rm --gpus all -v $PWD:/w -w /w --entrypoint /usr/local/bin/ffmpeg \
#       boris271142/ffmpeg-sm_75_120:latest <same args with /w paths>
set -u
VARIANT=${1:-${VARIANT:-release}}
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
echo "== HDR transcode (HDR10 -> SDR) [$VARIANT]"

ff -hide_banner -loglevel error -f lavfi -i "testsrc2=duration=2:size=1920x1080:rate=30" \
    -c:v hevc_nvenc -pix_fmt p010le \
    -colorspace bt2020nc -color_primaries bt2020 -color_trc smpte2084 -color_range tv \
    "$W/hdr10.mp4"
echo "  HDR10 source (hevc_nvenc p010le + PQ):"
info "$W/hdr10.mp4" | sed -n 's/^/    /p' | head -1

ff -hide_banner -loglevel error -i "$W/hdr10.mp4" \
    -vf "zscale=t=linear:npl=100,tonemap=tonemap=hable:desat=0,zscale=t=709:m=709:r=tv,format=yuv420p" \
    -c:v libx264 -preset veryfast "$W/sdr.mp4"
echo "  tone-mapped SDR output (zscale/tonemap, BT.709):"
info "$W/sdr.mp4" | sed -n 's/^/    /p' | head -1
