--------------------------------------------------------------------------------
--                                            __ _      _     _               --
--                                           / _(_)    | |   | |              --
--                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              --
--               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              --
--              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              --
--               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              --
--                  | |                                                       --
--                  |_|                                                       --
--                                                                            --
--                                                                            --
--              Peripheral-UART for MPSoC                                     --
--              Universal Asynchronous Receiver-Transmitter for MPSoC         --
--              AMBA4 AHB-Lite Bus Interface                                  --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2018-2019 by the author(s)
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in
-- all copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
-- THE SOFTWARE.
--
--------------------------------------------------------------------------------
-- Author(s):
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.vhdl_pkg.all;
  use work.peripheral_ahb4_pkg.all;

-- UART frame serializer with selectable word length and parity.

entity peripheral_uart_tx is
  port (
    -- Clock, reset and transfer signals.
    clk_i           : in    std_logic;
    rstn_i          : in    std_logic;
    tx_o            : out   std_logic;
    busy_o          : out   std_logic;
    cfg_en_i        : in    std_logic;
    cfg_div_i       : in    std_logic_vector(15 downto 0);
    cfg_parity_en_i : in    std_logic;
    cfg_bits_i      : in    std_logic_vector(1 downto 0);
    cfg_stop_bits_i : in    std_logic;
    tx_data_i       : in    std_logic_vector(7 downto 0);
    tx_valid_i      : in    std_logic;
    tx_ready_o      : out   std_logic
  );
end entity peripheral_uart_tx;

-- Advance framing and parity on baud boundaries while the transmitter is enabled.

architecture rtl of peripheral_uart_tx is

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------

  -- Frame processing states in hardware encoding.
  constant STATE_IDLE           : std_logic_vector(2 downto 0) := "110";
  constant STATE_START_BIT      : std_logic_vector(2 downto 0) := "101";
  constant STATE_DATA           : std_logic_vector(2 downto 0) := "100";
  constant STATE_PARITY         : std_logic_vector(2 downto 0) := "011";
  constant STATE_STOP_BIT_FIRST : std_logic_vector(2 downto 0) := "010";
  constant STATE_STOP_BIT_LAST  : std_logic_vector(2 downto 0) := "001";

  ------------------------------------------------------------------------------
  -- Variables
  ------------------------------------------------------------------------------

  -- Registered state and its combinational successor.
  signal current_state : std_logic_vector(2 downto 0);
  signal next_state    : std_logic_vector(2 downto 0);

  -- Frame shift register and its next value.
  signal reg_data      : std_logic_vector(7 downto 0);
  signal reg_data_next : std_logic_vector(7 downto 0);

  -- Bit position within the frame.
  signal reg_bit_count      : std_logic_vector(2 downto 0);
  signal reg_bit_count_next : std_logic_vector(2 downto 0);

  -- Encoded position of the final payload bit.
  signal target_bits : std_logic_vector(2 downto 0);

  -- Running parity and next parity value.
  signal parity_bit      : std_logic;
  signal parity_bit_next : std_logic;

  -- Qualify the shift register update.
  signal sample_data : std_logic;

  -- Baud divider phase and bit boundary pulse.
  signal baud_cnt   : std_logic_vector(15 downto 0);
  signal baudgen_en : std_logic;
  signal bit_done   : std_logic;

