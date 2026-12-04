# examples

Usage examples and automated tests for the two ways to use this project:

- **release** — the staged static binary, `build/static/ffmpeg`:
  extract this repo's
  [`ffmpeg-static-x86_64-linux-gnu.zip`](https://github.com/suedenglehem/jrottenberg-ffmpeg-sm_75_120/releases/latest/download/ffmpeg-static-x86_64-linux-gnu.zip)
  into `build/static/`, or set `STAGE=/path/to/stage`
- **docker** — the `boris271142/ffmpeg-sm_75_120:latest` image

Every script takes the variant as its first argument:

```bash
./ex-vmaf.sh release     # static binary
./ex-vmaf.sh docker      # docker image
./run-all.sh             # all the test shells, both variants
```

## Why both `ex-*` and `0*`?

The same workloads appear in both sets — they serve different jobs:

| | `ex-*.sh` | `0*.sh` |
|---|---|---|
| what it is | **usage demo** — does one real job and prints the result (VMAF score, file sizes, stream lines) | **automated check** — the same job as an assertion: prints `PASS`/`FAIL`, exits non-zero on any failure |
| who it's for | a human who wants the command to copy (the raw command for both variants is in each file's header comment) | a script or CI that wants a green/red signal |
| how it's run | you: `./ex-vmaf.sh release` or `docker` | `./run-all.sh` — its glob is `0[0-9]-*.sh`, so it never picks up the `ex-*` demos |

Example: `ex-nvenc.sh` runs the NVENC encodes and *shows* the outputs;
`03-nvenc.sh` runs the same encodes and *verifies* them (decodes back,
checks the geometry). A pure demo always exits 0, which makes it a bad CI
check; a PASS/FAIL harness with exit codes and `ok`/`bad` accounting is a
bad copy-paste example — hence the split.

## Usage examples (`ex-*.sh`)

Runnable demos — each performs one real workload and prints the result.
The raw `ffmpeg` command for both variants is in each script's header
comment, so the file itself is the copy-pasteable example. GPU examples
pin the RTX 3080 Ti by UUID (override with `GPU_UUID=...`; the 3090s on
this box run other tenants).

| script | what it shows |
|---|---|
| `ex-vmaf.sh` | `libvmaf_cuda` GPU quality scoring: h264_nvenc encode scored against the source (built-in model; the release variant also has the staged models for `model=path=`) |
| `ex-nvenc.sh` | `h264_nvenc` / `hevc_nvenc` GPU encodes, GPU-decoded with `h264_cuvid` |
| `ex-cuda-filters.sh` | a real `_cuda` filter chain: `hwupload_cuda → scale_cuda → transpose_cuda → pad_cuda` (the output geometry proves each step ran on the GPU) |
| `ex-hdr.sh` | HDR10 source built with `hevc_nvenc` (p010le, BT.2020, PQ) → tone-mapped to SDR with `zscale`/`tonemap`; the color metadata is printed for both ends |
| `ex-av1-scte.sh` | AV1 codec round-trip (`svtav1` → `dav1d`) + real SCTE-35 `splice_insert` markers injected into a live MPEG-TS (see notes below) |
| `ex-rist.sh` | RIST loopback streaming (sender = `@`-listener, receiver connects; the raw two-terminal commands are in the header) |

## Automated test shells (`0*.sh`)

The same workloads as CI checks: each prints `PASS`/`FAIL` per check and
exits non-zero on any failure. `./run-all.sh [release|docker]` runs all of
them (the `ex-*` demos are not part of `run-all`).

| script | what it proves |
|---|---|
| `01-vca.sh` | VCA: `vca` (CPU) and `vca_cuda` (GPU) produce **bit-exact** identical CSVs |
| `02-vmaf.sh` | `libvmaf_cuda`: identity VMAF ~100 (built-in model), a degraded encode scores lower, and the staged `share/libvmaf/model/` file works via `model=path=` (release only) |
| `03-nvenc.sh` | `h264_nvenc` / `hevc_nvenc` encode, `h264_cuvid` GPU-decodes the result, outputs verified |
| `04-cuda-filters.sh` | a real `_cuda` filter chain on the GPU: `hwupload_cuda → scale_cuda → transpose_cuda → pad_cuda` (output geometry proves each step ran) |
| `05-hdr.sh` | HDR10 source built with `hevc_nvenc` (p010le, BT.2020, PQ), tone-mapped to SDR with `zscale`/`tonemap`; color metadata verified end to end |
| `06-av1-scte.sh` | AV1 codec round-trip (`svtav1` → `dav1d`, 60/60 frames) + SCTE-35 `splice_insert` markers injected into a live MPEG-TS (PID 0x47, conformant CRC-32/MPEG-2) with the marked stream decoding intact |
| `07-rist.sh` | RIST loopback streaming round-trip (librist): sender listens (`rist://@…`), receiver connects and consumes 2 s of stream; docker variant runs both endpoints in one container (shared netns) |

Notes:

- `av1_nvenc` is in the binary but needs an sm_89+ GPU (RTX 40/50) — not
  this box's 3080 Ti — so AV1 is exercised on the CPU
  (`svtav1`/`libdav1d`); `ex-av1-scte.sh` is CPU-only.
- **SCTE-35:** this build has no native SCTE-35 mux/demux/filter (verified
  against the source at the build commit — no `scte35*` protocol, filter, or
  muxer option exists). `scte35_markers.py` therefore injects
  standards-conformant `splice_insert` sections at the TS packet level, and
  the examples prove the pipeline tolerates them. Full native SCTE-35
  support is a separate, later job.
- **AV1-in-TS:** the mpegts muxer has no AV1 stream type
  (`get_dvb_stream_type()` maps it to private data 0x06 → reads back as
  `bin_data`, undecodable), so `ex-av1-scte.sh` verifies AV1 through the
  codec pair in MKV and SCTE-35 through a marked h264 TS — the two halves
  of "sct-av1", each as far as this build supports it.
- `lib.sh` holds the shared helpers: variant dispatch (`ff`, `info`,
  `dockerff`), test-source generation, pass/fail accounting. It is
  sourced, not run.
- Release + bare-metal GPU: `lib.sh` exports
  `LD_LIBRARY_PATH=/lib/x86_64-linux-gnu` so the host driver (not the
  bundled CUDA 12.8 compat driver in `build/static/lib/`) is used —
  see the repo README, section 7 ("Linking model"). Inside a
  container that export is a no-op.
- Docker variant: files are exchanged through a temp dir mounted at `/w`;
  the image's ffmpeg is `/usr/local/bin/ffmpeg`.
