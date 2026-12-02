#!/usr/bin/env python3
# <-- Coin-Op Collection -->
"""
Slot-exact behavioral model of the OKI MSM6295 ADPCM voice synthesis LSI.

The model follows the chip one slot at a time: 33 slots of n cens per sample (n = 4 with SS high,
5 with SS low [p.15]), each channel in its window of 8 slots, in the order the README's Slot
Sequence gives. Its output is a log of every ROM read, every sample and every busy change, each
stamped with its cen number.

Timing:
    - cen c is the c-th enable after reset. A cen ends its slot when the slot has taken n - 1 cens
      before it (the count is checked against n at that cen, so SS may change at any cen).
    - Slots 0-7 are channel 1's window, 8-15 channel 2's, 16-23 channel 3's, 24-31 channel 4's,
      32 ends the sample. At the end of slot s of a window (k = s mod 8), for its channel:
        k = 0      waiting (from the take) or playing: play; at the stop address end the phrase,
                   else read the data byte
        k = 1      playing: take the nibble (high first)
        k = 2      idle or in the tail, busy flag set: its fall starts (the flag drops 2 cens later)
        k = 3      playing: decode it (value and width index)
        k = 4      playing or in the tail: attenuate the value
        k = 5      playing or in the tail: add it to the sample's sum
        k = 6      playing: after a low nibble, end the phrase when the next byte is the one at
                   the stop address, else step the address counter; switch the nibble. In the
                   tail: end it after its second sample (the channel is idle)
      k = 1, 3 and 6 do nothing once the phrase has ended.
      slot 32: PCM and DAC from the sum, the sum restarts; the pending stops are taken (the
      channels idle); a channel whose phrase has ended goes to its tail. Either way its busy
      flag falls in its next window (k = 2 above).
    - A start's second byte begins its fetch: the six bytes of its table entry are read at the
      next slot ends without a data read (k = 0 of a waiting or playing channel); the 15th slot
      end after the byte is the take: each named channel neither playing nor waiting (or
      stopped at that end of slot 32) waits for its window, its busy flag set. A start written
      with no busy flag set and no fetch in progress makes the slot in progress slot 18, so that
      the take ends slot 32.
    - A ROM read issued at a slot end returns its byte before the next slot end.

Usage:
    python sim/scripts/x6295_ref.py --cmd CMD.hex --cens N [--ss 0|1] [--rom ROM.hex]
                                    [--out LOG.hex] [--text LOG.txt]
    python sim/scripts/x6295_ref.py --playlist PLAYLIST.hex [--outdir DIR] [--check DIR]
                                    [--max-samples N] [--jobs N]

Inputs:
    CMD.hex - one 64-bit hex word per line ($readmemh format), applied before cen [63:32]:
                  [31:28] op, [7:0] data
              op 1 bus write of data, 2 SS level (data bit 0), 3 reset (RESET pin pulsed).
    ROM.hex - the sample ROM, one byte per line; address A reads byte A mod its length.
    PLAYLIST.hex - the VGM bench playlist (sim/scripts/vgm2hex.py), with rom_NN.hex beside it;
              there the bank (A21-A18) is added and a read beyond the ROM gives 0.

Outputs:
    LOG.hex - one 64-bit hex word per event: [63:32] cen, [31:28] kind, [27:0]:
              1 ROM read: [17:0] address (cen = the slot end that issues it)
              2 sample: [27:16] DAC, [15:0] PCM (cen = the end of slot 32)
              3 busy: [3:0] channels 4-1 (cen = the first cen that shows the new value)
              Sorted by cen, then kind.
    Playlist mode, per track NN: track_NN.hex, one 4-digit hex PCM word per 44.1 kHz period, the
    value after the last cen of the period. --check DIR compares them with the bench's
    track_NN.raw files in DIR.
"""

import argparse
import math
import os
import struct
import sys

