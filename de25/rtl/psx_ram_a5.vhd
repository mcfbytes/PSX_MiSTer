-- SPDX-License-Identifier: GPL-3.0-or-later
-- psx_ram_a5.vhd -- the PSX core's RAM entities on the DE25-Nano (Agilex 5)
--
-- CONTRACT. rtl/dpram.vhd's dpram and dpram_dif and rtl/RamMLAB.vhd's RamMLAB, with their names, generics and ports,
-- for de25/files_de25.qip, which lists this file in place of those two (in the work and the mem library, as
-- rtl/psx.qip does). Each picks an Agilex 5 form from de25/rtl/psx_ram_a5.sv by its instance's shape, the generics
-- alone; tb/de25/psx_ram_sites.py checks that every instance in rtl/ matches the row of its shape below, and
-- tb/de25/psx_ram.sh benches each form against Intel's model of the original.
--   dpram, by (addr_width, data_width):
--     (8,32)           A writes on clock_a, B reads on clock_b (cpu icache, two clocks)       -> simple dual-port
--     (14,32), (14,6)  B writes on clock_b, A reads on clock_a (datacache, two clocks)        -> simple dual-port
--     (8,8)            A reads and writes on clock_a, B reads on clock_b (cpu scratchpad)    -> split, two copies
--     any other        one clock (clock_a = clock_b)                                         -> single-clock RAM
--   dpram_dif, by (addr_width_a, data_width_a, addr_width_b, data_width_b):
--     (7,64,9,16)      both ports read and write, one clock (memcard)                       -> single-clock, lanes
--     (7,8,4,64)       both read and write, clock_b = 2 x clock_a (joypad)                  -> on clock_b, lanes
--     any other        A writes, B reads (one clock or two)                                  -> simple dual-port
--   RamMLAB: an inferred MLAB, write on inclock, read asynchronous.
-- cs_a/cs_b keep the original's meaning (a port's write is dropped and its q reads all ones while its cs is low);
-- no instance drives them, and the site check refuses one that does on a form other than the default.

library ieee;
use ieee.std_logic_1164.all;

package psx_ram_a5_pkg is
	component psx_a5_tdp
		generic (AW : integer; BYTES : integer; BSIZE : integer);
		port (
			clk    : in  std_logic;
			en_a   : in  std_logic;
			addr_a : in  std_logic_vector(AW-1 downto 0);
			d_a    : in  std_logic_vector(BYTES*BSIZE-1 downto 0);
			we_a   : in  std_logic;
			be_a   : in  std_logic_vector(BYTES-1 downto 0);
			q_a    : out std_logic_vector(BYTES*BSIZE-1 downto 0);
			en_b   : in  std_logic;
			addr_b : in  std_logic_vector(AW-1 downto 0);
			d_b    : in  std_logic_vector(BYTES*BSIZE-1 downto 0);
			we_b   : in  std_logic;
			be_b   : in  std_logic_vector(BYTES-1 downto 0);
			q_b    : out std_logic_vector(BYTES*BSIZE-1 downto 0));
	end component;

	component psx_a5_sdp
		generic (WAW : integer; WDW : integer; RAW : integer; RDW : integer);
		port (
			wclk  : in  std_logic;
			wen   : in  std_logic;
			we    : in  std_logic;
			waddr : in  std_logic_vector(WAW-1 downto 0);
			wdata : in  std_logic_vector(WDW-1 downto 0);
			rclk  : in  std_logic;
			ren   : in  std_logic;
			raddr : in  std_logic_vector(RAW-1 downto 0);
			q     : out std_logic_vector(RDW-1 downto 0));
	end component;

	component psx_a5_tdp_mixed
		generic (WAW : integer; WDW : integer; NAW : integer; NDW : integer);
		port (
			clk    : in  std_logic;
			en_w   : in  std_logic;
			addr_w : in  std_logic_vector(WAW-1 downto 0);
			d_w    : in  std_logic_vector(WDW-1 downto 0);
			we_w   : in  std_logic;
			q_w    : out std_logic_vector(WDW-1 downto 0);
			en_n   : in  std_logic;
			addr_n : in  std_logic_vector(NAW-1 downto 0);
			d_n    : in  std_logic_vector(NDW-1 downto 0);
			we_n   : in  std_logic;
			q_n    : out std_logic_vector(NDW-1 downto 0));
	end component;

	component psx_a5_dpram_split
		generic (AW : integer; DW : integer);
		port (
			clock_a   : in  std_logic;
			clken_a   : in  std_logic;
			address_a : in  std_logic_vector(AW-1 downto 0);
			data_a    : in  std_logic_vector(DW-1 downto 0);
			wren_a    : in  std_logic;
			q_a       : out std_logic_vector(DW-1 downto 0);
			clock_b   : in  std_logic;
			clken_b   : in  std_logic;
			address_b : in  std_logic_vector(AW-1 downto 0);
			q_b       : out std_logic_vector(DW-1 downto 0));
	end component;

	component psx_a5_dif_x2
		generic (NAW : integer; NDW : integer; WAW : integer; WDW : integer);
		port (
			clock_a   : in  std_logic;
			address_a : in  std_logic_vector(NAW-1 downto 0);
			data_a    : in  std_logic_vector(NDW-1 downto 0);
			wren_a    : in  std_logic;
			q_a       : out std_logic_vector(NDW-1 downto 0);
			clock_b   : in  std_logic;
			address_b : in  std_logic_vector(WAW-1 downto 0);
			data_b    : in  std_logic_vector(WDW-1 downto 0);
			wren_b    : in  std_logic;
			q_b       : out std_logic_vector(WDW-1 downto 0));
	end component;

	component psx_a5_mlab
		generic (W : integer; AW : integer);
		port (
			clk : in  std_logic;
			we  : in  std_logic;
			d   : in  std_logic_vector(W-1 downto 0);
			wa  : in  std_logic_vector(AW-1 downto 0);
			ra  : in  std_logic_vector(AW-1 downto 0);
			q   : out std_logic_vector(W-1 downto 0));
	end component;
