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
  use ieee.math_real.all;
  use work.vhdl_pkg.all;
  use work.peripheral_ahb4_pkg.all;

-- Ready and valid FIFO for buffered UART transfers.

entity peripheral_uart_fifo is
  generic (
    -- Payload width and FIFO storage dimensions.
    DATA_WIDTH       : integer := 32;
    BUFFER_DEPTH     : integer := 2;
    LOG_BUFFER_DEPTH : integer := 4
  );
  port (
    -- Clock, reset and transfer signals.
    clk_i  : in    std_logic;
    rstn_i : in    std_logic;

    -- Synchronous FIFO clear.
    clr_i : in    std_logic;

    -- Number of entries currently stored.
    elements_o : out   std_logic_vector(LOG_BUFFER_DEPTH downto 0);

    -- Read data and output handshake.
    data_o  : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    valid_o : out   std_logic;
    ready_i : in    std_logic;

    -- Input handshake and data path.
    valid_i : in    std_logic;
    data_i  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    ready_o : out   std_logic
  );
end entity peripheral_uart_fifo;

-- Track accepted reads and writes with circular pointers and an occupancy count.

architecture rtl of peripheral_uart_fifo is

  ------------------------------------------------------------------------------
  -- Variables
  ------------------------------------------------------------------------------

  -- Internal data structures
  signal pointer_in  : std_logic_vector(LOG_BUFFER_DEPTH - 1 downto 0); -- location to which we last wrote
  signal pointer_out : std_logic_vector(LOG_BUFFER_DEPTH - 1 downto 0); -- location from which we last sent
  signal elements    : std_logic_vector(LOG_BUFFER_DEPTH downto 0);     -- number of elements in the buffer
  signal buffered    : std_logic_matrix_t(BUFFER_DEPTH - 1 downto 0)(DATA_WIDTH - 1 downto 0);

  -- Block writes when full and advertise available data.
  signal full    : std_logic;
  signal valid_s : std_logic;

begin

  ------------------------------------------------------------------------------
  -- Module Body
  ------------------------------------------------------------------------------

  full       <= to_stdlogic(unsigned(elements) = to_unsigned(BUFFER_DEPTH, LOG_BUFFER_DEPTH + 1));
  valid_s    <= to_stdlogic(unsigned(elements) /= to_unsigned(0, LOG_BUFFER_DEPTH + 1));
  elements_o <= elements;

  -- Only unpaired pushes or pops change the occupancy.
  p_occupancy : process (clk_i, rstn_i)
  begin

    if (rstn_i = '0') then
      elements <= (others => '0');
    elsif (rising_edge(clk_i)) then
      if (clr_i = '1') then
        elements <= (others => '0');
      -- ------------------
      -- Are we filling up?
      -- ------------------
      -- One out, none in
      elsif (ready_i = '1' and valid_s = '1' and (valid_i = '0' or full = '1')) then
        elements <= std_logic_vector(unsigned(elements) - to_unsigned(1, LOG_BUFFER_DEPTH + 1));
      -- None out, one in
      elsif ((valid_s = '0' or ready_i = '0') and valid_i = '1' and full = '0') then
        elements <= std_logic_vector(unsigned(elements) + to_unsigned(1, LOG_BUFFER_DEPTH + 1));
      end if;
    end if;

  end process p_occupancy;

  -- Else, either one out and one in, or none out and none in - stays unchanged

  p_write_memory : process (clk_i, rstn_i)
  begin

    if (rstn_i = '0') then

      for i in 0 to BUFFER_DEPTH - 1 loop

        buffered(i) <= (others => '0');

      end loop;

    elsif (rising_edge(clk_i)) then
      -- Update the memory
      if (valid_i = '1' and full = '0') then
        buffered(to_integer(unsigned(pointer_in))) <= data_i;
      end if;
    end if;

  end process p_write_memory;

  -- Advance accepted transfers and wrap at the configured depth.
  p_pointers : process (clk_i, rstn_i)
  begin

    if (rstn_i = '0') then
      pointer_out <= (others => '0');
      pointer_in  <= (others => '0');
    elsif (rising_edge(clk_i)) then
      if (clr_i = '1') then
        pointer_out <= (others => '0');
        pointer_in  <= (others => '0');
      else
        -- ------------------------------------
        -- Check what to do with the input side
        -- ------------------------------------
        -- We have some input, increase by 1 the input pointer
        if (valid_i = '1' and full = '0') then
          if (unsigned(pointer_in) = to_unsigned(BUFFER_DEPTH - 1, LOG_BUFFER_DEPTH)) then
            pointer_in <= (others => '0');
          else
            pointer_in <= std_logic_vector(unsigned(pointer_in) + to_unsigned(1, LOG_BUFFER_DEPTH));
          end if;
        end if;
        -- Else we don't have any input, the input pointer stays the same

        -- -------------------------------------
        -- Check what to do with the output side
        -- -------------------------------------
        -- We had pushed one flit out, we can try to go for the next one
        if (ready_i = '1' and valid_s = '1') then
          if (unsigned(pointer_out) = to_unsigned(BUFFER_DEPTH - 1, LOG_BUFFER_DEPTH)) then
            pointer_out <= (others => '0');
          else
            pointer_out <= std_logic_vector(unsigned(pointer_out) + to_unsigned(1, LOG_BUFFER_DEPTH));
          end if;
        end if;
      -- Else stay on the same output location
      end if;
    end if;

  end process p_pointers;

  -- Update output ports
  data_o  <= buffered(to_integer(unsigned(pointer_out)));
  valid_o <= valid_s;

  ready_o <= not full;

end architecture rtl;