STEP = [int(math.floor(16 * 1.1 ** i)) for i in range(49)]
ADJ = [-1, -1, -1, -1, 2, 4, 6, 8]
ATT = [32, 22, 16, 11, 8, 6, 4, 3, 2, 0, 0, 0, 0, 0, 0, 0]

IDLE, TAIL, PLAY, WAIT = 0, 1, 2, 3
GAP = 75


def decode(x, idx, nib):
    """One ADPCM code: the new value (-2048 to +2047) and width index (0-48)."""
    st = STEP[idx]
    mag = (st >> 3) + ((st >> 2) if nib & 1 else 0) + ((st >> 1) if nib & 2 else 0) + (st if nib & 4 else 0)
    v = x - mag if nib & 8 else x + mag
    v = 2047 if v > 2047 else (-2048 if v < -2048 else v)
    i = idx + ADJ[nib & 7]
    i = 0 if i < 0 else (48 if i > 48 else i)
    return v, i


def atten(x, code):
    """The value times n / 32 for attenuation code 0-15, rounded down."""
    return (x * ATT[code]) >> 5


def dac_code(s):
    """12-bit offset-binary D/A code of a sum: held within -2048 to +2047, 800H at 0."""
    s = 2047 if s > 2047 else (-2048 if s < -2048 else s)
    return (s + 2048) & 0xFFF


class Chan:
    __slots__ = ('st', 'bsy', 'fal', 'att', 'addr', 'stop', 'nib', 'x', 'idx', 'end')

    def __init__(self):
        self.st = IDLE
        self.bsy = 0
        self.fal = 0
        self.att = 0
        self.addr = 0
        self.stop = 0
        self.nib = 0
        self.x = 0
        self.idx = 0
        self.end = 0


