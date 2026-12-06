// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/psx_sdram.sh's bench: two builds of rtl/sdram.sv on one stimulus, each with its own chip model.
`timescale 1ns/1ps
// Two sdram controllers on one stimulus: A is the reference (the DE10 text), B the candidate. The stimulus follows A.
// Every 3x cycle the SDRAM pins and the 3x outputs are compared; every 1x cycle the 1x outputs.
module psx_sdram_tb;
parameter N = 200000;      // requests
parameter STRICT = 1;      // 1: stop at the first difference
reg clk3 = 0, clk1 = 0; integer ph = 0;
always #5 begin clk3 = ~clk3; if (clk3) begin ph = (ph + 1) % 3; if (ph == 0) clk1 = 1; end else if (ph == 1) clk1 = 0; end
// (clk1 rises with every third clk3 rise, in the same time step)

reg init = 1;
reg [26:0] ch1_addr = 0; reg ch1_req = 0, ch1_dma = 0, ch1_cache = 0; reg [1:0] ch1_cnt = 0;
reg [26:0] ch2_addr = 0; reg [31:0] ch2_din = 0; reg ch2_req = 0; reg [3:0] ch2_be = 0;
reg [26:0] ch3_addr = 0; reg [31:0] ch3_din = 0; reg ch3_req = 0, ch3_rnw = 0; reg [3:0] ch3_be = 0;
reg refreshForce = 0;

`define DUT(M, X) \
wire [15:0] X``_dq; wire [12:0] X``_a; wire [1:0] X``_ba; wire X``_cs, X``_we, X``_ras, X``_cas, X``_clk; \
wire [127:0] X``_d128; wire [31:0] X``_d32, X``_cdata, X``_ddata, X``_d2, X``_d3; wire X``_r1, X``_r2, X``_r3, X``_idle, X``_dwr, X``_drp, X``_fr; \
wire [3:0] X``_cwr; wire [7:0] X``_caddr; \
reg [58:0] X``_ff [0:255]; reg [7:0] X``_wp = 0, X``_rp = 0; \
wire X``_fe = (X``_wp == X``_rp); \
M X (.init(init), .clk(clk3), .clk_base(clk1), .SDRAM_EN(1'b1), .SDRAM_DQ(X``_dq), .SDRAM_A(X``_a), .SDRAM_DQML(), .SDRAM_DQMH(), \
     .SDRAM_BA(X``_ba), .SDRAM_nCS(X``_cs), .SDRAM_nWE(X``_we), .SDRAM_nRAS(X``_ras), .SDRAM_nCAS(X``_cas), .SDRAM_CKE(), .SDRAM_CLK(X``_clk), \
     .refreshForce(refreshForce), .ram_idle(X``_idle), \
     .ch1_addr(ch1_addr), .ch1_dout(X``_d128), .ch1_dout32(X``_d32), .ch1_din(16'd0), .ch1_req(ch1_req), .ch1_rnw(1'b1), .ch1_dma(ch1_dma), \
     .ch1_cntDMA(ch1_cnt), .ch1_cache(ch1_cache), .ch1_ready(X``_r1), .cache_wr(X``_cwr), .cache_data(X``_cdata), .cache_addr(X``_caddr), \
     .dma_wr(X``_dwr), .dma_reqprocessed(X``_drp), .dma_data(X``_ddata), \
     .ch2_addr(ch2_addr), .ch2_dout(X``_d2), .ch2_din(ch2_din), .ch2_req(ch2_req), .ch2_rnw(1'b0), .ch2_be(ch2_be), .ch2_ready(X``_r2), \
     .ch3_addr(ch3_addr), .ch3_dout(X``_d3), .ch3_din(ch3_din), .ch3_req(ch3_req), .ch3_rnw(ch3_rnw), .ch3_be(ch3_be), .ch3_ready(X``_r3), \
     .dmafifo_adr(X``_ff[X``_rp][58:32]), .dmafifo_data(X``_ff[X``_rp][31:0]), .dmafifo_empty(X``_fe), .dmafifo_read(X``_fr)); \
