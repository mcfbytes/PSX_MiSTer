// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  psx_ram_a5.sv -- the PSX core's RAM cores on the DE25-Nano (Agilex 5)
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program.  If not, see <https://www.gnu.org/licenses/>.
//============================================================================

`default_nettype none

// CONTRACT. The cores behind de25/rtl/psx_ram_a5.vhd, which carries the PSX core's own RAM entities (rtl/dpram.vhd's
// dpram and dpram_dif, rtl/RamMLAB.vhd's RamMLAB: altsyncram BIDIR_DUAL_PORT and altdpram, Cyclone V megafunctions)
// with their names, generics and ports, and picks one of these per instance shape. de25/files_de25.qip lists both
// files, in the work and the mem library, INSTEAD of rtl/dpram.vhd and rtl/RamMLAB.vhd; the DE10 project keeps those.
// Agilex 5 has no true dual-port RAM on two clocks (error 22556) and refuses altera_syncram's BIDIR_DUAL_PORT (error
// 272006), so every core here is one of the two legal forms: a single-clock RAM (inferred, true dual-port if both
// ports write) or a simple dual-port RAM (one write port, one read port) on one or two clocks. The originals'
// behaviour these keep (tb/de25/psx_ram.sh benches each against Intel's model of the original):
//   - read data one clock after the address, on that port's clock (altsyncram's UNREGISTERED output);
//   - a port's clock enable holds its address, data and write enable (clock_enable_input NORMAL);
//   - a port that writes reads its own new data (NEW_DATA_NO_NBE_READ);
//   - mixed widths: narrow address n is the wide word n / R, lane n mod R, lane 0 the least significant;
//   - the mixed-port read-during-write (one port reads the word the other writes in the same clock, or across two
//     clocks) is DONT_CARE in the originals and is not kept;
//   - RamMLAB: write on the clock (address, data and enable registered), read asynchronous from rdaddress.

// A single-clock RAM with two ports of one width in BYTES lanes of BSIZE bits, each port with a clock enable and a
// write enable per lane. Inferred: Quartus Prime Pro maps it to M20K, true dual-port only if both write ports are
// live (a port whose write enable is tied off makes it simple dual-port, as the NES DE25 fit shows for
// sys_top|emu|composite_decoder|linebuf).
module psx_a5_tdp #(
	parameter AW    = 8,
	parameter BYTES = 1,
	parameter BSIZE = 8
) (
	input  wire                   clk,
	input  wire                   en_a,
	input  wire [AW-1:0]          addr_a,
	input  wire [BYTES*BSIZE-1:0] d_a,
	input  wire                   we_a,
	input  wire [BYTES-1:0]       be_a,
	output reg  [BYTES*BSIZE-1:0] q_a,
	input  wire                   en_b,
	input  wire [AW-1:0]          addr_b,
	input  wire [BYTES*BSIZE-1:0] d_b,
	input  wire                   we_b,
	input  wire [BYTES-1:0]       be_b,
	output reg  [BYTES*BSIZE-1:0] q_b
);

(* ramstyle = "M20K, no_rw_check" *) reg [BYTES*BSIZE-1:0] mem [0:2**AW-1];
integer i;

// zero at configuration, as the originals (power_up_uninitialized FALSE)
initial begin
	for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;
	q_a = 0;
	q_b = 0;
end

always @(posedge clk) if (en_a) begin
	for (i = 0; i < BYTES; i = i + 1) begin
		if (we_a && be_a[i]) begin
			mem[addr_a][i*BSIZE +: BSIZE] <= d_a[i*BSIZE +: BSIZE];
			q_a[i*BSIZE +: BSIZE] <= d_a[i*BSIZE +: BSIZE];
		end else q_a[i*BSIZE +: BSIZE] <= mem[addr_a][i*BSIZE +: BSIZE];
	end
end

always @(posedge clk) if (en_b) begin
	for (i = 0; i < BYTES; i = i + 1) begin
		if (we_b && be_b[i]) begin
			mem[addr_b][i*BSIZE +: BSIZE] <= d_b[i*BSIZE +: BSIZE];
			q_b[i*BSIZE +: BSIZE] <= d_b[i*BSIZE +: BSIZE];
		end else q_b[i*BSIZE +: BSIZE] <= mem[addr_b][i*BSIZE +: BSIZE];
	end
end

endmodule


// A simple dual-port RAM: one write port (wclk) and one read port (rclk), each with a clock enable; rclk may be wclk.
// The write port is the wider or equal one (WDW = RDW x 2^(RAW-WAW); every PSX site writes wide and reads narrow).
// Inferred: Quartus Prime Pro's mixed-width template (a row of RDW-bit lanes, read by row and lane), which maps to an
// M20K simple dual-port RAM on one clock or two, the one two-clock form the family has.
module psx_a5_sdp #(
	parameter WAW = 8,
	parameter WDW = 8,
	parameter RAW = 8,
	parameter RDW = 8
) (
	input  wire           wclk,
	input  wire           wen,
	input  wire           we,
	input  wire [WAW-1:0] waddr,
	input  wire [WDW-1:0] wdata,
	input  wire           rclk,
	input  wire           ren,
	input  wire [RAW-1:0] raddr,
	output reg  [RDW-1:0] q
);

localparam R = WDW / RDW;
localparam LB = RAW - WAW;

(* ramstyle = "M20K, no_rw_check" *) reg [R-1:0][RDW-1:0] sdp_mem [0:2**WAW-1];
integer i;

initial begin
	for (i = 0; i < 2**WAW; i = i + 1) sdp_mem[i] = 0;
	q = 0;
end

always @(posedge wclk) if (wen && we) sdp_mem[waddr] <= wdata;

generate
if (LB == 0) begin : g_eq
	always @(posedge rclk) if (ren) q <= sdp_mem[raddr];
end else begin : g_mixed
	always @(posedge rclk) if (ren) q <= sdp_mem[raddr[RAW-1:LB]][raddr[LB-1:0]];
end
endgenerate

endmodule


// A single-clock RAM with a wide port W (WDW bits, WAW address bits) and a narrow port N (NDW bits, NAW address
// bits), both reading and writing, built as WDW / NDW lanes, each a psx_a5_tdp of NDW bits (no byte enables: Quartus
// Prime Pro leaves a byte-enabled true dual-port in logic, 276007). W writes and reads every lane; N writes the lane
// its address names and reads it through a lane multiplexer after the RAMs. The enables must be constant 1 at a
// site that needs RAM (a clock enable on a true dual-port also leaves it in logic): the memory card ties them so.
module psx_a5_tdp_mixed #(
	parameter WAW = 7,
	parameter WDW = 64,
	parameter NAW = 9,
	parameter NDW = 16
) (
	input  wire           clk,
	input  wire           en_w,
	input  wire [WAW-1:0] addr_w,
	input  wire [WDW-1:0] d_w,
	input  wire           we_w,
	output wire [WDW-1:0] q_w,
	input  wire           en_n,
	input  wire [NAW-1:0] addr_n,
	input  wire [NDW-1:0] d_n,
	input  wire           we_n,
	output wire [NDW-1:0] q_n
);

localparam R  = WDW / NDW;
localparam LB = NAW - WAW;           // lane-number bits

wire [LB-1:0]    lane = addr_n[LB-1:0];
reg  [LB-1:0]    lane_q = 0;
wire [WDW-1:0]   q_lanes;

always @(posedge clk) if (en_n) lane_q <= lane;

genvar k;
generate
for (k = 0; k < R; k = k + 1) begin : g_lane
	psx_a5_tdp #(.AW(WAW), .BYTES(1), .BSIZE(NDW)) ram (
		.clk(clk),
		.en_a(en_w), .addr_a(addr_w), .d_a(d_w[k*NDW +: NDW]), .we_a(we_w), .be_a(1'b1), .q_a(q_w[k*NDW +: NDW]),
		.en_b(en_n), .addr_b(addr_n[NAW-1:LB]), .d_b(d_n), .we_b(we_n && lane == k), .be_b(1'b1),
		.q_b(q_lanes[k*NDW +: NDW])
	);
end
endgenerate

assign q_n = q_lanes[lane_q*NDW +: NDW];

endmodule


// One port reading and writing, with a clock enable: Quartus Prime Pro's single-port template (the address registered,
// the read through it: a write reads its own new data, NEW_DATA_NO_NBE_READ). While en is low the address holds, so
// q holds (no other port writes this RAM).
module psx_a5_spram #(
	parameter AW = 8,
	parameter DW = 8
) (
	input  wire          clk,
	input  wire          en,
	input  wire [AW-1:0] addr,
	input  wire [DW-1:0] d,
	input  wire          we,
	output wire [DW-1:0] q
);

(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] sp_mem [0:2**AW-1];
reg [AW-1:0] addr_q = 0;
integer i;

initial for (i = 0; i < 2**AW; i = i + 1) sp_mem[i] = 0;

always @(posedge clk) if (en) begin
	if (we) sp_mem[addr] <= d;
	addr_q <= addr;
end

assign q = sp_mem[addr_q];

endmodule


// dpram with port A reading and writing on clock_a and port B reading on clock_b (the CPU scratchpad: clk1x and
// clk2x): two copies, each written by port A. Copy A is a single-port RAM read by port A (its own new data), copy B
// a simple dual-port RAM read by port B. Port B never writes here (the VHDL wrapper's site table says so).
module psx_a5_dpram_split #(
	parameter AW = 8,
	parameter DW = 8
) (
	input  wire          clock_a,
	input  wire          clken_a,
	input  wire [AW-1:0] address_a,
	input  wire [DW-1:0] data_a,
	input  wire          wren_a,
	output wire [DW-1:0] q_a,
	input  wire          clock_b,
	input  wire          clken_b,
	input  wire [AW-1:0] address_b,
	output wire [DW-1:0] q_b
);

psx_a5_spram #(.AW(AW), .DW(DW)) copy_a (
	.clk(clock_a), .en(clken_a), .addr(address_a), .d(data_a), .we(wren_a), .q(q_a)
);

psx_a5_sdp #(.WAW(AW), .WDW(DW), .RAW(AW), .RDW(DW)) copy_b (
	.wclk(clock_a), .wen(clken_a), .we(wren_a), .waddr(address_a), .wdata(data_a),
	.rclk(clock_b), .ren(clken_b), .raddr(address_b), .q(q_b)
);

endmodule


// dpram_dif with a narrow port A on clock_a and a wide port B on clock_b = 2 x clock_a, edge-aligned (the joypad's
// memory-card buffer: clk1x 8 bits, clk2x 64 bits), both reading and writing. One single-clock RAM on clock_b;
// port A acts only on the clock_b edges that coincide with a clock_a edge, so it samples what a clock_a register
// would and its read data changes only there. `ta` toggles on every clock_a edge; a clock_b edge that sees it
// unchanged since the clock_b edge before is a coincident one (clock_b's other edge sees the toggle of the
// clock_a edge half a clock_a period earlier). Both clocks come from one PLL; the first clock_b edge after
// configuration may take the wrong phase, the next one corrects it.
module psx_a5_dif_x2 #(
	parameter NAW = 7,
	parameter NDW = 8,
	parameter WAW = 4,
	parameter WDW = 64
) (
	input  wire           clock_a,
	input  wire [NAW-1:0] address_a,
	input  wire [NDW-1:0] data_a,
	input  wire           wren_a,
	output wire [NDW-1:0] q_a,
	input  wire           clock_b,
	input  wire [WAW-1:0] address_b,
	input  wire [WDW-1:0] data_b,
	input  wire           wren_b,
	output wire [WDW-1:0] q_b
);

reg ta = 0;
always @(posedge clock_a) ta <= ~ta;

reg tb = 0;
always @(posedge clock_b) tb <= ta;
wire a_edge = (ta == tb);

// No clock enable reaches the RAM (it would leave it in logic, 276007): port A's address is the live one on a
// coincident edge and the held one otherwise, its write is gated, and its lane select holds between edges, so its q
// re-reads the same word on the other clock_b edge (changed only by port B's write to it: the mixed-port case).
reg  [NAW-1:0] addr_a_q = 0;
always @(posedge clock_b) if (a_edge) addr_a_q <= address_a;
wire [NAW-1:0] addr_a = a_edge ? address_a : addr_a_q;

psx_a5_tdp_mixed #(.WAW(WAW), .WDW(WDW), .NAW(NAW), .NDW(NDW)) ram (
	.clk(clock_b),
	.en_w(1'b1), .addr_w(address_b), .d_w(data_b), .we_w(wren_b), .q_w(q_b),
	.en_n(1'b1), .addr_n(addr_a), .d_n(data_a), .we_n(wren_a && a_edge), .q_n(q_a)
);

endmodule


// RamMLAB: write registered on inclock, read asynchronous (combinational from rdaddress), as the original altdpram
// (MLAB, UNREGISTERED read address and output). Inferred into MLAB. The mixed-port read of the word being written
// in that clock is CONSTRAINED_DONT_CARE in the original.
module psx_a5_mlab #(
	parameter W  = 8,
	parameter AW = 5
) (
	input  wire          clk,
	input  wire          we,
	input  wire [W-1:0]  d,
	input  wire [AW-1:0] wa,
	input  wire [AW-1:0] ra,
	output wire [W-1:0]  q
);

(* ramstyle = "MLAB, no_rw_check" *) reg [W-1:0] mlab_mem [0:2**AW-1];
integer i;

initial for (i = 0; i < 2**AW; i = i + 1) mlab_mem[i] = 0;

always @(posedge clk) if (we) mlab_mem[wa] <= d;

assign q = mlab_mem[ra];

endmodule

`default_nettype wire
