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
//  VGM playback bench for the OKI MSM6295 ADPCM voice synthesis LSI
//  implementation.
//
//  Plays the OKIM6295 writes of VGM files through the chip (x6295) and
//  writes, per track, the 44.1 kHz PCM stream. The playlist and the
//  sample ROMs come from sim/scripts/vgm2hex.py and
//  sim/scripts/wav_batch.py turns the streams into WAV files.
//
//  DUT:
//    uut - x6295, the sample ROM answering every read on the next clk
//
//  Usage (from the IP root, VGM/VGZ files in sim/output/vgm/):
//    python sim/scripts/vgm_scan.py
//    python sim/scripts/vgm2hex.py
//    vlib work
//    vlog -quiet hdl/x6295_*.v hdl/x6295.v sim/tb_x6295_vgm.v
//    vsim -quiet -c tb_x6295_vgm -do "run -all; quit -f"
//    python sim/scripts/wav_batch.py
//
//  Plusargs:
//    +hexdir=<dir>     playlist.hex and rom_NN.hex (sim/output/vgm_hex)
//    +playlist=<file>  playlist (<hexdir>/playlist.hex)
//    +outdir=<dir>     output files (sim/output/wav)
//
//  Playlist (32-bit words, one per line):
//    3_C_II_FFFF  track start: C bit 0 = SS; II.FFFF = XT clocks per
//                 44.1 kHz sample (Q8.16)
//    4_0_II_FFFF  XT clocks per sample from here on
//    1_00_00_DD   bus write of DD
//    5_000000S    SS level S
//    6_00000BB    ROM bank BB (A21-A18 of the bench ROM)
//    2_WWWWWWW    wait W samples
//    0_0000000    end of track
//    F_0000000    end of playlist
//
//  Clocking:
//    clk has a 10 ns period and cen, one XT clock of the chip, is high
//    for one clk every second clk while the bench runs it. Sample period
//    s of a track holds II clocks plus the carry of a 16-bit accumulator
//    that adds FFFF once per period and starts at 0 on each track, so
//    the clocks per sample average to the chip clock over 44100.
//
//  Write Spacing:
//    A write follows the one before it by at least 75 XT clocks, the
//    interval the datasheet asks between phrases [p.12]; a VGM puts the
//    writes of one 44.1 kHz period together. The clocks a write waits
//    are run at once and owed by the following sample periods, which run
//    that many fewer, so the output stays on the VGM's time.
//
//  Track Start and End:
//    The start resets the chip (RESETn low) and loads rom_NN.hex. The
//    end fades the live PCM to 0 over 256 samples, writes 78H (stop every
//    channel) and writes 256 more samples of the chip.
//
//  Output (<outdir>):
//    track_NN.raw - 16-bit little-endian two's complement PCM, one per
//                   44.1 kHz sample period
//
//  Reference: OKI MSM6295 Datasheet, Pin Description [p.7], Phrase
//             Selection [p.12].
//             VGM file format specification 1.71 (OKIM6295 clock at header
//             offset 98H, command B8H, ROM data block type 8BH).
//============================================================================

