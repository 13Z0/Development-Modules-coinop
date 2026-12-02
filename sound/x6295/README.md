# x6295 - OKI MSM6295 Verilog Implementation

<table align="center">
  <tr>
    <td align="center" style="padding: 10px;">
      <img align="center" src="img/coc_banner.png">
    </td>
  </tr>
</table>

## x6295 Overview

The **x6295** is a fully synchronous Verilog implementation of the OKI MSM6295 4-channel mixing ADPCM voice synthesis LSI. It implements the phrase-start, stop and busy-read command interface, the phrase table and ADPCM data of an external sample ROM of up to 256 KB, the OKI ADPCM synthesis of four channels with nine attenuation levels each, and the SS sampling-rate select.

Like the chip, it serves the four channels with one address counter, one compare and one synthesis circuit in turn, 33 slots per sample, and its command timing follows the datasheet and the MSM6295 as measured during validation. This implementation provides a functional equivalent of the MSM6295 silicon for FPGA-based applications.

### Features

<small>

- **Fully Synchronous Design**: All state changes occur on the positive edge of `CLK`. Chip timing counts `CEN`, one pulse per XT clock. Every register has a power-up value. No latches or asynchronous logic.
- **Time-Division Multiplexed Channels**: One datapath takes the four channels in turn, with 33 slots of 4 or 5 XT clocks per sample, a window of 8 slots per channel and one slot to end the sample. The channels' registers are the only per-channel state; there is no arbiter and no multiplier.
- **ADPCM Synthesis**: The OKI method with 49 quantization widths and 4-bit codes; the width index moves with each code within 0-48, and the 12-bit value is held within -2048 to +2047.
- **Attenuation**: Nine levels per channel, 0 to -24 dB, at the datasheet's values of 32, 22, 16, 11, 8, 6, 4, 3 and 2 thirty-seconds of full scale.
- **Command Interface**: Two-byte phrase starts, one-byte stops of any channels, the busy read on I0-I3, bytes taken at the WR rising edge. A start is busy 15 slots after its second byte and heard 48 slots after it on an idle chip, and stops are taken at the end of the sample, as the datasheet specifies [p.15].
- **Sample ROM Port**: 18-bit address with a request and acknowledge, so SDRAM or a slow memory can serve the reads; a late byte holds the slot until it arrives.
- **Two Audio Outputs**: `DAC`, the 12-bit offset-binary D/A code with its 800H rest level, and `PCM`, the full-precision sum of the four channels as 16-bit two's complement, with a `SAMPLE` strobe once per sample.
- **Validated Against the MSM6295**: Command timing measured against the MSM6295 chip, including the busy flag after a start and a stop, phrase lengths at both sampling rates, and a phrase's end before its stop byte. See [Validation Against the MSM6295](#validation-against-the-msm6295).
- **VGM Playback Validation**: A VGM playback testbench (`tb_x6295_vgm`) plays OKIM6295 VGM streams (command `0xB8`, the sample ROM from the VGM's data blocks) and `wav_batch.py` writes 16-bit mono WAV files. See [VGM Playback](#vgm-playback).

</small>

## Table of Contents

| # | Section | Description |
|---|---------|-------------|
| 1 | [System Architecture](#system-architecture) | Block diagram of the command interface, slot sequencer and voice engine |
| 2 | [Module Hierarchy](#module-hierarchy) | Source-file listing with each module's role and approximate line count |
| 3 | [Slot Sequence](#slot-sequence) | The 33 slots of a sample, the channel windows, a start's take, stops and a phrase's end |
| 4 | [Commands](#commands) | Phrase start, stop and busy read on the I0-I7 bus |
| 5 | [Sample ROM](#sample-rom) | Phrase table, ADPCM data, phrase end |
| 6 | [ADPCM Synthesis](#adpcm-synthesis) | Width table, steps, index changes and the accumulator |
| 7 | [Attenuation and Output](#attenuation-and-output) | The nine levels, the sample sum, `PCM` and `DAC` |
| 8 | [Control Interface](#control-interface) | Verilog port-level reference: `x6295` ports |
| 9 | [Design Usage](#design-usage) | Instantiation example, bus timing rules |
| 10 | [Device Usage](#device-usage) | FPGA resource usage, timing and Fmax of a standalone compile on two Cyclone V parts |
| 11 | [Implementation Notes](#implementation-notes) | Where the OKI documents are silent or the implementation departs from them |
| 12 | [Project Structure](#project-structure) | Directory tree of the IP package |
| 13 | [Design Verification](#design-verification) | Testbench section breakdown, run command, ModelSim screenshot, final summary box, the measurements against the MSM6295. Per-test log: [tb_x6295](doc/readme/tb_x6295_log.md). |
| 14 | [VGM Playback](#vgm-playback) | VGM playback testbench and the VGM-to-WAV toolchain |
| 15 | [Design References](#design-references) | OKI documents and the VGM specification |
| 16 | [License](#license) | Creative Commons Attribution-NonCommercial 4.0 International |
| 17 | [Support](#support) | Back ongoing Coin-Op Collection FPGA core development on Patreon |

## System Architecture

```
┌─────────────────────────────────────────────────────────────────────────────────────┐
│                                        x6295                                        │
│                                                                                     │
│  ┌──────────────────────┐   pending start / stops    ┌────────────────────────────┐ │
│  │  x6295_host          │──────────────────────────> │  x6295_voice               │ │
│  │                      │<────────────────────────── │                            │ │
│  │ CS WR: phrase byte,  │   take (15th slot end      │ 4-channel registers        │ │
│  │ channels + atten,    │   after go_new), take_stp, │ address counter, compare   │ │
│  │ stop                 │   busy                     │ ROM read per slot ─────────┼─┼─> A, ROM_RD
│  │ CS RD: busy on I0-I3 │──> I_OUT, I_OE             │ <──────────────────────────┼─┼── D, ROM_OK
│  └──────────────────────┘                            │                            │ │
│                                                      │  ┌──────────────────────┐  │ │
│  ┌──────────────────────┐   slot, slot_end           │  │  x6295_decode        │  │ │
│  │  x6295_seq           │──────────────────────────> │  │ step, index, value,  │  │ │
│  │ 33 slots of n CEN:   │<────────────────────────── │  │ attenuation n / 32   │  │ │
│  │ n = 4 (SS H), 5 (L)  │   hold, restart            │  └──────────────────────┘  │ │
│  └──────────────────────┘                            │ sample sum (14 bits) ──────┼─┼─> PCM, DAC
│                                                      └────────────────────────────┘ │
│  SAMPLE: one CLK at the end of slot 32, once per sample ────────────────────────────┼─> SAMPLE
└─────────────────────────────────────────────────────────────────────────────────────┘
```

## Module Hierarchy

| Module | Description | Lines |
|--------|-------------|-------|
| `x6295.v` | Top level: instances and the pins | ~202 |
| `x6295_host.v` | Command interface: the write strobe, phrase start and stop decode, the pending start until its take and the stops until the end of the sample, the busy read | ~135 |
| `x6295_seq.v` | Slot sequencer: 33 slots of 4 or 5 `CEN`, the ROM hold, the restart | ~86 |
| `x6295_voice.v` | Voice engine: the four channels' registers, the take and the table fetch, the address counter and compare, ROM reads, the synthesis steps, a phrase's end and tail, the busy flags, the sample sum and the outputs | ~385 |
| `x6295_decode.v` | Synthesis arithmetic: width table, step, width index, accumulator, attenuation | ~206 |

## Slot Sequence

One sample is 33 slots of n XT clocks, with n = 4 when SS is high and 5 when SS is low [p.15], 132 or 165 clocks.

| SS | Clocks per Sample | 1.056 MHz | 4.224 MHz |
|----|-------------------|-----------|-----------|
| H | 132 (33 x 4) | 8 kHz | 32 kHz |
| L | 165 (33 x 5) | 6.4 kHz | 25.6 kHz |

A slot ends on the `CEN` it takes with n - 1 `CEN`s before it, n from SS at that `CEN`, so SS may change inside a slot. Slots 0-7 are channel 1's window, 8-15 channel 2's, 16-23 channel 3's and 24-31 channel 4's; slot 32 ends the sample. At the end of slot k of a playing channel's window:

| k | Playing |
|---|---------|
| 0 | A channel waiting from its take starts playing; read the data byte at the address counter |
| 1 | Take the nibble, the high one first |
| 2 | The step and the next width index |
| 3 | The new value and index |
| 4 | The attenuated value |
| 5 | Add it to the sample's sum |
| 6 | After a low nibble, step the counter, or end the phrase when the next byte is the one at the stop address; switch the nibble |

Slot 32 puts the sum on `PCM` and `DAC`, pulses `SAMPLE` and takes the stops. A ROM read issued at a slot end must return its byte before the next slot end; while it is outstanding the slot does not end.

### Start

The six address bytes of a start's table entry are read in the 15 slots after its second byte, at slot ends without a channel's data read; the 15th slot end is the take. Each channel the start names that is neither playing nor waiting is busy from the take, 15n clocks after the second byte [p.15], and waits for its window, where it plays from the start address, value and index 0; its first value is out at the end of that sample, within 2 samples + 15n clocks of the second byte [p.15].

A start written while no channel is busy restarts the sample. The slot in progress becomes slot 18, so the take ends slot 32 and the first value is out one sample later, 48n clocks after the second byte [p.15]. The clock count runs on, so the restart moves the slots, not their edges.

### Stops and a Phrase's End

The end of the sample takes the stops, and the named channels are idle from the next sample [p.15]. A phrase ends before the byte at its stop address. Its last value is out at the end of that sample and held for two more samples, then the channel is idle, and the stop byte's nibbles are not played. A channel holding its last value adds it to the sum at k = 4 and 5.

After a stop or a phrase's last value, the channel's busy flag falls in its window of the next sample, 2 clocks into slot 3 of the window, which for channel 1 is 3 slots and 2 clocks after the end of the sample.

## Commands

Bytes are taken at the WR rising edge while CS is low [p.8], [p.12].

| Command | Byte | Fields |
|---------|------|--------|
| Phrase start, first | `1ppppppp` | D6-D0: phrase 1-127 [p.8] |
| Phrase start, second | `cccc aaaa` | Channels 4-1 in D7-D4, attenuation in D3-D0 [p.9] |
| Stop | `0cccc xxx` | D6-D3: channels 4-1 to stop; D2-D0 ignored [p.10] |
| Busy read | CS and RD low | I0-I3: channels 1-4 playing (high); I4-I7 read 1 [p.7], [p.14] |

- After a first byte, the next byte is the second whatever its D7. A second byte with no channel bit starts nothing.
- A start waits in the interface until its take, the 15th slot end after its second byte; a later start before the take replaces it and counts its 15 slots again. At the take the start goes to each channel it names that is neither playing nor waiting; a channel still playing keeps playing.
- Stops accumulate in the interface and are taken at the end of the sample.
- The datasheet asks for 75 XT clocks between phrase commands [p.12], the 15 slots of a take at SS low, so two starts never share a take.

## Sample ROM

Phrase n's address data is the 8 bytes at n x 8 [p.8], [p.10]:

| Byte | Contents |
|------|----------|
| 0 | `000000`, A17, A16 of the start address (bits 7-2 ignored) |
| 1 | Start address A15-A8 |
| 2 | Start address A7-A0 |
| 3 | `000000`, A17, A16 of the stop address (bits 7-2 ignored) |
| 4 | Stop address A15-A8 |
| 5 | Stop address A7-A0 |
| 6, 7 | Empty |

Each data byte holds two 4-bit codes, the high nibble (D7-D4) first, each {sign, magnitude} [p.11]. The phrase ends before the byte at the stop address, whose nibbles are not played, and a start equal to its stop plays nothing; the address counter is 18 bits, so a stop address below the start wraps through 3FFFFH. With 127 phrases the table fills 00008H-003FFH [p.11].

## ADPCM Synthesis

Each code adds qn = (-1)^B3 (4 dn B2 + 2 dn B1 + dn B0 + dn / 2) to the 12-bit value (Data Book 1987 p.6), and the width index moves for the next code (Data Book 1987 p.5-6). dn is a quarter of the width-table entry; each term is the entry shifted right with the remainder dropped. The data format is that of the MSM5218 and MSM6258 analyzers (Data Book 1987 p.41; the MSM6258 stores the nibbles the other way round, Data Book 1994 p.462).

### Width Table

49 entries, floor(16 x 1.1^n):

<table>
<tr><td>

| Index | Width |
|-------|-------|
| 0 | 16 |
| 1 | 17 |
| 2 | 19 |
| 3 | 21 |
| 4 | 23 |
| 5 | 25 |
| 6 | 28 |
| 7 | 31 |
| 8 | 34 |
| 9 | 37 |

</td><td>

| Index | Width |
|-------|-------|
| 10 | 41 |
| 11 | 45 |
| 12 | 50 |
| 13 | 55 |
| 14 | 60 |
| 15 | 66 |
| 16 | 73 |
| 17 | 80 |
| 18 | 88 |
| 19 | 97 |

</td><td>

| Index | Width |
|-------|-------|
| 20 | 107 |
| 21 | 118 |
| 22 | 130 |
| 23 | 143 |
| 24 | 157 |
| 25 | 173 |
| 26 | 190 |
| 27 | 209 |
| 28 | 230 |
| 29 | 253 |

</td><td>

| Index | Width |
|-------|-------|
| 30 | 279 |
| 31 | 307 |
| 32 | 337 |
| 33 | 371 |
| 34 | 408 |
| 35 | 449 |
| 36 | 494 |
| 37 | 544 |
| 38 | 598 |
| 39 | 658 |

</td><td>

| Index | Width |
|-------|-------|
| 40 | 724 |
| 41 | 796 |
| 42 | 876 |
| 43 | 963 |
| 44 | 1060 |
| 45 | 1166 |
| 46 | 1282 |
| 47 | 1411 |
| 48 | 1552 |
| &nbsp; | &nbsp; |

</td></tr>
</table>

Entry 48 is reached whenever a loud, fast-changing signal keeps the width growing; a table that holds only 48 entries decodes those passages with the wrong step from then on. The testbench checks entry 48 directly and through every code at every index.

### Steps and Index Changes

| Magnitude (B2-B0) | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
|-------------------|---|---|---|---|---|---|---|---|
| Step (w = width entry) | w/8 | w/8 + w/4 | w/8 + w/2 | w/8 + w/4 + w/2 | w/8 + w | w/8 + w/4 + w | w/8 + w/2 + w | w/8 + w/4 + w/2 + w |
| Index change | -1 | -1 | -1 | -1 | +2 | +4 | +6 | +8 |

B3 = 1 subtracts the step. The value is held within -2048 to +2047 and the index within 0-48. A phrase starts from value 0 and index 0.

## Attenuation and Output

The second byte's D3-D0 attenuate the channel [p.9]:

| Code | Datasheet | x6295 | 20 log (n / 32) |
|------|-----------|-------|-----------------|
| 0 | 0 dB | 32 / 32 | 0.00 dB |
| 1 | -3.2 dB | 22 / 32 | -3.25 dB |
| 2 | -6.0 dB | 16 / 32 | -6.02 dB |
| 3 | -9.2 dB | 11 / 32 | -9.28 dB |
| 4 | -12.0 dB | 8 / 32 | -12.04 dB |
| 5 | -14.5 dB | 6 / 32 | -14.54 dB |
| 6 | -18.0 dB | 4 / 32 | -18.06 dB |
| 7 | -20.5 dB | 3 / 32 | -20.56 dB |
| 8 | -24.0 dB | 2 / 32 | -24.08 dB |
| 9-15 | Not listed | 0 | - |

The attenuated value is the value times n / 32, rounded down. The four channels' attenuated values (a channel not playing gives 0) are summed in 14 bits each sample:

| Sum | `DAC` (Offset Binary) | `PCM` |
|-----|-----------------------|-------|
| -8192 (four channels at -2048) | 000H (held at -2048) | 8000H |
| -2048 | 000H | E000H |
| 0 | 800H (rest) | 0000H |
| +2047 | FFFH | 1FFCH |
| +8188 (four channels at +2047) | FFFH (held at +2047) | 7FF0H |

`PCM` is the sum shifted left 2, every bit kept. `DAC` is the sum held within 12 bits with the sign inverted, the code of the 12-bit D/A converter behind DAO [p.1], which rests at 1/2 VDD with no sound [p.14].

## Control Interface

### Chip Ports (x6295)

```verilog
// Clock and Reset
input  wire        CLK,
input  wire        CEN,    // one pulse per XT clock (1-5 MHz)
input  wire        RESETn, // RESET pin (active low): every channel stopped, the sample restarted

// Control Interface
input  wire        CSn,    // CS pin
input  wire        WRn,    // WR pin: the byte on I_IN is taken when WR (or CS) rises
input  wire        RDn,    // RD pin
input  wire        SS,     // SS pin: 1 = 132 clocks per sample, 0 = 165
input  wire  [7:0] I_IN,   // I0-I7 in
output wire  [7:0] I_OUT,  // {1111, busy of channels 4-1}, valid at all times
output wire        I_OE,   // high while CS and RD are low

// ROM Interface
output wire [17:0] A,      // A0-A17
input  wire  [7:0] D,      // D0-D7
output wire        ROM_RD, // high from the read's slot end until ROM_OK
input  wire        ROM_OK, // D is valid for A

// Audio Output
output wire [11:0] DAC,    // 12-bit offset-binary D/A code, 800H at rest
output wire [15:0] PCM,    // sum of the four channels shifted left 2, two's complement
output wire        SAMPLE  // one CLK with each new DAC and PCM, once per sample
```

The chip has no ROM strobe; `ROM_RD` and `ROM_OK` are the two ports this implementation adds so memory with a latency can serve the reads. The DAO pin is analog; `DAC` is the code of its D/A converter.

## Design Usage

The x6295 has no parameters.

### Instantiation Example

```verilog
x6295 u_msm6295 (
    // Clock and Reset
    .CLK    ( clk_sys    ),
    .CEN    ( oki_cen    ),
    .RESETn ( ~reset     ),

    // Control Interface
    .CSn    ( ~oki_cs    ),
    .WRn    ( ~cpu_wr    ),
    .RDn    ( ~cpu_rd    ),
    .SS     ( oki_ss     ),
    .I_IN   ( cpu_dout   ),
    .I_OUT  ( oki_dout   ),
    .I_OE   (            ),

    // ROM Interface
    .A      ( oki_rom_a  ),
    .D      ( oki_rom_d  ),
    .ROM_RD ( oki_rom_cs ),
    .ROM_OK ( oki_rom_ok ),

    // Audio Output
    .DAC    (            ),
    .PCM    ( oki_pcm    ),
    .SAMPLE ( oki_sample )
);
```

### Bus Timing Rules

- `CEN` is high for one `CLK` per XT clock of the chip (1-5 MHz [p.1]) and the slot sequencer counts it; `CLK` is any clock at least as fast. `CEN` on every `CLK` is allowed.
- `RESETn` is synchronous and active low. While it is low every channel is idle, the sample restarts at slot 0 and the outputs return to `DAC` 800H, `PCM` 0.
- Writes: the bus is sampled on every `CLK` with CS and WR low, and the byte is taken on the `CLK` after either rises; the last sample before the rise is the byte. A start acts at its take, 15 slots after its second byte, and stops at the end of the sample (see [Commands](#commands)); keep phrase commands 75 XT clocks apart as the datasheet asks [p.12].
- Busy read: `I_OUT` always shows the channels' busy state with I4-I7 high; `I_OE` marks a read cycle for a shared bus.
- ROM: `ROM_RD` rises with a new `A` at a slot end; `D` is taken on the `CLK` where `ROM_RD` and `ROM_OK` are both high, and `ROM_RD` falls on the next `CLK`. `ROM_OK` must answer for the `A` on the bus. The slot can end only after its byte is taken, so answer within n - 1 `CEN` to keep the chip's timing (about 280 `CLK` at 96 MHz with a 1 MHz `CEN`); a later answer stretches that sample.
- Audio: `DAC` and `PCM` change once per sample, at the end of slot 32, with `SAMPLE`. Boards follow DAO with a low-pass filter [p.16], which the integrating design supplies.

## Device Usage

A standalone compile of `x6295` in Quartus 22.1std, its ports as virtual pins, with a 96 MHz clock. The IP needs no SDC, as every path meets timing in one clock.

### Cyclone V 5CSEBA6U23I7

| Module | ALMs | ALUTs | Registers | Block Memory Bits | M10K | DSP |
|--------|------|-------|-----------|-------------------|------|-----|
| `x6295` | 462.5 (1.1%) | 656 | 456 | 0 | 0 | 0 |
| `x6295_voice` | 436.1 | 615 | 410 | 0 | 0 | 0 |
| `x6295_decode` (in `x6295_voice`) | 76.3 | 145 | 0 | 0 | 0 | 0 |
| `x6295_host` | 13.6 | 21 | 37 | 0 | 0 | 0 |
| `x6295_seq` | 12.9 | 20 | 9 | 0 | 0 | 0 |

Fmax 105.92 MHz. At 96 MHz, setup slack +0.975 ns and hold slack +0.123 ns.

### Cyclone V 5CEBA4F23C8

| Module | ALMs | ALUTs | Registers | Block Memory Bits | M10K | DSP |
|--------|------|-------|-----------|-------------------|------|-----|
| `x6295` | 462.5 (2.5%) | 656 | 456 | 0 | 0 | 0 |
| `x6295_voice` | 437.5 | 615 | 410 | 0 | 0 | 0 |
| `x6295_decode` (in `x6295_voice`) | 77.3 | 145 | 0 | 0 | 0 | 0 |
| `x6295_host` | 13.5 | 21 | 37 | 0 | 0 | 0 |
| `x6295_seq` | 11.5 | 20 | 9 | 0 | 0 | 0 |

Fmax 100.38 MHz. At 96 MHz, setup slack +0.454 ns and hold slack +0.124 ns.

## Implementation Notes

The datasheet and the data books give the pins, the commands, the ROM format, the attenuation levels, the sample length in clocks and the ADPCM method, but not the order of the work inside a sample, the width table, the overflow or the way four channels share the D/A converter. The table below lists the behavior the OKI documentation does not specify and the points where this implementation differs from it:

| Item | x6295 | OKI Documents |
|------|-------|---------------|
| Slot order | 8-slot windows per channel in order, the sample at slot 32 | 33 x n clocks per sample [p.15]; one address counter, compare and synthesis circuit for the four channels [p.2]; the order is not stated |
| Start, busy and stop timing | Busy 15n clocks after the second byte; the first value 48n clocks after it on an idle chip, within 2 samples + 15n with a channel playing; a stop at the end of the sample; the busy flag's fall in the channel's window of the next sample | BUSY 15n clocks after the second byte, sound 48n clocks after it for one channel, within 2 samples + 15n for several; a stop at the next sample [p.15] |
| Attenuation | n / 32 with n = 32, 22, 16, 11, 8, 6, 4, 3, 2 | The levels in dB, -3.2 to -24.0 [p.9] |
| Codes 9-15 | Silent | Not listed [p.9] |
| Width table, index changes | floor(16 x 1.1^n) and -1 -1 -1 -1 +2 +4 +6 +8, the established OKI ADPCM values | The method, without the values (Data Book 1987 p.5-6) |
| Overflow | The value is held within -2048 to +2047 | Not stated for the MSM6295 |
| Four channels and the D/A | The exact sum on `PCM`; `DAC` held within 12 bits | A 12-bit D/A converter [p.1]; how the channels share it is not stated |
| Phrase 0 | Played from table entry 0 | "Not valid" [p.8] |
| Several channel bits | Each named channel starts | "Not possible" [p.9] |
| Start to a playing channel | Ignored | Not stated; a start must follow a stop by more than one sample [p.15] |
| Phrase end | Before the byte at the stop address; the last value held two more samples | Speech data from the start address to the stop address, the final data at the stop address [p.10], [p.11] |
| Stopped channel | Gives 0 to the sum | DAO at 1/2 VDD with no sound [p.12], [p.14] |
| Write edge | WR rising | "written when WR goes low" [p.7]; latched at WR rising [p.8], [p.12], [p.14] and timed to it [p.6] |
| Busy read | I4-I7 read 1 | I0-I3 are the outputs [p.7] |
| ROM port | `ROM_RD` / `ROM_OK` | No strobe; data valid 5 tcyc + 90 ns after the address [p.5] |

- **Overflow**: no OKI document states the MSM6295's behavior; this implementation clamps, which keeps loud passages from flipping polarity.
- **Slot order**: the order of the channel windows inside a sample is this implementation's. Each channel's values and the sample's sum are the same in any order, so every phrase sounds the same; the order shows at the pins only through the start, busy and stop timing, which matches the MSM6295 (see [Validation Against the MSM6295](#validation-against-the-msm6295)).
- **Phrase end**: the MSM6295 does not play the byte at the stop address; a phrase's busy time measured on the chip counts its nibbles without that byte's, and its sound ends before them.

## Project Structure

```
x6295/
├── doc/
│   ├── 00_OKI_MSM6295_Datasheet.pdf
│   ├── 01_OKI_Voice_Synthesis_ICs_Data_Book_1994.pdf
│   ├── 02_OKI_Voice_Synthesis_LSI_Data_Book_Aug1987.pdf
│   └── readme/
│       └── tb_x6295_log.md       # Full regression log
├── hdl/
│   ├── x6295.v                   # Top level
│   ├── x6295_host.v              # Command interface
│   ├── x6295_seq.v               # Slot sequencer
│   ├── x6295_voice.v             # Voice engine
│   └── x6295_decode.v            # Synthesis arithmetic
├── img/
│   ├── 20261130_x6295.png
│   ├── 20261130_x6295_vgm.png
│   └── coc_banner.png
├── sim/
│   ├── tb_x6295.v                # Comprehensive testbench
│   ├── tb_x6295_vgm.v            # VGM playback testbench
│   ├── scripts/
│   │   ├── vgm_scan.py           # VGM/VGZ OKIM6295 content report
│   │   ├── vgm2hex.py            # VGM/VGZ to hex playlist and sample ROMs
│   │   ├── wav_batch.py          # Sample streams to WAV
│   │   ├── x6295_ref.py          # Slot-exact reference model of the chip
│   │   └── x6295_vectors.py      # Testbench vectors (Sections C and E) and the test ROM
│   └── output/
│       ├── ref/                  # Test ROM, decoder vectors, command lists and expected logs
│       ├── vgm/                  # User-supplied VGM/VGZ files
│       ├── vgm_hex/              # Generated playlist, sample ROMs and tracklist
│       └── wav/                  # Generated sample streams and WAV files
├── x6295.qip                     # Quartus project include file
└── README.md
```

## Design Verification

The testbench (`tb_x6295.v`) provides comprehensive verification - 249 self-checking assertions across 55 sections covering the slot sequencer, the command interface and the synthesis arithmetic on their own, and the full chip directed and against the model. Five units run on one clock. The sequencer, the command interface and the arithmetic are driven directly, and two chips share pins, one with a ROM that answers on the next `CLK` and one with a ROM that answers 12 `CLK` late. Expected values come from the vectors in `sim/output/ref/`, written by `x6295_vectors.py` from `x6295_ref.py`, a slot-exact Python model of the behavior this README describes.

<small>

- **SEQ Section A**: Power-up values, the slot ends and the slot count over three samples with SS high and with SS low, a `CLK` without `CEN`, SS changed after every count of a slot in both directions, the ROM hold, reset on a `CEN`, the restart with and without `CEN` (31 tests)
- **HOST Section B**: Power-up values, a start and its take, every channel mask of the second byte, every stop mask, stops accumulating and kept over a take, a second byte with D7 high, a start replacing a pending one, a write on the `CLK` of a take and of the sample's end, the write strobe (the bus while low, CS rising first, CS high, RD low), the busy read and its enable, reset (36 tests)
- **DECODE Section C**: Every width index and code at nine values from rail to rail against the model's 7,056 vectors, width entry 48 and the index limits, the attenuation of every 12-bit value at every code against (value x n) / 32 (17 tests)
- **CHIP Section D**: Power-up outputs and the sample period with SS high and low, a start from idle slot by slot (the restart, the six table reads, the take at the end of slot 32, the first data reads), its first samples, its end and the held last value, each channel's window, the slow ROM giving the fast ROM's samples, a stop at the end of the sample, attenuation, a start equal to its stop, a start while a channel plays, the restart against a held last value and a pending start, a stop with a start (73 tests)
- **CHIP Section E**: The full chip on ten command lists against the model's log of every ROM read, sample and busy change by `CEN`, covering one channel over all 16 attenuation codes, four channels with SS low, stops, the second byte, phrase ends with the address wrap and width index 48, SS changes inside slots, random writes, reset while playing, a long run, and starts at every `CEN` of a sample with channels playing and 300 to 519 `CEN`s apart on an idle chip; each with `CEN` on every `CLK` and one `CEN` in 3 `CLK` (80 tests)
- **PIN Section F**: Power-up pins, `I_OE` over CS, RD and WR, `I_OUT`'s upper nibble, `RESETn` while four channels play (12 tests)

</small>

From the IP root (the vectors in `sim/output/ref/` are made by `python sim/scripts/x6295_vectors.py`):

```
vlib work
vlog hdl/*.v sim/tb_x6295.v
vsim -c tb_x6295 -do "run -all"
```

<table align="center">
  <tr>
    <td align="center" style="padding: 10px;">
      <img align="center" src="img/20261130_x6295.png">
    </td>
  </tr>
</table>

```
=========================================================
  tb_x6295 results: 249 / 249 passed (0 failed)
=========================================================
  ALL TESTS PASSED
```

The per-test output is in [tb_x6295](doc/readme/tb_x6295_log.md).

### Validation Against the MSM6295

The timing the time-division multiplexed design shows at its pins was compared against an OKI MSM6295 on a Capcom CPS1 board, clocked at 1 MHz. The same test software ran on both and timed each chip from its busy flag, measuring a phrase's busy duration in software loops and the first status read after a start or a stop at steps across a sample period. Oscilloscope measurements taken on the board agree with the results below.

| Measurement | MSM6295 | x6295 |
|-------------|---------|-------|
| Phrase busy time, SS high / low (loops) | 17,674 / 22,092 | 17,674 / 22,093 |
| Long phrase busy time, SS high / low (loops) | 107,751 / 134,689 | 107,750 / 134,687 |
| Phrase busy time at the power-up rate, SS high, SS low (loops) | 17,674 / 17,674 / 22,093 | 17,674 / 17,674 / 22,092 |
| A start to its busy flag, a stop to its clear (loops) | 5 / 4 | 5 / 4 |
| A start's busy flag, SS high / low (41 and 51 steps) | 10 reads at every step / 12-13 reads | The MSM6295's at 41 of 41 / 49 of 51 steps |
| A stop's busy clear, SS high / low (41 and 51 steps) | Once per sample, at one point | The MSM6295's at 29 of 41 / 36 of 51 steps, +0.04 / +0.01 slot on average |
| The byte at the stop address | Not played | Not played |

Every busy time is within two loops of the chip's (under 0.002%), and the start's busy flag lands on the chip's read at 90 of 92 steps. With the testbench above and the VGM playback below, this validates the time-division multiplexing. The four channels share one datapath in their windows, each channel's values and the sample's sum are the same whatever its window, and the start, busy and stop timing the slots produce at the pins matches the MSM6295.

## VGM Playback

A VGM playback testbench is included for validating the chip against real game audio. The OKIM6295 is a standard VGM chip. Command `0xB8` carries a port and a byte, the clock and the SS pin are in the header at `0x98`, and the sample ROM travels in data blocks of type `0x8B`, so arcade rips with other chips play directly and their commands are skipped. The testbench replays the writes through the x6295 at the VGM's clock and captures the `PCM` output as WAV files.

| Port | Use |
|------|-----|
| `0x00` | Command byte, written on the bus |
| `0x08`-`0x0B` | Clock, least significant byte first, applied at `0x0B` |
| `0x0C` | SS pin (data bit 0) |
| `0x0F` | ROM bank: the ROM offset is the bank x 40000H |
| `0x0E`, `0x10`-`0x13` | NMK112 banking: reported by `vgm_scan.py` and `vgm2hex.py`, not applied |

Writes of the second chip (port bit 7) are dropped. A VGM puts the writes of one 44.1 kHz period together; the testbench keeps each write 75 XT clocks after the one before it, as the datasheet asks [p.12], and the following sample periods run that many fewer clocks, so the output stays on the VGM's time. Each track starts from a reset with its own sample ROM, and ends with the output faded to 0 over 256 samples, a stop of every channel and 256 more samples.

<table align="center">
  <tr>
    <td align="center" style="padding: 10px;">
      <img align="center" src="img/20261130_x6295_vgm.png">
    </td>
  </tr>
</table>

### Usage

1. Place VGZ/VGM files in `sim/output/vgm/`
2. Report their OKIM6295 content and generate the playlist and sample ROMs:
```
python sim/scripts/vgm_scan.py
python sim/scripts/vgm2hex.py
```
3. Run the simulation:
```
vlib work
vlog hdl/*.v sim/tb_x6295_vgm.v
vsim -c tb_x6295_vgm -do "run -all; quit -f"
```
4. Convert to WAV:
```
python sim/scripts/wav_batch.py
```

WAV files are written to `sim/output/wav/` with names derived from the source VGM filenames. `vgm2hex.py --seconds S` ends every track after S seconds and `--loops N` plays a looped file's loop N times. `x6295_ref.py --playlist sim/output/vgm_hex/playlist.hex --check sim/output/wav` renders the same playlist through the model and compares it with the testbench sample for sample.

### Pipeline

| Step | Input | Output |
|------|-------|--------|
| `vgm2hex.py` | VGZ/VGM files | `playlist.hex` + `rom_NN.hex` + `tracklist.txt` |
| `tb_x6295_vgm.v` | `playlist.hex` + `rom_NN.hex` | `track_NN.raw` (16-bit samples at 44100 Hz) |
| `wav_batch.py` | `track_NN.raw` + `tracklist.txt` | 16-bit mono WAV files |

## Design References

- [OKI MSM6295 4-Channel Mixing ADPCM Voice Synthesis LSI Datasheet](doc/00_OKI_MSM6295_Datasheet.pdf)<br>
  <small><i>(Features, p. 1; Block Diagram, p. 2; Electrical and AC Characteristics, pp. 4-5; Timing Chart, p. 6; Pin Description, p. 7; Phrase Selection, Channel and Reduction Specification, Channel Suspension and Data ROM, pp. 8-11; Phrase Selection Input, Attenuation, Suspension, Busy Status, Start and Stop, pp. 12-15; Application Circuit, p. 16)</i></small>
- [OKI Voice Synthesis ICs Data Book, 1994](doc/01_OKI_Voice_Synthesis_ICs_Data_Book_1994.pdf)<br>
  <small><i>(Printed page numbers. MSM6295, pp. 59-74, the same sheet; MSM6258 data order, p. 462)</i></small>
- [OKI Voice Synthesis LSI Data Book, First Edition, August 1987](doc/02_OKI_Voice_Synthesis_LSI_Data_Book_Aug1987.pdf)<br>
  <small><i>(Printed page numbers. Basic ADPCM Method, pp. 3-6; MSM6295, pp. 36-46)</i></small>
- [VGM File Format Specification 1.71](https://vgmrips.net/wiki/VGM_Specification)<br>
  <small><i>(Header offset 0x98, command 0xB8, data block type 0x8B)</i></small>

## License

This work is licensed under the [Creative Commons Attribution-NonCommercial 4.0 International License](../../LICENSE) (CC BY-NC 4.0). You may use, share, and modify this code for non-commercial purposes, provided that proper credit is given.

## Support

Please consider supporting this and future projects by joining the [**Coin-Op Collection Patreon**](https://www.patreon.com/atrac17).

---
