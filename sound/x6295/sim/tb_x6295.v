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
//  Comprehensive testbench for the OKI MSM6295 ADPCM voice synthesis LSI
//  implementation.
//
//  Verifies the slot sequencer (x6295_seq), the command interface
//  (x6295_host), the synthesis arithmetic (x6295_decode) and the full chip
//  (x6295): the slot and sample lengths with SS high and low, SS changed
//  inside a slot, the ROM hold and reset; the phrase and stop commands,
//  every channel mask, the second byte, pending starts and stops, the
//  take, the write strobe and the busy read; every width index and code
//  against the vectors of the model, the width table's top entry, and the
//  attenuation of every value at every code; the start of a phrase slot
//  by slot, its first samples and its end, each channel's window, a slow
//  ROM, a stop and the attenuation on the full chip; the full chip on
//  nine command lists against the expected log of the slot-exact model
//  sim/scripts/x6295_ref.py, every ROM read, every sample and every busy
//  change by cen, with cen on every clk and one cen in 3 clk; and the
//  chip pins.
//
//  DUTs:
//    seq_uut - x6295_seq driven directly
//    hs_uut  - x6295_host driven directly
//    dec_uut - x6295_decode driven directly
//    uut     - x6295 with the test ROM, ROM_OK high (data the clk after
//              the read starts)
//    uuts    - x6295 with the test ROM, ROM_OK 12 clk after ROM_RD rises;
//              shares every pin of uut but the ROM port
//  All share clk and cen; cen is driven by the bench, one pulse every
//  tb_ratio clk.
//
//  Test Organization:
//    SEQ Section A:    Power-up values, slot ends and the slot count over
//                      three samples with SS high and low, a clk without
//                      cen, SS changed at every position of a slot, the
//                      ROM hold, reset, the restart with and without cen
//    HOST Section B:   Power-up values, a start and its go_new, every
//                      channel mask of the second byte, every stop mask,
//                      stops accumulating and kept over take, a second
//                      byte with D7 high, a start replacing a pending one,
//                      a write on the clk of take and of take_stp, the
//                      write strobe (WR and CS edges, the bus sampled while
//                      low), the busy read, reset
//    DECODE Section C: Every width index and code at nine values against
//                      the model's vectors, the top width entry, the index
//                      limits, the attenuation of every 12-bit value at
//                      every code
//    CHIP Section D:   Power-up outputs and the sample period with SS high
//                      and low, a start from idle slot by slot (the
//                      restart, the six table reads, the take at the end
//                      of slot 32, the first data reads), its samples, its
//                      end and the held tail, each channel's window, a
//                      slow ROM against the fast one, a stop at the end of
//                      the sample, attenuation, a start equal to the stop,
//                      a start while a channel plays, the restart against
//                      a tail and a pending start, a stop with a start
//    CHIP Section E:   The full chip on ten command lists
//                      (sim/scripts/x6295_vectors.py) against the model's
//                      log: one channel over 16 codes, four channels with
//                      SS low, stops, the second byte, phrase ends, SS
//                      changes, random writes, reset while playing, a long
//                      run and the start against the sample; each with cen
//                      on every clk and one cen in 3 clk
//    PIN Section F:    Power-up pins, I_OE over CS, RD and WR, I_OUT's
//                      upper nibble, RESETn while playing
//============================================================================