class X6295:
    """The chip. rom is a bytes-like sample ROM; bank is added above A17 (board banking)."""

    def __init__(self, rom, ss=1, wrap=True):
        self.rom = rom
        self.rlen = len(rom)
        self.wrap = wrap
        self.ss = ss
        self.bank = 0
        self.log = None
        self.reset()

    def reset(self):
        self.sub = 0
        self.slot = 0
        self.ch = [Chan() for _ in range(4)]
        self.first = 0
        self.phr_q = 0
        self.go = 0
        self.go_mask = 0
        self.go_phr = 0
        self.go_att = 0
        self.stp = 0
        self.f_on = 0
        self.f_cnt = 0
        self.f_idx = 0
        self.f_hdr = [0] * 6
        self.rom_q = 0
        self.p_nib = 0
        self.p_att = 0
        self.sum = 0
        self.pcm = 0
        self.dac = 0x800

    # -------------------------------------------------------------- host
    def write(self, b):
        """A bus write, latched at the WR rising edge [p.8]. A start's second byte begins its
        fetch and, with no busy flag set and no fetch in progress, makes the slot in progress
        slot 18."""
        if self.first:
            m = (b >> 4) & 0xF
            if m:
                self.go = 1
                self.go_mask = m
                self.go_phr = self.phr_q
                self.go_att = b & 0xF
                if not self.f_on and not any(c.bsy for c in self.ch):
                    self.slot = 18
                self.f_on = 1
                self.f_cnt = 15
                self.f_idx = 0
            self.first = 0
        elif b & 0x80:
            self.phr_q = b & 0x7F
            self.first = 1
        else:
            self.stp |= (b >> 3) & 0xF

    def busy(self):
        return sum((1 << i) for i in range(4) if self.ch[i].bsy)

    # -------------------------------------------------------------- slots
    def read(self, a, cen):
        x = ((self.bank & 0xF) << 18) | a
        if self.wrap:
            d = self.rom[x % self.rlen]
        else:
            d = self.rom[x] if x < self.rlen else 0
        if self.log is not None:
            self.log.append((cen, 1, a))
        return d

    def take(self, s32, busy0):
        """The 15th slot end after the second byte: each named channel not busy before this
        slot end, or stopped at this end of slot 32, waits for its window."""
        h = self.f_hdr
        for i in range(4):
            if self.go and (self.go_mask >> i) & 1 and (((self.stp >> i) & 1 and s32) or not busy0[i]):
                c = self.ch[i]
                c.st = WAIT
                c.bsy = 1
                c.fal = 0
                c.att = self.go_att
                c.addr = ((h[0] & 3) << 16) | (h[1] << 8) | h[2]
                c.stop = ((h[3] & 3) << 16) | (h[4] << 8) | h[5]
                c.x = 0
                c.idx = 0
                c.nib = 0
                c.end = 0
        self.go = 0
        self.f_on = 0

    def slot_end(self, s, cen, fal0):
        k = s & 7
        c = self.ch[(s >> 3) & 3]
        busy0 = [ch.st >= PLAY for ch in self.ch]
        free = s == 32 or k != 0 or c.st < PLAY
        if s != 32 and k == 2 and c.st < PLAY and c.bsy and fal0[(s >> 3) & 3] == 0:
            c.fal = 2
        if s == 32:
            self.pcm = (self.sum << 2) & 0xFFFF
            self.dac = dac_code(self.sum)
            self.sum = 0
            if self.log is not None:
                self.log.append((cen, 2, (self.dac << 16) | self.pcm))
            for i in range(4):
                ch = self.ch[i]
                if (self.stp >> i) & 1:
                    ch.st = IDLE
                    ch.end = 0
                elif ch.end and ch.st == PLAY:
                    ch.st = TAIL
                    ch.nib = 0
                    ch.end = 0
        elif c.st >= PLAY and k == 0:
            c.st = PLAY
            if c.addr == c.stop:
                c.end = 1
            else:
                self.rom_q = self.read(c.addr, cen)
        elif c.st == PLAY:
            if k == 1:
                if not c.end:
                    self.p_nib = (self.rom_q & 0xF) if c.nib else (self.rom_q >> 4)
            elif k == 3:
                if not c.end:
                    c.x, c.idx = decode(c.x, c.idx, self.p_nib)
            elif k == 4:
                self.p_att = atten(c.x, c.att)
            elif k == 5:
                self.sum += self.p_att
            elif k == 6:
                if not c.end:
                    if c.nib:
                        if ((c.addr + 1) & 0x3FFFF) == c.stop:
                            c.end = 1
                        else:
                            c.addr = (c.addr + 1) & 0x3FFFF
                    c.nib ^= 1
        elif c.st == TAIL:
            if k == 4:
                self.p_att = atten(c.x, c.att)
            elif k == 5:
                self.sum += self.p_att
            elif k == 6:
                if c.nib:
                    c.st = IDLE
                else:
                    c.nib = 1
        if self.f_on:
            if self.f_idx < 6 and free:
                self.f_hdr[self.f_idx] = self.read((self.go_phr << 3) | self.f_idx, cen)
                self.f_idx += 1
            if self.f_cnt == 1:
                self.take(s == 32, busy0)
            else:
                self.f_cnt -= 1
        if s == 32:
            self.stp = 0

    def fall(self):
        """A cen: each busy flag's fall count; the flag drops when it runs out. Returns the
        counts before this cen."""
        fal0 = [c.fal for c in self.ch]
        for c in self.ch:
            if c.fal:
                c.fal -= 1
                if c.fal == 0:
                    c.bsy = 0
        return fal0

    def cen(self, cen):
        """One enable."""
        fal0 = self.fall()
        if self.sub >= (3 if self.ss else 4):
            self.sub = 0
            s = self.slot
            self.slot = 0 if s == 32 else s + 1
            self.slot_end(s, cen, fal0)
        else:
            self.sub += 1

    def run(self, k):
        """k enables, without logging (playlist mode)."""
        while k > 0:
            need = (3 if self.ss else 4) - self.sub
            if need < 0:
                need = 0
            if any(c.fal for c in self.ch):
                need = 0
            if need >= k:
                self.sub += k
                return
            if need:
                self.sub += need
                k -= need
                continue
            k -= 1
            fal0 = self.fall()
            if self.sub >= (3 if self.ss else 4):
                self.sub = 0
                s = self.slot
                self.slot = 0 if s == 32 else s + 1
                self.slot_end(s, 0, fal0)
            else:
                self.sub += 1


