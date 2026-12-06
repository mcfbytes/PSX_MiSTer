// SPDX-License-Identifier: GPL-3.0-or-later
// The bench of de25/rtl/psx_ram_a5.sv (tb/de25/psx_ram.sh runs it): each Agilex 5 form against Intel's simulation
// model (altera_mf.v) of the Cyclone V original it replaces, at a PSX instance's shape, on random traffic with random
// clock enables. Each port's q is compared after every edge of its clock. A compare is skipped only where the
// original's behaviour is unspecified: the mixed-port read-during-write (a read of a word the other port wrote within
// SKIP ns, and the held q of such a read while the port's clock enable is low; read_during_write_mode_mixed_ports is DONT_CARE in rtl/dpram.vhd, CONSTRAINED_DONT_CARE in RamMLAB.vhd).
// A port's read of its own write is compared (NEW_DATA_NO_NBE_READ). Ends with "PASS <case> <compares>" or "FAIL".
`timescale 1ns/1ps

// ---------------------------------------------------------------------------------------------------------------
// The original dpram: altsyncram BIDIR_DUAL_PORT, as rtl/dpram.vhd.
module ref_dpram #(parameter AW = 8, DW = 8, AWB = AW, DWB = DW) (
	input clock_a, clken_a, input [AW-1:0] address_a, input [DW-1:0] data_a, input wren_a, output [DW-1:0] q_a,
	input clock_b, clken_b, input [AWB-1:0] address_b, input [DWB-1:0] data_b, input wren_b, output [DWB-1:0] q_b);
	altsyncram #(.address_reg_b("CLOCK1"), .clock_enable_input_a("NORMAL"), .clock_enable_input_b("NORMAL"),
		.clock_enable_output_a("BYPASS"), .clock_enable_output_b("BYPASS"), .indata_reg_b("CLOCK1"),
		.intended_device_family("Cyclone V"), .lpm_type("altsyncram"), .numwords_a(2**AW), .numwords_b(2**AWB),
		.operation_mode("BIDIR_DUAL_PORT"), .outdata_aclr_a("NONE"), .outdata_aclr_b("NONE"),
		.outdata_reg_a("UNREGISTERED"), .outdata_reg_b("UNREGISTERED"), .power_up_uninitialized("FALSE"),
		.read_during_write_mode_port_a("NEW_DATA_NO_NBE_READ"), .read_during_write_mode_port_b("NEW_DATA_NO_NBE_READ"),
		.widthad_a(AW), .widthad_b(AWB), .width_a(DW), .width_b(DWB), .width_byteena_a(1), .width_byteena_b(1),
		.wrcontrol_wraddress_reg_b("CLOCK1"))
	r(.address_a(address_a), .address_b(address_b), .clock0(clock_a), .clock1(clock_b), .clocken0(clken_a),
	  .clocken1(clken_b), .data_a(data_a), .data_b(data_b), .wren_a(wren_a), .wren_b(wren_b), .q_a(q_a), .q_b(q_b));
endmodule

module psx_ram_tb;

localparam integer N = 20000;     // cycles of the slower clock per case
integer errors = 0, compares = 0, skipped = 0;
string seen_n [0:31]; integer seen_c [0:31]; integer seen_k = 0;
reg clk1 = 0, clk2 = 0, clk3 = 0, clkv = 0;
// clk1x 30 ns, clk2x 15 ns, clk3x 10 ns, rising edges aligned (one PLL); clkv 18.6 ns, unrelated.
always begin clk3 = 1; #5;   clk3 = 0; #5;   end
always begin clk2 = 1; #7.5; clk2 = 0; #7.5; end
always begin clk1 = 1; #15;  clk1 = 0; #15;  end
always begin #3.1; clkv = 1; #9.3; clkv = 0; #6.2; end

task automatic check(input string name, input [127:0] got, input [127:0] want, input integer w, input skip);
	if (skip) skipped = skipped + 1;
	else begin
		compares = compares + 1;
		if ((got & ((128'd1 << w) - 1)) !== (want & ((128'd1 << w) - 1))) begin
			errors = errors + 1;
			begin : find
				integer j, k;
				k = -1;
				for (j = 0; j < seen_k; j = j + 1) if (seen_n[j] == name) k = j;
				if (k < 0) begin k = seen_k; seen_n[k] = name; seen_c[k] = 0; seen_k = seen_k + 1; end
				seen_c[k] = seen_c[k] + 1;
				if (seen_c[k] <= 3) $display("%t %s: got %h want %h", $time, name, got, want);
			end
		end
	end
endtask


// The time of the last write to each word, in units of the wide port's word, for the skip rule.
`define SKIP 40.0

