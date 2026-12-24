// SPDX-License-Identifier: GPL-3.0-or-later
// de25_emif_b for tb/de25/psx_vram_tb.sv: an AXI4 memory with tb/de25/ddr_lat_tb.sv's timing model of the LPDDR4
// controller (its "b" figures), 8 MiB: VRAM, the 24-bit mirror, the 480p frames.
`timescale 1ns/1ps
`default_nettype none
module de25_emif_b
(
	input wire s0_axi4_clock_in, input wire core_init_n, output reg s0_axi4_reset_n,
	input wire [29:0] s0_axi4_awaddr, input wire [1:0] s0_axi4_awburst, input wire [6:0] s0_axi4_awid,
	input wire [7:0] s0_axi4_awlen, input wire s0_axi4_awlock, input wire [3:0] s0_axi4_awqos,
	input wire [2:0] s0_axi4_awsize, input wire s0_axi4_awvalid, input wire [13:0] s0_axi4_awuser,
	input wire [2:0] s0_axi4_awprot, output wire s0_axi4_awready,
	input wire [29:0] s0_axi4_araddr, input wire [1:0] s0_axi4_arburst, input wire [6:0] s0_axi4_arid,
	input wire [7:0] s0_axi4_arlen, input wire s0_axi4_arlock, input wire [3:0] s0_axi4_arqos,
	input wire [2:0] s0_axi4_arsize, input wire s0_axi4_arvalid, input wire [13:0] s0_axi4_aruser,
	input wire [2:0] s0_axi4_arprot, output wire s0_axi4_arready,
	input wire [255:0] s0_axi4_wdata, input wire [31:0] s0_axi4_wstrb, input wire s0_axi4_wlast,
	input wire s0_axi4_wvalid, output wire s0_axi4_wready, input wire s0_axi4_bready,
	output reg [6:0] s0_axi4_bid, output wire [1:0] s0_axi4_bresp, output reg s0_axi4_bvalid,
	input wire s0_axi4_rready, output reg [255:0] s0_axi4_rdata, output reg [6:0] s0_axi4_rid,
	output reg s0_axi4_rlast, output wire [1:0] s0_axi4_rresp, output reg s0_axi4_rvalid,
	input wire s0_axi4lite_clock, input wire s0_axi4lite_reset_n,
	input wire [26:0] s0_axi4lite_awaddr, input wire [2:0] s0_axi4lite_awprot, input wire s0_axi4lite_awvalid,
	output wire s0_axi4lite_awready, input wire [26:0] s0_axi4lite_araddr, input wire [2:0] s0_axi4lite_arprot,
	input wire s0_axi4lite_arvalid, output wire s0_axi4lite_arready, input wire [31:0] s0_axi4lite_wdata,
	input wire [3:0] s0_axi4lite_wstrb, input wire s0_axi4lite_wvalid, output wire s0_axi4lite_wready,
	input wire s0_axi4lite_bready, output wire [1:0] s0_axi4lite_bresp, output wire s0_axi4lite_bvalid,
	input wire s0_axi4lite_rready, output wire [31:0] s0_axi4lite_rdata, output wire [1:0] s0_axi4lite_rresp,
	output reg s0_axi4lite_rvalid,
	output wire mem_0_cs, output wire [5:0] mem_0_ca, output wire mem_0_cke, inout wire [31:0] mem_0_dq,
	inout wire [3:0] mem_0_dqs_t, inout wire [3:0] mem_0_dqs_c, inout wire [3:0] mem_0_dmi,
	output wire mem_0_ck_t, output wire mem_0_ck_c, output wire mem_0_reset_n, input wire oct_rzqin_0, input wire ref_clk
);
localparam CYC = 11, RL = 22, BCYC = 6;
localparam real KP = 10.003, TCK = 0.9375, FIX = 14.0, PIPE = 97.0, BFIX = 80.0;
localparam real tRCD = 18.0, tRP = 18.0, tWR = 18.0, tRAS = 42.0, tREFI = 3904.0, tRFC = 90.0;
wire clk = s0_axi4_clock_in;
reg [255:0] mem [0:262143];
function [17:0] ix(input [29:0] a); ix = a[22:5]; endfunction
integer calc = 0;
always @(posedge clk) if (!core_init_n) begin calc <= 0; s0_axi4_reset_n <= 0; end
	else begin if (calc < 100) calc <= calc + 1; s0_axi4_reset_n <= calc == 100; end