psx_sdram_model X``_m(.clk(clk3), .ncs(X``_cs), .nras(X``_ras), .ncas(X``_cas), .nwe(X``_we), .a(X``_a), .ba(X``_ba), .dq(X``_dq)); \
always @(posedge clk3) if (X``_fr) X``_rp <= X``_rp + 1'd1;

`DUT(sdram_a, A)
`DUT(sdram_b, B)

// the dma fifo's pushes (3x), the same to both
reg [31:0] seed = 32'h1234567;
function [31:0] rnd(input integer dummy); begin seed = seed * 32'd1664525 + 32'd1013904223; rnd = seed; end endfunction
integer fgap = 50;
reg [58:0] fpush;
always @(posedge clk3) if (!init) begin
	if (fgap > 0) fgap <= fgap - 1;
	else begin
		fpush = {rnd(0) & 27'h40FFFFE, rnd(0)};
		if ((A_wp + 8'd1) != A_rp && (B_wp + 8'd1) != B_rp) begin A_ff[A_wp] <= fpush; B_ff[B_wp] <= fpush; A_wp <= A_wp + 1'd1; B_wp <= B_wp + 1'd1; end
		fgap <= (rnd(0) % 16 < 10) ? (rnd(0) % 3) : (rnd(0) % 4000);
	end
end

// comparison
integer errs = 0, c3 = 0, c1 = 0;
always @(posedge clk3) if (!init) begin
	c3 <= c3 + 1;
	if ({A_cs, A_ras, A_cas, A_we, A_a, A_ba} !== {B_cs, B_ras, B_cas, B_we, B_a, B_ba} || A_dq !== B_dq || A_cwr !== B_cwr ||
	    (A_cwr != 0 && (A_cdata !== B_cdata || A_caddr !== B_caddr)) || A_fr !== B_fr) begin
		errs = errs + 1;
		if (errs < 10) $display("3x DIFF at 3x cycle %0d (t=%0t): pins A %b%b%b%b %h %h dq %h | B %b%b%b%b %h %h dq %h; cwr %h/%h fr %b/%b",
			c3, $time, A_cs, A_ras, A_cas, A_we, A_a, A_ba, A_dq, B_cs, B_ras, B_cas, B_we, B_a, B_ba, B_dq, A_cwr, B_cwr, A_fr, B_fr);
		if (STRICT) begin $display("FAIL"); $finish; end
	end
end
always @(posedge clk1) if (!init) begin
	c1 <= c1 + 1;
	if ({A_r1, A_r2, A_r3, A_idle, A_dwr, A_drp} !== {B_r1, B_r2, B_r3, B_idle, B_dwr, B_drp} || (A_r1 && A_d32 !== B_d32) ||
	    (A_dwr && A_ddata !== B_ddata) || (A_r3 && A_d3 !== B_d3)) begin
		errs = errs + 1;
		if (errs < 10) $display("1x DIFF at 1x cycle %0d: A r1 %b r2 %b r3 %b idle %b dwr %b drp %b d32 %h | B %b %b %b %b %b %b %h",
			c1, A_r1, A_r2, A_r3, A_idle, A_dwr, A_drp, A_d32, B_r1, B_r2, B_r3, B_idle, B_dwr, B_drp, B_d32);
		if (STRICT) begin $display("FAIL"); $finish; end
	end
end

// latency statistics of each DUT, measured on its own outputs (request cycle = 1)
integer la [0:2][0:15], lb [0:2][0:15]; integer cls = 0, ta = 0, tb_ = 0, bz_a = 0, bz_b = 0, k, j;
initial for (k = 0; k < 3; k = k + 1) for (j = 0; j < 16; j = j + 1) begin la[k][j] = 0; lb[k][j] = 0; end
always @(posedge clk1) begin
	if (ch1_req && !ch1_dma || ch2_req) begin ta <= 2; tb_ <= 2; bz_a <= 1; bz_b <= 1; cls <= ch2_req ? 2 : ch1_cache ? 1 : 0; end
	else begin
		if (bz_a) begin if ((cls == 2) ? A_r2 : A_r1) begin la[cls][ta > 15 ? 15 : ta] = la[cls][ta > 15 ? 15 : ta] + 1; bz_a <= 0; end else ta <= ta + 1; end
		if (bz_b) begin if ((cls == 2) ? B_r2 : B_r1) begin lb[cls][tb_ > 15 ? 15 : tb_] = lb[cls][tb_ > 15 ? 15 : tb_] + 1; bz_b <= 0; end else tb_ <= tb_ + 1; end
	end
end

// the CPU/DMA side (1x): one request at a time, the next no sooner than the cycle after A's ready
integer n = 0, g, t, burst;
task gap; begin g = rnd(0) % 16; g = (g < 9) ? 0 : (g < 13) ? (rnd(0) % 4) : (rnd(0) % 40); repeat (g) @(posedge clk1); end endtask
initial begin
	repeat (20) @(posedge clk1); init = 0;
	repeat (5000) @(posedge clk1);     // the controller's start-up
	while (n < N) begin
		t = rnd(0) % 100;
		if (t < 45) begin            // 32-bit read
			ch1_addr <= rnd(0) & 27'h47FFFFC; ch1_cache <= 0; ch1_dma <= 0; ch1_req <= 1; @(posedge clk1); ch1_req <= 0;
			while (!A_r1) @(posedge clk1);
		end else if (t < 60) begin   // cache line
			ch1_addr <= rnd(0) & 27'h47FFFFC; ch1_cache <= 1; ch1_dma <= 0; ch1_req <= 1; @(posedge clk1); ch1_req <= 0;
			while (!A_r1) @(posedge clk1);
			ch1_cache <= 0;
		end else if (t < 90) begin   // write
			ch2_addr <= rnd(0) & 27'h47FFFFC; ch2_din <= rnd(0); ch2_be <= rnd(0) | ((rnd(0) % 4 != 0) ? 4'hF : 4'h0); ch2_req <= 1; @(posedge clk1); ch2_req <= 0;
			while (!A_r2) @(posedge clk1);
		end else begin               // a run of DMA reads, the next on dma_reqprocessed as dma.vhd does
			burst = 1 + rnd(0) % 6;
			ch1_addr <= rnd(0) & 27'h47FFFF0; ch1_cache <= 0; ch1_dma <= 1; ch1_cnt <= rnd(0); ch1_req <= 1; @(posedge clk1); ch1_req <= 0;
			while (burst > 0) begin
				while (!A_drp) @(posedge clk1);
				burst = burst - 1;
				if (burst > 0) begin ch1_addr <= ch1_addr + 27'd16; ch1_req <= 1; @(posedge clk1); ch1_req <= 0; end
				else @(posedge clk1);
			end
			repeat (12) @(posedge clk1);
			ch1_dma <= 0;
		end
		n = n + 1;
		gap;
	end
	repeat (50) @(posedge clk1);
	$display("requests %0d, 3x cycles %0d, differences %0d", n, c3, errs);
	for (k = 0; k < 3; k = k + 1) begin
		$write("%s  A:", k == 0 ? "read32" : k == 1 ? "cache " : "write ");
		for (j = 1; j < 16; j = j + 1) if (la[k][j]) $write(" %0d:%0d", j, la[k][j]);
		$write("   B:");
		for (j = 1; j < 16; j = j + 1) if (lb[k][j]) $write(" %0d:%0d", j, lb[k][j]);
		$write("\n");
	end
	if (errs) $display("FAIL"); else $display("PASS");
	$finish;
end

// channel 3 (a level until served) and forced refreshes, at random
initial begin
	@(negedge init);
	forever begin
		repeat (200 + rnd(0) % 3000) @(posedge clk1);
		if (rnd(0) % 2) begin
			ch3_addr <= rnd(0) & 27'h47FFFFC; ch3_din <= rnd(0); ch3_rnw <= rnd(0); ch3_be <= 4'hF; ch3_req <= 1;
			while (!A_r3) @(posedge clk1);
			ch3_req <= 0;
		end else begin
			refreshForce <= 1; repeat (1 + rnd(0) % 20) @(posedge clk1); refreshForce <= 0;
		end
	end
end
initial begin #2000000000; $display("TIMEOUT n=%0d", n); $finish; end
endmodule