// ---------------------------------------------------------------------------------------------------------------
// Case 1: dpram default form, one clock, both ports write (mdec iIDCTiTable 6x11) and a wider one (cd_top 7x55).
generate
genvar gi;
for (gi = 0; gi < 2; gi = gi + 1) begin : c_tdp
	localparam AW = gi ? 7 : 6, DW = gi ? 55 : 11;
	reg en_a = 1, en_b = 1, we_a = 0, we_b = 0; reg [AW-1:0] ad_a = 0, ad_b = 0; reg [DW-1:0] d_a = 0, d_b = 0;
	wire [DW-1:0] qa, qb, ra, rb;
	real tw [0:2**AW-1];
	reg sa = 0, sb = 0;
	psx_a5_tdp #(.AW(AW), .BYTES(1), .BSIZE(DW)) dut(.clk(clk2), .en_a(en_a), .addr_a(ad_a), .d_a(d_a), .we_a(we_a),
		.be_a(1'b1), .q_a(qa), .en_b(en_b), .addr_b(ad_b), .d_b(d_b), .we_b(we_b), .be_b(1'b1), .q_b(qb));
	ref_dpram #(.AW(AW), .DW(DW)) rf(.clock_a(clk2), .clken_a(en_a), .address_a(ad_a), .data_a(d_a), .wren_a(we_a),
		.q_a(ra), .clock_b(clk2), .clken_b(en_b), .address_b(ad_b), .data_b(d_b), .wren_b(we_b), .q_b(rb));
	integer i;
	initial for (i = 0; i < 2**AW; i = i + 1) tw[i] = -1000;
	reg live = 0;
	always @(posedge clk2) begin
		// the other port's write in this edge or the last two: the mixed-port read is unspecified
		if (en_a) sa = ((we_b && en_b && ad_b == ad_a) || ($realtime - tw[ad_a] < `SKIP ));
		if (en_b) sb = ((we_a && en_a && ad_a == ad_b) || ($realtime - tw[ad_b] < `SKIP ));
		if (en_a && we_a) tw[ad_a] = $realtime;
		if (en_b && we_b) tw[ad_b] = $realtime;
		#1;
		if (live) begin
			check($sformatf("tdp%0d.a", gi), qa, ra, DW, sa);
			check($sformatf("tdp%0d.b", gi), qb, rb, DW, sb);
		end
		live <= 1;
		en_a <= $random; en_b <= ($random % 4) != 0; we_a <= $random; we_b <= ($random % 3) == 0;
		ad_a <= $random % 8; ad_b <= $random % 8; d_a <= {$random, $random}; d_b <= {$random, $random};
		if (($random % 5) == 0) begin ad_a <= $random; ad_b <= $random; end
		#0.1 if (we_a && we_b && ad_a == ad_b) we_b <= 0;
	end
end
endgenerate

