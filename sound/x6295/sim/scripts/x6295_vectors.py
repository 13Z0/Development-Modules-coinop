#!/usr/bin/env python3
# <-- Coin-Op Collection -->
"""
Vectors for tb_x6295: the test ROM, the decoder vectors of Section C and the scenario vectors of
Section E (command lists and the event logs the model, x6295_ref.py, gives for them).

Usage (from the IP root):
    python sim/scripts/x6295_vectors.py [--outdir sim/output/ref]

Writes:
    x6295_testrom.hex - the 64 KB test ROM, one byte per line; the bench and the model read
                        address A at A mod 10000H
    x6295_dec.hex     - decoder vectors, one 40-bit word per line:
                        [39:28] value, [27:22] width index, [21:18] code,
                        [17:6] new value, [5:0] new width index
    x6295_eNN_cmd.hex - scenario NN's command list (x6295_ref.py --cmd format)
    x6295_eNN_exp.hex - its expected log (the events before its last cen)
    x6295_e.hex       - one 64-bit word per scenario:
                        [63:48] commands, [47:32] events, [31:1] cens to run, [0] SS at the start

Test ROM phrases (table at 8 x phrase):
    0       table entry 0: start 0F000H, stop 0F001H
    1       1 byte played (ACH at 00800H; the stop byte, at 00801H, is not played)
    2       64 bytes of magnitude-7 codes: width index 48, both rails (63 played)
    3       start 3FFF0H, stop 00010H: the counter wraps through 3FFFFH (32 bytes played)
    4       start and stop bytes 1 and 4 with bits 7-2 set (ignored)
    5       start 1F000H, stop 1F07FH (A16 set; reads mirror into 0F000H-0F07FH)
    6       start = stop (00A80H): nothing played
    7-127   random, 2 to 160 bytes each from the start to the stop, in 0400H-0EFFFH
"""

import argparse
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from x6295_ref import run_commands, log_word, decode  # noqa: E402

ROM_SIZE = 0x10000


def entry(rom, n, sa, ea, b1=0, b4=0):
    o = 8 * n
    rom[o + 0] = ((sa >> 16) & 3) | b1
    rom[o + 1] = (sa >> 8) & 0xFF
    rom[o + 2] = sa & 0xFF
    rom[o + 3] = ((ea >> 16) & 3) | b4
    rom[o + 4] = (ea >> 8) & 0xFF
    rom[o + 5] = ea & 0xFF


def make_rom():
    rnd = random.Random(6295)
    rom = bytearray(rnd.randrange(256) for _ in range(ROM_SIZE))
    for o in range(0, 0x400):
        rom[o] = 0
    lens = {}
    entry(rom, 0, 0x0F000, 0x0F001)
    lens[0] = 2
    entry(rom, 1, 0x00800, 0x00801)
    lens[1] = 2
    entry(rom, 2, 0x00900, 0x0093F)
    for a in range(0x900, 0x940):
        rom[a] = rnd.choice((0x77, 0xFF, 0x7F, 0xF7)) if a < 0x920 else rnd.choice((0xFF, 0xF7, 0x77))
    lens[2] = 64
    entry(rom, 3, 0x3FFF0, 0x00010)
    lens[3] = 33
    entry(rom, 4, 0x00A00, 0x00A3F, 0xFC, 0xA8)
    lens[4] = 64
    entry(rom, 5, 0x1F000, 0x1F07F)
    lens[5] = 128
    entry(rom, 6, 0x00A80, 0x00A80)
    lens[6] = 1
    a = 0x0B00
    for n in range(7, 128):
        ln = rnd.randrange(2, 161)
        if a + ln > 0xEFFF:
            a = 0x0B00
        entry(rom, n, a, a + ln - 1)
        lens[n] = ln
        a += ln + rnd.randrange(0, 64)
    return bytes(rom), lens


def dec_vectors():
    out = []
    xs = (-2048, -2047, -1500, -1, 0, 1, 1500, 2046, 2047)
    for idx in range(49):
        for nib in range(16):
            for x in xs:
                v, i = decode(x, idx, nib)
                out.append(((x & 0xFFF) << 28) | (idx << 22) | (nib << 18) | ((v & 0xFFF) << 6) | i)
    return out


class Cmd:
    def __init__(self):
        self.c = []

    def wr(self, cen, *bytes_):
        for k, b in enumerate(bytes_):
            self.c.append((cen + k, 1, b))

    def start(self, cen, phrase, mask, att):
        self.wr(cen, 0x80 | phrase, (mask << 4) | att)

    def stop(self, cen, mask):
        self.wr(cen, mask << 3)

    def ss(self, cen, v):
        self.c.append((cen, 2, v))

    def reset(self, cen):
        self.c.append((cen, 3, 0))


