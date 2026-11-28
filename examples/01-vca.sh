#!/usr/bin/env bash
# 01 VCA — video complexity analysis: CPU (vca) vs GPU (vca_cuda).
# The flagship claim of this build: bit-exact identical CSVs from both paths.
set -u
VARIANT=${1:-${VARIANT:-release}}
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
banner "01 VCA (vca / vca_cuda)"

mktest in.mp4

ff -hide_banner -loglevel error -i "$W/in.mp4" \
    -vf "vca=file=$W/vca_cpu.csv" -f null - \
    && ok "vca (CPU) ran" || bad "vca (CPU)"
ff -hide_banner -loglevel error -i "$W/in.mp4" \
    -vf "hwupload_cuda,vca_cuda=file=$W/vca_gpu.csv" -f null - \
    && ok "vca_cuda (GPU) ran" || bad "vca_cuda (GPU)"
if [ -s "$WH/vca_cpu.csv" ] && [ -s "$WH/vca_gpu.csv" ] \
    && cmp -s "$WH/vca_cpu.csv" "$WH/vca_gpu.csv"; then
    ok "CPU/GPU outputs bit-exact"
else
    bad "CPU/GPU parity"
    cmp "$WH/vca_cpu.csv" "$WH/vca_gpu.csv" 2>&1 | head -3 | sed 's/^/    /'
fi
echo "  sample (first lines of the CSV):"
head -4 "$WH/vca_cpu.csv" 2>/dev/null | sed 's/^/    /'
report "vca"
