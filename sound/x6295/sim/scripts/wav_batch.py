#!/usr/bin/env python3
# <-- Coin-Op Collection -->
"""
Converts the sample streams of the x6295 VGM playback bench
(sim/tb_x6295_vgm.v) into named 16-bit mono WAV files at 44.1 kHz.

Usage:
    python sim/scripts/wav_batch.py [--dir DIR] [--tracklist FILE] [--dc]
                                    [--fade [N]] [--gain G] [--gainmatch]
                                    [--clean]

Input (DIR, default sim/output/wav/):
    track_NN.raw - 16-bit little-endian two's complement samples (the
                   bench output)
    track_NN.hex - or one 16-bit two's complement sample per line in hex
Names come from the tracklist (default sim/output/vgm_hex/tracklist.txt);
a track without an entry is written as track_NN.wav. Every WAV goes to
DIR.

The samples are written unchanged unless asked for:
    --dc         subtract the mean of the track
    --fade [N]   linear fade-in and fade-out over N samples (default 512)
    --gain G     scale by G (saturated to 16 bits)
    --gainmatch  also write <name>_gainmatched.wav, scaled so its peak
                 equals the peak of DIR/ref/<name>.wav when that exists
    --clean      delete the input stream after conversion
"""

import glob
import os
import re
import struct
import sys
import wave

SAMPLE_RATE = 44100
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
SIM_DIR = os.path.dirname(SCRIPT_DIR)
WAV_DIR = os.path.join(SIM_DIR, "output", "wav")
TRACKLIST = os.path.join(SIM_DIR, "output", "vgm_hex", "tracklist.txt")
FADE_LEN = 512


def load_tracklist(path):
    names = {}
    if os.path.exists(path):
        with open(path) as f:
            for line in f:
                p = line.split()
                if len(p) >= 2:
                    names[int(p[0])] = p[1]
    return names


def read_stream(path):
    if path.endswith(".raw"):
        with open(path, "rb") as f:
            raw = f.read()
        n = len(raw) // 2
        return list(struct.unpack("<%dh" % n, raw[:2 * n]))
    out = []
    with open(path) as f:
        for line in f:
            t = line.split("//")[0].strip()
            if t:
                v = int(t, 16) & 0xFFFF
                out.append(v - 0x10000 if v & 0x8000 else v)
    return out


def clamp(v):
    return 32767 if v > 32767 else (-32768 if v < -32768 else v)


def write_wav(path, samples):
    with wave.open(path, "w") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SAMPLE_RATE)
        w.writeframes(struct.pack("<%dh" % len(samples), *samples))


def ref_peak(wav_dir, name):
    ref = os.path.join(wav_dir, "ref", name + ".wav")
    if not os.path.exists(ref):
        return None
    with wave.open(ref, "rb") as w:
        n, ch, sw = w.getnframes(), w.getnchannels(), w.getsampwidth()
        if sw != 2:
            return None
        a = struct.unpack("<%dh" % (n * ch), w.readframes(n))
    return max((abs(v) for v in a), default=0)


def main():
    args = sys.argv[1:]
    wav_dir = WAV_DIR
    tracklist = TRACKLIST
    fade = 0
    gain = 1.0
    dc = "--dc" in args
    gainmatch = "--gainmatch" in args
    clean = "--clean" in args
    k = 0
    while k < len(args):
        if args[k] == "--dir":
            wav_dir = args[k + 1]
            k += 1
        elif args[k] == "--tracklist":
            tracklist = args[k + 1]
            k += 1
        elif args[k] == "--gain":
            gain = float(args[k + 1])
            k += 1
        elif args[k] == "--fade":
            fade = FADE_LEN
            if k + 1 < len(args) and args[k + 1].isdigit():
                fade = int(args[k + 1])
                k += 1
        k += 1

    files = []
    for p in sorted(glob.glob(os.path.join(wav_dir, "track_*"))):
        m = re.match(r"track_\s*(\d+)\.(hex|raw)$", os.path.basename(p))
        if m:
            files.append((int(m.group(1)), p))
    if not files:
        print("No track_NN.hex or track_NN.raw files in %s; run the bench first." % wav_dir)
        return 1
    names = load_tracklist(tracklist)
    print("Converting %d track(s) at %d Hz, 16-bit mono%s%s%s"
          % (len(files), SAMPLE_RATE, ", DC removed" if dc else "",
             ", fades of %d samples" % fade if fade else "", ", gain %.3f" % gain if gain != 1.0 else ""))

    for num, path in files:
        name = names.get(num, "track_%02d" % num)
        s = read_stream(path)
        n = len(s)
        if gain != 1.0:
            s = [clamp(int(round(v * gain))) for v in s]
        if dc and n:
            m = int(round(sum(s) / n))
            s = [clamp(v - m) for v in s]
        if fade and n:
            f = min(fade, n)
            for i in range(f):
                s[i] = int(s[i] * i / f)
                j = n - f + i
                s[j] = int(s[j] * (f - 1 - i) / f)
        out = os.path.join(wav_dir, name + ".wav")
        write_wav(out, s)
        note = ""
        if gainmatch:
            rp = ref_peak(wav_dir, name)
            dp = max((abs(v) for v in s), default=0)
            if rp and dp:
                g = rp / dp
                write_wav(os.path.join(wav_dir, name + "_gainmatched.wav"), [clamp(int(round(v * g))) for v in s])
                note = "  gainmatched x%.3f" % g
            else:
                note = "  (no reference for gainmatch)"
        if clean:
            os.remove(path)
        print("  %-44s %8.2f s  %9d samples%s" % (name + ".wav", n / SAMPLE_RATE, n, note))
    return 0


if __name__ == "__main__":
    sys.exit(main())
