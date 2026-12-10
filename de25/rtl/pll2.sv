// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  pll2.sv -- the PSX core's video clock on the DE25-Nano (de25/README.md)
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

// The module PSX.sv instantiates as `pll2` under MISTER_DE25: clk_vid, the GPU's video-out clock (de25/README.md).
// The DE10's pll2 is retuned for PAL. No IOPLL here can be, so there is one fixed PLL for each rate and a selector:
//   de25_pll_vid     (de25/vid_mhz)      50 MHz * 189 / 4 / 44 = 53.693182 MHz, NTSC (the DE10's to 0.2 ppm)
//   de25_pll_vid_alt (de25/vid_alt_mhz)  50 MHz *  83 / 2 / 39 = 53.205128 MHz, PAL (32 ppm above the DE10's
//                                        53.203425; the closest one Integer-N IOPLL makes from 50 MHz)
// The DE10's third rate, 85 MHz for fast-forward, is not built: fast-forward does not speed the video clock here.

module pll2
(
	input  wire refclk,    // emu's PLL_REFCLK: BF23 running from user mode
	input  wire rst,       // emu's PLL_REFRST
	input  wire clk_fab,   // emu's CLK_50M: its first edges are the fabric's release
	input  wire pal,       // 1 selects the PAL rate (PSX.sv's isPal, a register; any clock domain)
	output wire outclk_0,
	output wire locked     // the selected PLL's
);

// Both PLLs run all the time, each on the reference an HVIO site needs.
wire clk_ntsc, clk_pal, locked_ntsc, locked_pal;
de25_pll_vid     pll_vid    (.refclk(refclk), .rst(rst), .outclk_0(clk_ntsc), .locked(locked_ntsc));
de25_pll_vid_alt pll_vid_alt(.refclk(refclk), .rst(rst), .outclk_0(clk_pal),  .locked(locked_pal));
assign locked = pal ? locked_pal : locked_ntsc;

// Stage 2 has no clock edge before the release: the selector's enable opens on CLK_50M's second edge.
reg [1:0] rel = 2'b00;
always @(posedge clk_fab) rel <= {rel[0], 1'b1};

// de25_clkmux takes `pal` into each input clock's domain itself; outclk_0 stays low between the two rates.
de25_clkmux sel_vid(.inclk0x(clk_ntsc), .inclk1x(clk_pal), .clkselect(pal), .ena(rel[1]), .outclk(outclk_0));

endmodule

`default_nettype wire