assign s0_axi4lite_arready = 1, s0_axi4lite_rdata = {31'd0, s0_axi4_reset_n}, s0_axi4lite_rresp = 0;
assign s0_axi4lite_awready = 0, s0_axi4lite_wready = 0, s0_axi4lite_bvalid = 0, s0_axi4lite_bresp = 0;
always @(posedge s0_axi4lite_clock) s0_axi4lite_rvalid <= s0_axi4lite_reset_n & s0_axi4lite_arvalid;
assign s0_axi4_bresp = 0, s0_axi4_rresp = 0;
assign mem_0_cs = 0, mem_0_ca = 0, mem_0_cke = 0, mem_0_ck_t = 0, mem_0_ck_c = 0, mem_0_reset_n = 0;

real bank_t [0:7]; real act_t [0:7]; reg [14:0] row [0:7]; reg open_ [0:7];
real bus_t = 0, ref_t = tREFI, t, d; integer rb = 0, i, k, b;
initial for (i = 0; i < 8; i = i + 1) begin bank_t[i] = 0; act_t[i] = 0; row[i] = 0; open_[i] = 0; end
integer n_hit = 0, n_miss = 0, n_conf = 0;
task dram(input [29:0] a, input integer n, input isw, input ap, input real t0, output real first);
	begin
		while (ref_t < t0) begin
			rb = (rb + 1) % 8; if (bank_t[rb] < ref_t) bank_t[rb] = ref_t; bank_t[rb] = bank_t[rb] + tRFC; open_[rb] = 0; ref_t = ref_t + tREFI / 8.0;
		end
		b = a[14:12]; t = (t0 > bank_t[b]) ? t0 : bank_t[b];
		if (!open_[b] || row[b] != a[29:15]) begin
			if (open_[b]) begin n_conf = n_conf + 1; if (t < act_t[b] + tRAS) t = act_t[b] + tRAS; t = t + tRP; end
			else n_miss = n_miss + 1;
			act_t[b] = t; t = t + tRCD; row[b] = a[29:15]; open_[b] = 1;
		end
		else n_hit = n_hit + 1;
		if (t < bus_t) t = bus_t;
		k = (n + a[5] + 1) / 2;
		bus_t = t + k * 8 * TCK;
		bank_t[b] = isw ? bus_t + RL * TCK + tWR : bus_t;
		if (ap) begin open_[b] = 0; bank_t[b] = ((bank_t[b] > act_t[b] + tRAS) ? bank_t[b] : act_t[b] + tRAS) + tRP; end
		first = t + RL * TCK + 2.5 + 8 * TCK;
	end
endtask
real rq_t [0:63]; reg [29:0] rq_a [0:63]; reg [8:0] rq_n [0:63]; reg [6:0] rq_i [0:63]; integer rq_w = 0, rq_r = 0, rb_i = 0;
real bq_t [0:63]; reg [6:0] bq_i [0:63]; integer bq_w = 0, bq_r = 0;
reg [29:0] wq_a [0:63]; reg [8:0] wq_n [0:63]; reg [6:0] wq_i [0:63]; integer wq_w = 0, wq_r = 0, w_i = 0;
reg [288:0] wb [0:63]; reg [288:0] wt; integer wb_w = 0, wb_r = 0;
// a write's data lands only when its B is due: a read the client let pass a write it depends on gets old data
reg [288:0] pd [0:1023]; reg [17:0] pa [0:1023]; integer pn [0:63]; integer p_w = 0, p_r = 0;
reg arr = 0, awr = 0, wr = 0; integer n_ar = 0, n_aw = 0;
assign s0_axi4_arready = arr, s0_axi4_awready = awr, s0_axi4_wready = wr;
always @(posedge clk) if (s0_axi4_reset_n) begin
	if (s0_axi4_arvalid && arr) begin
		dram(s0_axi4_araddr, s0_axi4_arlen + 1, 1'b0, s0_axi4_aruser[0], $realtime + CYC * KP / 2 + (FIX + PIPE * TCK) / 2, d);
		rq_t[rq_w % 64] = d + (FIX + PIPE * TCK) / 2 + CYC * KP / 2; rq_a[rq_w % 64] = s0_axi4_araddr;
		rq_n[rq_w % 64] = s0_axi4_arlen + 1; rq_i[rq_w % 64] = s0_axi4_arid; rq_w = rq_w + 1; n_ar = n_ar + 1;
	end
	if (s0_axi4_awvalid && awr) begin
		wq_a[wq_w % 64] = s0_axi4_awaddr; wq_n[wq_w % 64] = s0_axi4_awlen + 1; wq_i[wq_w % 64] = s0_axi4_awid; wq_w = wq_w + 1; n_aw = n_aw + 1;
	end
	if (s0_axi4_wvalid && wr) begin wb[wb_w % 64] = {s0_axi4_wlast, s0_axi4_wstrb, s0_axi4_wdata}; wb_w = wb_w + 1; end
	while (wb_r < wb_w && wq_r < wq_w) begin
		wt = wb[wb_r % 64]; wb_r = wb_r + 1;
		pd[p_w % 1024] = wt; pa[p_w % 1024] = ix(wq_a[wq_r % 64] + w_i * 32); p_w = p_w + 1;
		w_i = w_i + 1;
		if (wt[288]) begin
			dram(wq_a[wq_r % 64], wq_n[wq_r % 64], 1'b1, 1'b0, $realtime + CYC * KP / 2, d);
			bq_t[bq_w % 64] = $realtime + BCYC * KP + BFIX; bq_i[bq_w % 64] = wq_i[wq_r % 64]; pn[bq_w % 64] = w_i;
			bq_w = bq_w + 1; w_i = 0; wq_r = wq_r + 1;
		end
	end
	s0_axi4_bvalid <= 0;
	if (bq_r < bq_w) if (bq_t[bq_r % 64] <= $realtime) begin
		s0_axi4_bvalid <= 1; s0_axi4_bid <= bq_i[bq_r % 64];
		for (i = 0; i < pn[bq_r % 64]; i = i + 1) begin
			wt = pd[p_r % 1024];
			for (k = 0; k < 32; k = k + 1) if (wt[256 + k]) mem[pa[p_r % 1024]][k * 8 +: 8] = wt[k * 8 +: 8];
			p_r = p_r + 1;
		end
		bq_r = bq_r + 1;
	end
	if (!s0_axi4_rvalid || s0_axi4_rready) begin
		s0_axi4_rvalid <= 0;
		if (rq_r < rq_w) if (rq_t[rq_r % 64] + (rb_i / 2) * 8 * TCK <= $realtime + KP) begin
			s0_axi4_rvalid <= 1; s0_axi4_rdata <= mem[ix(rq_a[rq_r % 64] + rb_i * 32)]; s0_axi4_rid <= rq_i[rq_r % 64];
			s0_axi4_rlast <= rb_i + 1 == rq_n[rq_r % 64];
			if (rb_i + 1 == rq_n[rq_r % 64]) begin rb_i = 0; rq_r = rq_r + 1; end else rb_i = rb_i + 1;
		end
	end
	arr <= rq_w - rq_r < 16; awr <= (wq_w - wq_r < 8) && (bus_t < $realtime + 400.0); wr <= wb_w - wb_r < 32;
end
else begin s0_axi4_bvalid <= 0; s0_axi4_rvalid <= 0; s0_axi4_rlast <= 0; end
endmodule
`default_nettype wire
