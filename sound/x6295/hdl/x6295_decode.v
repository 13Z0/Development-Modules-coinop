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
//  ADPCM synthesis arithmetic of the OKI MSM6295: the step of a code, the
//  accumulator update and the channel attenuation. Purely combinational;
//  the voice engine registers each part in its own slot.
//
//  Synthesis:
//    Each code adds qn = (-1)^B3 (4 dn B2 + 2 dn B1 + dn B0 + dn / 2) to
//    the accumulator, and the quantization width moves to the next value
//    (Data Book 1987 p.5-6). dn is a quarter of the width-table entry;
//    each term is the entry shifted right, the remainder dropped. The data
//    format is that of the MSM5218 and MSM6258 analyzers (Data Book 1987
//    p.41).
//
//  Width Table:
//    49 entries, floor(16 x 1.1^n) for n = 0-48, 16 to 1552. The OKI
//    documents state the method but not the table; it is the established
//    OKI ADPCM table.
//
//  Width Index:
//    Codes move the index by -1 -1 -1 -1 +2 +4 +6 +8 for magnitudes 0-7,
//    held within 0-48; the established OKI ADPCM values, not stated in
//    the documents.
//
//  Accumulator:
//    12 bits, held within -2048 to +2047. The documents do not state the
//    MSM6295's overflow; this implementation clamps.
//
//  Attenuation:
//    The value times 32, 22, 16, 11, 8, 6, 4, 3 or 2 over 32 for codes
//    0-8, rounded down: the levels 0, -3.2, -6.0, -9.2, -12.0, -14.5,
//    -18.0, -20.5 and -24.0 dB of the datasheet to within 0.1 dB [p.9].
//    Codes 9-15 are not listed; they give 0.
//
//  Reference: OKI MSM6295 Datasheet, Features [p.1], Reduction
//             Specification [p.9], ADPCM Speech Data [p.11].
//             OKI Voice Synthesis LSI Data Book (1987), Basic ADPCM Method
//             p.3-6, MSM6295 p.36-46.
//============================================================================

`timescale 1ns/1ps

module x6295_decode (
    // Step
    input  wire  [5:0] stp,
    input  wire  [3:0] dat,
    output wire [11:0] mag,
    output wire  [5:0] stp_nxt,

    // Accumulator
    input  wire [11:0] smp,
    input  wire        sgn,
    input  wire [11:0] mag_in,
    output wire [11:0] smp_nxt,

    // Attenuation
    input  wire [11:0] att_in,
    input  wire  [3:0] att,
    output wire [11:0] att_out
);

//========================================================================
// Width Table:
// floor(16 x 1.1^n) for n = 0-48.
//========================================================================
function [10:0] width;
    input [5:0] idx;
    begin
        case(idx)
            6'd0 : width = 11'd16;
            6'd1 : width = 11'd17;
            6'd2 : width = 11'd19;
            6'd3 : width = 11'd21;
            6'd4 : width = 11'd23;
            6'd5 : width = 11'd25;
            6'd6 : width = 11'd28;
            6'd7 : width = 11'd31;
            6'd8 : width = 11'd34;
            6'd9 : width = 11'd37;
            6'd10 : width = 11'd41;
            6'd11 : width = 11'd45;
            6'd12 : width = 11'd50;
            6'd13 : width = 11'd55;
            6'd14 : width = 11'd60;
            6'd15 : width = 11'd66;
            6'd16 : width = 11'd73;
            6'd17 : width = 11'd80;
            6'd18 : width = 11'd88;
            6'd19 : width = 11'd97;
            6'd20 : width = 11'd107;
            6'd21 : width = 11'd118;
            6'd22 : width = 11'd130;
            6'd23 : width = 11'd143;
            6'd24 : width = 11'd157;
            6'd25 : width = 11'd173;
            6'd26 : width = 11'd190;
            6'd27 : width = 11'd209;
            6'd28 : width = 11'd230;
            6'd29 : width = 11'd253;
            6'd30 : width = 11'd279;
            6'd31 : width = 11'd307;
            6'd32 : width = 11'd337;
            6'd33 : width = 11'd371;
            6'd34 : width = 11'd408;
            6'd35 : width = 11'd449;
            6'd36 : width = 11'd494;
            6'd37 : width = 11'd544;
            6'd38 : width = 11'd598;
            6'd39 : width = 11'd658;
            6'd40 : width = 11'd724;
            6'd41 : width = 11'd796;
            6'd42 : width = 11'd876;
            6'd43 : width = 11'd963;
            6'd44 : width = 11'd1060;
            6'd45 : width = 11'd1166;
            6'd46 : width = 11'd1282;
            6'd47 : width = 11'd1411;
            6'd48 : width = 11'd1552;
            default : width = 11'd16;
        endcase
    end
endfunction

//========================================================================
// Index Increase:
// For a magnitude with its top bit set: +2 +4 +6 +8 by the low bits.
//========================================================================
function [3:0] idx_inc;
    input [1:0] sel;
    begin
        case(sel)
            2'b00 : idx_inc = 4'd2;
            2'b01 : idx_inc = 4'd4;
            2'b10 : idx_inc = 4'd6;
            default : idx_inc = 4'd8;
        endcase
    end
endfunction

//========================================================================
// Step:
// The magnitude terms of the width-table entry, and the next index.
//========================================================================
wire [10:0] wv = width(stp);

assign mag = ({1'b0, wv} & {12{dat[2]}}) + ({2'b00, wv[10:1]} & {12{dat[1]}}) +
             ({3'b000, wv[10:2]} & {12{dat[0]}}) + {4'b0000, wv[10:3]};

wire [6:0] stp_sum = dat[2] ? ({1'b0, stp} + {3'b000, idx_inc(dat[1:0])}) : ({1'b0, stp} - 7'd1);

assign stp_nxt = stp_sum[6] ? 6'd0 : (stp_sum > 7'd48) ? 6'd48 : stp_sum[5:0];

//========================================================================
// Accumulator:
// The value and the step summed in 14 bits, wide enough for any step from
// any value, and held within -2048 to +2047.
//========================================================================
localparam signed [11:0] SMP_MAX = 12'sd2047;
localparam signed [11:0] SMP_MIN = {1'b1, 11'b0};

wire signed [13:0] sum = sgn ? ($signed({{2{smp[11]}}, smp}) - $signed({2'b00, mag_in})) :
                               ($signed({{2{smp[11]}}, smp}) + $signed({2'b00, mag_in}));

assign smp_nxt = (sum > $signed({{2{1'b0}}, SMP_MAX})) ? SMP_MAX :
                 (sum < $signed({{2{1'b1}}, SMP_MIN})) ? SMP_MIN : sum[11:0];

//========================================================================
// Attenuation:
// The value times n as shifted sums in 18 bits; bits 16-5 are the result
// divided by 32.
//========================================================================
wire signed [17:0] ax = {{6{att_in[11]}}, att_in};

reg signed [17:0] prod;

always @(*) begin
    case(att)
        4'd0 : prod = ax <<< 5;
        4'd1 : prod = (ax <<< 4) + (ax <<< 2) + (ax <<< 1);
        4'd2 : prod = ax <<< 4;
        4'd3 : prod = (ax <<< 3) + (ax <<< 1) + ax;
        4'd4 : prod = ax <<< 3;
        4'd5 : prod = (ax <<< 2) + (ax <<< 1);
        4'd6 : prod = ax <<< 2;
        4'd7 : prod = (ax <<< 1) + ax;
        4'd8 : prod = ax <<< 1;
        default : prod = 18'sd0;
    endcase
end

assign att_out = prod[16:5];

endmodule
