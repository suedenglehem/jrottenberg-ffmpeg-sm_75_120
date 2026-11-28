#!/usr/bin/env bash
# Example: CUDA filters — a real _cuda filter chain running on the GPU:
# hwupload_cuda -> scale_cuda -> transpose_cuda -> pad_cuda, then NVENC.
# The output geometry proves each filter actually ran:
# 1920x1080 source -> scaled 1280x720 -> rotated 90deg to 720x1280
# -> padded to 736x1296.
#
# The raw command, by variant (files in $PWD):
#   release:
#     build/static/ffmpeg -hide_banner -loglevel error -i big.mp4 \
#       -vf "hwupload_cuda,scale_cuda=1280:720,transpose_cuda=1,pad_cuda=736:1296:8:8" \
#       -c:v h264_nvenc -b:v 2M padded.mp4
#   docker:
#     docker run --rm --gpus all -v $PWD:/w -w /w --entrypoint /usr/local/bin/ffmpeg \
#       boris271142/ffmpeg-sm_75_120:latest <same args with /w paths>
set -u
VARIANT=${1:-${VARIANT:-release}}
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
echo "== CUDA filters (hwupload / scale / transpose / pad on GPU) [$VARIANT]"

ff -hide_banner -loglevel error -f lavfi -i "testsrc2=duration=2:size=1920x1080:rate=30" \
    -c:v libx264 -preset veryfast -pix_fmt yuv420p "$W/big.mp4"
ff -hide_banner -loglevel error -i "$W/big.mp4" \
    -vf "hwupload_cuda,scale_cuda=1280:720,transpose_cuda=1,pad_cuda=736:1296:8:8" \
    -c:v h264_nvenc -b:v 2M "$W/padded.mp4"
echo "  full-GPU filter chain output:"
info "$W/padded.mp4" | sed -n 's/^/    /p' | head -1