end package;


library ieee;
use ieee.std_logic_1164.all;
use work.psx_ram_a5_pkg.all;

entity dpram is
	generic (
		addr_width : integer := 8;
		data_width : integer := 8
	);
	port (
		clock_a   : in  std_logic;
		clken_a   : in  std_logic := '1';
		address_a : in  std_logic_vector(addr_width-1 downto 0);
		data_a    : in  std_logic_vector(data_width-1 downto 0);
		wren_a    : in  std_logic := '0';
		q_a       : out std_logic_vector(data_width-1 downto 0);

		clock_b   : in  std_logic;
		clken_b   : in  std_logic := '1';
		address_b : in  std_logic_vector(addr_width-1 downto 0);
		data_b    : in  std_logic_vector(data_width-1 downto 0) := (others => '0');
		wren_b    : in  std_logic := '0';
		q_b       : out std_logic_vector(data_width-1 downto 0)
	);
end dpram;

architecture a5 of dpram is
	constant ICACHE : boolean := addr_width = 8 and data_width = 32;
	constant DCACHE : boolean := addr_width = 14 and (data_width = 32 or data_width = 6);
	constant SCRPAD : boolean := addr_width = 8 and data_width = 8;
begin

	gIcache : if ICACHE generate
		ram : psx_a5_sdp
			generic map (WAW => addr_width, WDW => data_width, RAW => addr_width, RDW => data_width)
			port map (wclk => clock_a, wen => clken_a, we => wren_a, waddr => address_a, wdata => data_a,
			          rclk => clock_b, ren => clken_b, raddr => address_b, q => q_b);
		q_a <= (others => '0');
	end generate;

	gDcache : if DCACHE generate
		ram : psx_a5_sdp
			generic map (WAW => addr_width, WDW => data_width, RAW => addr_width, RDW => data_width)
			port map (wclk => clock_b, wen => clken_b, we => wren_b, waddr => address_b, wdata => data_b,
			          rclk => clock_a, ren => clken_a, raddr => address_a, q => q_a);
		q_b <= (others => '0');
	end generate;

	gScratch : if SCRPAD generate
		ram : psx_a5_dpram_split
			generic map (AW => addr_width, DW => data_width)
			port map (clock_a => clock_a, clken_a => clken_a, address_a => address_a, data_a => data_a,
			          wren_a => wren_a, q_a => q_a,
			          clock_b => clock_b, clken_b => clken_b, address_b => address_b, q_b => q_b);
	end generate;

	gOne : if not (ICACHE or DCACHE or SCRPAD) generate
		ram : psx_a5_tdp
			generic map (AW => addr_width, BYTES => 1, BSIZE => data_width)
			port map (clk => clock_a,
			          en_a => clken_a, addr_a => address_a, d_a => data_a, we_a => wren_a, be_a => "1", q_a => q_a,
			          en_b => clken_b, addr_b => address_b, d_b => data_b, we_b => wren_b, be_b => "1", q_b => q_b);
	end generate;

