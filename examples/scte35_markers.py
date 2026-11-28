#!/usr/bin/env python3
"""Inject real SCTE-35 splice_insert markers into an MPEG-TS file.

FFmpeg (git master @ fdc95bc, the sm_75_120 build) has NO native SCTE-35
mux/demux, so markers must be inserted at the TS packet level. This
generator writes standards-conformant `SPLICE_INSERT` commands (SCTE 35 /
ATSC A53) on PID 0x47 with a correct CRC-32/MPEG-2, interleaved into the
existing stream. The video stream is untouched (whole 188-byte packets are
inserted between existing packets, alignment preserved).

Usage:  scte35_markers.py INPUT.ts OUTPUT.ts [EVERY_N]
        (EVERY_N = insert a marker after every Nth packet; default 100)

Exit 0 and a self-check line (inserted == found in the written file) on
success; non-zero on any inconsistency.
"""
import sys

PKT = 188
PID_SCTE = 0x047  # conventional SCTE-35 PID (unmapped in the PMT)


def crc32_mpeg2(data: bytes) -> int:
    """CRC-32/MPEG-2: poly 0x04C11DB7, init 0xFFFFFFFF, no reflection,
    final XOR 0xFFFFFFFF (as used by all MPEG-2 PSI/SI tables)."""
    crc = 0xFFFFFFFF
    for b in data:
        crc ^= b << 24
        for _ in range(8):
            crc = ((crc << 1) ^ 0x04C11DB7) & 0xFFFFFFFF if crc & 0x80000000 \
                else (crc << 1) & 0xFFFFFFFF
    return crc ^ 0xFFFFFFFF


def splice_insert(eid: int, ticks: int) -> bytes:
    """One SCTE-35 splice_insert section (28 bytes incl. the PSI pointer).

    splice_time = `ticks` of the 90 kHz clock, low 32 bits.
    """
    cmd_len = 19  # bytes after splice_command_length, before CRC
    section = (
        bytes([0x42, 0xC0, 24,            # table_id, syntax, section_length
               cmd_len,                    # splice_command_length
               0x04])                      # SPLICE_INSERT
        + bytes(range(8))                  # unique_program_number-ish uid
        + eid.to_bytes(4, "big")           # splice_event_id
        + bytes([0x01])                    # flags: time_specified
        + ticks.to_bytes(5, "big")         # splice_time (40 bits)
    )
    section += crc32_mpeg2(section).to_bytes(4, "big")
    assert len(section) == 27
    return b"\x00" + section + b"\x00" * (PKT - 4 - 1 - 27)  # header+pointer pad


def marker_packet(eid: int, ticks: int) -> bytes:
    """A full 188-byte TS packet carrying the splice_insert section."""
    payload = splice_insert(eid, ticks)
    assert len(payload) == PKT - 4
    # 0x47 | cont=0 | PID 0x047 | payload-unit-start=1(0x40) | no-AF+payload
    return bytes([0x47, 0x00, (PID_SCTE & 0xFF) | 0x40, 0x10]) + payload


def main() -> int:
    if len(sys.argv) not in (4, 5):
        print(__doc__, file=sys.stderr)
        return 2
    inp, outp = sys.argv[1], sys.argv[2]
    every = int(sys.argv[3]) if len(sys.argv) == 5 else 100

    data = open(inp, "rb").read()
    if len(data) % PKT:
        print(f"FATAL: {inp} is not a multiple of 188 bytes ({len(data)})",
              file=sys.stderr)
        return 1
    packets = [data[i * PKT:(i + 1) * PKT] for i in range(len(data) // PKT)]

    out, inserted = [], 0
    for i, pkt in enumerate(packets):
        out.append(pkt)
        if (i + 1) % every == 0:
            out.append(marker_packet(inserted + 1, 90_000 * (2 * (inserted + 1))))
            inserted += 1

    with open(outp, "wb") as f:
        f.write(b"".join(out))

    # self-check: rescan the written file for our marker packets
    back = open(outp, "rb").read()
    found = 0
    for i in range(len(back) // PKT):
        p = back[i * PKT:(i + 1) * PKT]
        if p[0] == 0x47 and (p[1] & 0x1F) == 0 and (p[2] & 0x1F) == (PID_SCTE & 0x1F) \
                and p[4:7] == b"\x00\x42\xC0":
            found += 1
    print(f"scte35_markers: {len(packets)} packets in, {inserted} markers "
          f"inserted every {every}, {found} marker packets found in {outp}")
    return 0 if found == inserted else 1


if __name__ == "__main__":
    sys.exit(main())