begin

  ------------------------------------------------------------------------------
  -- Module Body
  ------------------------------------------------------------------------------

  busy_o <= to_stdlogic(current_state /= STATE_IDLE);

  -- Map the configured length to the last bit index.
  p_frame_width : process (cfg_bits_i)
  begin

    case ((cfg_bits_i)) is

      when "00" =>

        target_bits <= "100";

      when "01" =>

        target_bits <= "101";

      when "10" =>

        target_bits <= "110";

      when "11" =>

        target_bits <= "111";

      when others =>

        null;

    end case;

  end process p_frame_width;

  -- Select the serial bit and advance the frame on bit boundaries.
  p_tx_decode : process (all)
  begin

    next_state         <= current_state;
    tx_o               <= '1';
    sample_data        <= '0';
    reg_bit_count_next <= reg_bit_count;
    reg_data_next      <= ('1' & reg_data(7 downto 1));
    tx_ready_o         <= '0';
    baudgen_en         <= '0';
    parity_bit_next    <= parity_bit;

    case ((current_state)) is

      when STATE_IDLE =>

        if (cfg_en_i = '1') then
          tx_ready_o <= '1';
          if (tx_valid_i = '1') then
            next_state    <= STATE_START_BIT;
            sample_data   <= '1';
            reg_data_next <= tx_data_i;
          end if;
        end if;

      when STATE_START_BIT =>

        tx_o            <= '0';
        parity_bit_next <= '0';
        baudgen_en      <= '1';

        if (bit_done = '1') then
          next_state <= STATE_DATA;
        end if;

      when STATE_DATA =>

        tx_o            <= reg_data(0);
        baudgen_en      <= '1';
        parity_bit_next <= parity_bit xor reg_data(0);

        if (bit_done = '1') then
          if (reg_bit_count = target_bits) then
            reg_bit_count_next <= "000";
            if (cfg_parity_en_i = '1') then
              next_state <= STATE_PARITY;
            else
              next_state <= STATE_STOP_BIT_FIRST;
            end if;
          else
            reg_bit_count_next <= std_logic_vector(unsigned(reg_bit_count) + "001");
            sample_data        <= '1';
          end if;
        end if;

      when STATE_PARITY =>

        tx_o       <= parity_bit;
        baudgen_en <= '1';

        if (bit_done = '1') then
          next_state <= STATE_STOP_BIT_FIRST;
        end if;

      when STATE_STOP_BIT_FIRST =>

        tx_o       <= '1';
        baudgen_en <= '1';

        if (bit_done = '1') then
          if (cfg_stop_bits_i = '1') then
            next_state <= STATE_STOP_BIT_LAST;
          else
            next_state <= STATE_IDLE;
          end if;
        end if;

      when STATE_STOP_BIT_LAST =>

        tx_o       <= '1';
        baudgen_en <= '1';

        if (bit_done = '1') then
          next_state <= STATE_IDLE;
        end if;

      when others =>

        next_state <= STATE_IDLE;

    end case;

  end process p_tx_decode;

  -- Capture frame progress, shift data and parity on the rising edge.
  p_tx_registers : process (clk_i, rstn_i)
  begin

    if (rstn_i = '0') then
      current_state <= STATE_IDLE;
      reg_data      <= X"FF";
      reg_bit_count <= "000";
      parity_bit    <= '0';
    elsif (rising_edge(clk_i)) then
      if (bit_done = '1') then
        parity_bit <= parity_bit_next;
      end if;
      if (sample_data = '1') then
        reg_data <= reg_data_next;
      end if;
      reg_bit_count <= reg_bit_count_next;
      if (cfg_en_i = '1') then
        current_state <= next_state;
      else
        current_state <= STATE_IDLE;
      end if;
    end if;

  end process p_tx_registers;

  -- Generate a bit boundary pulse from the baud divisor.
  p_baud_counter : process (clk_i, rstn_i)
  begin

    if (rstn_i = '0') then
      baud_cnt <= X"0000";
      bit_done <= '0';
    elsif (rising_edge(clk_i)) then
      if (baudgen_en = '1') then
        if (baud_cnt = cfg_div_i) then
          baud_cnt <= X"0000";
          bit_done <= '1';
        else
          baud_cnt <= std_logic_vector(unsigned(baud_cnt) + to_unsigned(1, 16));
          bit_done <= '0';
        end if;
      else
        baud_cnt <= X"0000";
        bit_done <= '0';
      end if;
    end if;

  end process p_baud_counter;

end architecture rtl;