# ------------------------------------------------------------------ command mode
def read_hex_words(path):
    out = []
    for line in open(path):
        line = line.split('//')[0].strip()
        if line:
            out.append(int(line, 16))
    return out


def read_rom(path):
    return bytes(read_hex_words(path))


def run_commands(words, cens, rom, ss=1):
    chip = X6295(rom, ss)
    chip.log = []
    by_cen = {}
    for w in words:
        by_cen.setdefault(w >> 32, []).append(((w >> 28) & 0xF, w & 0xFF))
    busy = 0
    for c in range(cens):
        for op, d in by_cen.get(c, []):
            if op == 1:
                chip.write(d)
            elif op == 2:
                chip.ss = d & 1
            elif op == 3:
                chip.reset()
        chip.cen(c)
        b = chip.busy()
        if b != busy:
            chip.log.append((c, 3, b))
            busy = b
    return sorted(chip.log, key=lambda e: (e[0], e[1]))


def log_word(e):
    return (e[0] << 32) | (e[1] << 28) | e[2]


def write_log_hex(path, log):
    with open(path, 'w') as f:
        for e in log:
            f.write('%016x\n' % log_word(e))


def write_log_text(path, log):
    with open(path, 'w') as f:
        for c, k, p in log:
            if k == 1:
                f.write('%10d READ   %05X\n' % (c, p))
            elif k == 2:
                pcm = p & 0xFFFF
                f.write('%10d SAMPLE dac %03X pcm %6d\n' % (c, p >> 16, pcm - 0x10000 if pcm & 0x8000 else pcm))
            else:
                f.write('%10d BUSY   %X\n' % (c, p))


# ------------------------------------------------------------------ playlist mode
#
# Playlist words (sim/scripts/vgm2hex.py), each track's ROM in rom_NN.hex:
#     3_C_II_FFFF  track start: C bit 0 = SS; II.FFFF = cens per 44.1 kHz sample, Q8.16
#     4_0_II_FFFF  cens per sample from here on
#     1_00_00_DD   bus write of DD
#     5_000000S    SS level S
#     6_00000BB    ROM bank BB (A21-A18)
#     2_WWWWWWW    wait W samples
#     0_0000000    end of track
#     F_0000000    end of playlist
#
# The bench (sim/tb_x6295_vgm.v) resets the chip at the track start. A write follows the one
# before it by at least GAP cens: the cens it waits are run at once and owed by the next sample
# periods, which run that many fewer. Period s runs II cens plus the carry of a 16-bit
# accumulator adding FFFF; its output is the PCM after its last cen. The end of a track fades
# the live PCM to 0 over 256 periods, writes a stop of every channel and runs 256 more periods.


def playlist_tracks(words):
    tracks, cur = [], None
    for w in words:
        op = w >> 28
        if op == 0xF:
            break
        if op == 3:
            cur = [w]
        elif op == 0:
            tracks.append(cur)
            cur = None
        elif cur is not None:
            cur.append(w)
    return tracks


