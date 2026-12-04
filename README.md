# jrottenberg-ffmpeg-sm_75_120

Custom build of [jrottenberg/ffmpeg](https://github.com/jrottenberg/ffmpeg) (NVIDIA variant, `docker-images/9.0/nvidia2404`) tuned so the CUDA stack covers GPUs from **Turing (sm_75) through Blackwell (sm_120)**.

Built image: `boris271142/ffmpeg-sm_75_120` (Docker Hub) — only **`:latest`** is published:

- **`:latest`** — **FFmpeg git master** (2026-12-03 snapshot, `git-2026-12-03-2c28a8c`) + **VCA** block-analysis filter (CPU) + **`vca_cuda`** (CUDA port, bit-exact with the CPU filter) + **`rist://`** protocol + **CUDA libvmaf** (`libvmaf_cuda`) + extended codec set — **AVS2**, **MPEG-5 EVC**, **DVB teletext**, **JPEG XS**, **H.266/VVC**, **xHE-AAC** (section 6). Built from `../build/` — section 6.

Static build, no Docker: the `:latest` feature set (incl. **VCA**/`vca_cuda`) in self-contained `ffmpeg`/`ffprobe`/`ffplay` binaries — section 7, published on the [releases page](https://github.com/suedenglehem/jrottenberg-ffmpeg-sm_75_120/releases/latest) as the `ffmpeg-static-x86_64-linux-gnu.zip` asset.

## Differences from the original jrottenberg/ffmpeg

### 1. CUDA base image: `12.6.2` → `12.8.1`

Original pins `nvcr.io/nvidia/cuda:12.6.2-{devel,base}-ubuntu24.04`. CUDA 12.6's `nvcc` does not know `compute_120`/`sm_120` (Blackwell consumer, added in CUDA 12.8), so the base images are bumped to **12.8.1** (builder `devel`, runtime `base`).

CUDA 13.x was deliberately **not** used: it drops `sm_75` (Turing), breaking the target range.

### 2. ffmpeg `configure` gains `--nvccflags`

```
--nvccflags='-gencode arch=compute_75,code=compute_75 -O2'
```

The original build uses ffmpeg's default nvcc flags (`-gencode arch=compute_30,code=sm_30 -O2`).

**Why a single `compute_75` PTX and not the multi-arch SASS list (`sm_75,sm_80,sm_86,sm_89,sm_90,sm_120`)?**
ffmpeg's CUDA filters (`scale_cuda`, `yadif_cuda`, `overlay_cuda`, …) are compiled to a **single PTX blob** (`%.ptx: %.cu` in `ffbuild/common.mak`), gzipped and embedded into the binary, then JIT-compiled by the GPU driver at runtime. ffmpeg's `configure` hard-appends `-ptx` to `nvccflags` (configure:7206), and `nvcc` rejects `-ptx` when combined with multiple `-gencode` architectures:

```
nvcc fatal : Option '--ptx (-ptx)' is not allowed when compiling for multiple GPU architectures
```

So multi-SASS `--nvccflags` cannot work with ffmpeg as designed. PTX is **forward-compatible**: PTX built for `compute_75` JITs on every GPU from sm_75 upward — sm_75, 80, 86, 89, 90, 100, 120 — covering the whole target range with one blob.

Note: **NVENC/NVDEC/CUVID/libnpp do not use nvcc at all** (they are header-only, `ffnvcodec`), so hardware encode/decode works on all supported GPUs regardless of these flags. The nvccflags only affect the CUDA *filters*.

### 3. Build parallelism: `-j4` → `-j30`

`ENV MAKEFLAGS="-j30"` (original: `-j4`) — sized for the 32-CPU build host (2 kept free for co-tenant containers). The build is additionally capped by `docker buildx build --resource cpu-quota=3000000`, which also bounds `ninja`/`cmake -j$(nproc)`.

### 4. NVENC/NVDEC headers: `11.1.5.3` → `13.1.15.0`

`ENV NVIDIA_HEADERS_VERSION=13.1.15.0` (original: `11.1.5.3`) — the NVENC API 13.1 headers, matching the NVENC version loaded by modern drivers (570+/610.x load "Nvenc version 13.1").

### 5. libvmaf is built with CUDA — `libvmaf_cuda` (GPU VMAF scoring)

Stock `jrottenberg/ffmpeg` builds libvmaf **CPU-only** (`meson setup -Denable_tests=false … --default-library=static`). This build compiles libvmaf v3.0.0 with `-Denable_cuda=true -Dcuda_architectures="75;86;90-virtual"`, which switches on ffmpeg's **`libvmaf_cuda`** filter — VMAF scoring with the whole pipeline (decode, scaling, the VMAF computation) on the GPU.

Getting that to actually work needed five things:

1. **Build order.** The `nvidia-codec-headers` source pass now runs **before** the `kvazaar,libvmaf,whisper` pass: the CUDA libvmaf includes `<ffnvcodec/dynlink_loader.h>`, which that pass installs into `${PREFIX}/include`.
2. **`xxd` in the builder.** The CUDA libvmaf embeds the nvcc-generated kernel PTX into C headers via `xxd -i`; on ubuntu 24.04 `xxd` is a standalone package (neither `vim` nor `vim-common` provides it) and meson hard-fails without it.
3. **The CUDA-arch fix (the one that matters).** libvmaf v3.0.0's meson builds each CUDA kernel with a `nvcc --ptx` *custom_target that carries no arch flag*, so the embedded PTX defaults to nvcc 12.8's **`.target sm_52`**. Modern drivers (CUDA 13.x generation) have dropped JIT for pre-sm_75 PTX → `cuModuleLoadData` fails with `CUDA_ERROR_INVALID_PTX` (218) → `assert(0)` in `init_fex_cuda` (`integer_adm_cuda.c:1026`) the first time `libvmaf_cuda` is used — the filter looks present but is a landmine. The meson `cuda_architectures` option does **not** reach this custom target, so the build `sed`s the kernel target from `--ptx` to a **fatbin** — `compute_75` PTX (JIT-able on sm_75…sm_120, the image's range) + native `sm_86` SASS for the fleet's Ampere cards — and `cuModuleLoadData` picks the best image per device. A post-build check verifies every kernel module is a fatbin (classic `7db15fba` or 64-bit `50ed55ba` magic) and **hard-fails the build otherwise**.
4. **`--enable-cuda` runtime dependency.** ffmpeg links `libcuda.so.1`. Containers **without** a GPU (e.g. fass's `fass-worker` sidecar) get no nvidia-runtime driver mount, so the binary itself would fail to launch — the image therefore bundles the CUDA 12.8 **compat driver** at exactly `/usr/lib/x86_64-linux-gnu/libcuda.so.1`, the path the nvidia container runtime bind-mounts the host driver to: with a GPU the mount **shadows** the compat copy (real host driver wins); without one, the compat library satisfies the dynamic linker (non-CUDA paths never call `cuInit`; any real CUDA call fails cleanly). The builder's own post-install smoke test runs with `LD_LIBRARY_PATH=/usr/local/cuda/compat` for the same reason.
5. **Verify.**

```bash
docker run --rm boris271142/ffmpeg-sm_75_120 -hide_banner -filters 2>/dev/null | grep libvmaf
# -> .. libvmaf           ... VMAF (CPU)
#    .. libvmaf_cuda      ... VMAF (CUDA)

docker run --rm --gpus all boris271142/ffmpeg-sm_75_120 \
  -f lavfi -i testsrc=duration=1:size=320x240:rate=30 \
  -f lavfi -i testsrc2=duration=1:size=320x240:rate=30 \
  -filter_complex "[0:v]hwupload_cuda[dd];[1:v]hwupload_cuda[rd];[dd][rd]libvmaf_cuda=model=version=vmaf_v0.6.1" \
  -f null -
```

### 6. `:latest` variant: FFmpeg git master + VCA / vca_cuda + RIST + CUDA libvmaf

Built from `../build/` — the same Dockerfile base, with `build_ffmpeg_git.sh` replacing the release-tarball step by `git clone --depth 1 https://github.com/FFmpeg/FFmpeg.git`. Its configure flags are identical to sections 1–5 (same `--nvccflags`, headers, CUDA libvmaf) plus `--enable-librist`, so it carries **every capability of sections 1–5** — including the CUDA libvmaf of section 5 and the `rist://` protocol — and bundles the compat driver (section 5.4) so `ffmpeg` launches in GPU-less containers. vca_cuda is also compiled into the same single `compute_75` PTX blob, so it JITs across the whole sm_75…sm_120 range. As of the 2026-12-03 snapshot the codec set is extended with six libraries — **davs2** (AVS2 decode), **xevd** (MPEG-5 EVC decode), **zvbi** (DVB teletext decode), **fdk-xhe-aac** (xHE-AAC encode; fdk-aac 3.0.0 replaces the distro 2.0.2), **SVT-JPEG-XS** (JPEG XS encode+decode), **vvenc** (H.266/VVC encode).

It adds two filters:

- **`vca`** — the CPU [VCA filter](https://github.com/cd-athena/VCA-FFmpeg): per-block DCT energy + brightness analysis, written to a CSV.
- **`vca_cuda`** — a CUDA port of the same filter; the per-block analysis runs on the GPU. Its CSV is **bit-exact** with the CPU `vca` (verified: 384-case fuzz harness, 72832 blocks, plus a 12-case end-to-end byte comparison of the CSVs on a 3-GPU host — 8/10-bit, yuv420/422/444, block-aligned and odd-edge sizes).

```bash
# CPU:
ffmpeg -i in.mkv -vf "vca=blocksize=32:lowpass=1:file=vca.csv" -f null -

# GPU (upload the frames first; options and CSV are otherwise identical):
docker run --rm --gpus all -e CUDA_VISIBLE_DEVICES=<GPU-UUID> \
  -v "$PWD:/media" boris271142/ffmpeg-sm_75_120:latest \
  -i /media/in.mkv \
  -vf "hwupload_cuda,vca_cuda=blocksize=32:lowpass=1:file=/media/vca.csv" \
  -f null -
```

**Deliberate deviations from upstream VCA-FFmpeg** — two upstream bugs, fixed here in the CPU filter (and mirrored in the CUDA port so the two stay bit-exact); reported upstream as [cd-athena/VCA-FFmpeg#2](https://github.com/cd-athena/VCA-FFmpeg/issues/2):

1. **10/12-bit half-row stride bug.** Upstream passes `stride` in pixels but the 16-bit path advances in bytes (`srcptr += stride/2`, and the block offset's row part missing the ×2), so 10/12-bit blocks were analyzed with a half-row zigzag — and the result depended on the frame's `linesize`. This build reads the true blocks; **10/12-bit CSVs differ from a stock VCA-FFmpeg build** (upstream's values were a linesize-dependent wrong analysis; ours are independent of linesize).
2. **8-bit edge out-of-bounds read.** On widths not a multiple of the blocksize, upstream replicates the first *out-of-range* byte (heap garbage) at right edges; this build replicates the last real pixel. **8-bit odd-edge CSVs differ from stock** (upstream's value was non-deterministic UB to begin with).

Everything else is identical: same options, same CSV format. Notes: `vca_cuda` defers CUDA context creation to the first frame (the hwctx is only known then), does not support `yuview` (init error), and accepts but ignores `simd`.

**References.**
- [VCA-FFmpeg](https://github.com/cd-athena/VCA-FFmpeg) — the project this filter is based on (upstream bugs fixed here: [issue 2](https://github.com/cd-athena/VCA-FFmpeg/issues/2)).
- H. Amirpour, M. Skipenko, C. Timmerer, ["VCA-FFmpeg: A FFmpeg Filter for Video Complexity Analysis"](https://dl.acm.org/doi/epdf/10.1145/3767308.3834752), *Proceedings of the 34th ACM International Conference on Multimedia (MM '26)*, Rio de Janeiro, 2026, pp. 17100–17104.

### 7. Static build: one self-contained binary, no Docker

The `:latest` feature set — FFmpeg git master (2026-12-03 snapshot, `git-2026-12-03-2c28a8c`) + **VCA** (`vca`) + **`vca_cuda`** (bit-exact CUDA port) + **CUDA libvmaf** (`libvmaf_cuda`) + **RIST** + **SRT** + NVENC/cuvid/NPP + the extended codec set (section 6) — linked into **three static tools** (`ffmpeg`, `ffprobe`, `ffplay`; ~112 MB each). Published on the [releases page](https://github.com/suedenglehem/jrottenberg-ffmpeg-sm_75_120/releases/latest) (`releases/latest/download/ffmpeg-static-x86_64-linux-gnu.zip`, 145 MB, `SHA256SUMS` for all 216 files inside).

**Linking model.** Static against *every* third-party library; dynamic only against the system glibc family + `libstdc++`/`libgcc_s` + `libcuda.so.1` — the NVIDIA driver is kernel-module-backed and `.so`-only on Linux, so it cannot be static-linked. The zip bundles a CUDA 12.8 compat `libcuda.so.1` in `lib/`, resolved through the embedded `$ORIGIN/lib` RUNPATH — no `LD_LIBRARY_PATH` needed to launch. On a host whose driver is newer than the bundled compat, let the host driver win with `export LD_LIBRARY_PATH=/usr/lib/x86-64-linux-gnu` (a no-op inside containers, where the nvidia runtime mounts the host driver at exactly that path).

```bash
unzip ffmpeg-static-x86_64-linux-gnu.zip -d /opt/ffmpeg-static

# VCA analysis — CPU (no GPU needed) and GPU (bit-exact CSVs):
/opt/ffmpeg-static/ffmpeg -i in.mp4 -vf vca=file=vca.csv -f null -
CUDA_VISIBLE_DEVICES=<GPU-UUID> \
/opt/ffmpeg-static/ffmpeg -i in.mp4 -vf hwupload_cuda,vca_cuda=file=vca_gpu.csv -f null -

# GPU VMAF — the default model is embedded in the binary, works from any cwd:
/opt/ffmpeg-static/ffmpeg -i dist.mp4 -i ref.mp4 -lavfi \
  "[0:v]hwupload_cuda[ref];[1:v]hwupload_cuda[dis];[ref][dis]libvmaf_cuda" \
  -loglevel info -f null -
# custom model files live in share/libvmaf/model/ (e.g. vmaf_v0.6.1.json),
# passed as:  libvmaf_cuda=model=path=/full/path/vmaf_v0.6.1.json
```

Verified on an RTX 3080 Ti: `vca`/`vca_cuda` bit-exact against the `:latest` image's outputs, `libvmaf_cuda` identity score identical for the embedded and the staged model, `h264_nvenc` encodes, the codec round-trips run (`libvvenc`/VVC via Matroska, xHE-AAC; JPEG XS encode-to-null — upstream master registers no container muxer for it yet), NEEDED = exactly the six allowed entries + RUNPATH `$ORIGIN/lib`, all 216 staged files match their SHA256.

## Build

```bash
docker build -t boris271142/ffmpeg-sm_75_120:local .
```

The `:latest` variant (section 6) builds from `../build/`:

```bash
cd ../build
docker build -t boris271142/ffmpeg-sm_75_120:latest .
```

The static build (section 7) builds from `../build/`:

```bash
cd ../build
./build_static.sh     # docker build + stage into ./build/static/
./verify_static.sh    # staticness + features + GPU checks
./release_static.sh   # publish (auto-increments static-vN; needs GITHUB_TOKEN)
```

## Verify

```bash
docker run --rm boris271142/ffmpeg-sm_75_120 -hide_banner -buildconf | grep nvccflags
# -> --nvccflags='-gencode arch=compute_75,code=compute_75 -O2'

docker run --rm --gpus all boris271142/ffmpeg-sm_75_120 \
  -f lavfi -i testsrc=duration=1:size=320x240:rate=30 -c:v h264_nvenc -f null -

docker run --rm --gpus all boris271142/ffmpeg-sm_75_120 \
  -f lavfi -i testsrc=duration=1:size=320x240:rate=30 \
  -vf "hwupload_cuda,scale_cuda=w=160:h=120" -f null -

docker run --rm boris271142/ffmpeg-sm_75_120:latest -hide_banner -filters 2>/dev/null | grep -E '^\s*\S*\s+vca'
# -> .S vca        V->V       (null)
#    .. vca_cuda   V->V       (null)

docker run --rm boris271142/ffmpeg-sm_75_120:latest -hide_banner -protocols 2>/dev/null | grep rist
# ->  rist
```

## Multi-GPU hosts: how to select a GPU

On a host with several GPUs, restricting a container to a single GPU with
`--gpus '"device=N"'` can break NVENC/NVDEC on some cards: ffmpeg sees the GPU
via CUDA, but encoding fails with

```
[h264_nvenc] OpenEncodeSessionEx failed: unsupported device (2)
[h264_nvenc] No capable devices found
```

Observed on a 3-GPU host (2× RTX 3090 + RTX 3080 Ti): the 3080 Ti fails in a
container started with `--gpus '"device=1"'`, while the 3090s are fine — the
driver's NVENC unit mapping breaks when only one GPU is exposed and it becomes
CUDA device 0. (Not a hardware defect: the same card encodes fine on the host,
and the stock `jrottenberg/ffmpeg` image fails in the same container setup.)

**Fix: expose all GPUs, then pin the target GPU inside the container by UUID.**

```bash
# 1. find the GPU UUIDs on the host:
nvidia-smi --query-gpu=index,name,uuid --format=csv
# 1, NVIDIA GeForce RTX 3080 Ti, GPU-4fccb0bc-ead6-3306-6d15-b1d1cb6f8f9c

# 2. run with ALL GPUs exposed + CUDA_VISIBLE_DEVICES=<UUID> of the target:
docker run --rm --gpus all \
  -e CUDA_VISIBLE_DEVICES=GPU-4fccb0bc-ead6-3306-6d15-b1d1cb6f8f9c \
  -v /path/to/media:/media boris271142/ffmpeg-sm_75_120 \
  -hide_banner -y -i /media/input.mp4 \
  -c:v hevc_nvenc -preset p5 -cq 28 -c:a copy /media/output.mp4
```

Notes:

- Use the **UUID**, not an index: CUDA's enumeration order can differ from
  `nvidia-smi`'s index order, so `CUDA_VISIBLE_DEVICES=1` may select a
  different card than expected. The UUID is unambiguous.
- `CUDA_VISIBLE_DEVICES` accepts a comma-separated UUID list to allow several GPUs.
- `--gpus all` + UUID pinning also keeps NVENC working on the other GPUs, so a
  single command form works for every card on the host.

## Files

| File | Role |
|---|---|
| `Dockerfile` | patched from `docker-images/9.0/nvidia2404/Dockerfile` (CUDA 12.8.1, `-j24`, headers 13.1.15.0) |
| `build_source.sh` | patched: `--nvccflags` added to ffmpeg's `./configure` |
| `download_tarballs.sh`, `generate-source-of-truth-ffmpeg-versions.py`, `install_ffmpeg.sh` | unmodified from upstream |
| `../build/Dockerfile`, `../build/build_ffmpeg_git.sh`, `../build/VCA-FFmpeg/` | `:latest` variant (git master + VCA + vca_cuda, section 6) |
| `../build/static.Dockerfile`, `../build/build_static*.sh`, `../build/stage_static.sh`, `../build/release_static.sh` | static build (section 7) |
| `examples/` | usage demos (`ex-*.sh`) + test shells (`0*.sh`) — VCA, VMAF, NVENC, CUDA filters, HDR, AV1+SCTE-35, RIST — each with release-binary and docker-image variants |

Upstream: https://github.com/jrottenberg/ffmpeg (MIT-licensed parts; ffmpeg itself is LGPL/GPL with `--enable-gpl --enable-nonfree` components as in the original image).

## `ffmpeg -version` output

`:latest` (FFmpeg git master, 2026-12-03 snapshot):

```
ffmpeg version git-2026-12-03-2c28a8c Copyright (c) 2000-2026 the FFmpeg developers
built with gcc 13 (Ubuntu 13.3.0-6ubuntu2~24.04)
configuration: --disable-debug --disable-doc --disable-ffplay --enable-cuda --enable-cuda-nvcc --nvccflags='-gencode arch=compute_75,code=compute_75 -O2' --enable-cuvid --enable-fontconfig --enable-gpl --enable-libaom --enable-libaribb24 --enable-libass --enable-libbluray --enable-libdav1d --enable-libdavs2 --enable-libfdk-aac --enable-libfdk-xhe-aac --enable-libfontconfig --enable-libfreetype --enable-libfribidi --enable-libharfbuzz --enable-libkvazaar --enable-libmp3lame --enable-libnpp --enable-libopencore-amrnb --enable-libopencore-amrwb --enable-libopenjpeg --enable-libopus --enable-libsrt --enable-librist --enable-libsvtav1 --enable-libsvtjpegxs --enable-libtheora --enable-libvidstab --enable-libvmaf --enable-libvorbis --enable-libvpx --enable-libvvenc --enable-libwebp --enable-libx264 --enable-libx265 --enable-libxevd --enable-libxvid --enable-libzimg --enable-libzmq --enable-libzvbi --enable-nonfree --enable-nvenc --enable-openssl --enable-shared --enable-small --enable-version3 --enable-whisper --extra-cflags='-I/opt/ffmpeg/include -I/opt/ffmpeg/include/ffnvcodec -I/usr/local/cuda/include/ -I/usr/include/x86_64-linux-gnu -I/usr/include/aarch64-linux-gnu' --extra-ldflags='-L/opt/ffmpeg/lib -L/usr/local/cuda/lib64 -L/usr/local/cuda/lib32/ -L/usr/lib/x86_64-linux-gnu -L/usr/lib/aarch64-linux-gnu -L/usr/lib' --extra-ldflags=-L/opt/ffmpeg/lib/aarch64-linux-gnu --extra-ldflags=-L/opt/ffmpeg/lib/x86_64-linux-gnu --extra-libs=-ldl --extra-libs=-lm --extra-libs=-lpthread --ld=g++ --prefix=/opt/ffmpeg
libavutil      61. 21.102 / 61. 21.102
libavcodec     63. 29.101 / 63. 29.101
libavformat    63. 21.101 / 63. 21.101
libavdevice    63.  6.100 / 63.  6.100
libavfilter    12. 12.100 / 12. 12.100
libswscale     10.  6.100 / 10.  6.100
libswresample   7.  7.100 /  7.  7.100

Exiting with exit code 0
```