// ---------------------------------------------------------------------------------------------------------------
// Case 2: psx_a5_sdp, equal widths on two clocks: cpu icache (A writes on clk3x, B reads on clk1x, 8x32) and the
// datacache's reversed use (write on clk1x, read on clk2x, 14x6 at a reduced depth of 2**8 for speed is NOT done:
// the depth is the instance's).
generate
for (gi = 0; gi < 2; gi = gi + 1) begin : c_sdp
	localparam AW = gi ? 14 : 8, DW = gi ? 6 : 32;
	wire wclk = gi ? clk1 : clk3, rclk = gi ? clk2 : clk1;
	reg wen = 1, we = 0, ren = 1; reg [AW-1:0] wa = 0, ra = 0; reg [DW-1:0] wd = 0;
	wire [DW-1:0] q, rq, unused;
	real tw [0:2**AW-1];
	psx_a5_sdp #(.WAW(AW), .WDW(DW), .RAW(AW), .RDW(DW)) dut(.wclk(wclk), .wen(wen), .we(we), .waddr(wa), .wdata(wd),
		.rclk(rclk), .ren(ren), .raddr(ra), .q(q));
	ref_dpram #(.AW(AW), .DW(DW)) rf(.clock_a(wclk), .clken_a(wen), .address_a(wa), .data_a(wd), .wren_a(we),
		.q_a(unused), .clock_b(rclk), .clken_b(ren), .address_b(ra), .data_b({DW{1'b0}}), .wren_b(1'b0), .q_b(rq));
	integer i;
	initial for (i = 0; i < 2**AW; i = i + 1) tw[i] = -1000;
	always @(posedge wclk) begin
		if (wen && we) tw[wa] = $realtime;
		#1 wen <= ($random % 4) != 0; we <= $random; wa <= $random % 16; wd <= $random;
	end
	reg live = 0, s = 0;
	always @(posedge rclk) begin
		#0.5 if (ren) s = ($realtime - 0.5 - tw[ra] < `SKIP);
		#1;
		if (live) check($sformatf("sdp%0d", gi), q, rq, DW, s);
		live <= 1;
		ren <= ($random % 4) != 0; ra <= $random % 16;
	end
end
endgenerate

// ---------------------------------------------------------------------------------------------------------------
// Case 3: psx_a5_sdp mixed widths, wide write, narrow read: gpu lineram (8x64 -> 10x16, clk2x, one clock) and
// gpu_videoout (9x64 -> 11x16, clk2x -> clkvid), and cd_xa (10x32 -> 12x8, clk1x).
generate
for (gi = 0; gi < 3; gi = gi + 1) begin : c_dif
	localparam WAW = gi == 2 ? 10 : gi ? 9 : 8, WDW = gi == 2 ? 32 : 64;
	localparam RAW = WAW + 2, RDW = WDW / 4;
	wire wclk = gi == 2 ? clk1 : clk2, rclk = gi == 1 ? clkv : gi == 2 ? clk1 : clk2;
	reg wen = 1, we = 0, ren = 1; reg [WAW-1:0] wa = 0; reg [RAW-1:0] ra = 0; reg [WDW-1:0] wd = 0;
	wire [RDW-1:0] q, rq; wire [WDW-1:0] unused;
	real tw [0:2**WAW-1];
	psx_a5_sdp #(.WAW(WAW), .WDW(WDW), .RAW(RAW), .RDW(RDW)) dut(.wclk(wclk), .wen(wen), .we(we), .waddr(wa),
		.wdata(wd), .rclk(rclk), .ren(ren), .raddr(ra), .q(q));
	ref_dpram #(.AW(WAW), .DW(WDW), .AWB(RAW), .DWB(RDW)) rf(.clock_a(wclk), .clken_a(wen), .address_a(wa),
		.data_a(wd), .wren_a(we), .q_a(unused), .clock_b(rclk), .clken_b(ren), .address_b(ra), .data_b({RDW{1'b0}}),
		.wren_b(1'b0), .q_b(rq));
	integer i;
	initial for (i = 0; i < 2**WAW; i = i + 1) tw[i] = -1000;
	always @(posedge wclk) begin
		if (wen && we) tw[wa] = $realtime;
		#1 wen <= ($random % 4) != 0; we <= $random; wa <= $random % 8; wd <= {$random, $random};
	end
	reg live = 0, s = 0;
	always @(posedge rclk) begin
		#0.5 if (ren) s = ($realtime - 0.5 - tw[ra >> 2] < `SKIP);
		#1;
		if (live) check($sformatf("dif%0d", gi), q, rq, RDW, s);
		live <= 1;
		ren <= ($random % 4) != 0; ra <= $random % 32;
	end
end
endgenerate

// ---------------------------------------------------------------------------------------------------------------
// Case 4: psx_a5_dpram_split, the cpu scratchpad: A reads and writes on clk1x with clken_a, B reads on clk2x (8x8).
reg sp_en = 1, sp_we = 0; reg [7:0] sp_a = 0, sp_d = 0, sp_b = 0;
wire [7:0] sp_qa, sp_qb, sp_ra, sp_rb;
real sp_tw [0:255];
psx_a5_dpram_split #(.AW(8), .DW(8)) sp_dut(.clock_a(clk1), .clken_a(sp_en), .address_a(sp_a), .data_a(sp_d),
	.wren_a(sp_we), .q_a(sp_qa), .clock_b(clk2), .clken_b(1'b1), .address_b(sp_b), .q_b(sp_qb));
ref_dpram #(.AW(8), .DW(8)) sp_ref(.clock_a(clk1), .clken_a(sp_en), .address_a(sp_a), .data_a(sp_d), .wren_a(sp_we),
	.q_a(sp_ra), .clock_b(clk2), .clken_b(1'b1), .address_b(sp_b), .data_b(8'd0), .wren_b(1'b0), .q_b(sp_rb));
integer spi; initial for (spi = 0; spi < 256; spi = spi + 1) sp_tw[spi] = -1000;
reg sp_live = 0, sp_s;
always @(posedge clk1) begin
	if (sp_en && sp_we) sp_tw[sp_a] = $realtime;
	#1;
	if (sp_live) check("split.a", sp_qa, sp_ra, 8, 1'b0);
	sp_live <= 1;
	sp_en <= ($random % 4) != 0; sp_we <= $random; sp_a <= $random % 16; sp_d <= $random;
end
reg sp_liveb = 0;
always @(posedge clk2) begin
	#0.5 sp_s = $realtime - 0.5 - sp_tw[sp_b] < `SKIP;
	#1;
	if (sp_liveb) check("split.b", sp_qb, sp_rb, 8, sp_s);
	sp_liveb <= 1;
	sp_b <= $random % 16;
end

// ---------------------------------------------------------------------------------------------------------------
// Case 5: psx_a5_tdp_mixed, the memory card (wide 7x64, narrow 9x16, one clock clk2x, both write, clock enables).
reg mc_ew = 1, mc_en = 1, mc_ww = 0, mc_wn = 0; reg [6:0] mc_aw = 0; reg [8:0] mc_an = 0;
reg [63:0] mc_dw = 0; reg [15:0] mc_dn = 0;
wire [63:0] mc_qw, mc_rw; wire [15:0] mc_qn, mc_rn;
psx_a5_tdp_mixed #(.WAW(7), .WDW(64), .NAW(9), .NDW(16)) mc_dut(.clk(clk2), .en_w(mc_ew), .addr_w(mc_aw),
	.d_w(mc_dw), .we_w(mc_ww), .q_w(mc_qw), .en_n(mc_en), .addr_n(mc_an), .d_n(mc_dn), .we_n(mc_wn), .q_n(mc_qn));
ref_dpram #(.AW(7), .DW(64), .AWB(9), .DWB(16)) mc_ref(.clock_a(clk2), .clken_a(mc_ew), .address_a(mc_aw),
	.data_a(mc_dw), .wren_a(mc_ww), .q_a(mc_rw), .clock_b(clk2), .clken_b(mc_en), .address_b(mc_an), .data_b(mc_dn),
	.wren_b(mc_wn), .q_b(mc_rn));
real mc_tww [0:127], mc_twn [0:127];
integer mci; initial for (mci = 0; mci < 128; mci = mci + 1) begin mc_tww[mci] = -1000; mc_twn[mci] = -1000; end
reg mc_live = 0, mc_sw = 0, mc_sn = 0;
always @(posedge clk2) begin
	if (mc_ew) mc_sw = ((mc_wn && mc_en && mc_an[8:2] == mc_aw) || $realtime - mc_twn[mc_aw] < `SKIP);
	if (mc_en) mc_sn = ((mc_ww && mc_ew && mc_an[8:2] == mc_aw) || $realtime - mc_tww[mc_an[8:2]] < `SKIP);
	if (mc_ew && mc_ww) mc_tww[mc_aw] = $realtime;
	if (mc_en && mc_wn) mc_twn[mc_an[8:2]] = $realtime;
	#1;
	if (mc_live) begin check("memcard.w", mc_qw, mc_rw, 64, mc_sw); check("memcard.n", mc_qn, mc_rn, 16, mc_sn); end
	mc_live <= 1;
	mc_ew <= ($random % 4) != 0; mc_en <= ($random % 4) != 0; mc_ww <= ($random % 3) == 0; mc_wn <= $random;
	mc_aw <= $random % 4; mc_an <= $random % 16; mc_dw <= {$random, $random}; mc_dn <= $random;
	#0.1 if (mc_ww && mc_wn && mc_an[8:2] == mc_aw) mc_wn <= 0;
end

// ---------------------------------------------------------------------------------------------------------------
// Case 6: psx_a5_dif_x2, the joypad buffer: narrow A 7x8 on clk1x, wide B 4x64 on clk2x, both read and write.
reg jp_wa = 0, jp_wb = 0; reg [6:0] jp_aa = 0; reg [3:0] jp_ab = 0; reg [7:0] jp_da = 0; reg [63:0] jp_db = 0;
wire [7:0] jp_qa, jp_ra; wire [63:0] jp_qb, jp_rb;
psx_a5_dif_x2 #(.NAW(7), .NDW(8), .WAW(4), .WDW(64)) jp_dut(.clock_a(clk1), .address_a(jp_aa), .data_a(jp_da),
	.wren_a(jp_wa), .q_a(jp_qa), .clock_b(clk2), .address_b(jp_ab), .data_b(jp_db), .wren_b(jp_wb), .q_b(jp_qb));
ref_dpram #(.AW(7), .DW(8), .AWB(4), .DWB(64)) jp_ref(.clock_a(clk1), .clken_a(1'b1), .address_a(jp_aa),
	.data_a(jp_da), .wren_a(jp_wa), .q_a(jp_ra), .clock_b(clk2), .clken_b(1'b1), .address_b(jp_ab), .data_b(jp_db),
	.wren_b(jp_wb), .q_b(jp_rb));
real jp_twa [0:15], jp_twb [0:15];
integer jpi; initial for (jpi = 0; jpi < 16; jpi = jpi + 1) begin jp_twa[jpi] = -1000; jp_twb[jpi] = -1000; end
reg jp_live = 0, jp_liveb = 0, jp_sa, jp_sb;
always @(posedge clk1) begin
	if (jp_wa) jp_twa[jp_aa[6:3]] = $realtime;
	#0.5 jp_sa = $realtime - 0.5 - jp_twb[jp_aa[6:3]] < `SKIP;
	#0.5;
	jp_wa <= $random; jp_aa <= $random % 64; jp_da <= $random;
	// port A's q as the next clk1x edge samples it: the replacement's q moves on clk2x edges, so a compare just
	// after this edge would miss a q that is a clk2x early
	#28;
	if (jp_live) check("joypad.a", jp_qa, jp_ra, 8, jp_sa);
	jp_live <= 1;
end
// both ports writing one word at one edge is unspecified in the original: not driven
initial forever begin
	#28;
	if (jp_wa && jp_wb && jp_ab == jp_aa[6:3]) jp_wb = 0;
	#2;
end
always @(posedge clk2) begin
	if (jp_wb) jp_twb[jp_ab] = $realtime;
	#0.5 jp_sb = $realtime - 0.5 - jp_twa[jp_ab] < `SKIP;
	#1;
	if (jp_liveb) check("joypad.b", jp_qb, jp_rb, 64, jp_sb);
	jp_liveb <= 1;
	jp_wb <= ($random % 3) == 0; jp_ab <= $random % 8; jp_db <= {$random, $random};
end

// ---------------------------------------------------------------------------------------------------------------
// Case 7: psx_a5_mlab against RamMLAB's altdpram (registered write, asynchronous read): the cpu regfile 32x5 and
// the spu 103x5. The read is compared continuously (each clock, and half a clock after), skipped for the word written
// at this edge (CONSTRAINED_DONT_CARE).
generate
for (gi = 0; gi < 2; gi = gi + 1) begin : c_mlab
	localparam W = gi ? 103 : 32, AW = 5;
	reg we = 0; reg [AW-1:0] wa = 0, ra = 0; reg [W-1:0] d = 0;
	wire [W-1:0] q, rq;
	psx_a5_mlab #(.W(W), .AW(AW)) dut(.clk(clk1), .we(we), .d(d), .wa(wa), .ra(ra), .q(q));
	altdpram #(.indata_aclr("OFF"), .indata_reg("INCLOCK"), .intended_device_family("Cyclone V"),
		.lpm_type("altdpram"), .ram_block_type("MLAB"), .outdata_aclr("OFF"), .outdata_reg("UNREGISTERED"),
		.rdaddress_aclr("OFF"), .rdaddress_reg("UNREGISTERED"), .rdcontrol_aclr("OFF"), .rdcontrol_reg("UNREGISTERED"),
		.read_during_write_mode_mixed_ports("CONSTRAINED_DONT_CARE"), .width(W), .widthad(AW), .width_byteena(1),
		.wraddress_aclr("OFF"), .wraddress_reg("INCLOCK"), .wrcontrol_aclr("OFF"), .wrcontrol_reg("INCLOCK"))
	rf(.data(d), .inclock(clk1), .outclock(clk1), .rdaddress(ra), .wraddress(wa), .wren(we), .q(rq), .aclr(1'b0),
	   .byteena(1'b1), .inclocken(1'b1), .outclocken(1'b1), .rdaddressstall(1'b0), .rden(1'b1),
	   .wraddressstall(1'b0));
	reg live = 0;
	always @(posedge clk1) begin
		#1;
		if (live) check($sformatf("mlab%0d", gi), q, rq, W, 1'b0);
		live <= 1;
		we <= $random; wa <= $random; d <= {$random, $random, $random, $random};
		#7 ra = $random;
		#1 if (live) check($sformatf("mlab%0d.mid", gi), q, rq, W, we && ra == wa);
	end
end
endgenerate

initial begin
	#(30.0 * N);
	begin : rep
		integer j;
		for (j = 0; j < seen_k; j = j + 1) $display("  %s: %0d mismatches", seen_n[j], seen_c[j]);
	end
	$display("compares %0d, skipped %0d (mixed-port read-during-write), errors %0d", compares, skipped, errors);
	if (errors == 0 && compares > 0) $display("PASS psx_ram_a5 %0d", compares);
	else $display("FAIL psx_ram_a5");
	$finish;
end

endmodule
