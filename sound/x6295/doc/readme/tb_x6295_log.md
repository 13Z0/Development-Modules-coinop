# x6295 Regression Log

Full output of the `tb_x6295` testbench (249 tests across 55 sections). See [README.md](../../README.md#design-verification) for the section-by-section description.

```
============================================================
  tb_x6295 - OKI MSM6295 Comprehensive Testbench
============================================================

=== SEQ SECTION A.1: Power-up Values ===

PASS: A.1 power-up slot = 0 = 00000000
PASS: A.1 power-up: no slot end without cen = 00000000
PASS: A.1 power-up: no cen taken in the slot = 00000000

=== SEQ SECTION A.2: Slots, SS High ===

PASS: A.2 SS high: 99 slot ends over 396 cens (3 samples) = 00000063
PASS: A.2 SS high: each end on the 4th cen of its slot, slots 0-32 in turn (mismatches) = 00000000
PASS: A.2 SS high: slot 0 after three samples = 00000000

=== SEQ SECTION A.3: Slots, SS Low ===

PASS: A.3 SS low: 99 slot ends over 495 cens (3 samples) = 00000063
PASS: A.3 SS low: each end on the 5th cen of its slot, slots 0-32 in turn (mismatches) = 00000000
PASS: A.3 SS low: slot 0 after three samples = 00000000

=== SEQ SECTION A.4: Clk without Cen ===

PASS: A.4 40 clk without cen: slot and count held, no slot end (mismatches) = 00000000

=== SEQ SECTION A.5: SS Changed Inside a Slot ===

PASS: A.5 SS low to high after 0 cens of a slot: the slot ends after 4 more cens = 00000004
PASS: A.5 SS low to high after 1 cens of a slot: the slot ends after 3 more cens = 00000003
PASS: A.5 SS low to high after 2 cens of a slot: the slot ends after 2 more cens = 00000002
PASS: A.5 SS low to high after 3 cens of a slot: the slot ends after 1 more cens = 00000001
PASS: A.5 SS low to high after 4 cens of a slot: the slot ends after 1 more cens = 00000001
PASS: A.5 SS high to low after 0 cens of a slot: the slot ends after 5 more cens = 00000005
PASS: A.5 SS high to low after 1 cens of a slot: the slot ends after 4 more cens = 00000004
PASS: A.5 SS high to low after 2 cens of a slot: the slot ends after 3 more cens = 00000003
PASS: A.5 SS high to low after 3 cens of a slot: the slot ends after 2 more cens = 00000002

=== SEQ SECTION A.6: ROM Hold ===

PASS: A.6 hold high: no slot end over 12 cens = 00000000
PASS: A.6 hold high: slot 0 at its last count = 000000c0
PASS: A.6 hold low: the next cen ends the slot = 00000001
PASS: A.6 slot 1 follows = 00000001
PASS: A.6 hold high before the last count: the count runs on = 00000081

=== SEQ SECTION A.7: Reset ===

PASS: A.7 reset on a cen: slot 0, count 0 = 00000000
PASS: A.7 after reset: 33 slot ends in the next 132 cens = 00000021
PASS: A.7 after reset: ends on every 4th cen from the reset (mismatches) = 00000000

=== SEQ SECTION A.8: Restart ===

PASS: A.8 restart without cen in slot 5 after 2 cens: slot 18, the count kept = 00000092
PASS: A.8 the 15th slot end after the restart ends slot 32: 2 + 14 x 4 cens = 0000003a
PASS: A.8 restart on the cen that ends slot 0: slot 18, no cen taken = 00000012
PASS: A.8 slot 18 then takes its 4 cens = 00000004

=== HOST SECTION B.1: Power-up Values ===

PASS: B.1 power-up: no start pending = 00000000
PASS: B.1 power-up: no stop pending = 00000000
PASS: B.1 power-up: no go_new = 00000000
PASS: B.1 power-up: no phrase byte taken = 00000000
PASS: B.1 power-up read: F0H (no channel busy) = 000000f0
PASS: B.1 power-up: I0-I3 not driven = 00000000

=== HOST SECTION B.2: Start ===

PASS: B.2 85H: phrase byte taken = 00000001
PASS: B.2 85H: no start yet (synthesis waits for the second byte) = 00000000
PASS: B.2 3AH: start pending = 00000001
PASS: B.2 3AH: go_new for one clk, at the WR rising edge = 00000001
PASS: B.2 3AH: channels 1 and 2 (D5-D4) = 00000003
PASS: B.2 3AH: phrase 5 = 00000005
PASS: B.2 3AH: attenuation AH (D3-D0) = 0000000a
PASS: B.2 3AH: the next byte is a new command = 00000000
PASS: B.2 take: no start pending = 00000000

=== HOST SECTION B.3: Every Channel Mask ===

PASS: B.3 second byte masks 0-F: start and go_new for any channel bit, none for 0, its phrase and attenuation (mismatches) = 00000000

=== HOST SECTION B.4: Stops ===

PASS: B.4 stop bytes: D6-D3 name channels 4-1, D2-D0 ignored, kept over take, cleared by take_stp (mismatches) = 00000000
PASS: B.4 stops accumulate: 08H then 40H = channels 1 and 4 = 00000009

=== HOST SECTION B.5: Second Byte with D7 High ===

PASS: B.5 91H, A3H: A3H is the second byte: start pending = 00000001
PASS: B.5 channels 4 and 2, phrase 11H = 00000511
PASS: B.5 the next byte (10H) is a stop of channel 2 = 00000002

=== HOST SECTION B.6: A Start Replacing a Pending One ===

PASS: B.6 two starts before take: start pending = 00000001
PASS: B.6 go_new for each start (the later one's 15 slots counted again) = 00000002
PASS: B.6 the later start's channel, phrase and attenuation = 8fe00000

=== HOST SECTION B.7: Write on the Clk of a Take ===

PASS: B.7 second byte ends on the clk of take: the start stays pending = 00000001
PASS: B.7 its channel, phrase and attenuation = 40640000
PASS: B.7 stop ending on the clk of take_stp: kept (channel 3), the earlier one taken = 00000004

=== HOST SECTION B.8: Write Strobe ===

PASS: B.8 WR low: nothing taken until it rises = 00000000
PASS: B.8 WR rising: the byte on the bus while low (85H), not after = 00000085
PASS: B.8 WR low with CS high: ignored = 00000000
PASS: B.8 CS rising before WR: the byte (1FH) is taken = 00000011
PASS: B.8 RD low during a write: the write is taken (stop of channels 4 and 2) = 0000000a

=== HOST SECTION B.9: Busy Read ===

PASS: B.9 I0-I3 = busy of channels 1-4, I4-I7 = 1111 (mismatches) = 00000000
PASS: B.9 output enable = CS and RD low, whatever WR (mismatches) = 00000000

=== HOST SECTION B.10: Reset ===

PASS: B.10 reset: start, stops and the phrase byte dropped = 00000000
PASS: B.10 after reset a byte with D7 low is a stop = 00000008

=== DECODE SECTION C.1: Every Width Index and Code ===

PASS: C.1 vectors read: 49 x 16 x 9 = 00001b90
PASS: C.1 new value of every index, code and value against the model (mismatches) = 00000000
PASS: C.1 new width index of every index and code against the model (mismatches) = 00000000

=== DECODE SECTION C.2: Top Width Entry and Index Limits ===

PASS: C.2 index 48, code 0: 1552 / 8 = 194 (entry 48 = 1552) = 000000c2
PASS: C.2 index 48, code 4: 1552 + 194 = 000006d2
PASS: C.2 index 48, code 7: 1552 + 776 + 388 + 194 = 00000b5e
PASS: C.2 index 48, code 7: the index stays at 48 = 00000030
PASS: C.2 index 47, code 7 (+8): held at 48 = 00000030
PASS: C.2 index 0, code 3 (-1): held at 0 = 00000000
PASS: C.2 index 0, code 0: 16 / 8 = 2 = 00000002
PASS: C.2 7F0H + 2910: held at +2047 = 000007ff
PASS: C.2 -2032 - 2910: held at -2048 = 00000800

=== DECODE SECTION C.3: Attenuation ===

PASS: C.3 every value at every code: (value x n) / 32 rounded down (mismatches over 65536) = 00000000
PASS: C.3 code 0 passes -2048 unchanged = 00000800
PASS: C.3 code 8 (-24 dB): 2047 x 2 / 32 = 127 = 0000007f
PASS: C.3 code 5: -1 x 6 / 32 rounds down to -1 = 00000fff
PASS: C.3 code 9 (not listed): 0 = 00000000

=== CHIP SECTION D.1: Power-up Outputs and the Sample Period ===

PASS: D.1 reset: DAC 800H (no sound) = 00000800
PASS: D.1 reset: PCM 0 = 00000000
PASS: D.1 reset: no channel busy = 00000000
PASS: D.1 SS high: 4 samples in 528 cens = 00000004
PASS: D.1 SS high: a sample at cen 131 + 132 s, PCM 0, DAC 800H (mismatches) = 00000000
PASS: D.1 idle: no ROM read = 00000000
PASS: D.1 SS low: 4 samples in 660 cens = 00000004
PASS: D.1 SS low: a sample at cen 164 + 165 s (mismatches) = 00000000

=== CHIP SECTION D.2: A Start Slot by Slot ===

PASS: D.2 second byte with every channel idle: slot 18 = 00000012
PASS: D.2 busy rises at cen 59, the take at the end of slot 32 (15 slots after the second byte) = 0000003b
PASS: D.2 busy: channel 1 = 00000001
PASS: D.2 table reads 008H-00DH at cens 3-23, one per slot (mismatches) = 00000000
PASS: D.2 first data read: 00800H, the start address = 00000800
PASS: D.2 first data read at cen 63, the end of slot 0 = 0000003f
PASS: D.2 the next sample reads the same byte (low nibble) = 00000800
PASS: D.2 second data read at cen 195 = 000000c3

=== CHIP SECTION D.3: First Samples and the End ===

PASS: D.3 the take's sample at cen 59: PCM 0 = 00000001
PASS: D.3 the first decoded sample out at cen 191 (48 slots after the second byte) = 000000bf
PASS: D.3 first sample: -10, PCM -40 = 0000ffd8
PASS: D.3 first sample: DAC 7F6H = 000007f6
PASS: D.3 the second sample out at cen 323 = 00000143
PASS: D.3 second sample: -28, PCM -112 = 0000ff90
PASS: D.3 second sample: DAC 7E4H = 000007e4
PASS: D.3 busy falls at cen 337, 3 slots and 2 cens after the last value = 00000151
PASS: D.3 no channel busy = 00000000
PASS: D.3 the last value held at cens 455 and 587 = ff90ff90
PASS: D.3 after the tail: PCM 0 = 00000000
PASS: D.3 after the tail: DAC 800H = 00000800
PASS: D.3 eight ROM reads in all: the stop byte is not read = 00000008

=== CHIP SECTION D.4: Each Channel's Window ===

PASS: D.4 channel 2: busy at cen 59, table reads at cens 3-23, data read at slot 8, first value at cen 191 (mismatches) = 00000000
PASS: D.4 channel 3: busy at cen 59, table reads at cens 3-23, data read at slot 16, first value at cen 191 (mismatches) = 00000000
PASS: D.4 channel 4: busy at cen 59, table reads at cens 3-23, data read at slot 24, first value at cen 191 (mismatches) = 00000000

=== CHIP SECTION D.5: Slow ROM ===

PASS: D.5 the slow ROM holds slot ends = 00000001
PASS: D.5 the slow ROM gives fewer samples in the same cens = 00000001
PASS: D.5 at least 250 samples compared = 00000001
PASS: D.5 every sample of the slow ROM equals the fast ROM's, in order (mismatches) = 00000000
PASS: D.5 the phrases play (non-zero samples) = 00000001

=== CHIP SECTION D.6: Stop ===

PASS: D.6 stop before cen 1000: taken at cen 1115, the end of the sample; busy falls at cen 1129 = 00000469
PASS: D.6 every sample after cen 1115 is 0 (mismatches) = 00000000
PASS: D.6 the sample at cen 1115, made before the stop is taken, plays = 00000001

=== CHIP SECTION D.7: Attenuation ===

PASS: D.7 code 4: first sample -3, PCM -12 = 0000fff4
PASS: D.7 code 4: second sample -7, PCM -28 = 0000ffe4
PASS: D.7 code 4: DAC 7FDH = 000007fd

=== CHIP SECTION D.8: Start Equal to the Stop ===

PASS: D.8 table reads 030H-035H (mismatches) = 00000000
PASS: D.8 no data read = 00000006
PASS: D.8 busy at cen 59, the take = 0000003b
PASS: D.8 not busy at cen 205, 14 cens after the end of the next sample = 000000cd
PASS: D.8 every sample 0 (mismatches) = 00000000

=== CHIP SECTION D.9: A Start While a Channel Plays ===

PASS: D.9 second byte with channel 1 busy: no restart (slot 3) = 00000003
PASS: D.9 busy rises at cen 659, the 15th slot end after the second byte = 00000293
PASS: D.9 busy: channels 1 and 2 = 00000003
PASS: D.9 table reads 008H-00DH at cens 603-623 (mismatches) = 00000000
PASS: D.9 channel 2's first data read (00800H) at cen 755, the end of slot 8 = 00000001
PASS: D.9 channel 2's values: -40 at cen 851, -112 at 983, 1115 and 1247, 0 elsewhere (mismatches) = 00000000
PASS: D.9 channel 2 not busy at cen 1029, 2 cens into slot 11 after its last value = 00000405
PASS: D.9 busy: channel 1 = 00000001

=== CHIP SECTION D.10: Restart ===

PASS: D.10 second byte with channel 1's busy flag up: no restart (slot 1) = 00000001
PASS: D.10 the take at cen 387, the 15th slot end = 00000183
PASS: D.10 busy: channel 2 = 00000002
PASS: D.10 the samples stay at cen 59 + 132 s (mismatches) = 00000000
PASS: D.10 second byte in channel 1's tail, its flag down: slot 18 = 00000012
PASS: D.10 the take at cen 459, the end of slot 32 = 000001cb
PASS: D.10 the samples at cen 59 + 132 s, then 459 + 132 s = 00000001
PASS: D.10 second byte with every channel idle after the tail: slot 18 = 00000012
PASS: D.10 the take at cen 659, the end of slot 32 = 00000293
PASS: D.10 the samples move to cen 659 + 132 s = 00000001
PASS: D.10 the first value (-10, PCM -40) out at cen 791 = 00000001
PASS: D.10 a start replacing a pending one: the take at cen 87, its 15th slot end = 00000057
PASS: D.10 busy: channel 2 alone = 00000002
PASS: D.10 table reads 010H-015H at cens 3-23, then 008H-00DH at cens 31-51 (mismatches) = 00000000

=== CHIP SECTION D.11: Stop with a Start ===

PASS: D.11 before cen 921: the take at cen 979, channel 1 playing: ignored; not busy from 997, silent (mismatches) = 00000000
PASS: D.11 before cen 925: the take with the stop at cen 983: busy to 1261, -10 out at 1115 (mismatches) = 00000000
PASS: D.11 before cen 929: the take at 987, before the busy flag's fall: busy to 1393, -10 out at 1247 (mismatches) = 00000000

=== CHIP SECTION E.1: List 1, One Cen in 1 Clk ===

PASS: E.1 list 1, cen 1 in 1: 32 commands over 279914 cens read = 00000001
PASS: E.1 list 1, cen 1 in 1: 4288 events = 000010c0
PASS: E.1 list 1, cen 1 in 1: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.1 list 1, cen 1 in 1: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.2: List 2, One Cen in 1 Clk ===

PASS: E.2 list 2, cen 1 in 1: 48 commands over 322631 cens read = 00000001
PASS: E.2 list 2, cen 1 in 1: 6061 events = 000017ad
PASS: E.2 list 2, cen 1 in 1: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.2 list 2, cen 1 in 1: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.3: List 3, One Cen in 1 Clk ===

PASS: E.3 list 3, cen 1 in 1: 23 commands over 23910 cens read = 00000001
PASS: E.3 list 3, cen 1 in 1: 481 events = 000001e1
PASS: E.3 list 3, cen 1 in 1: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.3 list 3, cen 1 in 1: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.4: List 4, One Cen in 1 Clk ===

PASS: E.4 list 4, cen 1 in 1: 20 commands over 33210 cens read = 00000001
PASS: E.4 list 4, cen 1 in 1: 857 events = 00000359
PASS: E.4 list 4, cen 1 in 1: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.4 list 4, cen 1 in 1: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.5: List 5, One Cen in 1 Clk ===

PASS: E.5 list 5, cen 1 in 1: 12 commands over 52098 cens read = 00000001
PASS: E.5 list 5, cen 1 in 1: 1141 events = 00000475
PASS: E.5 list 5, cen 1 in 1: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.5 list 5, cen 1 in 1: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.6: List 6, One Cen in 1 Clk ===

PASS: E.6 list 6, cen 1 in 1: 48 commands over 25273 cens read = 00000001
PASS: E.6 list 6, cen 1 in 1: 741 events = 000002e5
PASS: E.6 list 6, cen 1 in 1: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.6 list 6, cen 1 in 1: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.7: List 7, One Cen in 1 Clk ===

PASS: E.7 list 7, cen 1 in 1: 700 commands over 42467 cens read = 00000001
PASS: E.7 list 7, cen 1 in 1: 2651 events = 00000a5b
PASS: E.7 list 7, cen 1 in 1: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.7 list 7, cen 1 in 1: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.8: List 8, One Cen in 1 Clk ===

PASS: E.8 list 8, cen 1 in 1: 15 commands over 17407 cens read = 00000001
PASS: E.8 list 8, cen 1 in 1: 469 events = 000001d5
PASS: E.8 list 8, cen 1 in 1: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.8 list 8, cen 1 in 1: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.9: List 9, One Cen in 1 Clk ===

PASS: E.9 list 9, cen 1 in 1: 284 commands over 233711 cens read = 00000001
PASS: E.9 list 9, cen 1 in 1: 5707 events = 0000164b
PASS: E.9 list 9, cen 1 in 1: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.9 list 9, cen 1 in 1: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.10: List 10, One Cen in 1 Clk ===

PASS: E.10 list 10, cen 1 in 1: 716 commands over 239500 cens read = 00000001
PASS: E.10 list 10, cen 1 in 1: 7172 events = 00001c04
PASS: E.10 list 10, cen 1 in 1: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.10 list 10, cen 1 in 1: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.11: List 1, One Cen in 3 Clk ===

PASS: E.11 list 1, cen 1 in 3: 32 commands over 279914 cens read = 00000001
PASS: E.11 list 1, cen 1 in 3: 4288 events = 000010c0
PASS: E.11 list 1, cen 1 in 3: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.11 list 1, cen 1 in 3: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.12: List 2, One Cen in 3 Clk ===

PASS: E.12 list 2, cen 1 in 3: 48 commands over 322631 cens read = 00000001
PASS: E.12 list 2, cen 1 in 3: 6061 events = 000017ad
PASS: E.12 list 2, cen 1 in 3: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.12 list 2, cen 1 in 3: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.13: List 3, One Cen in 3 Clk ===

PASS: E.13 list 3, cen 1 in 3: 23 commands over 23910 cens read = 00000001
PASS: E.13 list 3, cen 1 in 3: 481 events = 000001e1
PASS: E.13 list 3, cen 1 in 3: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.13 list 3, cen 1 in 3: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.14: List 4, One Cen in 3 Clk ===

PASS: E.14 list 4, cen 1 in 3: 20 commands over 33210 cens read = 00000001
PASS: E.14 list 4, cen 1 in 3: 857 events = 00000359
PASS: E.14 list 4, cen 1 in 3: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.14 list 4, cen 1 in 3: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.15: List 5, One Cen in 3 Clk ===

PASS: E.15 list 5, cen 1 in 3: 12 commands over 52098 cens read = 00000001
PASS: E.15 list 5, cen 1 in 3: 1141 events = 00000475
PASS: E.15 list 5, cen 1 in 3: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.15 list 5, cen 1 in 3: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.16: List 6, One Cen in 3 Clk ===

PASS: E.16 list 6, cen 1 in 3: 48 commands over 25273 cens read = 00000001
PASS: E.16 list 6, cen 1 in 3: 741 events = 000002e5
PASS: E.16 list 6, cen 1 in 3: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.16 list 6, cen 1 in 3: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.17: List 7, One Cen in 3 Clk ===

PASS: E.17 list 7, cen 1 in 3: 700 commands over 42467 cens read = 00000001
PASS: E.17 list 7, cen 1 in 3: 2651 events = 00000a5b
PASS: E.17 list 7, cen 1 in 3: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.17 list 7, cen 1 in 3: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.18: List 8, One Cen in 3 Clk ===

PASS: E.18 list 8, cen 1 in 3: 15 commands over 17407 cens read = 00000001
PASS: E.18 list 8, cen 1 in 3: 469 events = 000001d5
PASS: E.18 list 8, cen 1 in 3: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.18 list 8, cen 1 in 3: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.19: List 9, One Cen in 3 Clk ===

PASS: E.19 list 9, cen 1 in 3: 284 commands over 233711 cens read = 00000001
PASS: E.19 list 9, cen 1 in 3: 5707 events = 0000164b
PASS: E.19 list 9, cen 1 in 3: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.19 list 9, cen 1 in 3: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== CHIP SECTION E.20: List 10, One Cen in 3 Clk ===

PASS: E.20 list 10, cen 1 in 3: 716 commands over 239500 cens read = 00000001
PASS: E.20 list 10, cen 1 in 3: 7172 events = 00001c04
PASS: E.20 list 10, cen 1 in 3: every ROM read, sample and busy change against the model (mismatches) = 00000000
PASS: E.20 list 10, cen 1 in 3: I4-I7 read 1111 on every cen (mismatches) = 00000000

=== PIN SECTION F.1: Power-up Pins ===

PASS: F.1 power-up I_OUT = F0H = 000000f0
PASS: F.1 power-up I_OE low = 00000000
PASS: F.1 power-up A = 0 = 00000000
PASS: F.1 power-up ROM_RD low = 00000000
PASS: F.1 power-up DAC 800H = 00000800
PASS: F.1 power-up PCM 0 = 00000000
PASS: F.1 power-up SAMPLE low = 00000000

=== PIN SECTION F.2: I_OE ===

PASS: F.2 I_OE = CS and RD low, uut and uuts (mismatches) = 00000000

=== PIN SECTION F.3: RESETn While Playing ===

PASS: F.3 four channels busy = 0000000f
PASS: F.3 RESETn low: no channel busy, no read, DAC 800H = f0200000
PASS: F.3 RESETn low: PCM 0 = 00000000
PASS: F.3 after RESETn: silent, no read, no busy (count) = 00000000

=========================================================
  tb_x6295 results: 249 / 249 passed (0 failed)
=========================================================
  ALL TESTS PASSED
```
