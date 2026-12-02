/*
* <-- Coin-Op Collection -->
* https://coinopcollection.org
* https://github.com/Coin-OpCollection/
*
* Author: atrac17 (https://twitter.com/_atrac17)
* Copyright © 2026 Coin-Op Collection
*
* This work is licensed under the Creative Commons Attribution-NonCommercial 4.0 International License.
* To view a copy of this license, visit http://creativecommons.org/licenses/by-nc/4.0/.
*
* You may use, share, and modify this code for non-commercial purposes, provided that proper credit is given.
*/

//============================================================================
//  OKI MSM6295 4-channel mixing ADPCM voice synthesis LSI. Four channels
//  play OKI straight ADPCM phrases from an external ROM of up to 256 KB
//  and mix into a 12-bit D/A converter [p.1-2]. One address counter, one
//  compare and one synthesis circuit serve the four channels' registers
//  in turn [p.2]. The command interface (x6295_host), the slot sequencer
//  (x6295_seq) and the voice engine (x6295_voice, with x6295_decode) are
//  instantiated internally.
//
//  Clocking:
//    CEN is one pulse per XT clock, 1-5 MHz [p.1]; CLK is any faster
//    clock. One sample is 33 slots of n clocks, n = 4 with SS high and 5
//    with SS low [p.15]: 8 and 6.4 kHz at 1.056 MHz, 32 and 25.6 kHz at
//    4.224 MHz [p.7].
//
//  Pins:
//    - CSn, WRn, RDn: CS, WR, RD; a byte is taken when WR rises with CS
//      low [p.8]
//    - I_IN, I_OUT, I_OE: I0-I7; I_OUT is {1111, busy of channels 4-1}
//      at all times and I_OE is high while CS and RD are low; only I0-I3
//      are outputs on the chip [p.7]
//    - SS: sampling frequency select [p.7]
//    - A, D: A0-A17 and D0-D7 of the sample ROM
//    - ROM_RD, ROM_OK: no pins; ROM_RD is high from the read's slot end
//      until ROM_OK, when D is taken, and holds the next slot end until
//      then
//    - RESETn: RESET; low stops every channel and restarts the sample
//
//  Commands:
//    A start is busy 15 x n clocks after its second byte and is heard 48 x
//    n clocks after it when no channel was busy, the sample restarting
//    there [p.15]; a stop is taken at the end of the sample [p.15]. A
//    phrase ends before the byte at its stop address. After a stop or a
//    phrase's last value, the channel's busy flag falls in its window of
//    the next sample, 2 clocks into the window's slot 3.
//
//  Audio Output:
//    PCM is the sum of the four attenuated channel values shifted left 2,
//    two's complement; DAC is the sum held within 12 bits as an
//    offset-binary code, 800H with no sound (DAO at 1/2 VDD [p.14]).
//    SAMPLE is high for one CLK when they change, once per sample.
//
//  Reference: OKI MSM6295 Datasheet, Features [p.1], Block Diagram [p.2],
//             Pin Description [p.7], Function Explanation [p.8-11],
//             Functional Description [p.12-15].
//             OKI Voice Synthesis LSI Data Book (1987), MSM6295 p.36-46.
//============================================================================

`timescale 1ns/1ps

module x6295 (
    // Clock and Reset
    input  wire        CLK,
    input  wire        CEN,
    input  wire        RESETn,

    // Control Interface
    input  wire        CSn,
    input  wire        WRn,
    input  wire        RDn,
    input  wire        SS,
    input  wire  [7:0] I_IN,
    output wire  [7:0] I_OUT,
    output wire        I_OE,

    // ROM Interface
    output wire [17:0] A,
    input  wire  [7:0] D,
    output wire        ROM_RD,
    input  wire        ROM_OK,

    // Audio Output
    output wire [11:0] DAC,
    output wire [15:0] PCM,
    output wire        SAMPLE
);

wire rst = ~RESETn;

//========================================================================
// Command Interface:
// The pending start and stops, taken by the voice engine.
//========================================================================
wire       take;
wire       take_stp;
wire       go_new;
wire [3:0] busy;
wire       go;
wire [3:0] go_mask;
wire [6:0] go_phr;
wire [3:0] go_att;
wire [3:0] stp;

x6295_host u_host (
    // Clock and Reset
    .clk      ( CLK      ),
    .rst      ( rst      ),

    // Control Interface
    .cs_n     ( CSn      ),
    .wr_n     ( WRn      ),
    .rd_n     ( RDn      ),
    .din      ( I_IN     ),
    .dout     ( I_OUT    ),
    .doe      ( I_OE     ),

    // Channel Status
    .busy     ( busy     ),

    // Pending Commands
    .take     ( take     ),
    .take_stp ( take_stp ),
    .go_new   ( go_new   ),
    .go       ( go       ),
    .go_mask  ( go_mask  ),
    .go_phr   ( go_phr   ),
    .go_att   ( go_att   ),
    .stp      ( stp      )
);

//========================================================================
// Slot Sequencer:
// slot is the slot in progress; slot_end marks the cen that ends it.
//========================================================================
wire [5:0] slot;
wire       slot_end;
wire       hold;
wire       restart;

x6295_seq u_seq (
    // Clock and Reset
    .clk      ( CLK      ),
    .cen      ( CEN      ),
    .rst      ( rst      ),

    // Rate Select
    .ss       ( SS       ),

    // ROM Wait
    .hold     ( hold     ),

    // Sample Restart
    .restart  ( restart  ),

    // Slot Position
    .slot     ( slot     ),
    .slot_end ( slot_end )
);

//========================================================================
// Voice Engine:
//========================================================================
x6295_voice u_voice (
    // Clock and Reset
    .clk      ( CLK      ),
    .cen      ( CEN      ),
    .rst      ( rst      ),

    // Slot Position
    .slot     ( slot     ),
    .slot_end ( slot_end ),
    .restart  ( restart  ),

    // Pending Commands
    .go_new   ( go_new   ),
    .go       ( go       ),
    .go_mask  ( go_mask  ),
    .go_phr   ( go_phr   ),
    .go_att   ( go_att   ),
    .stp      ( stp      ),
    .take     ( take     ),
    .take_stp ( take_stp ),
    .busy     ( busy     ),

    // ROM Interface
    .a        ( A        ),
    .rd       ( ROM_RD   ),
    .d        ( D        ),
    .ok       ( ROM_OK   ),
    .hold     ( hold     ),

    // Audio Output
    .dac      ( DAC      ),
    .pcm      ( PCM      ),
    .sample   ( SAMPLE   )
);

endmodule
