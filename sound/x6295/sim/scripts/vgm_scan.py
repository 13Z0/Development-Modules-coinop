#!/usr/bin/env python3
# <-- Coin-Op Collection -->
"""
Scans VGM/VGZ files for OKIM6295 writes and reports the other chips.

Usage:
    python sim/scripts/vgm_scan.py [PATH]

PATH is a directory of VGM/VGZ files (default sim/output/vgm/). For each file the scanner
reports:

    - OKIM6295 writes (command B8H) by port: 00H commands, 08H-0BH clock, 0CH pin 7 (SS),
      0EH and 10H-13H NMK112 banking, 0FH bank; second-chip writes (port bit 7)
    - the OKIM6295 clock and pin 7 from header offset 98H (bits 29-0, bit 31), and the dual-chip
      flag (bit 30)
    - the sample ROM data blocks (type 8BH): ROM size and bytes carried
    - companion chips, from non-zero clock fields in the header
    - the duration (total wait samples / 44100 Hz)

Files with OKIM6295 command writes are flagged "OKI6295" to pick candidates for the playback
bench. Companion chip writes are not decoded; the bench takes the first OKIM6295 only.

Reference: VGM file format specification 1.71.
"""

import collections
import glob
import gzip
import os
import struct
import sys

SIM_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

CHIP_CLOCKS = [
    (0x0C, "SN76489"),
    (0x10, "YM2413"),
    (0x2C, "YM2612"),
    (0x30, "YM2151"),
    (0x38, "SegaPCM"),
    (0x40, "RF5C68"),
    (0x44, "YM2203"),
    (0x48, "YM2608"),
    (0x4C, "YM2610"),
    (0x50, "YM3812"),
    (0x54, "YM3526"),
    (0x58, "Y8950"),
    (0x5C, "YMF262"),
    (0x60, "YMF278B"),
    (0x64, "YMF271"),
    (0x68, "YMZ280B"),
    (0x6C, "RF5C164"),
    (0x70, "PWM"),
    (0x74, "AY8910/YM2149"),
    (0x80, "GameBoy"),
    (0x84, "NES APU"),
    (0x88, "MultiPCM"),
    (0x8C, "uPD7759"),
    (0x90, "OKIM6258"),
    (0x9C, "K051649"),
    (0xA0, "K054539"),
    (0xA4, "HuC6280"),
    (0xA8, "C140"),
    (0xAC, "K053260"),
    (0xB0, "Pokey"),
    (0xB4, "QSound"),
    (0xB8, "SCSP"),
    (0xBC, "WonderSwan"),
    (0xC0, "VSU"),
    (0xC4, "SAA1099"),
    (0xC8, "ES5503"),
    (0xCC, "ES5505/6"),
    (0xD8, "X1-010"),
    (0xDC, "C352"),
    (0xE0, "GA20"),
    (0xE4, "MIKEY"),
    (0xE8, "K007232"),
    (0xF0, "MSM5205"),
]


def parse_clock(data, offset):
    if offset + 4 > len(data):
        return 0
    return struct.unpack_from('<I', data, offset)[0] & 0x3FFFFFFF


def skip_len(cmd, data, pos):
    if cmd == 0x67:
        return 7 + (struct.unpack_from('<I', data, pos + 3)[0] & 0x7FFFFFFF)
    if cmd == 0x68:
        return 12
    if 0x30 <= cmd <= 0x3F or cmd in (0x4F, 0x50):
        return 2
    if 0x40 <= cmd <= 0x4E or 0x51 <= cmd <= 0x5F or 0xA0 <= cmd <= 0xBF:
        return 3
    if 0xC0 <= cmd <= 0xDF:
        return 4
    if 0xE0 <= cmd <= 0xFF:
        return 5
    if cmd in (0x90, 0x91, 0x95):
        return 5
    if cmd == 0x92:
        return 6
    if cmd == 0x93:
        return 11
    if cmd == 0x94:
        return 2
    return 1