end a5;


library ieee;
use ieee.std_logic_1164.all;
use work.psx_ram_a5_pkg.all;

entity dpram_dif is
	generic (
		addr_width_a : integer := 8;
		data_width_a : integer := 8;
		addr_width_b : integer := 8;
		data_width_b : integer := 8
	);
	port (
		clock_a   : in  std_logic;
		address_a : in  std_logic_vector(addr_width_a-1 downto 0);
		data_a    : in  std_logic_vector(data_width_a-1 downto 0) := (others => '0');
		clken_a   : in  std_logic := '1';
		wren_a    : in  std_logic := '0';
		q_a       : out std_logic_vector(data_width_a-1 downto 0);
		cs_a      : in  std_logic := '1';

		clock_b   : in  std_logic;
		address_b : in  std_logic_vector(addr_width_b-1 downto 0) := (others => '0');
		data_b    : in  std_logic_vector(data_width_b-1 downto 0) := (others => '0');
		clken_b   : in  std_logic := '1';
		wren_b    : in  std_logic := '0';
		q_b       : out std_logic_vector(data_width_b-1 downto 0);
		cs_b      : in  std_logic := '1'
	);
end entity;

architecture a5 of dpram_dif is
	constant MEMCARD : boolean := addr_width_a = 7 and data_width_a = 64 and addr_width_b = 9 and data_width_b = 16;
	constant JOYPAD  : boolean := addr_width_a = 7 and data_width_a = 8 and addr_width_b = 4 and data_width_b = 64;
	signal q0 : std_logic_vector(data_width_a-1 downto 0);
	signal q1 : std_logic_vector(data_width_b-1 downto 0);
begin

	q_a <= q0 when cs_a = '1' else (others => '1');
	q_b <= q1 when cs_b = '1' else (others => '1');

	gMemcard : if MEMCARD generate
		ram : psx_a5_tdp_mixed
			generic map (WAW => addr_width_a, WDW => data_width_a, NAW => addr_width_b, NDW => data_width_b)
			port map (clk => clock_a,
			          en_w => clken_a, addr_w => address_a, d_w => data_a, we_w => wren_a and cs_a, q_w => q0,
			          en_n => clken_b, addr_n => address_b, d_n => data_b, we_n => wren_b and cs_b, q_n => q1);
	end generate;

	gJoypad : if JOYPAD generate
		ram : psx_a5_dif_x2
			generic map (NAW => addr_width_a, NDW => data_width_a, WAW => addr_width_b, WDW => data_width_b)
			port map (clock_a => clock_a, address_a => address_a, data_a => data_a, wren_a => wren_a and cs_a,
			          q_a => q0,
			          clock_b => clock_b, address_b => address_b, data_b => data_b, wren_b => wren_b and cs_b,
			          q_b => q1);
	end generate;

	gSdp : if not (MEMCARD or JOYPAD) generate
		ram : psx_a5_sdp
			generic map (WAW => addr_width_a, WDW => data_width_a, RAW => addr_width_b, RDW => data_width_b)
			port map (wclk => clock_a, wen => clken_a, we => wren_a and cs_a, waddr => address_a, wdata => data_a,
			          rclk => clock_b, ren => clken_b, raddr => address_b, q => q1);
		q0 <= (others => '0');
	end generate;

end a5;


library ieee;
use ieee.std_logic_1164.all;
use work.psx_ram_a5_pkg.all;

entity RamMLAB is
	generic (
		width         : natural;
		width_byteena : natural := 1;
		widthad       : natural
	);
	port (
		inclock   : in  std_logic;
		wren      : in  std_logic;
		data      : in  std_logic_vector(width-1 downto 0);
		wraddress : in  std_logic_vector(widthad-1 downto 0);
		rdaddress : in  std_logic_vector(widthad-1 downto 0);
		q         : out std_logic_vector(width-1 downto 0)
	);
end;

architecture a5 of RamMLAB is
begin
	ram : psx_a5_mlab
		generic map (W => width, AW => widthad)
		port map (clk => inclock, we => wren, d => data, wa => wraddress, ra => rdaddress, q => q);
end a5;
