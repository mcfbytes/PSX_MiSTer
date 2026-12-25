// SPDX-License-Identifier: GPL-3.0-or-later
// The core's GPU (GHDL's netlist of rtl/gpu.vhd) draws one random command list into DDRAM2 through de25_ddram_split and
// de25_lp4b on a timed memory, the scaler reading beside it, or (IDEAL) into a plain memory of a set latency.
`timescale 1ns/1ps
module psx_vram_tb;
parameter IDEAL = 0;
localparam real KP = 10.003, VP = 18.624;
integer seed, ncmd, r24, h480, scal, wt, fx, i, x, y;
string dump;
reg clk1x = 0, clk2x = 0, clkvid = 0, clka = 0, clkb = 0;
always begin #7.3815 clk2x = 1; clk1x = ~clk1x; #7.3815 clk2x = 0; end
always #(VP/2) clkvid = ~clkvid;
always #(KP/2) clka = ~clka;
always #10 clkb = ~clkb;
reg tg = 0, tg2 = 0, idx = 0;
always @(posedge clk1x) tg <= ~tg;
always @(posedge clk2x) begin tg2 <= tg; idx <= tg2 == tg; end
reg reset = 1, ssr = 0, ce = 0, por = 1, ce_off = 0;
reg [3:0] ba = 0; reg [31:0] bd = 0, dd = 0; reg bw = 0, dw = 0;
wire dreq, act, ssi, busy, dv; wire [63:0] dout;
wire g_rd, g_we; wire [7:0] g_bc, g_be; wire [27:0] g_adr; wire [63:0] g_din; wire paused;
// rtl/psx_top.vhd's DDR3 arbiter, one client standing for the memory cards and the SPU, and its mux
reg a_act = 0, vpause = 0, a_we = 0, a_rd = 0, c_ack = 0, c_req = 0, c_we = 0; reg [7:0] a_bc = 0, c_bc = 0;
reg [27:0] a_adr = 0, c_adr = 0; reg [63:0] a_din = 0, c_din = 0; reg [1:0] as = 0;
wire rd = a_act ? a_rd : g_rd, we = a_act ? a_we : g_we;
wire [7:0] bc = a_act ? a_bc : g_bc, be = a_act ? 8'hFF : g_be;
wire [27:0] adr = a_act ? a_adr : g_adr; wire [63:0] din = a_act ? a_din : g_din;
always @(posedge clk2x) begin
	c_ack <= 0;
	if (reset) begin a_act <= 0; vpause <= 0; as <= 0; end
	else case (as)
		0: if (c_req) begin vpause <= 1; as <= 1; end
		1: if (paused) begin as <= 2; a_act <= 1; a_bc <= c_bc; a_adr <= c_adr; a_din <= c_din; a_we <= c_we; a_rd <= ~c_we; end
		2: if (!busy) begin as <= 3; a_we <= 0; a_rd <= 0; c_ack <= 1; end
		3: if (!c_req) begin as <= 0; a_act <= 0; vpause <= 0; end
	endcase
end
// the client: eight single writes, then a read of 8 or 128 words from their block; a reset drops what it does
integer cs = 0, ck = 0, cb = 0, c_ok = 0, c_bad = 0, nrst = 0, cgap = 0; reg ch = 0, c_got = 0, c_stop = 0; reg [31:0] c_seed = 7; reg [63:0] c_tag = 0;
always @(posedge clk2x) begin
	if (reset | ~ce) begin cs <= 0; c_req <= 0; cgap <= 0; end
	else case (cs)
		0: begin if (cgap != 300) cgap <= cgap + 1; if (cgap == 300 && !c_stop) begin cgap <= 0; ck <= 0; cs <= 1; c_tag <= c_tag + 64'h1_0000_0001;
			c_seed <= c_seed * 1103515245 + 12345; cb <= c_seed[26:16]; ch <= c_seed[30:27] == 0; end end
		1: begin c_req <= 1; c_we <= 1; c_bc <= 1; c_adr[27:20] <= 8'h01 + cb[10:9] % 3;
			c_adr[19:0] <= {cb[9:0], 10'd0} + ck * 8; c_din <= c_tag ^ (ck * 64'h0101_0101_0101_0101); cs <= 2; end
		2: if (c_ack) begin c_req <= 0; ck <= ck + 1; cs <= ck == 7 ? 3 : 5; end
		5: if (as == 0) cs <= 1;
		3: if (as == 0) begin c_req <= 1; c_we <= 0; c_bc <= ch ? 8'd128 : 8'd8; c_got <= 0; c_adr[19:0] <= {cb[9:0], 10'd0}; ck <= 0; cs <= 4; end
		4: if (c_ack) c_got <= 1; else if (dv & c_got) begin
			if (ck < 8) begin if (dout === (c_tag ^ (ck * 64'h0101_0101_0101_0101))) c_ok <= c_ok + 1; else begin c_bad <= c_bad + 1; if (c_bad < 5) $display("BAD client word %0d at %h: %h", ck, c_adr, dout); end end
			ck <= ck + 1; if (ck + 1 == c_bc) begin c_req <= 0; cs <= 0; end
		end
	endcase
end
// the contract itself: every word read is the memory as the accepted commands, in their order, left it
reg [63:0] sh [0:1048575]; bit shv [0:1048575]; reg [63:0] xq [0:1023]; bit xv [0:1023]; reg [19:0] xa [0:1023]; integer xw = 0, xr = 0, x_ok = 0, x_bad = 0, wcut = 0;
integer rl [0:8]; initial for (int j = 0; j < 9; j++) rl[j] = 0;
always @(posedge clk2x) begin
	if (dv) begin
		if (xr == xw) begin x_bad = x_bad + 1; if (x_bad < 5) $display("BAD a word nobody asked for, %0t", $realtime); end
		else begin
			if (xv[xr % 1024]) begin
				if (dout === xq[xr % 1024]) x_ok = x_ok + 1;
				else begin x_bad = x_bad + 1; if (x_bad < 5) $display("BAD read %h: %h, not %h", xa[xr % 1024], dout, xq[xr % 1024]); end
			end
			xr = xr + 1;
		end
	end
	if (we & ~busy) begin
		if (bc != 1) wcut = wcut + 1;
		for (int j = 0; j < 8; j++) if (be[j]) sh[adr[22:3]][j*8 +: 8] = din[j*8 +: 8];
		if (&be) shv[adr[22:3]] = 1;
	end
	else if (rd & ~busy) begin
		for (int j = 0; j < bc; j++) begin xa[xw % 1024] = adr[22:3] + j; xq[xw % 1024] = sh[adr[22:3] + j]; xv[xw % 1024] = shv[adr[22:3] + j]; xw = xw + 1; end
		rl[$clog2(bc)] = rl[$clog2(bc)] + 1;
	end
end
// a port that stays busy: the longest BUSY with a command waiting, clk2x cycles
integer bz = 0, bzmax = 0;
always @(posedge clk2x) begin bz <= (busy & (rd | we)) ? bz + 1 : 0; if (bz > bzmax) bzmax <= bz; end
// words read while the core still holds pixels for them in its own write queue: by a texture fetch, a copy, anything else
// HOLD: the DE25's waits. h_copy, h_tex: clk2x cycles a read could have started and did not; h_idle: of h_tex's, with no
// pixel for that word anywhere behind the pipeline
integer h_copy = 0, h_tex = 0, h_idle = 0, h_quad = 0; wire holding;
`ifdef HOLD
wire [16:0] t_wd = {g.igpu_pixelpipeline.reqvramypos, g.igpu_pixelpipeline.reqvramxpos[9:2]};
wire t_h = g.igpu_pixelpipeline.state == 2 && g.reqvramidle && g.texhold;
wire c_h = g.igpu_vram2vram.state == 5 && g.reqvramidle && !g.igpu_vram2vram.row_go;
wire q_h = g.igpu_poly.state == P_RL && g.reqvramidle && !g.pipeline_stall && !g.igpu_poly.row_go;   // a quad's second triangle
assign holding = t_h | c_h | (g.igpu_poly.state == P_RL && g.igpu_poly.rowclash);
always @(posedge clk2x) if (!reset && ce && !ce_off) begin
	if (c_h) h_copy = h_copy + 1;
	if (q_h) h_quad = h_quad + 1;
	if (t_h) begin h_tex = h_tex + 1;
		if (!(pend[t_wd] > 0 || (g.fifoout_wr && g.fifoout_din[80:64] == t_wd) || (g.pixel64filled && g.pixel64addr == t_wd) || (g.pixelwrite && g.pixeladdr[19:3] == t_wd))) h_idle = h_idle + 1;
	end