def scan(data):
    """Port write counts, second-chip writes, data blocks (rom size, bytes, chip) and the wait
    total."""
    version = struct.unpack_from('<I', data, 0x08)[0]
    pos = struct.unpack_from('<I', data, 0x34)[0] + 0x34 if version >= 0x150 else 0x40
    ports = collections.Counter()
    chip2 = 0
    blocks = []
    wait = 0
    while pos < len(data):
        cmd = data[pos]
        if cmd == 0xB8:
            if data[pos + 1] & 0x80:
                chip2 += 1
            else:
                ports[data[pos + 1]] += 1
            pos += 3
        elif cmd == 0x61:
            wait += struct.unpack_from('<H', data, pos + 1)[0]
            pos += 3
        elif cmd == 0x62:
            wait += 735
            pos += 1
        elif cmd == 0x63:
            wait += 882
            pos += 1
        elif 0x70 <= cmd <= 0x7F:
            wait += (cmd & 0x0F) + 1
            pos += 1
        elif cmd == 0x66:
            break
        elif cmd == 0x67:
            raw = struct.unpack_from('<I', data, pos + 3)[0]
            if data[pos + 2] == 0x8B:
                rom_size = struct.unpack_from('<I', data, pos + 7)[0]
                blocks.append((rom_size, (raw & 0x7FFFFFFF) - 8, raw >> 31))
            pos += 7 + (raw & 0x7FFFFFFF)
        else:
            pos += skip_len(cmd, data, pos)
    return ports, chip2, blocks, wait


def load_vgm_data(filepath):
    try:
        with gzip.open(filepath, 'rb') as f:
            return f.read()
    except (gzip.BadGzipFile, OSError):
        with open(filepath, 'rb') as f:
            return f.read()


def main():
    vgm_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(SIM_DIR, "output", "vgm")
    if not os.path.isdir(vgm_dir):
        print(f"Directory not found: {vgm_dir}")
        sys.exit(1)
    all_files = sorted(glob.glob(os.path.join(vgm_dir, "*.vgz")) + glob.glob(os.path.join(vgm_dir, "*.vgm")))
    if not all_files:
        print(f"No VGZ/VGM files found in {vgm_dir}/")
        sys.exit(1)
    print(f"Scanning {len(all_files)} file(s) in {vgm_dir}/")
    print(f"{'=' * 100}\n")
    found = []
    for filepath in all_files:
        filename = os.path.basename(filepath)
        data = load_vgm_data(filepath)
        if data[0:4] != b'Vgm ':
            print(f"  [skip]    {filename}  (not a valid VGM file)")
            continue
        raw = struct.unpack_from('<I', data, 0x98)[0] if len(data) >= 0x9C else 0
        clock, dual, ss = raw & 0x3FFFFFFF, (raw >> 30) & 1, (raw >> 31) & 1
        ports, chip2, blocks, wait = scan(data)
        cmds = ports.get(0x00, 0)
        flag = "OKI6295" if cmds else "       "
        print(f"  [{flag}] {filename}")
        print(f"            duration={wait / 44100:6.2f}s  commands={cmds:>6}  clock="
              f"{clock:,} Hz  SS={ss}  dual={dual}  second-chip writes={chip2}")
        other = {p: n for p, n in sorted(ports.items()) if p != 0x00}
        if other:
            print("            other ports: " + ", ".join(f"{p:02X}H x{n}" for p, n in other.items()))
        if any(p == 0x0E or 0x10 <= p <= 0x13 for p in ports):
            print("            NMK112 banking: not applied by the bench")
        for rs, n, c2 in blocks:
            print(f"            ROM block: size {rs:,}, {n:,} bytes, chip {c2 + 1}")
        comp = [(name, parse_clock(data, off)) for off, name in CHIP_CLOCKS if parse_clock(data, off)]
        print("            companions: " + (", ".join(f"{n} @ {c:,}" for n, c in comp) if comp else "(none)"))
        print()
        if cmds:
            found.append((filename, cmds, wait / 44100, clock, ss))
    print(f"{'=' * 100}")
    print(f"Summary: {len(found)} of {len(all_files)} file(s) contain OKIM6295 commands")
    for name, cmds, dur, clock, ss in sorted(found, key=lambda x: -x[1]):
        print(f"  {name:50s}  commands={cmds:>6}  {dur:6.2f}s  SS={ss}  clock={clock:,}")


if __name__ == "__main__":
    main()
