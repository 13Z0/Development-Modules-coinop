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
//  Voice engine of the OKI MSM6295: the four channels' registers, the
//  address counter and compare, the ROM reads, the synthesis datapath
//  (x6295_decode) and the sample sum, shared by the channels in turn
//  [p.2].
//
//  Windows:
//    Slots 0-7 belong to channel 1, 8-15 to channel 2, 16-23 to channel 3
//    and 24-31 to channel 4; slot 32 ends the sample. Each step below is
//    made by the slot_end of slot k of a playing channel's window:
//      k = 0    a channel waiting from the take starts playing; read the
//               data byte at the address counter
//      k = 1    take the nibble, the high one first
//      k = 2    the step and the next width index; a channel idle or in
//               its tail: its busy flag falls 2 cen later
//      k = 3    the new value and index
//      k = 4    the attenuated value
//      k = 5    the attenuated value added to the sum
//      k = 6    after a low nibble, step the counter, or end the phrase
//               when the next byte is the one at the stop address;
//               switch the nibble
//    A channel in its tail adds its last value at k = 4 and 5 and ends
//    at k = 6 of its second tail sample.
//
//  Start:
//    The phrase's 8-byte table entry is read in the 15 slots after the
//    start's second byte (go_new), at slot ends free of a channel's data
//    read; the 15th slot end is the take: each named channel neither
//    playing nor waiting is busy from there (15 x n clocks [p.15]) and
//    waits for its window, where it starts playing at k = 0 from the start
//    address, value and index 0; its first value is output at the end of
//    that sample, within 2 samples + 15 x n clocks [p.15]. A start written
//    while no channel is busy restarts the sample so that the take ends
//    slot 32 (restart): the first value is output one sample later (48 x
//    n clocks [p.15]). A channel still playing at the take keeps playing.
//
//  Stop and End:
//    The end of each sample takes the stops: the named channels are idle
//    from there (the next sample [p.15]). A phrase ends before the byte at
//    its stop address: its last value is output at the end of that
//    sample, where the channel goes to its tail, and is held for two more
//    samples (the stop byte's nibbles are not played), then the channel is
//    idle. Either way the channel's busy flag falls in its next window, 2
//    cen into slot k = 3: 3 slots and 2 clocks after the end of the sample
//    for channel 1.
//
//  Address Data:
//    Phrase n's table is the 8 bytes at n x 8 [p.8], [p.10]: start and
//    stop, 18 bits each, from bytes 0-2 and 3-5; bytes 0 and 3 give A17
//    and A16 only. The counter is 18 bits; a stop below the start wraps
//    through 3FFFFH. A start equal to the stop plays nothing.
//
//  ROM Reads:
//    A read is issued at a slot_end: a holds the address and rd is high
//    until ok, when d is taken. hold keeps the next slot_end from coming
//    while rd is high.
//
//  Audio Output:
//    The slot_end of slot 32 puts the sum of the four attenuated values
//    (14 bits) on pcm shifted left 2 and on dac held within 12 bits as an
//    offset-binary code (800H = no sound, DAO at 1/2 VDD [p.14]), and
//    pulses sample for one clk.
//============================================================================

