#!/usr/bin/env bash
# 03 NVENC — GPU hardware encoders (h264_nvenc / hevc_nvenc) + cuvid decode.
# (av1_nvenc exists in the binary but needs sm_89+ — an RTX 40/50 GPU —
#  so it is not exercised on this machine's 3080 Ti.)
set -u
VARIANT=${1:-${VARIANT:-release}}
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
banner "03 NVENC (h264_nvenc / hevc_nvenc / h264_cuvid)"

mktest in.mp4

ff -hide_banner -loglevel error -i "$W/in.mp4" -c:v h264_nvenc -b:v 2M "$W/out_h264.mp4" \
    && ok "h264_nvenc encode" || bad "h264_nvenc encode"
ff -hide_banner -loglevel error -i "$W/in.mp4" -c:v hevc_nvenc -b:v 2M "$W/out_hevc.mp4" \
    && ok "hevc_nvenc encode" || bad "hevc_nvenc encode"
ff -hide_banner -loglevel error -c:v h264_cuvid -i "$W/out_h264.mp4" -f null - \
    && ok "h264_cuvid GPU decode of the nvenc output" || bad "h264_cuvid decode"

if info "$W/out_h264.mp4" | grep -q "Video: h264"; then
    ok "output container holds h264"
else
    bad "h264 output verification"
fi
if info "$W/out_hevc.mp4" | grep -q "Video: hevc"; then
    ok "output container holds hevc"
else
    bad "hevc output verification"
fi
report "nvenc"