end
`else
assign holding = 0;
`endif
// +cedrop=1: the clock enable goes away for a while in one of eight cycles of a wait; with quads only while the
// pipeline is empty: upstream's loses pixels otherwise (the core itself pauses only when the GPU is idle)
integer cedrop = 0, ce_n = 0, ce_c = 0; reg [31:0] e_seed = 9;
always @(posedge clk1x) begin
	e_seed <= e_seed * 1103515245 + 12345;
	if (ce_n != 0) begin ce_n <= ce_n - 1; if (ce_n == 1) ce_off <= #1 0; end
	else if (cedrop != 0 && holding && (isquad == 0 || !g.pipeline_busy) && !reset && e_seed[24:22] == 0) begin ce_off <= #1 1; ce_n <= 1 + e_seed[21:15]; ce_c <= ce_c + 1; end
end
localparam P_RL = 20;   // gpu_poly's REQUESTLINE
integer cmd = 0, pend [0:131071], lane [0:524287], k_x = 0, k_y = 0, k_n = 0, e_tex = 0, e_copy = 0, e_else = 0, wlog = 0, k_e = 0; reg pidle = 1; reg [1:0] who = 0; reg k_p = 0; string wname;
// a queued pixel the reader uses: a texture fetch keeps the whole word, a copy only its own
// columns (a polygon from x to xstop), and not what a burst past x = 1023 reads of the next line (a second read replaces it)
function early(input [16:0] a);
	early = 0;
	for (int k = 0; k < 4; k++) if ((lane[{a, 2'(k)}] > 0 || (g.pixel64filled && g.pixel64addr == a && g.pixel64wordena[k])) &&
		(who != 2 || (a[16:8] == k_y && ((int'({a[7:0], 2'(k)}) - k_x) & 1023) < k_n)) &&
		(who != 0 || !k_p || (int'({a[7:0], 2'(k)}) >= k_x && int'({a[7:0], 2'(k)}) < k_e))) early = 1;