`timescale 1ns/1ps

module tb_x6295;

//=========================================================================
// Test Signals:
// Clock, the shared enable, the inputs of the directly driven units and
// the pins shared by the full-chip DUTs.
//=========================================================================
reg        clk;
reg        cen;
reg        sq_rst;
reg        sq_ss;
reg        sq_hold;
reg        sq_restart;
reg        hs_rst;
reg        hs_cs_n;
reg        hs_wr_n;
reg        hs_rd_n;
reg  [7:0] hs_din;
reg  [3:0] hs_busy;
reg        hs_take;
reg        hs_take_stp;
reg  [5:0] dc_stp;
reg  [3:0] dc_dat;
reg [11:0] dc_smp;
reg        dc_sgn;
reg [11:0] dc_magi;
reg [11:0] dc_atti;
reg  [3:0] dc_att;
reg        pin_rst_n;
reg        pin_cs_n;
reg        pin_wr_n;
reg        pin_rd_n;
reg        pin_ss;
reg  [7:0] pin_i;

//=========================================================================
// Test Statistics:
//=========================================================================
integer total_tests;
integer passed_tests;
integer failed_tests;
integer i;
integer j;
integer k;
integer n;
integer errs;
integer err2;
integer cnt;
integer t0;
integer t1;
integer seed;

reg [31:0] tmp32;
reg  [7:0] pu_iout;
reg        pu_ioe;
reg [17:0] pu_a;
reg        pu_rd;
reg [11:0] pu_dac;
reg [15:0] pu_pcm;
reg        pu_smp;

reg [8*160-1:0] nm;

//=========================================================================
// Enable:
// tb_ratio clk per cen; cen_tick makes one cen: tb_ratio - 1 clk without
// it, then one clk with it, driven 1 ns after the clk edge. cen_no counts
// every cen.
//=========================================================================
integer tb_ratio;
integer cen_no;

initial clk = 1'b0;
always #5 clk = ~clk;

always @(posedge clk)
    if(cen) cen_no <= cen_no + 1;

//=========================================================================
// Slot Sequencer DUT:
//=========================================================================
wire [5:0] sq_slot;
wire       sq_end;

x6295_seq seq_uut (
    // Clock and Reset
    .clk      ( clk        ),
    .cen      ( cen        ),
    .rst      ( sq_rst     ),

    // Rate Select
    .ss       ( sq_ss      ),

    // ROM Wait
    .hold     ( sq_hold    ),

    // Sample Restart
    .restart  ( sq_restart ),

    // Slot Position
    .slot     ( sq_slot    ),
    .slot_end ( sq_end     )
);

//=========================================================================
// Command Interface DUT:
//=========================================================================
wire [7:0] hs_dout;
wire       hs_doe;
wire       hs_go;
wire [3:0] hs_mask;
wire [6:0] hs_phr;
wire [3:0] hs_att;
wire [3:0] hs_stp;
wire       hs_go_new;

x6295_host hs_uut (
    // Clock and Reset
    .clk      ( clk         ),
    .rst      ( hs_rst      ),

    // Control Interface
    .cs_n     ( hs_cs_n     ),
    .wr_n     ( hs_wr_n     ),
    .rd_n     ( hs_rd_n     ),
    .din      ( hs_din      ),
    .dout     ( hs_dout     ),
    .doe      ( hs_doe      ),

    // Channel Status
    .busy     ( hs_busy     ),

    // Pending Commands
    .take     ( hs_take     ),
    .take_stp ( hs_take_stp ),
    .go_new   ( hs_go_new   ),
    .go       ( hs_go       ),
    .go_mask  ( hs_mask     ),
    .go_phr   ( hs_phr      ),
    .go_att   ( hs_att      ),
    .stp      ( hs_stp      )
);

//=========================================================================
// Command Interface Monitor:
// hs_gn counts the clks with go_new high.
//=========================================================================
integer hs_gn;

always @(posedge clk)
    if(hs_go_new) hs_gn = hs_gn + 1;

//=========================================================================
// Synthesis Arithmetic DUT:
//=========================================================================
wire [11:0] dc_mag;
wire  [5:0] dc_stpn;
wire [11:0] dc_smpn;
wire [11:0] dc_atto;

x6295_decode dec_uut (
    // Step
    .stp     ( dc_stp  ),
    .dat     ( dc_dat  ),
    .mag     ( dc_mag  ),
    .stp_nxt ( dc_stpn ),

    // Accumulator
    .smp     ( dc_smp  ),
    .sgn     ( dc_sgn  ),
    .mag_in  ( dc_magi ),
    .smp_nxt ( dc_smpn ),

    // Attenuation
    .att_in  ( dc_atti ),
    .att     ( dc_att  ),
    .att_out ( dc_atto )
);

//=========================================================================
// Test ROM:
// sim/output/ref/x6295_testrom.hex, 64 KB; address A reads A mod 10000H.
//=========================================================================
reg [7:0] trom [0:65535];

//=========================================================================
// Full-Chip DUTs:
// uut answers every read on the next clk; uuts raises ROM_OK 12 clk after
// ROM_RD rises.
//=========================================================================
wire  [7:0] u_iout;
wire        u_ioe;
wire [17:0] u_a;
wire        u_rd;
wire [11:0] u_dac;
wire [15:0] u_pcm;
wire        u_smp;

x6295 uut (
    // Clock and Reset
    .CLK    ( clk                 ),
    .CEN    ( cen                 ),
    .RESETn ( pin_rst_n           ),

    // Control Interface
    .CSn    ( pin_cs_n            ),
    .WRn    ( pin_wr_n            ),
    .RDn    ( pin_rd_n            ),
    .SS     ( pin_ss              ),
    .I_IN   ( pin_i               ),
    .I_OUT  ( u_iout              ),
    .I_OE   ( u_ioe               ),

    // ROM Interface
    .A      ( u_a                 ),
    .D      ( trom[u_a[15:0]]     ),
    .ROM_RD ( u_rd                ),
    .ROM_OK ( 1'b1                ),

    // Audio Output
    .DAC    ( u_dac               ),
    .PCM    ( u_pcm               ),
    .SAMPLE ( u_smp               )
);

wire  [7:0] s_iout;
wire        s_ioe;
wire [17:0] s_a;
wire        s_rd;
wire [11:0] s_dac;
wire [15:0] s_pcm;
wire        s_smp;
reg   [4:0] s_wait;
wire        s_ok = s_rd && (s_wait >= 5'd12);

always @(posedge clk)
    s_wait <= s_rd ? ((s_wait == 5'd31) ? s_wait : s_wait + 5'd1) : 5'd0;

x6295 uuts (
    // Clock and Reset
    .CLK    ( clk                 ),
    .CEN    ( cen                 ),
    .RESETn ( pin_rst_n           ),

    // Control Interface
    .CSn    ( pin_cs_n            ),
    .WRn    ( pin_wr_n            ),
    .RDn    ( pin_rd_n            ),
    .SS     ( pin_ss              ),
    .I_IN   ( pin_i               ),
    .I_OUT  ( s_iout              ),
    .I_OE   ( s_ioe               ),

    // ROM Interface
    .A      ( s_a                 ),
    .D      ( trom[s_a[15:0]]     ),
    .ROM_RD ( s_rd                ),
    .ROM_OK ( s_ok                ),

    // Audio Output
    .DAC    ( s_dac               ),
    .PCM    ( s_pcm               ),
    .SAMPLE ( s_smp               )
);

//=========================================================================
// Sequencer Monitor:
// sq_n counts the slot ends since sq_c0 was taken; sq_bad counts ends on a
// cen whose number from the start is not n - 1 mod n, or whose slot is
// not the end count mod 33 (sq_mode 1 = SS high, 0 = SS low).
//=========================================================================
integer sq_n;
integer sq_c0;
integer sq_bad;
reg     sq_mon;
reg     sq_mode;

always @(posedge clk) begin
    if(sq_mon && sq_end) begin
        if(sq_mode) begin
            if(((cen_no - sq_c0) % 4) != 3) sq_bad = sq_bad + 1;
        end else begin
            if(((cen_no - sq_c0) % 5) != 4) sq_bad = sq_bad + 1;
        end
        if(sq_slot != (sq_n % 33)) sq_bad = sq_bad + 1;
        sq_n = sq_n + 1;
    end
end

//=========================================================================
// Chip Sample Log:
// The PCM of every uut and uuts sample, in order, and the cen of each.
//=========================================================================
reg  [15:0] lu_pcm [0:1023];
reg  [15:0] ls_pcm [0:1023];
integer     lu_cen [0:1023];
integer     lu_n;
integer     ls_n;
integer     ls_stall;
reg         l_run;

always @(posedge clk) begin
    if(l_run) begin
        if(u_smp) begin
            if(lu_n < 1024) begin
                lu_pcm[lu_n] = u_pcm;
                lu_cen[lu_n] = cen_no;
            end
            lu_n = lu_n + 1;
        end
        if(s_smp) begin
            if(ls_n < 1024) ls_pcm[ls_n] = s_pcm;
            ls_n = ls_n + 1;
        end
        if(cen && uuts.u_seq.last && uuts.hold) ls_stall = ls_stall + 1;
    end
end

//=========================================================================
// Helper Tasks:
//=========================================================================

//-------------------------------------------------------------------------
// Generic Equality Check:
//-------------------------------------------------------------------------
task check;
    input [31:0]      actual;
    input [31:0]      expected;
    input [8*160-1:0] name;
    begin
        total_tests = total_tests + 1;
        if(actual === expected) begin
            passed_tests = passed_tests + 1;
            $display("PASS: %0s = %h", name, actual);
        end else begin
            failed_tests = failed_tests + 1;
            $display("FAIL: %0s - Expected: %h, Got: %h", name, expected, actual);
        end
    end
endtask

//-------------------------------------------------------------------------
// Enable Stepping:
// cen_tick returns 1 ns after the clk edge that carries the cen, when
// every register update of that cen is visible; a stimulus change made
// there is first sampled on the next cen. clk_idle runs clk without cen.
//-------------------------------------------------------------------------
task cen_tick;
    integer g;
    begin
        for(g = 1; g < tb_ratio; g = g + 1) begin
            @(posedge clk);
            #1;
        end
        cen = 1'b1;
        @(posedge clk);
        #1 cen = 1'b0;
    end
endtask

task cen_wait;
    input integer c;
    integer m;
    begin
        for(m = 0; m < c; m = m + 1) cen_tick();
    end
endtask

task clk_idle;
    input integer c;
    integer m;
    begin
        for(m = 0; m < c; m = m + 1) begin
            @(posedge clk);
            #1;
        end
    end
endtask

//-------------------------------------------------------------------------
// Host Bus:
// hs_write makes one write cycle on the host DUT without cen: CS low, WR
// low for two clk with the byte on the bus, WR high, CS high.
//-------------------------------------------------------------------------
task hs_write;
    input [7:0] b;
    begin
        hs_cs_n = 1'b0;
        clk_idle(1);
        hs_wr_n = 1'b0;
        hs_din = b;
        clk_idle(2);
        hs_wr_n = 1'b1;
        clk_idle(1);
        hs_cs_n = 1'b1;
        clk_idle(1);
    end
endtask

task hs_takeit;
    begin
        hs_take = 1'b1;
        clk_idle(1);
        hs_take = 1'b0;
    end
endtask

task hs_takestp;
    begin
        hs_take_stp = 1'b1;
        clk_idle(1);
        hs_take_stp = 1'b0;
    end
endtask

//-------------------------------------------------------------------------
// Chip Bus:
// wr makes one write cycle on the chip pins without cen; chip_reset holds
// RESETn low for three clk without cen.
//-------------------------------------------------------------------------
task wr;
    input [7:0] b;
    begin
        pin_cs_n = 1'b0;
        clk_idle(1);
        pin_wr_n = 1'b0;
        pin_i = b;
        clk_idle(2);
        pin_wr_n = 1'b1;
        clk_idle(1);
        pin_cs_n = 1'b1;
        clk_idle(1);
    end
endtask

task chip_reset;
    begin
        pin_rst_n = 1'b0;
        clk_idle(3);
        pin_rst_n = 1'b1;
        clk_idle(1);
    end
endtask

//-------------------------------------------------------------------------
// Chip Run:
// run_to runs cens until the chip's cen count (from its last reset, d_c)
// reaches c, logging on uut: the ROM reads (address and cen) in d_ra and
// d_rc, the samples in d_sp, d_sd and d_sc, the busy changes in d_bv and
// d_bc. d_rp keeps the samples of an earlier run.
//-------------------------------------------------------------------------
reg  [17:0] d_ra [0:255];
integer     d_rc [0:255];
reg  [15:0] d_sp [0:255];
reg  [15:0] d_rp [0:255];
reg  [11:0] d_sd [0:255];
integer     d_sc [0:255];
reg   [3:0] d_bv [0:255];
integer     d_bc [0:255];
integer     d_nr;
integer     d_ns;
integer     d_nb;
integer     d_c;
reg   [3:0] d_busy;

task d_start;
    begin
        d_nr = 0;
        d_ns = 0;
        d_nb = 0;
        d_c = 0;
        d_busy = 4'h0;
    end
endtask

task run_to;
    input integer c;
    begin
        while(d_c < c) begin
            cen_tick();
            if(u_rd && (d_nr < 256)) begin
                d_ra[d_nr] = u_a;
                d_rc[d_nr] = d_c;
                d_nr = d_nr + 1;
            end
            if(u_smp && (d_ns < 256)) begin
                d_sp[d_ns] = u_pcm;
                d_sd[d_ns] = u_dac;
                d_sc[d_ns] = d_c;
                d_ns = d_ns + 1;
            end
            if((u_iout[3:0] !== d_busy) && (d_nb < 256)) begin
                d_bv[d_nb] = u_iout[3:0];
                d_bc[d_nb] = d_c;
                d_nb = d_nb + 1;
                d_busy = u_iout[3:0];
            end
            d_c = d_c + 1;
        end
    end
endtask

//-------------------------------------------------------------------------
// Chip Against the Model:
// e_play runs command list nn (sim/output/ref/x6295_eNN_cmd.hex) on uut
// from a reset: the commands of cen c are made before it, a write as one
// bus cycle, an SS change on the pin, a reset as RESETn low for two clk,
// all without cen. After every cen it logs the chip's events in the
// model's order (ROM read while ROM_RD is high, sample while SAMPLE is
// high, busy when I0-I3 change) and compares them with the expected log
// (x6295_eNN_exp.hex). e_hi counts the cens with I4-I7 not 1111.
//-------------------------------------------------------------------------
reg [63:0] e_idx [0:15];
reg [63:0] e_cmd [0:4095];
reg [63:0] e_exp [0:16383];

integer e_nc;
integer e_nx;
integer e_cens;
integer e_ci;
integer e_n;
integer e_err;
integer e_hi;
reg     e_ss;
reg [3:0] e_busy;

reg [8*64-1:0] e_cf;
reg [8*64-1:0] e_ef;

task e_ev;
    input [63:0] w;
    begin
        if((e_n >= e_nx) || (e_exp[e_n] !== w)) begin
            e_err = e_err + 1;
            if(e_err <= 5) $display("  event %0d: model %h, chip %h", e_n, e_exp[e_n], w);
        end
        e_n = e_n + 1;
    end
endtask

task e_play;
    input integer nn;
    integer c;
    reg [3:0] op;
    reg [31:0] cc;
    begin
        e_nc = e_idx[nn - 1][63:48];
        e_nx = e_idx[nn - 1][47:32];
        e_cens = e_idx[nn - 1][31:1];
        e_ss = e_idx[nn - 1][0];
        $sformat(e_cf, "sim/output/ref/x6295_e%0d%0d_cmd.hex", nn / 10, nn % 10);
        $sformat(e_ef, "sim/output/ref/x6295_e%0d%0d_exp.hex", nn / 10, nn % 10);
        for(c = 0; c < 4096; c = c + 1) e_cmd[c] = {64{1'b1}};
        for(c = 0; c < 16384; c = c + 1) e_exp[c] = {64{1'b1}};
        $readmemh(e_cf, e_cmd);
        $readmemh(e_ef, e_exp);
        e_ci = 0;
        e_n = 0;
        e_err = 0;
        e_hi = 0;
        e_busy = 4'h0;
        pin_ss = e_ss;
        chip_reset();
        for(c = 0; c < e_cens; c = c + 1) begin
            while((e_ci < e_nc) && (e_cmd[e_ci][63:32] == c)) begin
                op = e_cmd[e_ci][31:28];
                if(op == 4'd1)
                    wr(e_cmd[e_ci][7:0]);
                else if(op == 4'd2)
                    pin_ss = e_cmd[e_ci][0];
                else if(op == 4'd3) begin
                    pin_rst_n = 1'b0;
                    clk_idle(2);
                    pin_rst_n = 1'b1;
                    clk_idle(1);
                end
                e_ci = e_ci + 1;
            end
            cen_tick();
            cc = c;
            if(u_rd) e_ev({cc, 4'd1, 10'h000, u_a});
            if(u_smp) e_ev({cc, 4'd2, u_dac, u_pcm});
            if(u_iout[3:0] !== e_busy) begin
                e_ev({cc, 4'd3, 24'h000000, u_iout[3:0]});
                e_busy = u_iout[3:0];
            end
            if(u_iout[7:4] !== 4'hF) e_hi = e_hi + 1;
        end
    end
endtask

task e_chk;
    input [8*96-1:0] tag;
    begin
        $sformat(nm, "%0s: %0d commands over %0d cens read", tag, e_nc, e_cens);
        check({31'h0, (e_nc > 0) && (e_cens > 0) && (e_cmd[e_nc - 1] !== {64{1'b1}}) &&
               (e_cmd[e_nc] === {64{1'b1}}) && (e_exp[e_nx - 1] !== {64{1'b1}})}, 32'h1, nm);
        $sformat(nm, "%0s: %0d events", tag, e_nx);
        check(e_n, e_nx, nm);
        $sformat(nm, "%0s: every ROM read, sample and busy change against the model (mismatches)", tag);
        check(e_err, 0, nm);
        $sformat(nm, "%0s: I4-I7 read 1111 on every cen (mismatches)", tag);
        check(e_hi, 0, nm);
    end
endtask

//=========================================================================
// Test Execution:
//=========================================================================
reg  [39:0] dvec [0:8191];
reg  [11:0] v_smp;
reg   [5:0] v_stp;
reg   [3:0] v_dat;
reg  [11:0] v_smpn;
reg   [5:0] v_stpn;
reg  [17:0] v_prod;
reg  [11:0] v_att;
reg  [15:0] v_dif;
integer     att_n [0:15];

initial begin
    //---------------------------------------------------------------------
    // Initialize Stimulus:
    //---------------------------------------------------------------------
    seed     = 32'h6295_2026;
    cen      = 1'b0;
    tb_ratio = 1;
    cen_no   = 0;
    nm       = "";

    // slot sequencer: SS high, no hold, no restart
    sq_rst     = 1'b0;
    sq_ss      = 1'b1;
    sq_hold    = 1'b0;
    sq_restart = 1'b0;
    sq_mon     = 1'b0;
    sq_mode    = 1'b1;
    sq_n       = 0;
    sq_c0      = 0;
    sq_bad     = 0;

    // command interface: bus idle, no channel busy
    hs_rst      = 1'b0;
    hs_cs_n     = 1'b1;
    hs_wr_n     = 1'b1;
    hs_rd_n     = 1'b1;
    hs_din      = 8'h00;
    hs_busy     = 4'h0;
    hs_take     = 1'b0;
    hs_take_stp = 1'b0;
    hs_gn       = 0;

    // synthesis arithmetic
    dc_stp  = 6'd0;
    dc_dat  = 4'h0;
    dc_smp  = 12'h000;
    dc_sgn  = 1'b0;
    dc_magi = 12'h000;
    dc_atti = 12'h000;
    dc_att  = 4'h0;

    // full chips: bus idle, SS high
    pin_rst_n = 1'b1;
    pin_cs_n  = 1'b1;
    pin_wr_n  = 1'b1;
    pin_rd_n  = 1'b1;
    pin_ss    = 1'b1;
    pin_i     = 8'h00;
    l_run     = 1'b0;
    lu_n      = 0;
    ls_n      = 0;
    ls_stall  = 0;
    s_wait    = 5'd0;

    att_n[0] = 32;
    att_n[1] = 22;
    att_n[2] = 16;
    att_n[3] = 11;
    att_n[4] = 8;
    att_n[5] = 6;
    att_n[6] = 4;
    att_n[7] = 3;
    att_n[8] = 2;
    for(i = 9; i < 16; i = i + 1) att_n[i] = 0;

    for(i = 0; i < 16; i = i + 1) e_idx[i] = 64'h0;
    $readmemh("sim/output/ref/x6295_e.hex", e_idx);
    $readmemh("sim/output/ref/x6295_testrom.hex", trom);
    for(i = 0; i < 8192; i = i + 1) dvec[i] = {40{1'b1}};
    $readmemh("sim/output/ref/x6295_dec.hex", dvec);

    total_tests  = 0;
    passed_tests = 0;
    failed_tests = 0;

    $display("============================================================");
    $display("  tb_x6295 - OKI MSM6295 Comprehensive Testbench");
    $display("============================================================");

    // full-chip pins before the first clk, checked in Section F.1
    #1;
    pu_iout = u_iout;
    pu_ioe = u_ioe;
    pu_a = u_a;
    pu_rd = u_rd;
    pu_dac = u_dac;
    pu_pcm = u_pcm;
    pu_smp = u_smp;

    //=====================================================================
    // SEQ SECTION A.1: Power-up Values
    //=====================================================================
    $display("\n=== SEQ SECTION A.1: Power-up Values ===\n");

    check({26'h0, sq_slot}, 32'h0, "A.1 power-up slot = 0");
    check({31'h0, sq_end}, 32'h0, "A.1 power-up: no slot end without cen");
    check({29'h0, seq_uut.sub}, 32'h0, "A.1 power-up: no cen taken in the slot");

    //=====================================================================
    // SEQ SECTION A.2: Slots, SS High
    // A slot ends on every 4th cen; slots 0-32 in turn, 132 cens per
    // sample.
    //=====================================================================
    $display("\n=== SEQ SECTION A.2: Slots, SS High ===\n");

    sq_ss = 1'b1;
    sq_mode = 1'b1;
    sq_n = 0;
    sq_bad = 0;
    sq_c0 = cen_no;
    sq_mon = 1'b1;
    cen_wait(3 * 132);
    sq_mon = 1'b0;
    check(sq_n, 99, "A.2 SS high: 99 slot ends over 396 cens (3 samples)");
    check(sq_bad, 0, "A.2 SS high: each end on the 4th cen of its slot, slots 0-32 in turn (mismatches)");
    check({26'h0, sq_slot}, 32'h0, "A.2 SS high: slot 0 after three samples");

    //=====================================================================
    // SEQ SECTION A.3: Slots, SS Low
    //=====================================================================
    $display("\n=== SEQ SECTION A.3: Slots, SS Low ===\n");

    sq_ss = 1'b0;
    sq_mode = 1'b0;
    sq_n = 0;
    sq_bad = 0;
    sq_c0 = cen_no;
    sq_mon = 1'b1;
    cen_wait(3 * 165);
    sq_mon = 1'b0;
    check(sq_n, 99, "A.3 SS low: 99 slot ends over 495 cens (3 samples)");
    check(sq_bad, 0, "A.3 SS low: each end on the 5th cen of its slot, slots 0-32 in turn (mismatches)");
    check({26'h0, sq_slot}, 32'h0, "A.3 SS low: slot 0 after three samples");

    //=====================================================================
    // SEQ SECTION A.4: Clk without Cen
    //=====================================================================
    $display("\n=== SEQ SECTION A.4: Clk without Cen ===\n");

    cen_wait(7);
    tmp32 = {23'h0, seq_uut.sub, sq_slot};
    errs = 0;
    for(i = 0; i < 40; i = i + 1) begin
        @(posedge clk);
        #1;
        if(sq_end || ({23'h0, seq_uut.sub, sq_slot} !== tmp32)) errs = errs + 1;
    end
    check(errs, 0, "A.4 40 clk without cen: slot and count held, no slot end (mismatches)");

    //=====================================================================
    // SEQ SECTION A.5: SS Changed Inside a Slot
    // The end comes on the first cen taken with n - 1 cens before it, n
    // from SS at that cen.
    //=====================================================================
    $display("\n=== SEQ SECTION A.5: SS Changed Inside a Slot ===\n");

    for(i = 0; i < 5; i = i + 1) begin
        sq_rst = 1'b1;
        sq_ss = 1'b0;
        clk_idle(1);
        sq_rst = 1'b0;
        cen_wait(i);
        sq_ss = 1'b1;
        cnt = 0;
        while(sq_slot == 6'd0 && cnt < 10) begin
            cen_tick();
            cnt = cnt + 1;
        end
        $sformat(nm, "A.5 SS low to high after %0d cens of a slot: the slot ends after %0d more cens", i, (i >= 3) ? 1 : 4 - i);
        check(cnt, (i >= 3) ? 1 : 4 - i, nm);
    end
    for(i = 0; i < 4; i = i + 1) begin
        sq_rst = 1'b1;
        sq_ss = 1'b1;
        clk_idle(1);
        sq_rst = 1'b0;
        cen_wait(i);
        sq_ss = 1'b0;
        cnt = 0;
        while(sq_slot == 6'd0 && cnt < 10) begin
            cen_tick();
            cnt = cnt + 1;
        end
        $sformat(nm, "A.5 SS high to low after %0d cens of a slot: the slot ends after %0d more cens", i, 5 - i);
        check(cnt, 5 - i, nm);
    end

    //=====================================================================
    // SEQ SECTION A.6: ROM Hold
    // hold high at the slot's last cen keeps it from ending; the slot ends
    // on the first cen after hold drops.
    //=====================================================================
    $display("\n=== SEQ SECTION A.6: ROM Hold ===\n");

    sq_rst = 1'b1;
    sq_ss = 1'b1;
    clk_idle(1);
    sq_rst = 1'b0;
    cen_wait(3);
    sq_hold = 1'b1;
    errs = 0;
    for(i = 0; i < 12; i = i + 1) begin
        cen = 1'b1;
        #1;
        if(sq_end) errs = errs + 1;
        @(posedge clk);
        #1 cen = 1'b0;
    end
    check(errs, 0, "A.6 hold high: no slot end over 12 cens");
    check({23'h0, seq_uut.sub, sq_slot}, {23'h0, 3'd3, 6'd0}, "A.6 hold high: slot 0 at its last count");
    sq_hold = 1'b0;
    cen = 1'b1;
    #1;
    tmp32 = {31'h0, sq_end};
    @(posedge clk);
    #1 cen = 1'b0;
    check(tmp32, 32'h1, "A.6 hold low: the next cen ends the slot");
    check({26'h0, sq_slot}, 32'h1, "A.6 slot 1 follows");
    sq_hold = 1'b1;
    cen_wait(2);
    check({23'h0, seq_uut.sub, sq_slot}, {23'h0, 3'd2, 6'd1}, "A.6 hold high before the last count: the count runs on");
    sq_hold = 1'b0;

    //=====================================================================
    // SEQ SECTION A.7: Reset
    //=====================================================================
    $display("\n=== SEQ SECTION A.7: Reset ===\n");

    cen_wait(50);
    sq_rst = 1'b1;
    cen_tick();
    check({23'h0, seq_uut.sub, sq_slot}, 32'h0, "A.7 reset on a cen: slot 0, count 0");
    sq_rst = 1'b0;
    sq_mode = 1'b1;
    sq_n = 0;
    sq_bad = 0;
    sq_c0 = cen_no;
    sq_mon = 1'b1;
    cen_wait(132);
    sq_mon = 1'b0;
    check(sq_n, 33, "A.7 after reset: 33 slot ends in the next 132 cens");
    check(sq_bad, 0, "A.7 after reset: ends on every 4th cen from the reset (mismatches)");

    //=====================================================================
    // SEQ SECTION A.8: Restart
    // restart makes the slot in progress slot 18 and keeps the count; the
    // 15th slot end after it ends slot 32. On the cen that ends a slot,
    // slot 18 starts with no cen taken.
    //=====================================================================
    $display("\n=== SEQ SECTION A.8: Restart ===\n");

    sq_rst = 1'b1;
    sq_ss = 1'b1;
    clk_idle(1);
    sq_rst = 1'b0;
    cen_wait(4 * 5 + 2);
    sq_restart = 1'b1;
    clk_idle(1);
    sq_restart = 1'b0;
    check({23'h0, seq_uut.sub, sq_slot}, {23'h0, 3'd2, 6'd18}, "A.8 restart without cen in slot 5 after 2 cens: slot 18, the count kept");
    cnt = 0;
    while(sq_slot != 6'd0 && cnt < 100) begin
        cen_tick();
        cnt = cnt + 1;
    end
    check(cnt, 58, "A.8 the 15th slot end after the restart ends slot 32: 2 + 14 x 4 cens");
    cen_wait(3);
    sq_restart = 1'b1;
    cen_tick();
    sq_restart = 1'b0;
    check({23'h0, seq_uut.sub, sq_slot}, {23'h0, 3'd0, 6'd18}, "A.8 restart on the cen that ends slot 0: slot 18, no cen taken");
    cnt = 0;
    while(sq_slot == 6'd18 && cnt < 10) begin
        cen_tick();
        cnt = cnt + 1;
    end
    check(cnt, 4, "A.8 slot 18 then takes its 4 cens");

    //=====================================================================
    // HOST SECTION B.1: Power-up Values
    //=====================================================================
    $display("\n=== HOST SECTION B.1: Power-up Values ===\n");

    check({31'h0, hs_go}, 32'h0, "B.1 power-up: no start pending");
    check({28'h0, hs_stp}, 32'h0, "B.1 power-up: no stop pending");
    check({31'h0, hs_go_new}, 32'h0, "B.1 power-up: no go_new");
    check({31'h0, hs_uut.first}, 32'h0, "B.1 power-up: no phrase byte taken");
    check({24'h0, hs_dout}, 32'hF0, "B.1 power-up read: F0H (no channel busy)");
    check({31'h0, hs_doe}, 32'h0, "B.1 power-up: I0-I3 not driven");

    //=====================================================================
    // HOST SECTION B.2: Start
    // 85H then 3AH: phrase 5, channels 1 and 2, attenuation AH.
    //=====================================================================
    $display("\n=== HOST SECTION B.2: Start ===\n");

    hs_write(8'h85);
    check({31'h0, hs_uut.first}, 32'h1, "B.2 85H: phrase byte taken");
    check({31'h0, hs_go}, 32'h0, "B.2 85H: no start yet (synthesis waits for the second byte)");
    hs_gn = 0;
    hs_write(8'h3A);
    check({31'h0, hs_go}, 32'h1, "B.2 3AH: start pending");
    check(hs_gn, 1, "B.2 3AH: go_new for one clk, at the WR rising edge");
    check({28'h0, hs_mask}, 32'h3, "B.2 3AH: channels 1 and 2 (D5-D4)");
    check({25'h0, hs_phr}, 32'h05, "B.2 3AH: phrase 5");
    check({28'h0, hs_att}, 32'hA, "B.2 3AH: attenuation AH (D3-D0)");
    check({31'h0, hs_uut.first}, 32'h0, "B.2 3AH: the next byte is a new command");
    hs_takeit();
    check({31'h0, hs_go}, 32'h0, "B.2 take: no start pending");

    //=====================================================================
    // HOST SECTION B.3: Every Channel Mask
    //=====================================================================
    $display("\n=== HOST SECTION B.3: Every Channel Mask ===\n");

    errs = 0;
    for(i = 0; i < 16; i = i + 1) begin
        hs_write(8'h80 | (i * 7 + 1));
        hs_gn = 0;
        hs_write({i[3:0], 4'h0} | (i ^ 4'h5));
        if(hs_go !== (i != 0)) errs = errs + 1;
        if(hs_gn != ((i != 0) ? 1 : 0)) errs = errs + 1;
        if((i != 0) && ({hs_mask, hs_phr, hs_att} !== {i[3:0], i[6:0] * 7'd7 + 7'd1, i[3:0] ^ 4'h5})) errs = errs + 1;
        if(hs_uut.first !== 1'b0) errs = errs + 1;
        hs_takeit();
    end
    check(errs, 0, "B.3 second byte masks 0-F: start and go_new for any channel bit, none for 0, its phrase and attenuation (mismatches)");

    //=====================================================================
    // HOST SECTION B.4: Stops
    //=====================================================================
    $display("\n=== HOST SECTION B.4: Stops ===\n");

    errs = 0;
    for(i = 0; i < 16; i = i + 1) begin
        hs_write({1'b0, i[3:0], i[2:0]});
        if(hs_stp !== i[3:0]) errs = errs + 1;
        if((hs_go !== 1'b0) || (hs_uut.first !== 1'b0)) errs = errs + 1;
        hs_takeit();
        if(hs_stp !== i[3:0]) errs = errs + 1;
        hs_takestp();
        if(hs_stp !== 4'h0) errs = errs + 1;
    end
    check(errs, 0, "B.4 stop bytes: D6-D3 name channels 4-1, D2-D0 ignored, kept over take, cleared by take_stp (mismatches)");
    hs_write(8'h08);
    hs_write(8'h40);
    check({28'h0, hs_stp}, 32'h9, "B.4 stops accumulate: 08H then 40H = channels 1 and 4");
    hs_takestp();

    //=====================================================================
    // HOST SECTION B.5: Second Byte with D7 High
    //=====================================================================
    $display("\n=== HOST SECTION B.5: Second Byte with D7 High ===\n");

    hs_write(8'h91);
    hs_write(8'hA3);
    check({31'h0, hs_go}, 32'h1, "B.5 91H, A3H: A3H is the second byte: start pending");
    check({21'h0, hs_mask, hs_phr}, {21'h0, 4'hA, 7'h11}, "B.5 channels 4 and 2, phrase 11H");
    hs_write(8'h10);
    check({28'h0, hs_stp}, 32'h2, "B.5 the next byte (10H) is a stop of channel 2");
    hs_takeit();
    hs_takestp();

    //=====================================================================
    // HOST SECTION B.6: A Start Replacing a Pending One
    //=====================================================================
    $display("\n=== HOST SECTION B.6: A Start Replacing a Pending One ===\n");

    hs_gn = 0;
    hs_write(8'h81);
    hs_write(8'h11);
    hs_write(8'hFF);
    hs_write(8'h80);
    check({31'h0, hs_go}, 32'h1, "B.6 two starts before take: start pending");
    check(hs_gn, 2, "B.6 go_new for each start (the later one's 15 slots counted again)");
    check({hs_mask, hs_phr, hs_att, 17'h0}, {4'h8, 7'h7F, 4'h0, 17'h0}, "B.6 the later start's channel, phrase and attenuation");
    hs_takeit();

    //=====================================================================
    // HOST SECTION B.7: Write on the Clk of a Take
    //=====================================================================
    $display("\n=== HOST SECTION B.7: Write on the Clk of a Take ===\n");

    hs_write(8'h83);
    hs_cs_n = 1'b0;
    clk_idle(1);
    hs_wr_n = 1'b0;
    hs_din = 8'h42;
    clk_idle(2);
    hs_wr_n = 1'b1;
    hs_take = 1'b1;
    clk_idle(1);
    hs_take = 1'b0;
    hs_cs_n = 1'b1;
    clk_idle(1);
    check({31'h0, hs_go}, 32'h1, "B.7 second byte ends on the clk of take: the start stays pending");
    check({hs_mask, hs_phr, hs_att, 17'h0}, {4'h4, 7'h03, 4'h2, 17'h0}, "B.7 its channel, phrase and attenuation");
    hs_takeit();
    hs_write(8'h18);
    hs_cs_n = 1'b0;
    clk_idle(1);
    hs_wr_n = 1'b0;
    hs_din = 8'h20;
    clk_idle(2);
    hs_wr_n = 1'b1;
    hs_take_stp = 1'b1;
    clk_idle(1);
    hs_take_stp = 1'b0;
    hs_cs_n = 1'b1;
    clk_idle(1);
    check({28'h0, hs_stp}, 32'h4, "B.7 stop ending on the clk of take_stp: kept (channel 3), the earlier one taken");
    hs_takestp();

    //=====================================================================
    // HOST SECTION B.8: Write Strobe
    //=====================================================================
    $display("\n=== HOST SECTION B.8: Write Strobe ===\n");

    hs_cs_n = 1'b0;
    clk_idle(1);
    hs_wr_n = 1'b0;
    hs_din = 8'h55;
    clk_idle(1);
    hs_din = 8'h85;
    clk_idle(2);
    check({31'h0, hs_uut.first}, 32'h0, "B.8 WR low: nothing taken until it rises");
    hs_wr_n = 1'b1;
    hs_din = 8'h12;
    clk_idle(1);
    check({24'h0, hs_uut.first, hs_uut.phr_q}, {24'h0, 1'b1, 7'h05}, "B.8 WR rising: the byte on the bus while low (85H), not after");
    hs_cs_n = 1'b1;
    clk_idle(1);
    hs_wr_n = 1'b0;
    hs_din = 8'h1F;
    clk_idle(3);
    hs_wr_n = 1'b1;
    clk_idle(2);
    check({31'h0, hs_go}, 32'h0, "B.8 WR low with CS high: ignored");
    hs_cs_n = 1'b0;
    hs_wr_n = 1'b0;
    hs_din = 8'h1F;
    clk_idle(2);
    hs_cs_n = 1'b1;
    clk_idle(1);
    check({31'h0, hs_go, hs_mask}, {27'h0, 1'b1, 4'h1}, "B.8 CS rising before WR: the byte (1FH) is taken");
    hs_wr_n = 1'b1;
    clk_idle(2);
    hs_takeit();
    hs_rd_n = 1'b0;
    hs_write(8'h50);
    hs_rd_n = 1'b1;
    check({28'h0, hs_stp}, 32'hA, "B.8 RD low during a write: the write is taken (stop of channels 4 and 2)");
    hs_takestp();

    //=====================================================================
    // HOST SECTION B.9: Busy Read
    //=====================================================================
    $display("\n=== HOST SECTION B.9: Busy Read ===\n");

    errs = 0;
    for(i = 0; i < 16; i = i + 1) begin
        hs_busy = i;
        #1;
        if(hs_dout !== {4'hF, i[3:0]}) errs = errs + 1;
    end
    check(errs, 0, "B.9 I0-I3 = busy of channels 1-4, I4-I7 = 1111 (mismatches)");
    errs = 0;
    for(i = 0; i < 8; i = i + 1) begin
        hs_cs_n = i[0];
        hs_rd_n = i[1];
        hs_wr_n = i[2];
        #1;
        if(hs_doe !== (!i[0] && !i[1])) errs = errs + 1;
    end
    check(errs, 0, "B.9 output enable = CS and RD low, whatever WR (mismatches)");
    hs_cs_n = 1'b1;
    hs_rd_n = 1'b1;
    hs_wr_n = 1'b1;
    hs_busy = 4'h0;
    clk_idle(1);

    //=====================================================================
    // HOST SECTION B.10: Reset
    //=====================================================================
    $display("\n=== HOST SECTION B.10: Reset ===\n");

    hs_write(8'h08);
    hs_write(8'h82);
    hs_write(8'h70);
    hs_write(8'h83);
    hs_rst = 1'b1;
    clk_idle(1);
    hs_rst = 1'b0;
    check({29'h0, hs_go, hs_uut.first, |hs_stp}, 32'h0, "B.10 reset: start, stops and the phrase byte dropped");
    hs_write(8'h40);
    check({28'h0, hs_stp}, 32'h8, "B.10 after reset a byte with D7 low is a stop");
    hs_takestp();

    //=====================================================================
    // DECODE SECTION C.1: Every Width Index and Code
    // 49 indexes x 16 codes x 9 values against the model's vectors
    // (sim/output/ref/x6295_dec.hex): the new value and index.
    //=====================================================================
    $display("\n=== DECODE SECTION C.1: Every Width Index and Code ===\n");

    errs = 0;
    err2 = 0;
    cnt = 0;
    for(i = 0; i < 8192; i = i + 1) begin
        if(dvec[i] !== {40{1'b1}}) begin
            {v_smp, v_stp, v_dat, v_smpn, v_stpn} = dvec[i];
            dc_stp = v_stp;
            dc_dat = v_dat;
            #1;
            dc_smp = v_smp;
            dc_sgn = v_dat[3];
            dc_magi = dc_mag;
            #1;
            if(dc_smpn !== v_smpn) begin
                errs = errs + 1;
                if(errs <= 5) $display("  index %0d code %h value %h: model %h, decode %h", v_stp, v_dat, v_smp, v_smpn, dc_smpn);
            end
            if(dc_stpn !== v_stpn) err2 = err2 + 1;
            cnt = cnt + 1;
        end
    end
    check(cnt, 49 * 16 * 9, "C.1 vectors read: 49 x 16 x 9");
    check(errs, 0, "C.1 new value of every index, code and value against the model (mismatches)");
    check(err2, 0, "C.1 new width index of every index and code against the model (mismatches)");

    //=====================================================================
    // DECODE SECTION C.2: Top Width Entry and Index Limits
    //=====================================================================
    $display("\n=== DECODE SECTION C.2: Top Width Entry and Index Limits ===\n");

    dc_stp = 6'd48;
    dc_dat = 4'h0;
    #1;
    check({20'h0, dc_mag}, 32'd194, "C.2 index 48, code 0: 1552 / 8 = 194 (entry 48 = 1552)");
    dc_dat = 4'h4;
    #1;
    check({20'h0, dc_mag}, 32'd1746, "C.2 index 48, code 4: 1552 + 194");
    dc_dat = 4'h7;
    #1;
    check({20'h0, dc_mag}, 32'd2910, "C.2 index 48, code 7: 1552 + 776 + 388 + 194");
    check({26'h0, dc_stpn}, 32'd48, "C.2 index 48, code 7: the index stays at 48");
    dc_stp = 6'd47;
    #1;
    check({26'h0, dc_stpn}, 32'd48, "C.2 index 47, code 7 (+8): held at 48");
    dc_stp = 6'd0;
    dc_dat = 4'h3;
    #1;
    check({26'h0, dc_stpn}, 32'd0, "C.2 index 0, code 3 (-1): held at 0");
    dc_dat = 4'h0;
    #1;
    check({20'h0, dc_mag}, 32'd2, "C.2 index 0, code 0: 16 / 8 = 2");
    dc_smp = 12'h7F0;
    dc_sgn = 1'b0;
    dc_magi = 12'd2910;
    #1;
    check({20'h0, dc_smpn}, 32'h7FF, "C.2 7F0H + 2910: held at +2047");
    dc_smp = 12'h810;
    dc_sgn = 1'b1;
    #1;
    check({20'h0, dc_smpn}, 32'h800, "C.2 -2032 - 2910: held at -2048");

    //=====================================================================
    // DECODE SECTION C.3: Attenuation
    // Every 12-bit value at every code against (value x n) / 32 rounded
    // down, n = 32 22 16 11 8 6 4 3 2 for codes 0-8 and 0 for 9-F.
    //=====================================================================
    $display("\n=== DECODE SECTION C.3: Attenuation ===\n");

    errs = 0;
    for(i = 0; i < 16; i = i + 1) begin
        dc_att = i;
        for(j = 0; j < 4096; j = j + 1) begin
            dc_atti = j;
            #1;
            v_prod = $signed({{6{dc_atti[11]}}, dc_atti}) * att_n[i];
            v_att = v_prod[16:5];
            if(dc_atto !== v_att) begin
                errs = errs + 1;
                if(errs <= 5) $display("  code %0d value %h: expected %h, got %h", i, j, v_att, dc_atto);
            end
        end
    end
    check(errs, 0, "C.3 every value at every code: (value x n) / 32 rounded down (mismatches over 65536)");
    dc_att = 4'h0;
    dc_atti = 12'h800;
    #1;
    check({20'h0, dc_atto}, 32'h800, "C.3 code 0 passes -2048 unchanged");
    dc_att = 4'h8;
    dc_atti = 12'h7FF;
    #1;
    check({20'h0, dc_atto}, 32'h07F, "C.3 code 8 (-24 dB): 2047 x 2 / 32 = 127");
    dc_att = 4'h5;
    dc_atti = 12'hFFF;
    #1;
    check({20'h0, dc_atto}, 32'hFFF, "C.3 code 5: -1 x 6 / 32 rounds down to -1");
    dc_att = 4'h9;
    dc_atti = 12'h7FF;
    #1;
    check({20'h0, dc_atto}, 32'h000, "C.3 code 9 (not listed): 0");

    //=====================================================================
    // CHIP SECTION D.1: Power-up Outputs and the Sample Period
    //=====================================================================
    $display("\n=== CHIP SECTION D.1: Power-up Outputs and the Sample Period ===\n");

    tb_ratio = 1;
    pin_ss = 1'b1;
    chip_reset();
    check({20'h0, u_dac}, 32'h800, "D.1 reset: DAC 800H (no sound)");
    check({16'h0, u_pcm}, 32'h0, "D.1 reset: PCM 0");
    check({28'h0, u_iout[3:0]}, 32'h0, "D.1 reset: no channel busy");
    d_start();
    run_to(132 * 4);
    errs = 0;
    for(i = 0; i < d_ns; i = i + 1)
        if((d_sc[i] != 131 + 132 * i) || (d_sp[i] !== 16'h0000) || (d_sd[i] !== 12'h800)) errs = errs + 1;
    check(d_ns, 4, "D.1 SS high: 4 samples in 528 cens");
    check(errs, 0, "D.1 SS high: a sample at cen 131 + 132 s, PCM 0, DAC 800H (mismatches)");
    check(d_nr, 0, "D.1 idle: no ROM read");
    pin_ss = 1'b0;
    chip_reset();
    d_start();
    run_to(165 * 4);
    errs = 0;
    for(i = 0; i < d_ns; i = i + 1)
        if(d_sc[i] != 164 + 165 * i) errs = errs + 1;
    check(d_ns, 4, "D.1 SS low: 4 samples in 660 cens");
    check(errs, 0, "D.1 SS low: a sample at cen 164 + 165 s (mismatches)");

    //=====================================================================
    // CHIP SECTION D.2: A Start Slot by Slot
    // Phrase 1 on channel 1 before cen 0, SS high: every channel is idle,
    // so the second byte makes the slot in progress slot 18. The six table
    // bytes 008H-00DH are read at the next six slot ends (cens 3-23); the
    // 15th (the end of slot 32, cen 59) is the take: busy. The data byte
    // 00800H is read at the end of slot 0 (cen 63) and again a sample
    // later (cen 195, the low nibble).
    //=====================================================================
    $display("\n=== CHIP SECTION D.2: A Start Slot by Slot ===\n");

    pin_ss = 1'b1;
    chip_reset();
    wr(8'h81);
    wr(8'h10);
    check({26'h0, uut.u_seq.slot}, 32'd18, "D.2 second byte with every channel idle: slot 18");
    d_start();
    run_to(900);
    check(d_bc[0], 59, "D.2 busy rises at cen 59, the take at the end of slot 32 (15 slots after the second byte)");
    check({28'h0, d_bv[0]}, 32'h1, "D.2 busy: channel 1");
    errs = 0;
    for(i = 0; i < 6; i = i + 1)
        if((d_ra[i] !== 18'h00008 + i) || (d_rc[i] != 3 + 4 * i)) errs = errs + 1;
    check(errs, 0, "D.2 table reads 008H-00DH at cens 3-23, one per slot (mismatches)");
    check({14'h0, d_ra[6]}, 32'h00800, "D.2 first data read: 00800H, the start address");
    check(d_rc[6], 63, "D.2 first data read at cen 63, the end of slot 0");
    check({14'h0, d_ra[7]}, 32'h00800, "D.2 the next sample reads the same byte (low nibble)");
    check(d_rc[7], 195, "D.2 second data read at cen 195");

    //=====================================================================
    // CHIP SECTION D.3: First Samples and the End
    // Phrase 1 plays ACH, the byte before its stop address (00801H, not
    // played): A (-2) from 0 at index 0 gives -10, out at cen 191, 48
    // slots after the second byte; C (-4) at index 0 gives -10 - 18 = -28,
    // out at cen 323; busy falls 3 slots and 2 cens later (cen 337, 2 cens
    // into slot 3 of channel 1's next window). The value is held for two
    // more samples (cens 455 and 587), then 0.
    //=====================================================================
    $display("\n=== CHIP SECTION D.3: First Samples and the End ===\n");

    check({31'h0, (d_sc[0] == 59) && (d_sp[0] === 16'h0000)}, 32'h1, "D.3 the take's sample at cen 59: PCM 0");
    check(d_sc[1], 191, "D.3 the first decoded sample out at cen 191 (48 slots after the second byte)");
    check({16'h0, d_sp[1]}, 32'hFFD8, "D.3 first sample: -10, PCM -40");
    check({20'h0, d_sd[1]}, 32'h7F6, "D.3 first sample: DAC 7F6H");
    check(d_sc[2], 323, "D.3 the second sample out at cen 323");
    check({16'h0, d_sp[2]}, 32'hFF90, "D.3 second sample: -28, PCM -112");
    check({20'h0, d_sd[2]}, 32'h7E4, "D.3 second sample: DAC 7E4H");
    check(d_bc[1], 337, "D.3 busy falls at cen 337, 3 slots and 2 cens after the last value");
    check({28'h0, d_bv[1]}, 32'h0, "D.3 no channel busy");
    check({d_sp[3], d_sp[4]}, {16'hFF90, 16'hFF90}, "D.3 the last value held at cens 455 and 587");
    check({16'h0, d_sp[5]}, 32'h0000, "D.3 after the tail: PCM 0");
    check({20'h0, d_sd[5]}, 32'h800, "D.3 after the tail: DAC 800H");
    check(d_nr, 8, "D.3 eight ROM reads in all: the stop byte is not read");

    //=====================================================================
    // CHIP SECTION D.4: Each Channel's Window
    // Phrase 1 on channel 2, 3 and 4 alone: the same restart, table reads
    // and take; the data read at the end of slot 8w (cen 63 + 32w), the
    // first value at cen 191 for each.
    //=====================================================================
    $display("\n=== CHIP SECTION D.4: Each Channel's Window ===\n");

    for(k = 1; k < 4; k = k + 1) begin
        chip_reset();
        wr(8'h81);
        wr(8'h10 << k);
        d_start();
        run_to(400);
        errs = 0;
        for(i = 0; i < 6; i = i + 1)
            if((d_ra[i] !== 18'h00008 + i) || (d_rc[i] != 3 + 4 * i)) errs = errs + 1;
        if((d_bc[0] != 59) || (d_bv[0] !== (4'h1 << k))) errs = errs + 1;
        if((d_ra[6] !== 18'h00800) || (d_rc[6] != 63 + 32 * k)) errs = errs + 1;
        if((d_sc[1] != 191) || (d_sp[1] !== 16'hFFD8)) errs = errs + 1;
        $sformat(nm, "D.4 channel %0d: busy at cen 59, table reads at cens 3-23, data read at slot %0d, first value at cen 191 (mismatches)",
                 k + 1, 8 * k);
        check(errs, 0, nm);
    end

    //=====================================================================
    // CHIP SECTION D.5: Slow ROM
    // uuts takes each byte 12 clk after the read starts, so slots wait; its
    // samples are the same as uut's, later.
    //=====================================================================
    $display("\n=== CHIP SECTION D.5: Slow ROM ===\n");

    chip_reset();
    lu_n = 0;
    ls_n = 0;
    ls_stall = 0;
    l_run = 1'b1;
    wr(8'h82);
    wr(8'h10);
    wr(8'h85);
    wr(8'h24);
    cen_wait(132 * 400);
    l_run = 1'b0;
    errs = 0;
    n = (ls_n < lu_n) ? ls_n : lu_n;
    if(n > 1024) n = 1024;
    for(i = 0; i < n; i = i + 1)
        if(ls_pcm[i] !== lu_pcm[i]) errs = errs + 1;
    check({31'h0, ls_stall > 0}, 32'h1, "D.5 the slow ROM holds slot ends");
    check({31'h0, ls_n < lu_n}, 32'h1, "D.5 the slow ROM gives fewer samples in the same cens");
    check({31'h0, n >= 250}, 32'h1, "D.5 at least 250 samples compared");
    check(errs, 0, "D.5 every sample of the slow ROM equals the fast ROM's, in order (mismatches)");
    errs = 0;
    for(i = 0; i < n; i = i + 1)
        if(lu_pcm[i] !== 16'h0000) errs = errs + 1;
    check({31'h0, errs > 100}, 32'h1, "D.5 the phrases play (non-zero samples)");

    //=====================================================================
    // CHIP SECTION D.6: Stop
    // Phrase 2 on channel 1, stopped before cen 1000: the stop is taken at
    // the end of the sample (cen 1115) [p.15], busy falls 3 slots and 2
    // cens later (cen 1129); channel 1's value of that sample, made in its
    // window before, is output, the samples after are 0.
    //=====================================================================
    $display("\n=== CHIP SECTION D.6: Stop ===\n");

    chip_reset();
    wr(8'h82);
    wr(8'h10);
    d_start();
    run_to(1000);
    wr(8'h08);
    run_to(1400);
    check(d_bc[1], 1129, "D.6 stop before cen 1000: taken at cen 1115, the end of the sample; busy falls at cen 1129");
    errs = 0;
    t0 = -1;
    for(i = 0; i < d_ns; i = i + 1) begin
        if(d_sc[i] == 1115) t0 = i;
        if((d_sc[i] > 1115) && (d_sp[i] !== 16'h0000)) errs = errs + 1;
    end
    check(errs, 0, "D.6 every sample after cen 1115 is 0 (mismatches)");
    check({31'h0, (t0 >= 0) && (d_sp[t0] !== 16'h0000)}, 32'h1, "D.6 the sample at cen 1115, made before the stop is taken, plays");

    //=====================================================================
    // CHIP SECTION D.7: Attenuation
    // Phrase 1 with code 4 (8 / 32): -10 x 8 / 32 = -2.5, rounded down to
    // -3 (PCM -12); -28 x 8 / 32 = -7 (PCM -28).
    //=====================================================================
    $display("\n=== CHIP SECTION D.7: Attenuation ===\n");

    chip_reset();
    wr(8'h81);
    wr(8'h14);
    d_start();
    run_to(700);
    check({16'h0, d_sp[1]}, 32'hFFF4, "D.7 code 4: first sample -3, PCM -12");
    check({16'h0, d_sp[2]}, 32'hFFE4, "D.7 code 4: second sample -7, PCM -28");
    check({20'h0, d_sd[1]}, 32'h7FD, "D.7 code 4: DAC 7FDH");

    //=====================================================================
    // CHIP SECTION D.8: Start Equal to the Stop
    // Phrase 6 (start and stop 00A80H) on channel 1: its six table reads
    // (030H-035H) and no data read; busy from the take (cen 59) to 3 slots
    // and 2 cens after the end of the next sample (cen 205); every sample 0.
    //=====================================================================
    $display("\n=== CHIP SECTION D.8: Start Equal to the Stop ===\n");

    chip_reset();
    wr(8'h86);
    wr(8'h10);
    d_start();
    run_to(700);
    errs = 0;
    for(i = 0; i < 6; i = i + 1)
        if(d_ra[i] !== 18'h00030 + i) errs = errs + 1;
    check(errs, 0, "D.8 table reads 030H-035H (mismatches)");
    check(d_nr, 6, "D.8 no data read");
    check(d_bc[0], 59, "D.8 busy at cen 59, the take");
    check(d_bc[1], 205, "D.8 not busy at cen 205, 14 cens after the end of the next sample");
    errs = 0;
    for(i = 0; i < d_ns; i = i + 1)
        if(d_sp[i] !== 16'h0000) errs = errs + 1;
    check(errs, 0, "D.8 every sample 0 (mismatches)");

    //=====================================================================
    // CHIP SECTION D.9: A Start While a Channel Plays
    // Phrase 2 on channel 1 from idle, then phrase 1 on channel 2 before
    // cen 600 (slot 3): no restart. Its table reads at the six slot ends
    // from cen 603, the take at the 15th (cen 659, slot 17): busy. Channel
    // 2 waits for its window: its data read at the end of slot 8 (cen
    // 755), its first value out at the end of that sample (cen 851), within
    // 2 samples + 15 slots of the second byte [p.15]. Its values are the
    // samples less those of channel 1 alone: -40 at cen 851, -112 at 983,
    // held at 1115 and 1247, then 0; its busy falls at cen 1029, 2 cens into
    // slot 3 of its next window.
    //=====================================================================
    $display("\n=== CHIP SECTION D.9: A Start While a Channel Plays ===\n");

    chip_reset();
    wr(8'h82);
    wr(8'h10);
    d_start();
    run_to(1400);
    for(i = 0; i < d_ns; i = i + 1) d_rp[i] = d_sp[i];
    t1 = d_ns;
    chip_reset();
    wr(8'h82);
    wr(8'h10);
    d_start();
    run_to(600);
    wr(8'h81);
    wr(8'h20);
    check({26'h0, uut.u_seq.slot}, 32'd3, "D.9 second byte with channel 1 busy: no restart (slot 3)");
    run_to(1400);
    check(d_bc[1], 659, "D.9 busy rises at cen 659, the 15th slot end after the second byte");
    check({28'h0, d_bv[1]}, 32'h3, "D.9 busy: channels 1 and 2");
    errs = 0;
    t0 = -1;
    for(i = 6; i < d_nr; i = i + 1)
        if((t0 < 0) && (d_ra[i] === 18'h00008)) t0 = i;
    for(i = 0; i < 6; i = i + 1)
        if((t0 < 0) || (d_ra[t0 + i] !== 18'h00008 + i) || (d_rc[t0 + i] != 603 + 4 * i)) errs = errs + 1;
    check(errs, 0, "D.9 table reads 008H-00DH at cens 603-623 (mismatches)");
    t0 = -1;
    for(i = 0; i < d_nr; i = i + 1)
        if((t0 < 0) && (d_ra[i] === 18'h00800)) t0 = i;
    check({31'h0, (t0 >= 0) && (d_rc[t0] == 755)}, 32'h1, "D.9 channel 2's first data read (00800H) at cen 755, the end of slot 8");
    errs = 0;
    for(i = 0; i < d_ns; i = i + 1) begin
        v_dif = d_sp[i] - d_rp[i];
        if((i >= t1) || (d_sc[i] != 59 + 132 * i)) errs = errs + 1;
        else if((d_sc[i] == 851) && (v_dif !== 16'hFFD8)) errs = errs + 1;
        else if(((d_sc[i] == 983) || (d_sc[i] == 1115) || (d_sc[i] == 1247)) && (v_dif !== 16'hFF90)) errs = errs + 1;
        else if(((d_sc[i] < 851) || (d_sc[i] > 1247)) && (v_dif !== 16'h0000)) errs = errs + 1;
    end
    check(errs, 0, "D.9 channel 2's values: -40 at cen 851, -112 at 983, 1115 and 1247, 0 elsewhere (mismatches)");
    check(d_bc[2], 1029, "D.9 channel 2 not busy at cen 1029, 2 cens into slot 11 after its last value");
    check({28'h0, d_bv[2]}, 32'h1, "D.9 busy: channel 1");

    //=====================================================================
    // CHIP SECTION D.10: Restart
    // Phrase 1 on channel 1 from idle (its last value out at cen 323, its
    // busy flag down at 337, its tail to cen 587), then phrase 1 on channel
    // 2. Before cen 330, the flag still up: no restart, the take at cen
    // 387, the samples stay at 59 + 132 s. Before cen 400, in the tail with
    // no flag up: the slot in progress becomes slot 18, the take at the end
    // of slot 32 (cen 459), the samples move to 459 + 132 s. Before cen
    // 600, every channel idle: the take at cen 659, the first value out at
    // cen 791 (48 slots after the second byte). A start before cen 30, the
    // first (phrase 2 on channel 1, before cen 0) still pending, replaces
    // it and counts its 15 slots again: its table reads from cen 31, the
    // take at cen 87, channel 2 alone.
    //=====================================================================
    $display("\n=== CHIP SECTION D.10: Restart ===\n");

    chip_reset();
    wr(8'h81);
    wr(8'h10);
    d_start();
    run_to(330);
    wr(8'h81);
    wr(8'h20);
    check({26'h0, uut.u_seq.slot}, 32'd1, "D.10 second byte with channel 1's busy flag up: no restart (slot 1)");
    run_to(1200);
    check(d_bc[2], 387, "D.10 the take at cen 387, the 15th slot end");
    check({28'h0, d_bv[2]}, 32'h2, "D.10 busy: channel 2");
    errs = 0;
    for(i = 0; i < d_ns; i = i + 1)
        if(d_sc[i] != 59 + 132 * i) errs = errs + 1;
    check(errs, 0, "D.10 the samples stay at cen 59 + 132 s (mismatches)");

    chip_reset();
    wr(8'h81);
    wr(8'h10);
    d_start();
    run_to(400);
    wr(8'h81);
    wr(8'h20);
    check({26'h0, uut.u_seq.slot}, 32'd18, "D.10 second byte in channel 1's tail, its flag down: slot 18");
    run_to(1200);
    check(d_bc[2], 459, "D.10 the take at cen 459, the end of slot 32");
    errs = 0;
    t0 = -1;
    for(i = 0; i < d_ns; i = i + 1) begin
        if((d_sc[i] > 400) && (t0 < 0)) t0 = i;
        if((d_sc[i] > 400) && (d_sc[i] != 459 + 132 * (i - t0))) errs = errs + 1;
        if((d_sc[i] < 400) && (d_sc[i] != 59 + 132 * i)) errs = errs + 1;
    end
    check({31'h0, (t0 > 0) && (errs == 0)}, 32'h1, "D.10 the samples at cen 59 + 132 s, then 459 + 132 s");

    chip_reset();
    wr(8'h81);
    wr(8'h10);
    d_start();
    run_to(600);
    wr(8'h81);
    wr(8'h20);
    check({26'h0, uut.u_seq.slot}, 32'd18, "D.10 second byte with every channel idle after the tail: slot 18");
    run_to(1200);
    check(d_bc[2], 659, "D.10 the take at cen 659, the end of slot 32");
    errs = 0;
    t0 = -1;
    for(i = 0; i < d_ns; i = i + 1) begin
        if((d_sc[i] > 600) && (t0 < 0)) t0 = i;
        if((d_sc[i] > 600) && (d_sc[i] != 659 + 132 * (i - t0))) errs = errs + 1;
    end
    check({31'h0, (t0 > 0) && (errs == 0)}, 32'h1, "D.10 the samples move to cen 659 + 132 s");
    check({31'h0, (t0 > 0) && (d_sp[t0] === 16'h0000) && (d_sp[t0 + 1] === 16'hFFD8)}, 32'h1, "D.10 the first value (-10, PCM -40) out at cen 791");

    chip_reset();
    wr(8'h82);
    wr(8'h10);
    d_start();
    run_to(30);
    wr(8'h81);
    wr(8'h20);
    run_to(400);
    check(d_bc[0], 87, "D.10 a start replacing a pending one: the take at cen 87, its 15th slot end");
    check({28'h0, d_bv[0]}, 32'h2, "D.10 busy: channel 2 alone");
    errs = 0;
    for(i = 0; i < 6; i = i + 1) begin
        if((d_ra[i] !== 18'h00010 + i) || (d_rc[i] != 3 + 4 * i)) errs = errs + 1;
        if((d_ra[6 + i] !== 18'h00008 + i) || (d_rc[6 + i] != 31 + 4 * i)) errs = errs + 1;
    end
    check(errs, 0, "D.10 table reads 010H-015H at cens 3-23, then 008H-00DH at cens 31-51 (mismatches)");

    //=====================================================================
    // CHIP SECTION D.11: Stop with a Start
    // Phrase 2 on channel 1 from idle, then a stop of channel 1 and phrase
    // 1 on channel 1 together, before cen 921, 925 or 929 (slots 17, 18
    // and 19 of the sample out at cen 983). The stop is taken at cen 983,
    // the end of the sample; the start's take, its 15th slot end, comes
    // before it (cen 979: channel 1 playing, the start ignored; busy falls
    // at cen 997), with it (983: channel 1 starts again, its first value
    // out at cen 1115) or after it (987, the end of slot 0, before the busy
    // flag's fall: channel 1 plays from the next sample, its first value
    // out at cen 1247). A start must follow a stop by more than one sample
    // [p.15].
    //=====================================================================
    $display("\n=== CHIP SECTION D.11: Stop with a Start ===\n");

    for(k = 0; k < 3; k = k + 1) begin
        chip_reset();
        wr(8'h82);
        wr(8'h10);
        d_start();
        run_to(921 + 4 * k);
        wr(8'h08);
        wr(8'h81);
        wr(8'h10);
        run_to(1700);
        errs = 0;
        t0 = -1;
        for(i = 0; i < d_ns; i = i + 1)
            if((d_sc[i] > 983) && (t0 < 0)) t0 = i;
        if(t0 < 0) errs = errs + 1;
        else if(k == 0) begin
            if((d_nb != 2) || (d_bc[1] != 997)) errs = errs + 1;
            for(i = t0; i < d_ns; i = i + 1)
                if(d_sp[i] !== 16'h0000) errs = errs + 1;
        end else if(k == 1) begin
            if((d_nb != 2) || (d_bc[1] != 1261)) errs = errs + 1;
            if((d_sc[t0] != 1115) || (d_sp[t0] !== 16'hFFD8)) errs = errs + 1;
        end else begin
            if((d_nb != 2) || (d_bc[1] != 1393)) errs = errs + 1;
            if((d_sp[t0] !== 16'h0000) || (d_sc[t0 + 1] != 1247) || (d_sp[t0 + 1] !== 16'hFFD8)) errs = errs + 1;
        end
        if(k == 0)
            $sformat(nm, "D.11 before cen 921: the take at cen 979, channel 1 playing: ignored; not busy from 997, silent (mismatches)");
        else if(k == 1)
            $sformat(nm, "D.11 before cen 925: the take with the stop at cen 983: busy to 1261, -10 out at 1115 (mismatches)");
        else
            $sformat(nm, "D.11 before cen 929: the take at 987, before the busy flag's fall: busy to 1393, -10 out at 1247 (mismatches)");
        check(errs, 0, nm);
    end

    //=====================================================================
    // CHIP SECTION E: Chip Against the Model
    // Each list with cen on every clk (E.1-E.10) and with one cen in 3 clk
    // (E.11-E.20).
    //=====================================================================
    for(k = 0; k < 2; k = k + 1) begin
        tb_ratio = k ? 3 : 1;
        for(n = 1; n <= 10; n = n + 1) begin
            $display("\n=== CHIP SECTION E.%0d: List %0d, One Cen in %0d Clk ===\n", 10 * k + n, n, tb_ratio);
            e_play(n);
            $sformat(nm, "E.%0d list %0d, cen 1 in %0d", 10 * k + n, n, tb_ratio);
            e_chk(nm);
        end
    end
    tb_ratio = 1;

    //=====================================================================
    // PIN SECTION F.1: Power-up Pins
    //=====================================================================
    $display("\n=== PIN SECTION F.1: Power-up Pins ===\n");

    check({24'h0, pu_iout}, 32'hF0, "F.1 power-up I_OUT = F0H");
    check({31'h0, pu_ioe}, 32'h0, "F.1 power-up I_OE low");
    check({14'h0, pu_a}, 32'h0, "F.1 power-up A = 0");
    check({31'h0, pu_rd}, 32'h0, "F.1 power-up ROM_RD low");
    check({20'h0, pu_dac}, 32'h800, "F.1 power-up DAC 800H");
    check({16'h0, pu_pcm}, 32'h0, "F.1 power-up PCM 0");
    check({31'h0, pu_smp}, 32'h0, "F.1 power-up SAMPLE low");

    //=====================================================================
    // PIN SECTION F.2: I_OE
    //=====================================================================
    $display("\n=== PIN SECTION F.2: I_OE ===\n");

    errs = 0;
    for(i = 0; i < 8; i = i + 1) begin
        pin_cs_n = i[0];
        pin_rd_n = i[1];
        pin_wr_n = i[2];
        #1;
        if({u_ioe, s_ioe} !== {2{!i[0] && !i[1]}}) errs = errs + 1;
    end
    check(errs, 0, "F.2 I_OE = CS and RD low, uut and uuts (mismatches)");
    pin_cs_n = 1'b1;
    pin_rd_n = 1'b1;
    pin_wr_n = 1'b1;
    clk_idle(1);

    //=====================================================================
    // PIN SECTION F.3: RESETn While Playing
    //=====================================================================
    $display("\n=== PIN SECTION F.3: RESETn While Playing ===\n");

    chip_reset();
    wr(8'h82);
    wr(8'hF0);
    cen_wait(132 * 20);
    check({28'h0, u_iout[3:0]}, 32'hF, "F.3 four channels busy");
    pin_rst_n = 1'b0;
    clk_idle(2);
    check({u_iout, u_ioe, u_rd, u_dac, 10'h0}, {8'hF0, 1'b0, 1'b0, 12'h800, 10'h0}, "F.3 RESETn low: no channel busy, no read, DAC 800H");
    check({16'h0, u_pcm}, 32'h0, "F.3 RESETn low: PCM 0");
    pin_rst_n = 1'b1;
    clk_idle(1);
    d_start();
    run_to(132 * 3);
    errs = 0;
    for(i = 0; i < d_ns; i = i + 1)
        if(d_sp[i] !== 16'h0000) errs = errs + 1;
    check(errs + d_nr + d_nb, 0, "F.3 after RESETn: silent, no read, no busy (count)");

    //---------------------------------------------------------------------
    // Summary
    //---------------------------------------------------------------------
    $display("\n=========================================================");
    $display("  tb_x6295 results: %0d / %0d passed (%0d failed)",
             passed_tests, total_tests, failed_tests);
    $display("=========================================================");
    if(failed_tests == 0) $display("  ALL TESTS PASSED");
    else                  $display("  *** %0d FAILURE(S) ***", failed_tests);
    $display("");
    $stop;
end

endmodule