def render_track(words, rom, max_samples=0):
    w0 = words[0]
    chip = X6295(rom, (w0 >> 24) & 1, wrap=False)
    rate_i, rate_f = (w0 >> 16) & 0xFF, w0 & 0xFFFF
    acc = 0
    debt = 0
    since = GAP
    out = []

    def period():
        nonlocal acc, debt, since
        s = acc + rate_f
        acc = s & 0xFFFF
        clks = rate_i + (s >> 16)
        if debt >= clks:
            debt -= clks
            return
        run = clks - debt
        debt = 0
        chip.run(run)
        since += run

    def write(d):
        nonlocal debt, since
        if since < GAP:
            k = GAP - since
            chip.run(k)
            debt += k
        chip.write(d)
        since = 0

    for w in words[1:]:
        op = w >> 28
        if op == 1:
            write(w & 0xFF)
        elif op == 2:
            for _ in range(w & 0x0FFFFFFF):
                period()
                out.append(chip.pcm)
                if max_samples and len(out) >= max_samples:
                    return out
        elif op == 4:
            rate_i, rate_f = (w >> 16) & 0xFF, w & 0xFFFF
        elif op == 5:
            chip.ss = w & 1
        elif op == 6:
            chip.bank = w & 0xFF
    for k in range(256):
        period()
        p = chip.pcm - 0x10000 if chip.pcm & 0x8000 else chip.pcm
        v = abs(p) * (255 - k) // 255
        out.append((-v if p < 0 else v) & 0xFFFF)
    write(0x78)
    for k in range(256):
        period()
        out.append(chip.pcm)
    return out if not max_samples else out[:max_samples]


def _render_one(args):
    num, words, rompath, outdir, max_samples = args
    rom = read_rom(rompath) if os.path.exists(rompath) else bytes(1)
    res = render_track(words, rom, max_samples)
    if outdir:
        with open(os.path.join(outdir, 'track_%02d.hex' % num), 'w') as f:
            for p in res:
                f.write('%04x\n' % p)
    return num, res


def run_playlist(path, outdir, check=None, max_samples=0, jobs=1):
    hexdir = os.path.dirname(os.path.abspath(path))
    tracks = playlist_tracks(read_hex_words(path))
    if outdir:
        os.makedirs(outdir, exist_ok=True)
    work = [(n, t, os.path.join(hexdir, 'rom_%02d.hex' % n), outdir, max_samples) for n, t in enumerate(tracks, 1)]
    if jobs > 1:
        import multiprocessing
        with multiprocessing.Pool(jobs) as pool:
            results = dict(pool.map(_render_one, work))
    else:
        results = dict(map(_render_one, work))
    bad = 0
    for n in sorted(results):
        res = results[n]
        if check:
            fn = os.path.join(check, 'track_%02d.raw' % n)
            if not os.path.exists(fn):
                continue
            raw = open(fn, 'rb').read()
            got = list(struct.unpack('<%dH' % (len(raw) // 2), raw[:len(raw) // 2 * 2]))
            if max_samples:
                got = got[:max_samples]
            if got != res:
                i = next((j for j, (a, b) in enumerate(zip(got, res)) if a != b), min(len(got), len(res)))
                print('track %02d: MISMATCH at sample %d (%d bench, %d model)' % (n, i, len(got), len(res)))
                bad += 1
            else:
                print('track %02d: %d samples match' % (n, len(res)))
        else:
            print('track %02d: %d samples' % (n, len(res)))
    return bad


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--cmd')
    ap.add_argument('--cens', type=int, default=0)
    ap.add_argument('--ss', type=int, default=1)
    ap.add_argument('--rom')
    ap.add_argument('--out')
    ap.add_argument('--text')
    ap.add_argument('--playlist')
    ap.add_argument('--outdir')
    ap.add_argument('--check')
    ap.add_argument('--max-samples', type=int, default=0)
    ap.add_argument('--jobs', type=int, default=1)
    a = ap.parse_args()
    if a.playlist:
        sys.exit(1 if run_playlist(a.playlist, a.outdir, a.check, a.max_samples, a.jobs) else 0)
    rom = read_rom(a.rom) if a.rom else bytes(1)
    log = run_commands(read_hex_words(a.cmd) if a.cmd else [], a.cens, rom, a.ss)
    if a.out:
        write_log_hex(a.out, log)
    if a.text:
        write_log_text(a.text, log)


if __name__ == '__main__':
    main()
