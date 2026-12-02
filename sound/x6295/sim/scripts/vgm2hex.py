#!/usr/bin/env python3
# <-- Coin-Op Collection -->
"""
Converts the VGM/VGZ files in sim/output/vgm/ into the playlist and sample ROMs of the x6295
VGM playback bench (sim/tb_x6295_vgm.v).

Usage:
    python sim/scripts/vgm2hex.py [VGM_DIR] [--out HEX_DIR] [--loops N] [--seconds S]

VGM_DIR defaults to sim/output/vgm/ and HEX_DIR to sim/output/vgm_hex/; --loops N plays the loop
body of a looped file N times (default 1); --seconds S ends every track after S seconds (default
0, the whole track).

Output (HEX_DIR):
    playlist.hex  - every track, 32-bit hex words, one per line
    rom_NN.hex    - track NN's sample ROM, one byte per line
    tracklist.txt - 'NN name seconds clock ss' per track

Playlist words:
    3_C_II_FFFF  track start: C bit 0 = SS (pin 7, header 98H bit 31); II.FFFF = XT clocks per
                 44.1 kHz sample, Q8.16, from the header clock (98H bits 29-0)
    4_0_II_FFFF  XT clocks per sample from here on (a clock write, port 0BH)
    1_00_00_DD   bus write of DD (port 00H)
    5_000000S    SS level S (port 0CH)
    6_00000BB    ROM bank BB (port 0FH): the ROM offset is BB x 40000H
    2_WWWWWWW    wait W samples at 44.1 kHz
    0_0000000    end of track
    F_0000000    end of playlist

Command B8H carries a port and a byte; port bit 7 selects the second chip, whose writes are
dropped. Ports 08H-0BH set the clock a byte at a time, least significant first, applied at 0BH.
Ports 0EH and 10H-13H (NMK112 banking) are reported and not applied. The sample ROM comes from
data blocks of type 8BH (ROM size, start offset, data); bit 31 of a block's size marks the second
chip. Every other command is skipped with its length. A file without OKIM6295 writes or clock
is skipped.

Reference: VGM file format specification 1.71 (header 98H, command B8H, data block 67H type
           8BH).
"""

import glob
import gzip
import os
import struct
import sys

SIM_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VGM_DIR = os.path.join(SIM_DIR, "output", "vgm")
HEX_DIR = os.path.join(SIM_DIR, "output", "vgm_hex")
ROM_MAX = 1 << 22


def skip_len(cmd, data, pos):
    """Length of a command other than B8H, 61H-63H, 66H and 70H-7FH, with its byte."""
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


def rate_word(op, clock):
    q = round(clock * 65536 / 44100)
    return (op << 28) | ((q >> 16) & 0xFF) << 16 | (q & 0xFFFF)


def parse_vgm(data, loops=1, seconds=0.0):
    """Returns (clock, ss, words, rom, notes): the track's playlist words after the start word,
    its ROM image and remarks."""
    version = struct.unpack_from('<I', data, 0x08)[0]
    data_offset = struct.unpack_from('<I', data, 0x34)[0] + 0x34 if version >= 0x150 else 0x40
    raw = struct.unpack_from('<I', data, 0x98)[0] if data_offset >= 0x9C else 0
    clock = raw & 0x3FFFFFFF
    ss = (raw >> 31) & 1
    loop_raw = struct.unpack_from('<I', data, 0x1C)[0]
    loop_abs = 0x1C + loop_raw if loop_raw else 0
    cap = int(seconds * 44100) if seconds > 0 else 0

    words, rom, notes = [], bytearray(), set()
    clk_bytes = [clock & 0xFF, (clock >> 8) & 0xFF, (clock >> 16) & 0xFF, (clock >> 24) & 0x3F]
    pend = 0
    total = 0
    loops_left = max(loops - 1, 0)
    pos = data_offset

    def flush():
        nonlocal pend, total
        if pend:
            if cap and total + pend > cap:
                pend = cap - total
            if pend > 0:
                words.append((2 << 28) | pend)
                total += pend
            pend = 0

    while pos < len(data):
        if cap and total + pend >= cap:
            flush()
            break
        cmd = data[pos]
        if cmd == 0xB8:
            port, val = data[pos + 1], data[pos + 2]
            pos += 3
            if port & 0x80:
                notes.add('second chip dropped')
                continue
            if port == 0x00:
                flush()
                words.append((1 << 28) | val)
            elif 0x08 <= port <= 0x0B:
                clk_bytes[port - 0x08] = val
                if port == 0x0B:
                    flush()
                    c = clk_bytes[0] | (clk_bytes[1] << 8) | (clk_bytes[2] << 16) | ((clk_bytes[3] & 0x3F) << 24)
                    words.append(rate_word(4, c))
            elif port == 0x0C:
                flush()
                words.append((5 << 28) | (val & 1))
            elif port == 0x0F:
                flush()
                if val > 15:
                    notes.add('bank %d beyond the bench ROM' % val)
                words.append((6 << 28) | (val & 0xFF))
            elif port == 0x0E or 0x10 <= port <= 0x13:
                notes.add('NMK112 banking not applied')
        elif cmd == 0x61:
            pend += struct.unpack_from('<H', data, pos + 1)[0]
            pos += 3
        elif cmd == 0x62:
            pend += 735
            pos += 1
        elif cmd == 0x63:
            pend += 882
            pos += 1
        elif 0x70 <= cmd <= 0x7F:
            pend += (cmd & 0x0F) + 1
            pos += 1
        elif cmd == 0x66:
            flush()
            if loop_abs and loops_left > 0:
                pos = loop_abs
                loops_left -= 1
                continue
            break
        elif cmd == 0x67:
            tt = data[pos + 2]
            size_raw = struct.unpack_from('<I', data, pos + 3)[0]
            size = size_raw & 0x7FFFFFFF
            if tt == 0x8B and not (size_raw >> 31):
                total_sz, start = struct.unpack_from('<II', data, pos + 7)
                blk = data[pos + 15: pos + 7 + size]
                end = min(max(total_sz, start + len(blk)), ROM_MAX)
                if len(rom) < end:
                    rom.extend(bytes(end - len(rom)))
                n = min(len(blk), ROM_MAX - start) if start < ROM_MAX else 0
                rom[start:start + n] = blk[:n]
                if start + len(blk) > ROM_MAX:
                    notes.add('ROM beyond 4 MB cut')
            pos += 7 + size
        else:
            pos += skip_len(cmd, data, pos)
    flush()
    return clock, ss, words, rom, notes, total


