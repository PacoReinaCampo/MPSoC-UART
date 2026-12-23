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
--              WishBone Bus Interface                                        --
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
--   Jacob Gorban <gorban@opencores.org>
--   Igor Mohor <igorm@opencores.org>
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.peripheral_wb_pkg.all;

-- Transmit queue for pending UART bytes.

entity peripheral_uart_tfifo_wb is
  generic (
    -- Payload width and FIFO storage dimensions.
    FIFO_WIDTH     : integer := 8;
    FIFO_DEPTH     : integer := 16;
    FIFO_POINTER_W : integer := 4;
    FIFO_COUNTER_W : integer := 5
  );
  port (
    -- Wishbone clock, reset and bus signals.
    clk          : in    std_logic;
    wb_rst_i     : in    std_logic;
    push         : in    std_logic;
    pop          : in    std_logic;
    data_in      : in    std_logic_vector(FIFO_WIDTH - 1 downto 0);
    fifo_reset   : in    std_logic;
    reset_status : in    std_logic;

    -- Read data and output handshake.
    data_out : out   std_logic_vector(FIFO_WIDTH - 1 downto 0);
    overrun  : out   std_logic;
    count    : out   std_logic_vector(FIFO_COUNTER_W - 1 downto 0)
  );
end entity peripheral_uart_tfifo_wb;

-- Manage circular pointers, occupancy and overflow status.

architecture rtl of peripheral_uart_tfifo_wb is

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------

  component peripheral_raminfr_wb
    generic (
      -- Memory addressing and storage capacity.
      ADDR_WIDTH : integer := 4;
      DATA_WIDTH : integer := 8;
      DEPTH      : integer := 16
    );
    port (
      -- Wishbone clock, reset and bus signals.
      clk  : in    std_logic;
      we   : in    std_logic;
      a    : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
      dpra : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
      di   : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
      dpo  : out   std_logic_vector(DATA_WIDTH - 1 downto 0)
    );
  end component peripheral_raminfr_wb;

  ------------------------------------------------------------------------------
  -- Variables
  ------------------------------------------------------------------------------

  -- FIFO pointers
  signal top    : std_logic_vector(FIFO_POINTER_W - 1 downto 0);
  signal bottom : std_logic_vector(FIFO_POINTER_W - 1 downto 0);

  -- FIFO occupancy and pointer state.
  signal count_o    : std_logic_vector(FIFO_COUNTER_W - 1 downto 0);
  signal top_plus_1 : std_logic_vector(FIFO_POINTER_W - 1 downto 0);

begin

  ------------------------------------------------------------------------------
  -- Module Body
  ------------------------------------------------------------------------------
  top_plus_1 <= std_logic_vector(unsigned(top) + to_unsigned(1, FIFO_POINTER_W));

  -- Buffer outgoing data until the serializer accepts it.
  u_tfifo : peripheral_raminfr_wb
    generic map (
      ADDR_WIDTH => FIFO_POINTER_W,
      DATA_WIDTH => FIFO_WIDTH,
      DEPTH      => FIFO_DEPTH
    )
    port map (
      clk  => clk,
      we   => push,
      a    => top,
      dpra => bottom,
      di   => data_in,
      dpo  => data_out
    );

  p_fifo_pointers : process (clk, wb_rst_i)  -- synchronous FIFO

    variable state : std_logic_vector(1 downto 0);

  begin

    if (wb_rst_i = '1') then
      top     <= (others => '0');
      bottom  <= (others => '0');
      count_o <= (others => '0');
    elsif (rising_edge(clk)) then
      if (fifo_reset = '1') then
        top     <= (others => '0');
        bottom  <= (others => '0');
        count_o <= (others => '0');
      else
        state := push & pop;

        case (state) is

          when "10" =>

            -- overrun condition
            if (unsigned(count_o) < to_unsigned(FIFO_DEPTH, FIFO_COUNTER_W)) then
              top     <= top_plus_1;
              count_o <= std_logic_vector(unsigned(count_o) + to_unsigned(1, FIFO_COUNTER_W));
            end if;

          when "01" =>

            if (unsigned(count_o) > to_unsigned(0, FIFO_COUNTER_W)) then
              bottom  <= std_logic_vector(unsigned(bottom) + to_unsigned(1, FIFO_POINTER_W));
              count_o <= std_logic_vector(unsigned(count_o) - to_unsigned(1, FIFO_COUNTER_W));
            end if;

          when "11" =>

            bottom <= std_logic_vector(unsigned(bottom) + to_unsigned(1, FIFO_POINTER_W));
            top    <= top_plus_1;

          when others =>

            null;

        end case;

      end if;
    end if;

  end process p_fifo_pointers;

  p_overrun : process (clk, wb_rst_i)  -- synchronous FIFO
  begin

    if (wb_rst_i = '1') then
      overrun <= '0';
    elsif (rising_edge(clk)) then
      if (fifo_reset = '1' or reset_status = '1') then
        overrun <= '0';
      elsif (push = '1' and (unsigned(count_o) = to_unsigned(FIFO_DEPTH, FIFO_COUNTER_W))) then
        overrun <= '1';
      end if;
    end if;

  end process p_overrun;

  count <= count_o;

end architecture rtl;
