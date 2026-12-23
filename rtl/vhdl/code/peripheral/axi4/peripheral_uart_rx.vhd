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
--              AMBA4 AXI4 Bus Interface                                      --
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
  use work.peripheral_axi4_pkg.all;

-- UART frame receiver with selectable word length and parity.

entity peripheral_uart_rx is
  port (
    -- Clock, reset and transfer signals.
    clk_i           : in    std_logic;
    rstn_i          : in    std_logic;
    rx_i            : in    std_logic;
    cfg_div_i       : in    std_logic_vector(15 downto 0);
    cfg_en_i        : in    std_logic;
    cfg_parity_en_i : in    std_logic;
    cfg_bits_i      : in    std_logic_vector(1 downto 0);
    busy_o          : out   std_logic;
    err_o           : out   std_logic;
    err_clr_i       : in    std_logic;
    rx_data_o       : out   std_logic_vector(7 downto 0);
    rx_valid_o      : out   std_logic;
    rx_ready_i      : in    std_logic
  );
end entity peripheral_uart_rx;

-- Synchronize the input and time frame samples from the detected start bit.

architecture rtl of peripheral_uart_rx is

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------

  -- Frame processing states in hardware encoding.
  constant STATE_IDLE      : std_logic_vector(2 downto 0) := "110";
  constant STATE_START_BIT : std_logic_vector(2 downto 0) := "101";
  constant STATE_DATA      : std_logic_vector(2 downto 0) := "100";
  constant STATE_SAVE_DATA : std_logic_vector(2 downto 0) := "011";
  constant STATE_PARITY    : std_logic_vector(2 downto 0) := "010";
  constant STATE_STOP_BIT  : std_logic_vector(2 downto 0) := "001";

  ------------------------------------------------------------------------------
  -- Variables
  ------------------------------------------------------------------------------

  -- Registered state and its combinational successor.
  signal current_state : std_logic_vector(2 downto 0);
  signal next_state    : std_logic_vector(2 downto 0);

  -- Frame shift register and its next value.
  signal reg_data      : std_logic_vector(7 downto 0);
  signal reg_data_next : std_logic_vector(7 downto 0);

  -- Receive samples used to detect the start edge.
  signal reg_rx_sync : std_logic_vector(2 downto 0);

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

  -- Start bit timing and receive error detection.
  signal start_bit_s : std_logic;
  signal set_error   : std_logic;
  signal rx_fall     : std_logic;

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

  -- Sequence sampling, parity checking and delivery of a received word.
  p_rx_decode : process (all)
  begin

    next_state         <= current_state;
    sample_data        <= '0';
    reg_bit_count_next <= reg_bit_count;
    reg_data_next      <= reg_data;
    rx_valid_o         <= '0';
    baudgen_en         <= '0';
    start_bit_s        <= '0';
    parity_bit_next    <= parity_bit;
    set_error          <= '0';

    case ((current_state)) is

      when STATE_IDLE =>

        if (rx_fall = '1') then
          next_state  <= STATE_START_BIT;
          baudgen_en  <= '1';
          start_bit_s <= '1';
        end if;

      when STATE_START_BIT =>

        parity_bit_next <= '0';
        baudgen_en      <= '1';
        start_bit_s     <= '1';

        if (bit_done = '1') then
          next_state <= STATE_DATA;
        end if;

      when STATE_DATA =>

        baudgen_en      <= '1';
        parity_bit_next <= parity_bit xor reg_rx_sync(2);

        case ((cfg_bits_i)) is

          when "00" =>

            reg_data_next <= ("000" & reg_rx_sync(2) & reg_data(4 downto 1));

          when "01" =>

            reg_data_next <= ("00" & reg_rx_sync(2) & reg_data(5 downto 1));

          when "10" =>

            reg_data_next <= ('0' & reg_rx_sync(2) & reg_data(6 downto 1));

          when "11" =>

            reg_data_next <= (reg_rx_sync(2) & reg_data(7 downto 1));

          when others =>

            null;

        end case;

        if (bit_done = '1') then
          sample_data <= '1';
          if (reg_bit_count = target_bits) then
            reg_bit_count_next <= "000";
            next_state         <= STATE_SAVE_DATA;
          else
            reg_bit_count_next <= std_logic_vector(unsigned(reg_bit_count) + "001");
          end if;
        end if;

      when STATE_SAVE_DATA =>

        baudgen_en <= '1';
        rx_valid_o <= '1';

        if (rx_ready_i = '1') then
          if (cfg_parity_en_i = '1') then
            next_state <= STATE_PARITY;
          else
            next_state <= STATE_STOP_BIT;
          end if;
        end if;

      when STATE_PARITY =>

        baudgen_en <= '1';

        if (bit_done = '1') then
          if (parity_bit /= reg_rx_sync(2)) then
            set_error <= '1';
          end if;
          next_state <= STATE_STOP_BIT;
        end if;

      when STATE_STOP_BIT =>

        baudgen_en <= '1';

        if (bit_done = '1') then
          next_state <= STATE_IDLE;
        end if;

      when others =>

        next_state <= STATE_IDLE;

    end case;

  end process p_rx_decode;

  -- Capture frame progress, shift data and parity on the rising edge.
  p_rx_registers : process (clk_i, rstn_i)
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

  end process p_rx_registers;

  rx_fall <= not reg_rx_sync(1) and reg_rx_sync(2);

  -- Sample the asynchronous input before edge detection.
  p_rx_synchronizer : process (clk_i, rstn_i)
  begin

    if (rstn_i = '0') then
      reg_rx_sync <= "111";
    elsif (rising_edge(clk_i)) then
      if (cfg_en_i = '1') then
        reg_rx_sync <= (reg_rx_sync(1 downto 0) & rx_i);
      else
        reg_rx_sync <= "111";
      end if;
    end if;

  end process p_rx_synchronizer;

  -- Generate a bit boundary pulse from the baud divisor.
  p_baud_counter : process (clk_i, rstn_i)
  begin

    if (rstn_i = '0') then
      baud_cnt <= X"0000";
      bit_done <= '0';
    elsif (rising_edge(clk_i)) then
      if (baudgen_en = '1') then
        if (start_bit_s = '0' and (baud_cnt = cfg_div_i)) then
          baud_cnt <= X"0000";
          bit_done <= '1';
        elsif (start_bit_s = '1' and (baud_cnt = ('0' & cfg_div_i(15 downto 1)))) then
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

  -- Keep an error pending until explicitly cleared.
  p_parity_error : process (clk_i, rstn_i)
  begin

    if (rstn_i = '0') then
      err_o <= '0';
    elsif (rising_edge(clk_i)) then
      if (err_clr_i = '1') then
        err_o <= '0';
      elsif (set_error = '1') then
        err_o <= '1';
      end if;
    end if;

  end process p_parity_error;

  rx_data_o <= reg_data;

end architecture rtl;
