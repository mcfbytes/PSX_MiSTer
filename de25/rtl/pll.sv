// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  pll.sv -- the PSX core's clocks on the DE25-Nano (de25/README.md)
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

// CONTRACT. The module PSX.sv instantiates as `pll` under MISTER_DE25, with its ports. It wraps de25_pll_core, an
// IOPLL made by de25/ip/make-ip.sh from de25/core_casc: outclk_0 clk_1x, outclk_1 clk_2x, outclk_2 clk_3x, outclk_3
// clk_3x at +180 degrees, the SDRAM clock (de25_sdram_clk in rtl/sdram.sv).
// Its reference is not the board's 50 MHz, from which one Integer-N IOPLL gets no closer than 432 ppm to the DE10's
// 33.8688 MHz. It is the framework's PLL_CASCCLK, a third output of pll_pix (VCO 2970 MHz / 57 = 52.105263 MHz;
// Quartus's core clock network cascading), and this IOPLL is * 39 / 60, 30, 20: 33.868421, 67.736842 and
// 101.605263 MHz, the DE10's 1:2:3 ratios exactly and its 33.8688 MHz 11.2 ppm slow. The clocks are right only
// while pll_pix makes 148.5 MHz, which the framework fixes.
// Its reset and start: clk_fab is CLK_50M, de25_top's stage-2 clock (V16 through the gate that fab_clk_en opens on
// the first FABRIC_CTRL.RELEASE), with no edge before the release. `por` starts at its configuration value (all
// ones) and counts down on it, so the IOPLL is in reset from configuration until 15 cycles after the release.
// pll_pix leaves its reset on the same clock's third edge and locks; permit_cal is its locked, and the IOPLL
// calibrates only once it is high (the tool requires the connection: synthesis error 20181 without it). PSX.sv ties
// `rst` to 0 and a warm reboot resets neither PLL, so the core clocks run through one, as the DE10's do.
// `por` has no reset input by design: it is this clock's power-on reset.

module pll
(
	input  wire refclk,     // PLL_CASCCLK
	input  wire rst,
	input  wire clk_fab,    // CLK_50M, for por
	input  wire permit_cal, // PLL_CASCLOCKED
	output wire outclk_0,
	output wire outclk_1,
	output wire outclk_2,
	output wire outclk_3,
	output wire locked
);

reg [3:0] por = 4'hF;
always @(posedge clk_fab) if (por != 4'd0) por <= por - 4'd1;

de25_pll_core pll_core(.refclk(refclk), .rst(rst | (por != 4'd0)), .permit_cal(permit_cal), .outclk_0(outclk_0),
	.outclk_1(outclk_1), .outclk_2(outclk_2), .outclk_3(outclk_3), .locked(locked));

endmodule

`default_nettype wire
