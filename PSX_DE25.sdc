# SPDX-License-Identifier: GPL-3.0-or-later
# The PSX core's own constraints on the DE25-Nano (PSX.sdc's, with this board's clock names): read after the shell's.
# The core's clocks: de25_pll_core outclk0 clk_1x, outclk1 clk_2x, outclk2 clk_3x, outclk3 clk_3x at +90 degrees
# (SDRAM_CLK only), one VCO, so the three are related and timed as such (as the DE10's one pll). clk_vid is one of
# two more IOPLLs, de25_pll_vid (NTSC) or de25_pll_vid_alt (PAL), through a selector (de25/rtl/pll2.sv): asynchronous
# to the core's, as PSX.sdc's false paths make the DE10's pll2. de25_lw.sdc puts every clock under emu in one group
# of its set_clock_groups, which does not relate them; this cuts core <-> vid. Only one of the two video clocks
# reaches the core at a time, so they are exclusive: no path is timed from one to the other.
set psx_core [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk*}]
set psx_ntsc [get_clocks -nowarn {*|emu|pll2|pll_vid|de25_pll_vid_outclk*}]
set psx_pal  [get_clocks -nowarn {*|emu|pll2|pll_vid_alt|de25_pll_vid_alt_outclk*}]
if {[get_collection_size $psx_core] == 0 || [get_collection_size $psx_ntsc] == 0 || [get_collection_size $psx_pal] == 0} {
	post_message -type critical_warning "PSX_DE25.sdc: no clock *|emu|pll|pll_core|de25_pll_core_outclk*, *|emu|pll2|pll_vid|de25_pll_vid_outclk* or *|emu|pll2|pll_vid_alt|de25_pll_vid_alt_outclk*: clk_vid's crossings are timed as synchronous"
} else {
	set_clock_groups -asynchronous -group $psx_core -group [get_clocks {*|emu|pll2|pll_vid*|de25_pll_vid*_outclk*}]
	set_clock_groups -logically_exclusive -group $psx_ntsc -group $psx_pal
}

# the PLL's locked output, two flops into clk_3x (PSX.sv: sdram_init_sr): the first flop samples an asynchronous signal
set_false_path -to [get_registers -nowarn {*|emu|sdram_init_sr[0]}]