def main():
    args = sys.argv[1:]
    vgm_dir = VGM_DIR
    hex_dir = HEX_DIR
    loops = 1
    seconds = 0.0
    k = 0
    while k < len(args):
        if args[k] == "--out":
            hex_dir = args[k + 1]
            k += 1
        elif args[k] == "--loops":
            loops = int(args[k + 1])
            k += 1
        elif args[k] == "--seconds":
            seconds = float(args[k + 1])
            k += 1
        else:
            vgm_dir = args[k]
        k += 1
    os.makedirs(hex_dir, exist_ok=True)
    all_files = sorted(glob.glob(os.path.join(vgm_dir, "*.vgz")) + glob.glob(os.path.join(vgm_dir, "*.vgm")))
    if not all_files:
        print(f"No VGZ/VGM files found in {vgm_dir}/")
        sys.exit(1)
    print(f"Found {len(all_files)} file(s) in {vgm_dir}/\n")

    entries = []
    with open(os.path.join(hex_dir, "playlist.hex"), 'w') as pf:
        num = 0
        for filepath in all_files:
            filename = os.path.basename(filepath)
            name = os.path.splitext(filename)[0].replace(' ', '_')
            try:
                with gzip.open(filepath, 'rb') as f:
                    data = f.read()
            except (gzip.BadGzipFile, OSError):
                with open(filepath, 'rb') as f:
                    data = f.read()
            if data[0:4] != b'Vgm ':
                print(f"  Skipping {filename} (not a valid VGM file)")
                continue
            clock, ss, words, rom, notes, total = parse_vgm(data, loops, seconds)
            writes = sum(1 for w in words if w >> 28 == 1)
            if not clock or not writes:
                print(f"  Skipping {filename} (no OKIM6295 clock or writes)")
                continue
            num += 1
            pf.write("%08X\n" % (rate_word(3, clock) | (ss << 24)))
            for w in words:
                pf.write("%08X\n" % w)
            pf.write("00000000\n")
            with open(os.path.join(hex_dir, "rom_%02d.hex" % num), 'w') as rf:
                for b in rom:
                    rf.write("%02x\n" % b)
            entries.append((num, name, total / 44100, clock, ss))
            note = ("  [" + "; ".join(sorted(notes)) + "]") if notes else ""
            print(f"  [{num:02d}] {filename:50.50s} {total / 44100:6.2f} s  clock {clock:,} Hz  SS {ss}  "
                  f"rate {clock / (132 if ss else 165):,.0f} Hz  writes {writes}  ROM {len(rom):,} bytes{note}")
        pf.write("F0000000\n")
    with open(os.path.join(hex_dir, "tracklist.txt"), 'w') as tf:
        for num, name, dur, clock, ss in entries:
            tf.write(f"{num:02d} {name} {dur:.2f} {clock} {ss}\n")
    print(f"\nPlaylist: {os.path.join(hex_dir, 'playlist.hex')} ({len(entries)} track(s))")


if __name__ == "__main__":
    main()
