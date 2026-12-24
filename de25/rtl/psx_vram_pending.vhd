-- SPDX-License-Identifier: GPL-3.0-or-later
-- Does the GPU still hold a pixel for this texture word? (DE25 only; de25/NOTES.md, "Reads that wait".)
--
-- Two tables hold the number of the last word pushed into the write queue: for each 4-pixel column of a 128-line band,
-- and for each line of a half of video RAM. A number is still queued while it is among the pushed and not yet popped
-- ones. A queued word makes both of its entries say so, as a newer push only replaces an older one: the answer is never
-- a false no. It is a false yes only where column and line are both in use for other words, until those have passed.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity psx_vram_pending is
   port
   (
      clk      : in  std_logic;
      reset    : in  std_logic;                      -- the queue's
      idle     : in  std_logic;                      -- nothing queued and nothing on its way in
      push     : in  std_logic;
      push_ix  : in  std_logic_vector(16 downto 0);
      pop      : in  std_logic;
      pix      : in  std_logic;                      -- a pixel out of the pipeline this cycle
      pix_ix   : in  std_logic_vector(16 downto 0);
      part     : in  std_logic;                      -- the word being gathered from pixels
      part_ix  : in  std_logic_vector(16 downto 0);
      look_ix  : in  std_logic_vector(16 downto 0);  -- what rd_ix will be in the next cycle
      rd_ix    : in  std_logic_vector(16 downto 0);
      hold     : out std_logic                       -- for rd_ix, this cycle
   );
end entity;

architecture arch of psx_vram_pending is
   signal pushed  : unsigned(15 downto 0) := (others => '0');
   signal popped  : unsigned(15 downto 0) := (others => '0');
   signal last_c  : std_logic_vector(15 downto 0);
   signal last_l  : std_logic_vector(15 downto 0);
   signal push_1  : std_logic := '0';
   signal ix_1    : std_logic_vector(16 downto 0) := (others => '0');
   signal live_c  : std_logic;
   signal live_l  : std_logic;
   signal near    : std_logic;
begin

   -- a word's number is the count of words pushed before it. An entry written while it was read gives no usable data
   -- (M20K), but its word has just been pushed
   live_c <= '1' when (unsigned(last_c) - popped) < (pushed - popped) or
                      (push_1 = '1' and ix_1(16 downto 15) & ix_1(7 downto 0) = rd_ix(16 downto 15) & rd_ix(7 downto 0)) else '0';
   live_l <= '1' when (unsigned(last_l) - popped) < (pushed - popped) or
                      (push_1 = '1' and ix_1(16 downto 7) = rd_ix(16 downto 7)) else '0';

   -- not in the tables yet
   near <= '1' when (pix = '1' and pix_ix = rd_ix) or (part = '1' and part_ix = rd_ix) or
                    (push = '1' and push_ix = rd_ix) else '0';

   hold <= (((live_c and live_l) or near) and not idle) or (pix and near);

   process (clk)
   begin
      if rising_edge(clk) then
         push_1 <= push;
         ix_1   <= push_ix;
         if (reset = '1') then
            popped <= pushed;
         else
            if (push = '1') then pushed <= pushed + 1; end if;
            if (pop  = '1') then popped <= popped + 1; end if;
         end if;
      end if;
   end process;

   -- addresses are (line, column): 9 and 8 bits
   icolumn : entity work.dpram_dif
   generic map (addr_width_a => 10, data_width_a => 16, addr_width_b => 10, data_width_b => 16)
   port map
   (
      clock_a     => clk,
      address_a   => push_ix(16 downto 15) & push_ix(7 downto 0),
      data_a      => std_logic_vector(pushed),
      wren_a      => push,

      clock_b     => clk,
      address_b   => look_ix(16 downto 15) & look_ix(7 downto 0),
      data_b      => (15 downto 0 => '0'),
      wren_b      => '0',
      q_b         => last_c
   );

   iline : entity work.dpram_dif
   generic map (addr_width_a => 10, data_width_a => 16, addr_width_b => 10, data_width_b => 16)
   port map
   (
      clock_a     => clk,
      address_a   => push_ix(16 downto 8) & push_ix(7),
      data_a      => std_logic_vector(pushed),
      wren_a      => push,

      clock_b     => clk,
      address_b   => look_ix(16 downto 8) & look_ix(7),
      data_b      => (15 downto 0 => '0'),
      wren_b      => '0',
      q_b         => last_l
   );

end architecture;
