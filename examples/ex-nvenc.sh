#!/usr/bin/env bash
# Example: NVENC — GPU hardware encoders (h264_nvenc / hevc_nvenc) and
# h264_cuvid GPU decode of the result.
#
# The raw commands, by variant (files in $PWD):
#   release:
#     build/static/ffmpeg -hide_banner -loglevel error -i in.mp4 \
#       -c:v h264_nvenc -b:v 2M out_h264.mp4
#     build/static/ffmpeg -hide_banner -loglevel error -i in.mp4 \
#       -c:v hevc_nvenc -b:v 2M out_hevc.mp4
#     build/static/ffmpeg -hide_banner -loglevel error -c:v h264_cuvid \
#       -i out_h264.mp4 -f null -
#   docker:
#     docker run --rm --gpus all -v $PWD:/w -w /w --entrypoint /usr/local/bin/ffmpeg \
#       boris271142/ffmpeg-sm_75_120:latest <same args with /w paths>
#
# av1_nvenc is in the binary but needs an sm_89+ GPU (RTX 40/50).
set -u
VARIANT=${1:-${VARIANT:-release}}
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
echo "== NVENC (h264_nvenc / hevc_nvenc / h264_cuvid) [$VARIANT]"

mktest in.mp4
ff -hide_banner -loglevel error -i "$W/in.mp4" -c:v h264_nvenc -b:v 2M "$W/out_h264.mp4"
ff -hide_banner -loglevel error -i "$W/in.mp4" -c:v hevc_nvenc -b:v 2M "$W/out_hevc.mp4"
ff -hide_banner -loglevel error -c:v h264_cuvid -i "$W/out_h264.mp4" -f null -
echo "  encoded on GPU, h264 decode ran on GPU (h264_cuvid):"
ls -lh "$WH/out_h264.mp4" "$WH/out_hevc.mp4" | awk '{printf "    %s  %s\n", $5, $NF}'
info "$W/out_h264.mp4" | sed -n 's/^/    /p' | head -1
info "$W/out_hevc.mp4" | sed -n 's/^/    /p' | head -1