`timescale 1ns/1ps

module x6295_voice (
    // Clock and Reset
    input  wire        clk,
    input  wire        cen,
    input  wire        rst,

    // Slot Position
    input  wire  [5:0] slot,
    input  wire        slot_end,
    output wire        restart,

    // Pending Commands
    input  wire        go_new,
    input  wire        go,
    input  wire  [3:0] go_mask,
    input  wire  [6:0] go_phr,
    input  wire  [3:0] go_att,
    input  wire  [3:0] stp,
    output wire        take,
    output wire        take_stp,
    output wire  [3:0] busy,

    // ROM Interface
    output reg  [17:0] a = 18'd0,
    output reg         rd = 1'b0,
    input  wire  [7:0] d,
    input  wire        ok,
    output wire        hold,

    // Audio Output
    output reg  [11:0] dac = 12'h800,
    output reg  [15:0] pcm = 16'h0000,
    output reg         sample = 1'b0
);

localparam [1:0] IDLE = 2'd0;
localparam [1:0] TAIL = 2'd1;
localparam [1:0] PLAY = 2'd2;
localparam [1:0] WAIT = 2'd3;

//========================================================================
// Channel Registers:
// Four entries each, channel i in bits [w*i +: w]: state (bit 1 = PLAY, or
// WAIT for the window after the take), attenuation, address counter, stop
// address, nibble (1 = low; in the tail, the second sample), value, width
// index, the phrase's end, the busy flag and the cen left to its fall.
//========================================================================
reg   [7:0] st_v   = 8'h00;
reg  [15:0] att_v  = 16'h0;
reg  [71:0] adr_v  = 72'h0;
reg  [71:0] stop_v = 72'h0;
reg   [3:0] nib_v  = 4'h0;
reg  [47:0] smp_v  = 48'h0;
reg  [23:0] stx_v  = 24'h0;
reg   [3:0] end_v  = 4'h0;
reg   [3:0] bsy_v  = 4'h0;
reg   [7:0] fal_v  = 8'h0;

//========================================================================
// Slot Decode:
// ch is the channel of the window and k the slot in it; the channel's
// registers are read through c_*.
//========================================================================
wire [1:0] ch  = slot[4:3];
wire [2:0] k   = slot[2:0];
wire       s32 = slot[5];

wire  [1:0] c_st   = st_v[2*ch +: 2];
wire  [3:0] c_att  = att_v[4*ch +: 4];
wire [17:0] c_adr  = adr_v[18*ch +: 18];
wire [17:0] c_stop = stop_v[18*ch +: 18];
wire        c_nib  = nib_v[ch];
wire [11:0] c_smp  = smp_v[12*ch +: 12];
wire  [5:0] c_stx  = stx_v[6*ch +: 6];
wire        c_end  = end_v[ch];

assign busy = bsy_v;

//========================================================================
// Table Fetch:
// f_on while a start's table entry is read: f_cnt the slot ends left to
// its take, f_idx the next byte, f_hdr the six bytes (byte 0 in [47:40]);
// f_rd marks the read in flight as a table byte, f_got its index.
//========================================================================
reg        f_on  = 1'b0;
reg  [3:0] f_cnt = 4'd0;
reg  [2:0] f_idx = 3'd0;
reg [47:0] f_hdr = 48'h0;
reg        f_rd  = 1'b0;
reg  [2:0] f_got = 3'd0;

wire idle_all = (bsy_v == 4'h0) & ~f_on;
wire f_issue  = f_on & (f_idx < 3'd6) & ~(~s32 & (k == 3'd0) & c_st[1]);

assign restart  = go_new & idle_all;
assign take     = slot_end & f_on & (f_cnt == 4'd1);
assign take_stp = slot_end & s32;
assign hold     = rd;

//========================================================================
// Datapath Registers:
// rom_q is the byte of the last data read; p_nib, p_mag, p_stx and p_att
// carry a decode through its slots; sum adds the attenuated values of a
// sample.
//========================================================================
reg  [7:0] rom_q = 8'h00;
reg  [3:0] p_nib = 4'h0;
reg [11:0] p_mag = 12'h000;
reg  [5:0] p_stx = 6'd0;
reg [11:0] p_att = 12'h000;

reg signed [13:0] sum   = 14'sd0;

//========================================================================
// Synthesis Arithmetic:
//========================================================================
wire [11:0] mag;
wire  [5:0] stx_nxt;
wire [11:0] smp_nxt;
wire [11:0] att_out;

x6295_decode u_decode (
    // Step
    .stp     ( c_stx    ),
    .dat     ( p_nib    ),
    .mag     ( mag      ),
    .stp_nxt ( stx_nxt  ),

    // Accumulator
    .smp     ( c_smp    ),
    .sgn     ( p_nib[3] ),
    .mag_in  ( p_mag    ),
    .smp_nxt ( smp_nxt  ),

    // Attenuation
    .att_in  ( c_smp    ),
    .att     ( c_att    ),
    .att_out ( att_out  )
);

//========================================================================
// Sample Output:
// The sum held within -2048 to +2047 for the D/A code.
//========================================================================
wire [11:0] sum_sat = (sum > 14'sd2047)  ? 12'h7FF :
                      (sum < -14'sd2048) ? 12'h800 : sum[11:0];

//========================================================================
// Voice Engine:
//========================================================================
integer i;

always @(posedge clk) begin
    if(rst) begin
        st_v <= 8'h00;
        att_v <= 16'h0;
        adr_v <= 72'h0;
        stop_v <= 72'h0;
        nib_v <= 4'h0;
        smp_v <= 48'h0;
        stx_v <= 24'h0;
        end_v <= 4'h0;
        bsy_v <= 4'h0;
        fal_v <= 8'h0;
        f_on <= 1'b0;
        f_cnt <= 4'd0;
        f_idx <= 3'd0;
        f_hdr <= 48'h0;
        f_rd <= 1'b0;
        f_got <= 3'd0;
        rom_q <= 8'h00;
        p_nib <= 4'h0;
        p_mag <= 12'h000;
        p_stx <= 6'd0;
        p_att <= 12'h000;
        sum <= 14'sd0;
        a <= 18'd0;
        rd <= 1'b0;
        dac <= 12'h800;
        pcm <= 16'h0000;
        sample <= 1'b0;
    end else begin
        sample <= 1'b0;
        if(cen) begin
            for(i = 0; i < 4; i = i + 1) begin
                if(fal_v[2*i +: 2] != 2'd0) begin
                    fal_v[2*i +: 2] <= fal_v[2*i +: 2] - 2'd1;
                    if(fal_v[2*i +: 2] == 2'd1)
                        bsy_v[i] <= 1'b0;
                end
            end
        end
        if(rd & ok) begin
            if(f_rd)
                f_hdr[8*(5-f_got) +: 8] <= d;
            else
                rom_q <= d;
            rd <= 1'b0;
        end
        if(slot_end) begin
            if(s32) begin
                pcm <= {sum, 2'b00};
                dac <= {~sum_sat[11], sum_sat[10:0]};
                sum <= 14'sd0;
                sample <= 1'b1;
                for(i = 0; i < 4; i = i + 1) begin
                    if(stp[i]) begin
                        st_v[2*i +: 2] <= IDLE;
                        end_v[i] <= 1'b0;
                    end else if(end_v[i] & (st_v[2*i +: 2] == PLAY)) begin
                        st_v[2*i +: 2] <= TAIL;
                        nib_v[i] <= 1'b0;
                        end_v[i] <= 1'b0;
                    end
                end
            end else if(c_st[1] & (k == 3'd0)) begin
                st_v[2*ch +: 2] <= PLAY;
                if(c_adr == c_stop) begin
                    end_v[ch] <= 1'b1;
                end else begin
                    a <= c_adr;
                    rd <= 1'b1;
                    f_rd <= 1'b0;
                end
            end else if(c_st == PLAY) begin
                case(k)
                    3'd1 : if(!c_end) p_nib <= c_nib ? rom_q[3:0] : rom_q[7:4];
                    3'd2 : begin
                        if(!c_end) begin
                            p_mag <= mag;
                            p_stx <= stx_nxt;
                        end
                    end
                    3'd3 : begin
                        if(!c_end) begin
                            smp_v[12*ch +: 12] <= smp_nxt;
                            stx_v[6*ch +: 6] <= p_stx;
                        end
                    end
                    3'd4 : p_att <= att_out;
                    3'd5 : sum <= sum + $signed({{2{p_att[11]}}, p_att});
                    3'd6 : begin
                        if(!c_end) begin
                            if(c_nib) begin
                                if(c_adr + 18'd1 == c_stop)
                                    end_v[ch] <= 1'b1;
                                else
                                    adr_v[18*ch +: 18] <= c_adr + 18'd1;
                            end
                            nib_v[ch] <= ~c_nib;
                        end
                    end
                    default : ;
                endcase
            end else if(c_st == TAIL) begin
                case(k)
                    3'd4 : p_att <= att_out;
                    3'd5 : sum <= sum + $signed({{2{p_att[11]}}, p_att});
                    3'd6 : begin
                        if(c_nib)
                            st_v[2*ch +: 2] <= IDLE;
                        else
                            nib_v[ch] <= 1'b1;
                    end
                    default : ;
                endcase
            end
            if(~s32 & (k == 3'd2) & ~c_st[1] & bsy_v[ch] & (fal_v[2*ch +: 2] == 2'd0))
                fal_v[2*ch +: 2] <= 2'd2;
            if(f_issue) begin
                a <= {8'h00, go_phr, f_idx};
                rd <= 1'b1;
                f_rd <= 1'b1;
                f_got <= f_idx;
                f_idx <= f_idx + 3'd1;
            end
            if(take) begin
                f_on <= 1'b0;
                for(i = 0; i < 4; i = i + 1) begin
                    if(go & go_mask[i] & (stp[i] & s32 | ~st_v[2*i+1])) begin
                        st_v[2*i +: 2] <= WAIT;
                        bsy_v[i] <= 1'b1;
                        fal_v[2*i +: 2] <= 2'd0;
                        att_v[4*i +: 4] <= go_att;
                        adr_v[18*i +: 18] <= {f_hdr[41:40], f_hdr[39:32], f_hdr[31:24]};
                        stop_v[18*i +: 18] <= {f_hdr[17:16], f_hdr[15:8], f_hdr[7:0]};
                        smp_v[12*i +: 12] <= 12'h000;
                        stx_v[6*i +: 6] <= 6'd0;
                        nib_v[i] <= 1'b0;
                        end_v[i] <= 1'b0;
                    end
                end
            end else if(f_on) begin
                f_cnt <= f_cnt - 4'd1;
            end
        end
        if(go_new) begin
            f_on <= 1'b1;
            f_cnt <= 4'd15;
            f_idx <= 3'd0;
        end
    end
end

endmodule
