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
//  Command interface of the OKI MSM6295 ADPCM voice synthesis LSI: the
//  I0-I7 bus, the phrase start and stop commands and the busy read
//  [p.7-10], [p.12-14].
//
//  Writes:
//    A byte is taken when WR (or CS) rises with both low [p.8], [p.12];
//    the bus is sampled on every clk while they are low. A start is two
//    bytes: the first, D7 = 1, holds the phrase in D6-D0 [p.8]; the next
//    byte is always the second, its D7-D4 naming channels 4-1 and D3-D0
//    the attenuation [p.9]. A second byte with no channel bit starts
//    nothing. A byte with D7 = 0 outside a start stops the channels named
//    in D6-D3 [p.10].
//
//  Pending Commands:
//    go holds one start (channels, phrase, attenuation) from its second
//    byte, marked by go_new, until take, the 15th slot end after it, when
//    the voice engine starts the named channels [p.15]. stp holds the
//    channels to stop until take_stp, the end of the sample [p.15]. A
//    later start replaces an earlier one still pending and counts its 15
//    slots again; stops accumulate. A write on the clk of a take is kept.
//
//  Busy Read:
//    dout is {1111, busy of channels 4-1} at all times; doe is high while
//    CS and RD are low. Only I0-I3 are outputs on the chip [p.7].
//============================================================================

`timescale 1ns/1ps

module x6295_host (
    // Clock and Reset
    input  wire       clk,
    input  wire       rst,

    // Control Interface
    input  wire       cs_n,
    input  wire       wr_n,
    input  wire       rd_n,
    input  wire [7:0] din,
    output wire [7:0] dout,
    output wire       doe,

    // Channel Status
    input  wire [3:0] busy,

    // Pending Commands
    input  wire       take,
    input  wire       take_stp,
    output wire       go_new,
    output reg        go = 1'b0,
    output reg  [3:0] go_mask = 4'h0,
    output reg  [6:0] go_phr = 7'h00,
    output reg  [3:0] go_att = 4'h0,
    output reg  [3:0] stp = 4'h0
);

//========================================================================
// Write Strobe:
// wr_q is the strobe at the last clk and d_q the bus while it was low;
// wr_end marks the rising edge.
//========================================================================
reg       wr_q = 1'b0;
reg [7:0] d_q  = 8'h00;

wire wr_act = ~cs_n & ~wr_n;
wire wr_end = wr_q & ~wr_act;

//========================================================================
// Command Decode:
// first marks a phrase byte taken and phr_q holds its phrase.
//========================================================================
reg       first = 1'b0;
reg [6:0] phr_q = 7'h00;

wire       set_go  = wr_end & first & (d_q[7:4] != 4'h0);
wire [3:0] set_stp = (wr_end & ~first & ~d_q[7]) ? d_q[6:3] : 4'h0;

assign go_new = set_go;

always @(posedge clk) begin
    if(rst) begin
        wr_q <= 1'b0;
        d_q <= 8'h00;
        first <= 1'b0;
        phr_q <= 7'h00;
        go <= 1'b0;
        go_mask <= 4'h0;
        go_phr <= 7'h00;
        go_att <= 4'h0;
        stp <= 4'h0;
    end else begin
        wr_q <= wr_act;
        if(wr_act)
            d_q <= din;
        if(wr_end) begin
            if(first) begin
                first <= 1'b0;
            end else if(d_q[7]) begin
                phr_q <= d_q[6:0];
                first <= 1'b1;
            end
        end
        if(set_go) begin
            go <= 1'b1;
            go_mask <= d_q[7:4];
            go_phr <= phr_q;
            go_att <= d_q[3:0];
        end else if(take) begin
            go <= 1'b0;
        end
        stp <= (take_stp ? 4'h0 : stp) | set_stp;
    end
end

//========================================================================
// Busy Read:
//========================================================================
assign dout = {4'hF, busy};
assign doe  = ~cs_n & ~rd_n;

endmodule