endfunction
initial begin for (int j = 0; j < 131072; j++) pend[j] = 0; for (int j = 0; j < 524288; j++) lane[j] = 0;
	if ($value$plusargs("wlog=%s", wname)) wlog = $fopen(wname, "w"); end
always @(posedge clk2x) if (g.fifoout_reset) begin
	for (int j = 0; j < 131072; j++) pend[j] = 0; for (int j = 0; j < 524288; j++) lane[j] = 0;
end
else if (!reset) begin
	pidle <= g.proc_idle; if (pidle & ~g.proc_idle) cmd = cmd + 1;
	if (g.fifoout_wr) begin pend[g.fifoout_din[80:64]] = pend[g.fifoout_din[80:64]] + 1;
		for (int k = 0; k < 4; k++) if (g.fifoout_din[81 + k]) lane[{g.fifoout_din[80:64], 2'(k)}] = lane[{g.fifoout_din[80:64], 2'(k)}] + 1; end
	if (we & ~busy & ~a_act & adr[27:20] == 0) begin
		if (pend[adr[19:3]] > 0) begin pend[adr[19:3]] = pend[adr[19:3]] - 1;
			for (int k = 0; k < 4; k++) if (be[2 * k] && lane[{adr[19:3], 2'(k)}] > 0) lane[{adr[19:3], 2'(k)}] = lane[{adr[19:3], 2'(k)}] - 1; end
		if (wlog != 0) $fdisplay(wlog, "W %0d %h %h %h", cmd, adr[19:3], be, din);
	end
	if (rd & ~busy & ~a_act & adr[27:20] == 0 & who != 3) for (int j = 0; j < bc; j++) begin
		if (early(adr[19:3] + j)) begin
			if (who == 1) e_tex = e_tex + 1; else if (who == 2) e_copy = e_copy + 1; else e_else = e_else + 1;
			if (wlog != 0) $fdisplay(wlog, "R %0d %h %0d", cmd, adr[19:3] + j, who);
		end
	end
	if (g.reqvramenable) begin k_x <= g.reqvramxpos; k_y <= g.reqvramypos; k_n <= g.reqvramsize;
		k_p <= g.poly_reqvramenable; k_e <= int'(g.igpu_poly.xstop) > g.reqvramxpos ? int'(g.igpu_poly.xstop) : g.reqvramxpos + 1; end
	if (g.pipeline_reqvramenable) who <= 1; else if (g.vram2vram_reqvramenable) who <= 2; else if (g.videoout_reqvramenable) who <= 3;
	else if (g.reqvramenable) who <= 0;
end
wire eline, erect, epoly, egpu, efifo;
gpu g
(
	.clk1x(clk1x), .clk2x(clk2x), .clk2xIndex(idx), .clkvid(clkvid), .ce(ce & ~ce_off), .reset(reset), .allowunpause(),
	.savestate_busy(1'b0), .system_paused(1'b0), .ditherOff(1'b0), .interlaced480pHack(h480[0]), .REPRODUCIBLEGPUTIMING(1'b0),
	.videoout_on(1'b1), .isPal(1'b0), .pal60(1'b0), .fpscountOn(1'b0), .noTexture(1'b0), .textureFilter(2'b00),
	.textureFilterStrength(2'b00), .textureFilter2DOff(1'b0), .dither24(1'b0), .render24(r24[0]), .drawSlow(1'b0),
	.debugmodeOn(1'b0), .syncVideoOut(1'b0), .syncInterlace(1'b0), .rotate180(1'b0), .fixedVBlank(1'b0), .vCrop(2'b00),
	.hCrop(1'b0), .oldGPU(1'b0), .Gun1CrosshairOn(1'b0), .Gun1X(8'd0), .Gun1Y_scanlines(9'd0), .Gun1offscreen(1'b0),
	.Gun1IRQ10(), .Gun2CrosshairOn(1'b0), .Gun2X(8'd0), .Gun2Y_scanlines(9'd0), .Gun2offscreen(1'b0), .Gun2IRQ10(),
	.cdSlow(1'b0), .errorOn(1'b0), .errorEna(1'b0), .errorCode(4'd0), .LBAOn(1'b0), .LBAdisplay(20'd0),
	.errorLINE(eline), .errorRECT(erect), .errorPOLY(epoly), .errorGPU(egpu), .errorMASK(), .errorFIFO(efifo),
	.bus_addr(ba), .bus_dataWrite(bd), .bus_read(1'b0), .bus_write(bw), .bus_dataRead(), .bus_stall(),
	.dmaOn(dw), .gpu_dmaRequest(dreq), .gpu_dmaDrawActive(act), .DMA_GPU_waiting(1'b0), .DMA_GPU_writeEna(dw),
	.DMA_GPU_readEna(1'b0), .DMA_GPU_write(dd), .DMA_GPU_read(), .irq_VBLANK(), .irq_GPU(), .vram_pause(vpause), .vram_paused(paused),
	.vram_BUSY(busy), .vram_DOUT(dout), .vram_DOUT_READY(dv), .vram_BURSTCNT(g_bc), .vram_ADDR(g_adr), .vram_DIN(g_din),
	.vram_BE(g_be), .vram_WE(g_we), .vram_RD(g_rd), .hblank_tmr(), .vblank_tmr(), .dotclock(), .video_hsync(), .video_vsync(),
	.video_hblank(), .video_vblank(), .video_DisplayWidth(), .video_DisplayHeight(), .video_DisplayOffsetX(),
	.video_DisplayOffsetY(), .video_ce(), .video_interlace(), .video_r(), .video_g(), .video_b(), .video_isPal(),
	.video_fbmode(), .video_fb24(), .video_hResMode(), .video_frameindex(), .loading_savestate(1'b0), .SS_reset(ssr),
	.SS_DataWrite(32'd0), .SS_Adr(3'd0), .SS_wren_GPU(1'b0), .SS_wren_Timing(1'b0), .SS_rden_GPU(1'b0),
	.SS_rden_Timing(1'b0), .SS_DataRead_GPU(), .SS_DataRead_Timing(), .SS_Idle(ssi)
);
wire up;
generate if (IDEAL) begin : ref_
	// lat clocks to the first word, one word a clock; a write takes wps ps, eight may wait; +jit adds up to jit clocks a read
	reg [63:0] mem [0:1048575]; integer lat, wps, jit, owe = 0, left = 0, jseed = 5;
	initial begin
		if (!$value$plusargs("lat=%d", lat)) lat = 9;
		if (!$value$plusargs("wps=%d", wps)) wps = 0;
		if (!$value$plusargs("jit=%d", jit)) jit = 0;
	end
	reg [19:0] ra = 0; reg [7:0] rn = 0; reg v = 0; reg [63:0] q = 0;
	assign busy = rn != 0 || owe > 8 * wps; assign dv = v; assign dout = q; assign up = 1;
	always @(posedge clk2x) begin
		v <= 0;
		owe = owe > 14763 ? owe - 14763 : 0;
		if (we & ~busy) begin owe = owe + wps; for (int j = 0; j < 8; j++) if (be[j]) mem[adr[22:3]][j*8 +: 8] <= din[j*8 +: 8]; end
		if (rd & ~busy) begin ra <= adr[22:3]; rn <= bc; left <= lat + (jit == 0 ? 0 : $unsigned($random(jseed)) % (jit + 1)); end
		else if (rn != 0) begin
			if (left != 0) left <= left - 1;
			else begin v <= 1; q <= mem[ra]; ra <= ra + 1; rn <= rn - 1; end
		end
	end
end
else begin : dut
	wire [28:0] b_a; wire [7:0] b_bc, b_be; wire b_bs, b_dv, b_rd, b_we; wire [63:0] b_do, b_di;
	de25_ddram_split s (.clk(clk2x), .rst(por), .m_addr({4'b0011, adr[27:3]}), .m_burstcnt(bc), .m_busy(busy), .m_dout(dout),
		.m_dout_ready(dv), .m_rd(rd), .m_din(din), .m_be(be), .m_we(we), .a_addr(), .a_burstcnt(), .a_busy(1'b1),
		.a_dout(64'd0), .a_dout_ready(1'b0), .a_rd(), .a_din(), .a_be(), .a_we(), .b_addr(b_a), .b_burstcnt(b_bc),
		.b_busy(b_bs), .b_dout(b_do), .b_dout_ready(b_dv), .b_rd(b_rd), .b_din(b_di), .b_be(b_be), .b_we(b_we));
	reg v_rd = 0; reg [27:0] v_a = 28'h3000000; wire v_bs, v_dv; integer v_n = 0, v_w = 0, vmax = 0;
	realtime v_t; real vlat = 0;
	wire [127:0] v_q;
	de25_lp4b #(.CPU(0)) m (.clk_br(clkb), .ninit_done(por), .rst_br(por), .clk_axi(clka), .axi_locked(1'b1), .rst_ddr(por),
		.ready(up), .fail(), .rerr(), .t_cal(), .core_open(), .ram1_clk(clk2x), .rst_ram1(por), .ram1_reset_req(1'b0),
		.ram1_address(b_a), .ram1_burstcount(b_bc), .ram1_waitrequest(b_bs), .ram1_readdata(b_do), .ram1_readdatavalid(b_dv),
		.ram1_read(b_rd), .ram1_writedata(b_di), .ram1_byteenable(b_be), .ram1_write(b_we),
		.h2f_address(27'd0), .h2f_burstcount(8'd0), .h2f_waitrequest(), .h2f_readdata(), .h2f_readdatavalid(), .h2f_read(1'b0),
		.h2f_writedata(64'd0), .h2f_byteenable(8'd0), .h2f_write(1'b0),
		.vbuf_reset_req(1'b0), .vbuf_address(v_a), .vbuf_burstcount(8'd16), .vbuf_waitrequest(v_bs), .vbuf_readdata(v_q),
		.vbuf_readdatavalid(v_dv), .vbuf_read(v_rd), .vbuf_ok(), .LPDDR4B_REFCLK_p(1'b0), .LPDDR4B_CS_n(), .LPDDR4B_CA(),
		.LPDDR4B_CK(), .LPDDR4B_CK_n(), .LPDDR4B_CKE(), .LPDDR4B_DM(), .LPDDR4B_DQ(), .LPDDR4B_DQS(), .LPDDR4B_DQS_n(),
		.LPDDR4B_RESET_n(), .LPDDR4B_RZQ(1'b0));
	// the scaler: a 256-byte burst every 3.5 us, 640x480x4 at 60 Hz, and the longest wait for one
	always @(posedge clka) if (up && scal != 0) begin
		v_n <= v_n == 349 ? 0 : v_n + 1;
		if (v_n == 349 && v_w == 0) begin v_rd <= 1; v_w <= 16; v_t = $realtime; end
		else if (v_rd && !v_bs) begin v_rd <= 0; v_a <= {v_a[27:16], v_a[15:0] + 16'd16}; end
		if (v_dv) begin v_w <= v_w - 1; if (v_w == 1 && $realtime - v_t > vlat) vlat = $realtime - v_t; end
	end
end endgenerate

integer dma = 0; reg [31:0] d_seed = 3;
function integer rn(input integer lo, input integer hi); rn = lo + $unsigned($random(seed)) % (hi - lo + 1); endfunction
task w(input [3:0] a, input [31:0] v);
	begin   // +dma=1: half of the command words by the GPU's DMA port
		d_seed = d_seed * 1103515245 + 12345;
		if (dma != 0 && a == 0 && d_seed[20]) begin dd = v; dw = 1; end else begin ba = a; bd = v; bw = 1; end
		@(posedge clk1x); #1 bw = 0; dw = 0;
	end
endtask
task room; begin @(posedge clk1x); #1; while (!dreq) begin @(posedge clk1x); #1; end end endtask
function [31:0] xy(input integer px, input integer py); xy = {5'd0, py[10:0], 5'd0, px[10:0]}; endfunction
function [31:0] uv(input [15:0] hi); uv = {hi, 8'(rn(0, 255)), 8'(rn(0, 255))}; endfunction
reg [15:0] clut, page; reg [4:0] f; integer n, cx, cy, sz, kind; realtime t0, t1;
task poly;
	begin
		f = $random(seed); f[3] = fx ? 1'b1 : f[3]; if (fx) f = 5'b01100 | {3'd0, f[1], 1'b0};
		sz = fx ? 90 : (rn(0, 3) == 0 ? 200 : 40); cx = rn(0, 600); cy = rn(0, 400);
		clut = {1'b0, 9'(rn(480, 487)), 6'(rn(32, 47))}; page = 16'(rn(10, 13)) | (16'(rn(0, 3)) << 5) | (16'(rn(0, 2)) << 7);
		n = f[3] ? 4 : 3;
		w(0, {3'b001, f, 24'($random(seed))});
		for (i = 0; i < n; i = i + 1) begin
			if (i != 0 && f[4]) w(0, {8'd0, 24'($random(seed))});
			w(0, fx ? xy(cx + (i & 1) * sz, cy + (i >> 1) * sz) : xy(cx + rn(-sz, sz), cy + rn(-sz, sz)));
			if (f[2]) w(0, uv(i == 0 ? clut : i == 1 ? page : 16'd0));
		end
	end
endtask
integer bat = 0, sx, sy, swi, shi, dx, dy, kk;
task texpage(input integer px, input integer py, input integer col); w(0, 32'hE1000400 | col << 7 | (py / 256) << 4 | px / 64); endtask
task trect(input integer x0, input integer y0, input integer u0, input integer v0, input integer ww, input integer hh);
	begin w(0, 32'h65808080); w(0, xy(x0, y0)); w(0, {1'b0, 9'd480, 6'd32, 8'(v0), 8'(u0)}); w(0, {16'(hh), 16'(ww)}); end
endtask
task copy(input integer x0, input integer y0, input integer x1, input integer y1, input integer ww, input integer hh);
	begin w(0, 32'h80000000); w(0, xy(x0, y0)); w(0, xy(x1, y1)); w(0, {16'(hh), 16'(ww)}); end
endtask
// feed: commands that read what was just drawn, copied, filled or sent
task feed;
	begin
		sx = 64 * rn(0, 9); sy = 256 * rn(0, 1) + rn(0, 180); if (sy > 440) sy = 440; swi = rn(1, 60); shi = rn(1, 30); kk = rn(0, 9);
		if (rn(0, 1)) begin w(0, 32'h01000000); room; end
		case (kk)
			0, 1, 2: begin texpage(sx, sy, 2); w(0, {8'h60, 24'($random(seed))}); w(0, xy(sx, sy)); w(0, {16'(shi), 16'(swi)}); room;
				trect(rn(0, 700), rn(0, 400), 0, sy & 255, swi, shi); end
			3: begin texpage(sx, sy, 2); w(0, {8'h02, 24'($random(seed))}); w(0, xy(sx, sy)); w(0, {16'(shi), 16'd48}); room; trect(rn(0, 700), rn(0, 400), rn(0, 16), sy & 255, 32, shi); end
			4: begin texpage(sx, sy, rn(0, 2)); w(0, 32'hA0000000); w(0, xy(sx, sy)); w(0, {16'd16, 16'd16}); for (i = 0; i < 128; i = i + 1) begin if (i % 16 == 0) room; w(0, $random(seed)); end room;
				trect(rn(0, 700), rn(0, 400), 0, sy & 255, 16, 16); end
			5: begin texpage(sx, sy, 2); trect(sx + rn(0, 20), sy + rn(0, 4), 0, sy & 255, swi, shi); end   // over its own texture
			6: begin copy(rn(0, 1000), rn(0, 400), sx, sy, swi, shi); room; texpage(sx, sy, 2); trect(rn(0, 700), rn(0, 400), 0, sy & 255, swi, shi); end
			default: begin x = rn(0, 1023); y = rn(0, 511); copy(x, y, x + rn(-20, 20), y + (rn(0, 1) ? 1 : rn(-2, 3)), rn(1, 200), rn(1, 30)); end
		endcase
	end
endtask
// quad: blended or masked quads; one in two folded, so that its second triangle draws over the first
task quad(input integer x0, input integer y0, input integer ww, input integer hh, input integer fold);
	begin f = {1'($random(seed)), 1'b1, 1'($random(seed)), 1'b1, 1'b0}; if (bat != 0) f = 5'b01010; clut = {1'b0, 9'd480, 6'd32}; page = 16'h010A | (16'(rn(0, 3)) << 5);
		if (bat == 0) begin w(0, {8'hE6, 22'd0, 2'(rn(0, 7) == 0 ? rn(1, 3) : 0)}); room; end
		w(0, {3'b001, f, 24'($random(seed))});
		for (i = 0; i < 4; i = i + 1) begin
			if (i != 0 && f[4]) w(0, {8'd0, 24'($random(seed))});
			w(0, i == 3 && fold != 0 ? xy(x0 + ww / 5, y0 + hh / 7) : xy(x0 + (i & 1) * ww, y0 + (i >> 1) * hh + (i & 1) * (bat != 0 ? 0 : 3)));
			if (f[2]) w(0, uv(i == 0 ? clut : i == 1 ? page : 16'd0));
		end
	end
endtask
// batch: forty commands of one kind, for the time they take
task batch1(input integer k);
	begin
		x = (wt % 8) * 64; y = (wt / 8 % 6) * 40;
		case (k)
			1: begin w(0, 32'h20406080); w(0, xy(x, y)); w(0, xy(x + 60, y)); w(0, xy(x, y + 38)); end
			2: begin w(0, 32'h2C808080); w(0, xy(x, y)); w(0, {16'h7820, 16'd0}); w(0, xy(x + 60, y)); w(0, {16'h010A, 8'd0, 8'd60}); w(0, xy(x, y + 38)); w(0, {16'd0, 8'd38, 8'd0}); w(0, xy(x + 60, y + 38)); w(0, {16'd0, 8'd38, 8'd60}); end
			3: begin texpage(640, 0, 2); trect(x, y, 0, wt, 60, 38); end
			4: begin w(0, 32'h2E808080); w(0, xy(x, y)); w(0, {16'h7820, 16'd0}); w(0, xy(x + 60, y)); w(0, {16'h010A, 8'd0, 8'd60}); w(0, xy(x, y + 38)); w(0, {16'd0, 8'd38, 8'd0}); w(0, xy(x + 60, y + 38)); w(0, {16'd0, 8'd38, 8'd60}); end
			5: begin w(0, {8'h40, 24'h123456}); w(0, xy(x, y)); w(0, xy(x + 60, y + 38)); end
			6: begin w(0, {8'h02, 24'h123456}); w(0, xy(x, y)); w(0, {16'd38, 16'd64}); end
			7: copy(640 + wt, 0, x, y, 60, 38);
			8: copy(x, y + 1, x, y, 60, 38);
			9: copy(x, y, x + 8, y, 60, 38);
			10: copy(x, y, x, y + 2, 60, 38);
			11: copy(x, y, x, y + 1, 60, 38);
			12: copy(x, y, x + 3, y + 1, 200, 38);
			13: begin texpage(x, 0, 2); w(0, {8'h60, 24'($random(seed))}); w(0, xy(x, y)); w(0, {16'd38, 16'd60}); room; w(0, 32'h01000000); trect(640, 256, 0, y, 60, 38); end
			14: begin texpage(x, 0, 2); w(0, 32'h01000000); trect(x + 2, y + 1, 0, y, 58, 38); end
			15: begin texpage(704, 256, 2); w(0, 32'hA0000000); w(0, xy(704, 256)); w(0, {16'd16, 16'd16}); for (i = 0; i < 128; i = i + 1) begin if (i % 16 == 0) room; w(0, $random(seed)); end room; trect(x, y, 0, 0, 16, 16); end
			17: quad(x, y, 60, 38, 0);
			18: quad(x, y, 60, 38, 1);
			19: quad(x + 3, y, 8, 8, 0);
			20: quad(x + 3, y, 8, 8, 1);
			16: begin texpage(640, 0, 0); trect(x, y, 0, wt, 60, 38); end
		endcase
	end
endtask
task quads; if (rn(0, 9) == 0) poly; else quad(rn(0, 900), rn(0, 400), rn(1, 3) * rn(2, 24), rn(1, 3) * rn(2, 20), rn(0, 1)); endtask
integer fd, rr, nr, seed0, clean, isfeed, rsth, n_rh, n_aim, isquad;
task init;
	begin
	w(4, 32'h00000000); repeat (10) @(posedge clk1x); #1;
	w(4, 32'h04000002); w(4, 32'h06C60260); w(4, 32'h0703FC10); w(4, 32'h08000001); w(4, 32'h05000000); w(4, 32'h03000000);
	w(0, 32'hE1000400); w(0, 32'hE3000000); w(0, {8'hE4, 5'd0, 9'd511, 10'd1023}); w(0, 32'hE5000000); w(0, 32'hE6000000);
	w(4, 32'h04000002);
	end
endtask
initial begin
	if (!$value$plusargs("seed=%d", seed)) seed = 1;
	seed0 = seed;
	if (!$value$plusargs("rst=%d", nr)) nr = 0;
	if (!$value$plusargs("clean=%d", clean)) clean = 0;
	if (!$value$plusargs("feed=%d", isfeed)) isfeed = 0;
	if (!$value$plusargs("quad=%d", isquad)) isquad = 0;   // blended and masked quads, half of them folded
	if (!$value$plusargs("rsth=%d", rsth)) rsth = 0;       // the resets of +rst during a wait
	if (!$value$plusargs("batch=%d", bat)) bat = 0;
	if (!$value$plusargs("cedrop=%d", cedrop)) cedrop = 0;
	if (!$value$plusargs("dma=%d", dma)) dma = 0;
	if (!$value$plusargs("n=%d", ncmd)) ncmd = 150; n_rh = 0;
	if (!$value$plusargs("r24=%d", r24)) r24 = 0;
	if (!$value$plusargs("h480=%d", h480)) h480 = 0;
	if (!$value$plusargs("scal=%d", scal)) scal = 0;
	if (!$value$plusargs("fx=%d", fx)) fx = 0;
	if (!$value$plusargs("dump=%s", dump)) dump = "vram.hex";
	#200 por = 0; repeat (5) @(posedge clk1x); #1 ssr = 1; repeat (5) @(posedge clk1x); #1 ssr = 0;
	wait (up); repeat (400) @(posedge clk1x); #1 reset = 0; ce = 1; repeat (20) @(posedge clk1x); #1;
	for (rr = 0; rr < nr; rr = rr + 1) begin   // core resets at random points of the drawing, then the savestate unit's settling
		init;
		fork : work
			begin forever begin room; if (rsth != 0 && isquad != 0) quad(rn(0, 900), rn(0, 400), rn(8, 60), rn(4, 30), 1); else if (rsth != 0) feed; else if (rn(0, 5) == 0) begin w(0, 32'h80000000); w(0, xy(rn(0, 1000), rn(0, 400))); w(0, xy(rn(0, 500), rn(0, 400))); w(0, {16'd60, 16'd300}); end else poly; end end
			begin repeat (rn(400, 9000)) @(posedge clk2x); if (rsth != 0) begin : aim for (n_aim = 0; n_aim < 60000 && !holding; n_aim = n_aim + 1) @(posedge clk2x); repeat (rn(0, isquad != 0 ? 1 : 3)) @(posedge clk2x); end end
		join_any
		disable work;
		bw = 0; dw = 0; #1 reset = 1; if (holding) n_rh = n_rh + 1; if (rsth != 0 && rn(0, 1)) ssr = 1; nrst = nrst + 1; repeat (rn(3, 40)) @(posedge clk1x); #1 ssr = 0; repeat (2048) @(posedge clk1x); #1 reset = 0; repeat (5) @(posedge clk1x); #1;
	end
	seed = seed0;
	init;
	for (rr = 0; rr < 2; rr = rr + 1) begin room; w(0, 32'h02204060); w(0, xy(0, rr * 256)); w(0, {16'd256, 16'd1023}); end
	room; w(0, 32'hA0000000); w(0, xy(640, 0)); w(0, {16'd128, 16'd128});
	for (wt = 0; wt < 8192; wt = wt + 1) begin if (wt % 16 == 0) room; w(0, $random(seed)); end
	room; w(0, 32'hA0000000); w(0, xy(512, 480)); w(0, {16'd8, 16'd256});
	for (wt = 0; wt < 1024; wt = wt + 1) begin if (wt % 16 == 0) room; w(0, $random(seed)); end
	room; w(0, 32'h80000000); w(0, xy(640, 0)); w(0, xy(768, 128)); w(0, {16'd128, 16'd128});
	t0 = 0;
	if (clean != 0) begin room; w(0, {8'hE4, 5'd0, 9'd470, 10'd630}); end
	for (wt = 0; wt < ncmd; wt = wt + 1) begin
		room;
		if (wt == 0 && bat != 0) begin n = 0; while (n < 200) begin @(posedge clk1x); #1 n = (act | ~dreq | g_we) ? 0 : n + 1; end t0 = $realtime; room; end
		if (wt == 5 && bat == 0) t0 = $realtime;
		if (clean != 0) begin n = 0; while (n < 60) begin @(posedge clk1x); #1 n = (act | ~dreq | g_we) ? 0 : n + 1; end end
		if (isquad != 0) quads; else if (isfeed != 0) feed; else if (bat != 0) batch1(bat); else begin
		kind = fx ? 0 : rn(0, clean != 0 ? 16 : 19);
		if (kind < 11) poly;
		else if (kind < 15) begin   // rectangles
			f = $random(seed); f[4:3] = 2'b00;
			w(0, {3'b011, f, 24'($random(seed))}); w(0, xy(rn(0, 960), rn(0, 440)));
			if (f[2]) w(0, uv({1'b0, 9'(rn(480, 487)), 6'(rn(32, 47))}));
			w(0, {16'(rn(1, 70)), 16'(rn(1, 130))});
		end
		else if (kind < 17) begin   // one line, some of them past x = 1023 (the read that wraps)
			f = $random(seed); f[3:2] = 2'b00; f[0] = 0;
			w(0, {3'b010, f, 24'($random(seed))}); x = rn(0, 960); y = rn(0, 400);
			w(0, xy(x, y)); if (f[4]) w(0, $random(seed) & 32'hFFFFFF); w(0, xy(x + rn(0, 63), y + rn(0, 100)));
		end
		else if (kind == 17) begin w(0, {8'h02, 24'($random(seed))}); w(0, xy(rn(0, 500), rn(0, 300))); w(0, {16'(rn(1, 60)), 16'(rn(1, 200))}); end
		else begin   // copies, some over themselves, some past the right edge
			w(0, 32'h80000000); x = rn(0, 1000); y = rn(0, 400); w(0, xy(x, y));
			w(0, xy(rn(0, 1) ? x + rn(0, 20) : rn(0, 1000), rn(0, 1) ? y + rn(0, 3) : rn(0, 400))); w(0, {16'(rn(1, 60)), 16'(rn(1, 200))});
		end
		end
	end
	room; n = 0; t1 = $realtime;
	while (n < 2000) begin
		@(posedge clk1x); #1 n = (act | ~dreq | g_we) ? 0 : n + 1;
		if (n == 1) t1 = $realtime;
	end
	c_stop = 1; repeat (2000) @(posedge clk1x);
	for (n = 0; xw != xr && n < 20000; n = n + 1) @(posedge clk2x);   // a line for the screen may be on its way; a lost word stays owed
	fd = $fopen(dump, "w");
	for (i = 0; i < (r24 != 0 ? 655360 : 131072); i = i + 1) if (i < 131072 || i >= 524288) $fdisplay(fd, "%h", rdw(i));
	$fclose(fd);
	$display("DRAW %0.1f us", (t1 - t0) / 1000.0);
	report;
	$display("client words good %0d bad %0d  resets %0d  longest wait for BUSY %0d clk2x", c_ok, c_bad, nrst, bzmax);
	$display("order: %0d words right, %0d wrong, %0d owed at the end; writes longer than a beat %0d; reads by length to 1 2 4 8 16 32 64 128: %0d %0d %0d %0d %0d %0d %0d %0d",
		x_ok, x_bad, xw - xr, wcut, rl[0], rl[1], rl[2], rl[3], rl[4], rl[5], rl[6], rl[7]);
	$display("early: words read before the core had written its queued pixels for them: texture %0d copy %0d other %0d", e_tex, e_copy, e_else);
	$display("waits: copy %0d quad %0d texture %0d cycles, %0d of them with nothing queued for the word; resets in a wait %0d, clock enable dropped in %0d", h_copy, h_quad, h_tex, h_idle, n_rh, ce_c);
	$display("DONE"); $finish;
end
always @(posedge clk1x) if (ce && (eline | erect | epoly | egpu | efifo)) $display("ERR %0t line %b rect %b poly %b gpu %b fifo %b", $realtime, eline, erect, epoly, egpu, efifo);
initial begin #120_000_000 $display("TIMEOUT wt %0d dreq %b act %b", wt, dreq, act); $finish; end
generate if (IDEAL) begin : acc
	function [63:0] rdw(input integer a); rdw = ref_.mem[a]; endfunction
	task report; endtask
end
else begin : acc
	function [63:0] rdw(input integer a); rdw = dut.m.emif_b.mem[a >> 2][(a & 3) * 64 +: 64]; endfunction
	task report; $display("AR %0d AW %0d  row hit %0d closed %0d conflict %0d  scaler longest %0.0f ns", dut.m.emif_b.n_ar, dut.m.emif_b.n_aw,
		dut.m.emif_b.n_hit, dut.m.emif_b.n_miss, dut.m.emif_b.n_conf, dut.vlat); endtask
end endgenerate
function [63:0] rdw(input integer a); rdw = acc.rdw(a); endfunction
task report; acc.report; endtask
endmodule
