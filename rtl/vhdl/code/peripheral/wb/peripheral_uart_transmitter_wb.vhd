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
  use work.vhdl_pkg.all;
  use work.peripheral_uart_pkg.all;
  use work.peripheral_wb_pkg.all;

-- Serialize bytes from the transmit FIFO.

entity peripheral_uart_transmitter_wb is
  generic (
    -- Simulation control for the UART datapath.
    SIM : integer := 0
  );
  port (
    -- Wishbone clock, reset and bus signals.
    clk       : in    std_logic;
    wb_rst_i  : in    std_logic;
    lcr       : in    std_logic_vector(7 downto 0);
    tf_push   : in    std_logic;
    wb_dat_i  : in    std_logic_vector(7 downto 0);
    enable    : in    std_logic;
    tx_reset  : in    std_logic;
    lsr_mask  : in    std_logic;          -- reset of fifo
    stx_pad_o : out   std_logic;
    tstate    : out   std_logic_vector(2 downto 0);
    tf_count  : out   std_logic_vector(UART_FIFO_COUNTER_W - 1 downto 0)
  );
end entity peripheral_uart_transmitter_wb;

-- Sequence start, data, optional parity and stop bits.

architecture rtl of peripheral_uart_transmitter_wb is

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------

  component peripheral_uart_tfifo_wb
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
  end component peripheral_uart_tfifo_wb;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------

  -- TRANSMITTER FINAL STATE MACHINE
  constant STATE_IDLE        : std_logic_vector(2 downto 0) := "000";
  constant STATE_SEND_START  : std_logic_vector(2 downto 0) := "001";
  constant STATE_SEND_BYTE   : std_logic_vector(2 downto 0) := "010";
  constant STATE_SEND_PARITY : std_logic_vector(2 downto 0) := "011";
  constant STATE_SEND_STOP   : std_logic_vector(2 downto 0) := "100";
  constant STATE_POP_BYTE    : std_logic_vector(2 downto 0) := "101";

  ------------------------------------------------------------------------------
  -- Variables
  ------------------------------------------------------------------------------
  -- Transmit state and shift timing.
  signal tstate_o    : std_logic_vector(2 downto 0);
  signal counter     : std_logic_vector(4 downto 0);
  signal bit_counter : std_logic_vector(2 downto 0); -- counts the bits to be sent
  signal shift_out   : std_logic_vector(6 downto 0); -- output shift register
  signal stx_o_tmp   : std_logic;
  signal parity_xor  : std_logic;                    -- parity of the word
  signal tf_pop      : std_logic;
  signal bit_out     : std_logic;

  -- TX FIFO instance

  -- Transmitter FIFO signals
  signal tf_data_in  : std_logic_vector(UART_FIFO_WIDTH - 1 downto 0);
  signal tf_data_out : std_logic_vector(UART_FIFO_WIDTH - 1 downto 0);
  signal tf_overrun  : std_logic;
  signal tf_count_o  : std_logic_vector(UART_FIFO_COUNTER_W - 1 downto 0);

