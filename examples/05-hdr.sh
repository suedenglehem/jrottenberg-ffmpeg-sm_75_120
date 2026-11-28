#!/usr/bin/env bash
# 05 HDR transcode — build an HDR10 source (hevc_nvenc, p010le, BT.2020,
# PQ) and tone-map it to SDR with zscale + tonemap (zimg), verifying the
# color metadata actually changes end to end.
set -u
VARIANT=${1:-${VARIANT:-release}}
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
banner "05 HDR transcode (HDR10 -> SDR)"

ff -hide_banner -loglevel error -f lavfi -i "testsrc2=duration=2:size=1920x1080:rate=30" \
    -c:v hevc_nvenc -pix_fmt p010le \
    -colorspace bt2020nc -color_primaries bt2020 -color_trc smpte2084 -color_range tv \
    "$W/hdr10.mp4" \
    && ok "HDR10 source generated (hevc_nvenc p010le + PQ tags)" \
    || bad "HDR10 source"
if info "$W/hdr10.mp4" | grep -q "smpte2084"; then
    ok "source carries HDR10 metadata (transfer=smpte2084)"
else
    bad "HDR10 metadata"
    info "$W/hdr10.mp4" | sed 's/^/    /'
fi

ff -hide_banner -loglevel error -i "$W/hdr10.mp4" \
    -vf "zscale=t=linear:npl=100,tonemap=tonemap=hable:desat=0,zscale=t=709:m=709:r=tv,format=yuv420p" \
    -c:v libx264 -preset veryfast "$W/sdr.mp4" \
    && ok "HDR->SDR tone-map transcode (zscale/tonemap)" || bad "HDR->SDR transcode"
if info "$W/sdr.mp4" | grep -qE "smpte170m|bt709"; then
    ok "output is SDR (BT.709)"
else
    bad "SDR metadata"
    info "$W/sdr.mp4" | sed 's/^/    /'
fi
report "hdr"
