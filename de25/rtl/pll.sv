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

// The module PSX.sv instantiates as `pll` under MISTER_DE25: de25_pll_core (de25/core_up), clk_1x, clk_2x, clk_3x
// and clk_3x at 180 degrees for SDRAM_CLK. Its reference is the framework's pll_up on BF23 (docs/DE25_PLL.md 2.4).

module pll
(
	input  wire refclk,     // PLL_UPCLK: pll_up's 52.105263 MHz
	input  wire rst,
	input  wire clk_fab,    // CLK_50M, for por
	input  wire permit_cal, // PLL_UPLOCKED
	output wire outclk_0,
	output wire outclk_1,
	output wire outclk_2,
	output wire outclk_3,
	output wire locked
);

// this clock's power-on reset: the IOPLL leaves reset 15 CLK_50M cycles after the release, pll_up on the third
reg [3:0] por = 4'hF;
always @(posedge clk_fab) if (por != 4'd0) por <= por - 4'd1;

de25_pll_core pll_core(.refclk(refclk), .rst(rst | (por != 4'd0)), .permit_cal(permit_cal), .outclk_0(outclk_0),
	.outclk_1(outclk_1), .outclk_2(outclk_2), .outclk_3(outclk_3), .locked(locked));

endmodule

`default_nettype wire
