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
//  Slot sequencer for the OKI MSM6295 ADPCM voice synthesis LSI. It
//  divides each sample into its 33 slots of n clocks: n = 4 with SS high
//  and 5 with SS low, 132 or 165 clocks per sample [p.15].
//
//  Slots:
//    slot is the slot in progress, 0-32. slot_end is high on the cen that
//    ends it: the cen taken when the slot has had n - 1 cens before it,
//    with n from SS at that cen, so SS may change inside a slot. hold
//    (a ROM read still outstanding) keeps the slot from ending until it
//    drops.
//
//  Restart:
//    A start written while no channel is busy restarts the sample:
//    restart makes the slot in progress slot 18, so the 15th slot_end
//    from it ends slot 32. The started channel is busy from that slot_end
//    (15 x n clocks after the second byte [p.15]) and its first value is
//    output one sample later (48 x n clocks [p.15]). The n-clock count
//    runs on, so the restart moves the slots, not their edges.
//============================================================================

`timescale 1ns/1ps

module x6295_seq (
    // Clock and Reset
    input  wire       clk,
    input  wire       cen,
    input  wire       rst,

    // Rate Select
    input  wire       ss,

    // ROM Wait
    input  wire       hold,

    // Sample Restart
    input  wire       restart,

    // Slot Position
    output reg  [5:0] slot = 6'd0,
    output wire       slot_end
);

//========================================================================
// Slot Count:
// sub counts the cens taken in the slot; last marks the cen that ends it.
//========================================================================
reg [2:0] sub = 3'd0;

wire last = (sub >= (ss ? 3'd3 : 3'd4));

assign slot_end = cen & last & ~hold;

always @(posedge clk) begin
    if(rst) begin
        sub <= 3'd0;
        slot <= 6'd0;
    end else begin
        if(cen) begin
            if(!last) begin
                sub <= sub + 3'd1;
            end else if(!hold) begin
                sub <= 3'd0;
                slot <= (slot == 6'd32) ? 6'd0 : slot + 6'd1;
            end
        end
        if(restart)
            slot <= 6'd18;
    end
end

endmodule