begin

  ------------------------------------------------------------------------------
  -- Module Body
  ------------------------------------------------------------------------------
  tf_data_in <= wb_dat_i;

  -- Buffer outgoing data until the serializer accepts it.
  u_fifo_tx : peripheral_uart_tfifo_wb
    generic map (
      FIFO_WIDTH     => 8,
      FIFO_DEPTH     => 16,
      FIFO_POINTER_W => 4,
      FIFO_COUNTER_W => 5
    )
    port map (
      -- error bit signal is not used in transmitter FIFO
      clk          => clk,
      wb_rst_i     => wb_rst_i,
      data_in      => tf_data_in,
      data_out     => tf_data_out,
      push         => tf_push,
      pop          => tf_pop,
      overrun      => tf_overrun,
      count        => tf_count_o,
      fifo_reset   => tx_reset,
      reset_status => lsr_mask
    );

  p_transmit_frame : process (clk, wb_rst_i)

    -- Parity mode selected by the line control bits.
    variable state_ep_sp : std_logic_vector(1 downto 0);
    variable state_sb    : std_logic_vector(2 downto 0);

  begin

    if (wb_rst_i = '1') then
      tstate_o    <= STATE_IDLE;
      stx_o_tmp   <= '1';
      counter     <= (others => '0');
      shift_out   <= (others => '0');
      bit_out     <= '0';
      parity_xor  <= '0';
      tf_pop      <= '0';
      bit_counter <= (others => '0');
    elsif (rising_edge(clk)) then
      if (enable = '1' or SIM = 1) then

        case ((tstate_o)) is

          when STATE_IDLE =>

            if (reduce_nor(tf_count_o) = '1') then
              tstate_o  <= STATE_IDLE;
              stx_o_tmp <= '1';
            else
              tf_pop    <= '0';
              stx_o_tmp <= '1';
              tstate_o  <= STATE_POP_BYTE;
            end if;

          when STATE_POP_BYTE =>

            tf_pop <= '1';

            case ((lcr(1 downto 0))) is --`UART_LC_BITS*/          -- number of bits in a word

              when "00" =>

                bit_counter <= "100";
                parity_xor  <= reduce_xor(tf_data_out(4 downto 0));

              when "01" =>

                bit_counter <= "101";
                parity_xor  <= reduce_xor(tf_data_out(5 downto 0));

              when "10" =>

                bit_counter <= "110";
                parity_xor  <= reduce_xor(tf_data_out(6 downto 0));

              when "11" =>

                bit_counter <= "111";
                parity_xor  <= reduce_xor(tf_data_out(7 downto 0));

              when others =>

                null;

            end case;

            shift_out <= tf_data_out(7 downto 1);
            bit_out   <= tf_data_out(0);
            tstate_o  <= STATE_SEND_START;

          when STATE_SEND_START =>

            tf_pop <= '0';
            if (reduce_nor(counter) = '1') then
              counter <= "01111";
            elsif (counter = "00001") then
              counter  <= (others => '0');
              tstate_o <= STATE_SEND_BYTE;
            else
              counter <= std_logic_vector(unsigned(counter) - "00001");
            end if;
            stx_o_tmp <= '0';
            if (SIM = 1) then
              tstate_o <= STATE_IDLE;
            end if;

          when STATE_SEND_BYTE =>

            if (reduce_nor(counter) = '1') then
              counter <= "01111";
            elsif (counter = "00001") then
              if (bit_counter > "000") then
                bit_counter <= std_logic_vector(unsigned(bit_counter) - "001");
                bit_out     <= shift_out(0);
                tstate_o    <= STATE_SEND_BYTE;

                shift_out(5 downto 0) <= shift_out(6 downto 1);
              elsif (lcr(UART_LC_PE) = '0') then -- end of byte
                tstate_o <= STATE_SEND_STOP;
              else
                state_ep_sp := lcr(UART_LC_EP) & lcr(UART_LC_SP);

                case (state_ep_sp) is

                  when "00" =>

                    bit_out <= not parity_xor;

                  when "01" =>

                    bit_out <= '1';

                  when "10" =>

                    bit_out <= parity_xor;

                  when "11" =>

                    bit_out <= '0';

                  when others =>

                    null;

                end case;

                tstate_o <= STATE_SEND_PARITY;
              end if;
              counter <= (others => '0');
            else
              counter <= std_logic_vector(unsigned(counter) - "00001");
            end if;
            stx_o_tmp <= bit_out; -- set output pin

          when STATE_SEND_PARITY =>

            if (reduce_nor(counter) = '1') then
              counter <= "01111";
            elsif (counter = "00001") then
              counter  <= "00000";
              tstate_o <= STATE_SEND_STOP;
            else
              counter <= std_logic_vector(unsigned(counter) - "00001");
            end if;
            stx_o_tmp <= bit_out;

          when STATE_SEND_STOP =>

            if (reduce_nor(counter) = '1') then
              state_sb := lcr(UART_LC_SB) & lcr(1 downto 0);

              case (state_sb) is

                when "000" | "001" | "010" | "011" =>

                  -- 1 stop bit ok igor
                  counter <= "01101";

                when "100" =>

                  -- 1.5 stop bit
                  counter <= "10101";

                when others =>

                  -- 2 stop bits
                  counter <= "11101";

              end case;

            elsif (counter = "00001") then
              counter  <= (others => '0');
              tstate_o <= STATE_IDLE;
            else
              counter <= std_logic_vector(unsigned(counter) - "00001");
            end if;
            stx_o_tmp <= '1';

          when others =>

            -- should never get here
            tstate_o <= STATE_IDLE;

        end case;

      else -- end if enable
        -- tf_pop must be 1 cycle width
        tf_pop <= '0';
      end if;
    end if;

  end process p_transmit_frame;  -- transmitter logic

  tf_count  <= tf_count_o;
  tstate    <= tstate_o;
  stx_pad_o <= '0' when lcr(UART_LC_BC) = '1' else stx_o_tmp; -- Break condition

end architecture rtl;