def play_time(ln, ss):
    return 2 * ln * 33 * (4 if ss else 5) + 400


def scenarios(lens):
    out = []

    # E.1 one channel: phrases 1, 6 (start = stop) and 7-20 in turn on channel 1, attenuation codes 0-15 in turn
    cm = Cmd()
    c = 10
    for k, ph in enumerate([1, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20]):
        cm.start(c, ph, 1, k)
        c += play_time(lens[ph], 1)
    out.append(('E.1 one channel, attenuation codes 0-15', c, 1, cm.c))

    # E.2 four channels together, random phrases and codes, SS low
    rnd = random.Random(2)
    cm = Cmd()
    c = 10
    for rnd_k in range(6):
        for ch in range(4):
            ph = rnd.randrange(6, 128)
            cm.start(c, ph, 1 << ch, rnd.randrange(9))
            c += rnd.randrange(80, 400)
        c += 4 * 33 * 5 * 2 * 40
    out.append(('E.2 four channels together, SS low', c, 0, cm.c))

    # E.3 stops: one, several, an idle channel, stop and start together, starts to busy channels
    cm = Cmd()
    c = 10
    for ch in range(4):
        cm.start(c, 20 + ch, 1 << ch, 0)
        c += 100
    c += 3000
    cm.stop(c, 0b0010)
    c += 2000
    cm.stop(c, 0b1101)
    c += 2000
    cm.stop(c, 0b0100)
    c += 500
    cm.start(c, 30, 0b0001, 2)
    c += 3000
    cm.stop(c, 0b0001)
    cm.start(c + 1, 31, 0b0001, 3)
    c += 3000
    cm.start(c, 32, 0b0001, 1)
    c += 3000
    cm.start(c, 33, 0b0010, 0)
    cm.start(c + 2, 34, 0b0010, 5)
    c += 4000
    cm.stop(c, 0b1111)
    c += 3000
    out.append(('E.3 stops, stop with start, starts to busy channels', c, 1, cm.c))

    # E.4 the second byte: two, three and four channel bits, none; phrase 0; overwritten starts
    cm = Cmd()
    c = 10
    cm.start(c, 40, 0b0011, 1)
    c += 6000
    cm.stop(c, 0b1111)
    c += 300
    cm.start(c, 41, 0b1110, 2)
    c += 6000
    cm.stop(c, 0b1111)
    c += 300
    cm.start(c, 42, 0b1111, 0)
    c += 6000
    cm.stop(c, 0b1111)
    c += 300
    cm.wr(c, 0x80 | 43, 0x05)
    c += 300
    cm.start(c, 0, 0b0100, 0)
    c += 2000
    cm.start(c, 44, 0b0001, 0)
    cm.start(c + 2, 45, 0b0010, 3)
    c += 6000
    cm.wr(c, 0x80 | 46, 0x80 | 47, 0x20)
    c += 6000
    out.append(('E.4 channel bits, phrase 0, overwritten start', c, 1, cm.c))

    # E.5 phrase ends: 1 byte, the wrap through 3FFFFH, masked table bits, A16 set, width index 48;
    # each start after the take of the one before (15 slots, 60 cens)
    cm = Cmd()
    c = 10
    for ph, ch in ((1, 0), (3, 1), (4, 2), (5, 3)):
        cm.start(c, ph, 1 << ch, 0)
        c += 100
    c += play_time(128, 1)
    cm.start(c, 2, 0b0001, 0)
    cm.start(c + 100, 2, 0b0010, 8)
    c += play_time(64, 1) + 200
    out.append(('E.5 phrase ends, wrap, masked bits, width index 48', c, 1, cm.c))

    # E.6 SS changes at random cens, inside slots
    rnd = random.Random(6)
    cm = Cmd()
    c = 10
    for ch in range(4):
        cm.start(c, 50 + ch, 1 << ch, rnd.randrange(16))
        c += 90
    for k in range(40):
        c += rnd.randrange(150, 900)
        cm.ss(c, k & 1)
    c += 2000
    out.append(('E.6 SS changes inside slots', c, 1, cm.c))

    # E.7 dense random bus writes
    rnd = random.Random(7)
    cm = Cmd()
    c = 10
    for k in range(700):
        cm.wr(c, rnd.randrange(256))
        c += rnd.randrange(3, 120)
    c += 2000
    out.append(('E.7 random bus writes', c, 1, cm.c))

    # E.8 reset while every channel plays, then new starts
    rnd = random.Random(8)
    cm = Cmd()
    c = 10
    for ch in range(4):
        cm.start(c, 60 + ch, 1 << ch, ch)
        c += 80
    c += 7777
    cm.reset(c)
    cm.wr(c + 1, 0x80 | 64)
    c += 300
    cm.start(c, 65, 0b0110, 4)
    c += 6000
    cm.wr(c, 0x80 | 66)
    cm.reset(c + 3)
    cm.wr(c + 6, 0x21)
    c += 3000
    out.append(('E.8 reset while playing', c, 1, cm.c))

    # E.9 a long run: random starts and stops on random channels
    rnd = random.Random(9)
    cm = Cmd()
    c = 10
    for k in range(160):
        if rnd.randrange(5):
            cm.start(c, rnd.randrange(128), 1 << rnd.randrange(4), rnd.randrange(16))
        else:
            cm.stop(c, rnd.randrange(16))
        c += rnd.randrange(80, 2500)
        if rnd.randrange(30) == 0:
            cm.ss(c, rnd.randrange(2))
    c += 20000
    out.append(('E.9 long run', c, 1, cm.c))

    # E.10 the start against the sample: phrase 1 on channel 2 with its second byte one cen later in
    # the sample each time, over a whole sample, while channels 1 and 3 play the longest phrases in
    # turn (no restart: the take wherever its 15th slot end falls, then the wait for the window);
    # then phrase 1 on channel 2 alone, each start 300 to 519 cens after the one before (busy, in
    # the tail, idle: a restart). No start within 100 cens of another (each after the take before).
    longest = sorted(range(7, 128), key=lambda n: -lens[n])
    cm = Cmd()
    c = 10
    span = 132 * 7 + 1
    taken = [c + 1000 + j * span for j in range(132)]
    for p in taken:
        cm.start(p, 1, 0b0010, 0)
    ends = []
    for ch, a in ((0, c), (1, c + 20000)):
        k = 0
        while a < taken[131] + 4000:
            while any(abs(a - p) < 100 for p in taken):
                a += 100
            ph = longest[(2 * k + ch) % 8]
            cm.start(a, ph, 1 << (2 * ch), k % 9)
            taken.append(a)
            a += (2 * lens[ph] + 6) * 132
            k += 1
        ends.append(a)
    c = max(ends) + 2000
    for d in range(300, 520):
        cm.start(c, 1, 0b0010, 0)
        c += d
    c += 2000
    out.append(('E.10 the start against the sample', c, 1, cm.c))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--outdir', default='sim/output/ref')
    a = ap.parse_args()
    os.makedirs(a.outdir, exist_ok=True)
    rom, lens = make_rom()
    with open(os.path.join(a.outdir, 'x6295_testrom.hex'), 'w') as f:
        for b in rom:
            f.write('%02x\n' % b)
    with open(os.path.join(a.outdir, 'x6295_dec.hex'), 'w') as f:
        for w in dec_vectors():
            f.write('%010x\n' % w)
    index = []
    for n, (name, cens, ss, cmds) in enumerate(scenarios(lens), 1):
        cmds = sorted(cmds, key=lambda x: x[0])
        words = [(ce << 32) | (op << 28) | (d & 0xFF) for ce, op, d in cmds]
        log = [e for e in run_commands(words, cens, rom, ss)]
        with open(os.path.join(a.outdir, 'x6295_e%02d_cmd.hex' % n), 'w') as f:
            f.write('// %s\n' % name)
            for w in words:
                f.write('%016x\n' % w)
        with open(os.path.join(a.outdir, 'x6295_e%02d_exp.hex' % n), 'w') as f:
            for e in log:
                f.write('%016x\n' % log_word(e))
        index.append((len(words) << 48) | (len(log) << 32) | (cens << 1) | ss)
        kinds = [sum(1 for e in log if e[1] == k) for k in (1, 2, 3)]
        print('E.%-2d %-52s %7d cens %4d commands %6d events (%d reads, %d samples, %d busy)'
              % (n, name.split(' ', 1)[1], cens, len(words), len(log), kinds[0], kinds[1], kinds[2]))
    with open(os.path.join(a.outdir, 'x6295_e.hex'), 'w') as f:
        for w in index:
            f.write('%016x\n' % w)


if __name__ == '__main__':
    main()
