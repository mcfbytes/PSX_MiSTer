library IEEE;
use IEEE.std_logic_1164.all;  
use IEEE.numeric_std.all;     

entity divider is
   port 
   (
      clk       : in  std_logic;
      start     : in  std_logic;
      done      : out std_logic := '0';
      busy      : out std_logic := '0';
      dividend  : in  signed;
      divisor   : in  signed;
      quotient  : out signed;
      remainder : out signed
   );
end entity;

architecture arch of divider is

   constant bits_per_cycle : integer := 1;
   
--DE25 {
--DE10>   signal dividend_u    : unsigned(dividend'length downto 0);
   -- One shift register holds what is left of the dividend above the quotient's bits so far, in place of two registers
   -- with a multiplexer and a decoder. For a dividend as wide as the quotient. Same results in the same cycles
   -- (de25/NOTES.md); the DE10's quotient is also kept for the cycle before done, which the polygon unit uses.
   signal shifter       : unsigned(dividend'length downto 0) := (others => '0');
   signal lastbit       : std_logic := '0';
--DE25 }
   signal divisor_u     : unsigned(divisor'length downto 0);
--DE25 {
--DE10>   signal quotient_u    : unsigned(quotient'length downto 0) := (others => '0');
--DE25 }
   signal Akku          : unsigned (divisor'left + 1 downto divisor'right);
--DE25 {
--DE10>   signal QPointer      : integer range quotient_u'range;
   signal QPointer      : integer range quotient'length downto 0;
--DE25 }
   signal done_buffer   : std_logic := '0';
   
   signal sign_dividend : std_logic := '0';
   signal sign_divisor  : std_logic := '0';

begin 
   
   process (clk) is
--DE25 {
--DE10>      variable XPointer    : integer range dividend_u'range;
--DE25 }
--DE25 {
--DE10>      variable QPointerNew : integer range quotient_u'range;
      variable QPointerNew : integer range 0 to quotient'length;
--DE25 }
      variable AkkuNew     : unsigned (divisor'left + 1 downto divisor'right);
      variable Rdy_i       : std_logic;
      variable Q_bits      : std_logic_vector(bits_per_cycle-1 downto 0);
--DE25 {
--DE10>      variable Diff        : unsigned (AkkuNew'range);
      variable Diff        : unsigned (AkkuNew'range);
      variable result      : unsigned (quotient'length - 1 downto 0);
--DE25 }
   begin
      if rising_edge(clk) then

         done_buffer <= '0';
--DE25 {
--DE10>         busy        <= '0';
         busy        <= '0';
         result      := shifter(quotient'length - 1 downto 0);
--DE25 }
         
         -- == Initialize loop ===============================================
         if start = '1' then
            
            busy    <= '1';
            
--DE25 {
--DE10>            dividend_u  <= '0' & unsigned(abs(dividend));
            shifter     <= '0' & unsigned(abs(dividend));
--DE25 }
            divisor_u   <= '0' & unsigned(abs(divisor));
            
            sign_dividend <= dividend(dividend'left);
            sign_divisor  <= divisor(divisor'left);
            
--DE25 {
--DE10>            QPointerNew := quotient_u'left;
            QPointerNew := quotient'length;
--DE25 }
--DE25 {
--DE10>            XPointer    := dividend_u'left;
--DE25 }
            Rdy_i       := '0';
            --AkkuNew     := (Akku'left downto 1 => '0') & dividend(XPointer);
            AkkuNew     := (others => '0');
         -- == Repeat for every Digit in Q ===================================
         elsif Rdy_i = '0' then
            busy    <= '1';
            AkkuNew := Akku;
--DE25 {
--DE10>            QPointerNew := QPointer;        
            QPointerNew := QPointer;
            result      := shifter(quotient'length - 2 downto 0) & lastbit;
--DE25 }
            
            for i in 1 to bits_per_cycle loop
             
               -- Calculate output digit and new Akku ---------------------------
               Diff := AkkuNew - divisor_u;
               if Diff(Diff'left) = '0' then              -- Does Y fit in Akku?
                  Q_bits(bits_per_cycle-i)   := '1';                         -- YES: Digit is '1'
                  AkkuNew := unsigned(shift_left(Diff,1));--      Diff -> Akku
               else                                       --    
                  Q_bits(bits_per_cycle-i)   := '0';                         -- NO : Digit is '0'
                  AkkuNew := unsigned(Shift_left(AkkuNew,1));--      Shift Akku
               end if;
               -- ---------------------------------------------------------------
--DE25 {
--DE10>               if XPointer > dividend'right then                 -- divisor read completely?
--DE10>                  XPointer := XPointer - 1;               -- NO : Put next digit
--DE10>                  AkkuNew(AkkuNew'right) := dividend_u(XPointer);  --      in Akku         
--DE10>               else
--DE10>                  AkkuNew(AkkuNew'right) := '0'        ;  -- YES: Read Zeros (post point)      
--DE10>               end if;
               AkkuNew(AkkuNew'right) := shifter(dividend'length - 1);     -- the next digit, or zeros (post point)
--DE25 }
               -- ---------------------------------------------------------------
               if QPointerNew > quotient'right then                 -- Has this been the last cycle?
                  QPointerNew := QPointerNew - 1;               -- NO : Prepare next cycle
               else                                       -- 
                  Rdy_i := '1';                             -- YES: work done
                  done_buffer <= '1';
               end if;
               
            end loop; 
            
--DE25 {
--DE10>            quotient_u(QPointer downto QPointer-(bits_per_cycle-1)) <= unsigned(Q_bits);
            shifter <= shifter(dividend'length - 1 downto 0) & Q_bits(0);
            if (QPointer = 0) then lastbit <= Q_bits(0); end if;
--DE25 }
         end if;

         QPointer  <= QPointerNew;
         Akku      <= AkkuNew;
         
         if ((sign_dividend xor sign_divisor) = '1') then
--DE25 {
--DE10>            quotient <= -signed(quotient_u(quotient'left downto 0));
            quotient <= -signed(result);
--DE25 }
         else
--DE25 {
--DE10>            quotient <= signed(quotient_u(quotient'left downto 0));
            quotient <= signed(result);
--DE25 }
         end if;
         if (sign_dividend = '1') then
            remainder <= -signed(AkkuNew(remainder'left + 1 downto remainder'right + 1));
         else
            remainder <= signed(AkkuNew(remainder'left + 1 downto remainder'right + 1));
         end if;
         
         done <= done_buffer;
            
      end if;
      
      
      
   end process;
   

end architecture;





