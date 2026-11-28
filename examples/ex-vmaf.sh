#!/usr/bin/env bash
# Example: VMAF quality scoring on the GPU (libvmaf_cuda).
#
# What it does: encodes the test source with h264_nvenc, then scores the
# encode against the original with the libvmaf_cuda filter and prints the
# score. No model file needed — vmaf_v0.6.1 is built into libvmaf.
#
# The raw command, by variant (files in $PWD):
#   release:
#     build/static/ffmpeg -hide_banner -loglevel info -i ref.mp4 -i enc.mp4 \
#       -lavfi "[0:v]hwupload_cuda[ref];[1:v]hwupload_cuda[dis];[ref][dis]libvmaf_cuda" \
#       -f null -
#   docker:
#     docker run --rm --gpus all -v $PWD:/w -w /w --entrypoint /usr/local/bin/ffmpeg \
#       boris271142/ffmpeg-sm_75_120:latest -hide_banner -loglevel info \
#       -i /w/ref.mp4 -i /w/enc.mp4 \
#       -lavfi "[0:v]hwupload_cuda[ref];[1:v]hwupload_cuda[dis];[ref][dis]libvmaf_cuda" \
#       -f null -
#
# Release variant only: the staged model dir works too —
#   libvmaf_cuda=model=path=$STAGE/share/libvmaf/model/vmaf_v0.6.1.json
# (the value of model= is itself a key=value string).
set -u
VARIANT=${1:-${VARIANT:-release}}
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
echo "== VMAF (libvmaf_cuda) [$VARIANT]"

mktest ref.mp4
ff -hide_banner -loglevel error -i "$W/ref.mp4" -c:v h264_nvenc -b:v 2M "$W/enc.mp4"

out=$(ff -hide_banner -loglevel info -i "$W/ref.mp4" -i "$W/enc.mp4" \
      -lavfi "[0:v]hwupload_cuda[ref];[1:v]hwupload_cuda[dis];[ref][dis]libvmaf_cuda" \
      -f null - 2>&1)
echo "  VMAF (nvenc 2M encode vs source):"
echo "$out" | grep -E 'VMAF score' | tail -1 | sed 's/^/    /'
