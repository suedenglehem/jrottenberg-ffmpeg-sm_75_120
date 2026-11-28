#!/usr/bin/env bash
# 04 CUDA filters — a real _cuda filter chain running on the GPU:
# hwupload_cuda -> scale_cuda -> transpose_cuda -> pad_cuda -> NVENC.
# The output geometry proves each filter actually ran (1920x1080 source ->
# scaled 1280x720 -> rotated 90deg to 720x1280 -> padded to 736x1296).
set -u
VARIANT=${1:-${VARIANT:-release}}
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
banner "04 CUDA filters (hwupload / scale / transpose / pad on GPU)"

ff -hide_banner -loglevel error -f lavfi -i "testsrc2=duration=2:size=1920x1080:rate=30" \
    -c:v libx264 -preset veryfast -pix_fmt yuv420p "$W/big.mp4" \
    || { echo "FATAL: could not generate 1080p source" >&2; exit 2; }

ff -hide_banner -loglevel error -i "$W/big.mp4" \
    -vf "hwupload_cuda,scale_cuda=1280:720,transpose_cuda=1,pad_cuda=736:1296:8:8" \
    -c:v h264_nvenc -b:v 2M "$W/padded.mp4" \
    && ok "hwupload_cuda + scale_cuda + transpose_cuda + pad_cuda chain" \
    || bad "cuda filter chain"

if info "$W/padded.mp4" | grep -q "736x1296"; then
    ok "output geometry 736x1296 (rotate+pad applied on the GPU)"
else
    bad "output geometry"
    info "$W/padded.mp4" | sed 's/^/    /'
fi
report "cuda-filters"
