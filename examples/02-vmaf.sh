#!/usr/bin/env bash
# 02 VMAF — libvmaf_cuda quality scoring on the GPU.
#  (a) identity: ref == dis -> score ~100 (built-in default model, no files)
#  (b) degraded: low-bitrate x264 vs original -> noticeably lower score
#  (c) release only: the staged model file (model=path=)
set -u
VARIANT=${1:-${VARIANT:-release}}
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
banner "02 VMAF (libvmaf_cuda)"

mktest ref.mp4

# The CUDA filter prints "VMAF score: X" only at -loglevel info or above.
# No model= at all: the filter's default (vmaf_v0.6.1) is built into libvmaf.
# The identity score is content-dependent (97-100 in practice) — the real
# signal is that the degraded encode scores measurably lower than identity.
IDENTITY=
out=$(ff -hide_banner -loglevel info -i "$W/ref.mp4" -i "$W/ref.mp4" \
      -lavfi "[0:v]hwupload_cuda[ref];[1:v]hwupload_cuda[dis];[ref][dis]libvmaf_cuda" \
      -f null - 2>&1)
score=$(echo "$out" | grep -oE 'VMAF score: [0-9.]+' | tail -1 | awk '{print $3}')
if [ -n "${score:-}" ]; then
    IDENTITY=$score
    ok "identity VMAF = $score (built-in model)"
    awk -v s="$score" 'BEGIN{exit !(s>=90.0)}' \
        && ok "identity score is high, as expected" \
        || bad "identity score unexpectedly low ($score)"
else
    bad "identity VMAF (no score line)"
    echo "$out" | tail -4 | sed 's/^/    /'
fi

ff -hide_banner -loglevel error -i "$W/ref.mp4" \
    -c:v libx264 -preset veryfast -b:v 200k "$W/dist.mp4"
out=$(ff -hide_banner -loglevel info -i "$W/ref.mp4" -i "$W/dist.mp4" \
      -lavfi "[0:v]hwupload_cuda[ref];[1:v]hwupload_cuda[dis];[ref][dis]libvmaf_cuda" \
      -f null - 2>&1)
score=$(echo "$out" | grep -oE 'VMAF score: [0-9.]+' | tail -1 | awk '{print $3}')
if [ -n "${score:-}" ]; then
    ok "degraded VMAF = $score (200k x264 vs original)"
    if [ -n "${IDENTITY:-}" ]; then
        awk -v d="$score" -v r="$IDENTITY" 'BEGIN{exit !(d<r)}' \
            && ok "metric responds: degraded ($score) < identity ($IDENTITY)" \
            || bad "degraded score not below identity ($score >= $IDENTITY)"
    fi
else
    bad "degraded VMAF (no score line)"
fi

if [ "$VARIANT" = release ]; then
    MODEL="$STAGE/share/libvmaf/model/vmaf_v0.6.1.json"
    if [ -f "$MODEL" ]; then
        # The value of model= is itself a key=value string — `model:path=X`
        # would parse as TWO options and fail with "Option not found".
        out=$(ff -hide_banner -loglevel info -i "$W/ref.mp4" -i "$W/ref.mp4" \
              -lavfi "[0:v]hwupload_cuda[ref];[1:v]hwupload_cuda[dis];[ref][dis]libvmaf_cuda=model=path=$MODEL" \
              -f null - 2>&1)
        score=$(echo "$out" | grep -oE 'VMAF score: [0-9.]+' | tail -1 | awk '{print $3}')
        if [ -n "${score:-}" ]; then
            ok "staged model VMAF = $score (model=path= from share/libvmaf/model/)"
        else
            bad "staged model (no score line)"
        fi
    else
        bad "staged model file missing: $MODEL"
    fi
fi
report "vmaf"