`timescale 1ns/1ps

module tb_x6295_vgm;

//=========================================================================
// Test Signals:
// Clock, the XT enable and the chip pins.
//=========================================================================
reg        clk;
reg        cen;
reg        rst_n;
reg        cs_n;
reg        wr_n;
reg        ss;
reg  [7:0] i_in;
reg  [3:0] bank;

wire  [7:0] i_out;
wire        i_oe;
wire [17:0] a;
wire        rom_rd;
wire [11:0] dac;
wire [15:0] pcm;
wire        sample;

//=========================================================================
// Sample ROM:
// 4 MB; the bank gives A21-A18.
//=========================================================================
reg [7:0] rom [0:4194303];

//=========================================================================
// Playback State:
//=========================================================================
localparam integer MAX_CMDS = 50331648;
localparam integer GAP      = 75;

reg [31:0] playlist [0:MAX_CMDS-1];

integer     fd;
integer     cmd_idx;
integer     trk;
integer     total;
integer     clk_int;
integer     clks;
integer     wait_n;
integer     debt;
integer     since;
integer     c;
integer     s;
integer     done;
integer     active;
integer     v;
reg   [3:0] cmd_type;
reg  [15:0] clk_frac;
reg  [16:0] frac_sum;
reg  [15:0] frac_acc;
reg  [15:0] f;

reg [8*256-1:0] hexdir;
reg [8*256-1:0] plfile;
reg [8*256-1:0] outdir;
reg [8*256-1:0] fn;
reg   [8*2-1:0] nn;

//=========================================================================
// DUT Instantiation:
//=========================================================================
x6295 uut (
    // Clock and Reset
    .CLK    ( clk                 ),
    .CEN    ( cen                 ),
    .RESETn ( rst_n               ),

    // Control Interface
    .CSn    ( cs_n                ),
    .WRn    ( wr_n                ),
    .RDn    ( 1'b1                ),
    .SS     ( ss                  ),
    .I_IN   ( i_in                ),
    .I_OUT  ( i_out               ),
    .I_OE   ( i_oe                ),

    // ROM Interface
    .A      ( a                   ),
    .D      ( rom[{bank, a}]      ),
    .ROM_RD ( rom_rd              ),
    .ROM_OK ( 1'b1                ),

    // Audio Output
    .DAC    ( dac                 ),
    .PCM    ( pcm                 ),
    .SAMPLE ( sample              )
);

//=========================================================================
// Clock Generation:
// 10 ns period.
//=========================================================================
initial clk = 1'b0;
always #5 clk = ~clk;

//=========================================================================
// Helper Tasks:
//=========================================================================

//-------------------------------------------------------------------------
// XT Clocks and Sample Period:
// xt_clock is one cen pulse; xt_run runs k of them; one_sample runs the
// clocks of one 44.1 kHz period, less any owed by a write.
//-------------------------------------------------------------------------
task xt_clock;
    begin
        @(posedge clk);
        #1 cen = 1'b1;
        @(posedge clk);
        #1 cen = 1'b0;
    end
endtask

task xt_run;
    input integer k;
    integer m;
    begin
        for(m = 0; m < k; m = m + 1)
            xt_clock();
        since = since + k;
    end
endtask

task one_sample;
    begin
        frac_sum = {1'b0, frac_acc} + {1'b0, clk_frac};
        frac_acc = frac_sum[15:0];
        clks = clk_int + frac_sum[16];
        if(debt >= clks) begin
            debt = debt - clks;
        end else begin
            xt_run(clks - debt);
            debt = 0;
        end
    end
endtask

//-------------------------------------------------------------------------
// Chip Reset:
// RESETn low for 100 ns with the bus idle and bank 0.
//-------------------------------------------------------------------------
task chip_reset;
    begin
        rst_n = 1'b0;
        cen = 1'b0;
        cs_n = 1'b1;
        wr_n = 1'b1;
        i_in = 8'h00;
        bank = 4'h0;
        #100;
        rst_n = 1'b1;
        #50;
        debt = 0;
        since = GAP;
    end
endtask

//-------------------------------------------------------------------------
// Bus Write:
// After the spacing, CS low, WR low for two clk with the byte, WR high,
// CS high; no cen meanwhile.
//-------------------------------------------------------------------------
task bus_write;
    input [7:0] b;
    begin
        if(since < GAP) begin
            debt = debt + (GAP - since);
            xt_run(GAP - since);
        end
        @(posedge clk);
        #1 cs_n = 1'b0;
        @(posedge clk);
        #1 wr_n = 1'b0;
        i_in = b;
        @(posedge clk);
        @(posedge clk);
        #1 wr_n = 1'b1;
        @(posedge clk);
        #1 cs_n = 1'b1;
        @(posedge clk);
        since = 0;
    end
endtask

//-------------------------------------------------------------------------
// Sample Output:
// write_pcm writes the PCM; write_fade writes it scaled by
// (255 - k) / 255.
//-------------------------------------------------------------------------
task write_pcm;
    begin
        $fwrite(fd, "%c%c", pcm[7:0], pcm[15:8]);
    end
endtask

task write_fade;
    input integer k;
    begin
        v = ($signed(pcm) * (255 - k)) / 255;
        f = v[15:0];
        $fwrite(fd, "%c%c", f[7:0], f[15:8]);
    end
endtask

//-------------------------------------------------------------------------
// ROM Load:
// The ROM cleared, then rom_NN.hex from the playlist folder.
//-------------------------------------------------------------------------
task rom_load;
    integer m;
    begin
        for(m = 0; m < 4194304; m = m + 1)
            rom[m] = 8'h00;
        $sformat(fn, "%0s/rom_%0s.hex", hexdir, nn);
        $readmemh(fn, rom);
    end
endtask

//=========================================================================
// Test Execution:
//=========================================================================
initial begin
    if(!$value$plusargs("hexdir=%s", hexdir))
        hexdir = "sim/output/vgm_hex";
    if(!$value$plusargs("playlist=%s", plfile))
        $sformat(plfile, "%0s/playlist.hex", hexdir);
    if(!$value$plusargs("outdir=%s", outdir))
        outdir = "sim/output/wav";

    $display("============================================================");
    $display("  tb_x6295_vgm - OKI MSM6295 VGM Playback");
    $display("============================================================");

    $readmemh(plfile, playlist);
    cen = 1'b0;
    rst_n = 1'b0;
    cs_n = 1'b1;
    wr_n = 1'b1;
    ss = 1'b1;
    i_in = 8'h00;
    bank = 4'h0;
    cmd_idx = 0;
    trk = 0;
    done = 0;
    fd = 0;

    while(!done && cmd_idx < MAX_CMDS) begin
        cmd_type = playlist[cmd_idx][31:28];
        case(cmd_type)
            4'hF : done = 1;
            4'h3 : begin
                trk = trk + 1;
                ss = playlist[cmd_idx][24];
                clk_int = playlist[cmd_idx][23:16];
                clk_frac = playlist[cmd_idx][15:0];
                frac_acc = 16'h0000;
                if(trk < 10)
                    $sformat(nn, "0%0d", trk);
                else
                    $sformat(nn, "%0d", trk);
                $display("  track %0s: %0d + %h / 65536 clocks per sample, SS %b", nn, clk_int, clk_frac, ss);
                $sformat(fn, "%0s/track_%0s.raw", outdir, nn);
                fd = $fopen(fn, "wb");
                if(fd == 0) begin
                    $display("    cannot open %0s", fn);
                    while(cmd_idx < MAX_CMDS && playlist[cmd_idx][31:28] != 4'h0)
                        cmd_idx = cmd_idx + 1;
                end else begin
                    rom_load();
                    chip_reset();
                    total = 0;
                    active = 1;
                    while(active && cmd_idx < MAX_CMDS - 1) begin
                        cmd_idx = cmd_idx + 1;
                        cmd_type = playlist[cmd_idx][31:28];
                        case(cmd_type)
                            4'h0 : begin
                                for(s = 0; s < 256; s = s + 1) begin
                                    one_sample();
                                    write_fade(s);
                                    total = total + 1;
                                end
                                bus_write(8'h78);
                                for(s = 0; s < 256; s = s + 1) begin
                                    one_sample();
                                    write_pcm();
                                    total = total + 1;
                                end
                                $fclose(fd);
                                fd = 0;
                                $display("    %0d samples (%0d.%0d s)", total, total / 44100,
                                         (total % 44100) * 10 / 44100);
                                active = 0;
                            end
                            4'h1 : bus_write(playlist[cmd_idx][7:0]);
                            4'h2 : begin
                                wait_n = playlist[cmd_idx][27:0];
                                for(s = 0; s < wait_n; s = s + 1) begin
                                    one_sample();
                                    write_pcm();
                                    total = total + 1;
                                end
                            end
                            4'h4 : begin
                                clk_int = playlist[cmd_idx][23:16];
                                clk_frac = playlist[cmd_idx][15:0];
                            end
                            4'h5 : ss = playlist[cmd_idx][0];
                            4'h6 : bank = playlist[cmd_idx][3:0];
                            default : ;
                        endcase
                    end
                end
            end
            default : ;
        endcase
        cmd_idx = cmd_idx + 1;
    end

    $display("============================================================");
    $display("  %0d track(s); run python sim/scripts/wav_batch.py", trk);
    $display("============================================================");
    $stop;
end

endmodule
