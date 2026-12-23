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
--              MPSoC-UART Verification                                       --
--              Procedures PERIPHERAL UART Testbench                          --
--              UART Bus & Loopback Testbench                                 --
--              TileLink TL-UL Bus Interface                                  --
--                                                                            --
--------------------------------------------------------------------------------
-- Copyright (c) 2022-2025 by the author(s)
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
  use std.env.all;
  use work.peripheral_tl_pkg.all;
  use work.peripheral_types_design_pkg.all;
  use work.peripheral_types_model_pkg.all;

-- Self-checking TileLink UART testbench.

entity peripheral_types_testbench is
end entity peripheral_types_testbench;

-- Drive timed bus requests and check UART readback and loopback.

architecture test of peripheral_types_testbench is

  -- TileLink clock, reset and bus signals.
  signal clk       : std_logic                                      := '0';
  signal rst_n     : std_logic                                      := '0';
  signal a_valid   : std_logic                                      := '0';
  signal a_ready   : std_logic;
  signal a_opcode  : std_logic_vector(2 downto 0)                   := OPCODE_TL_A_GET;
  signal a_param   : std_logic_vector(2 downto 0)                   := (others => '0');
  signal a_size    : std_logic_vector(TL_SIZE_WIDTH - 1 downto 0)   := "10";
  signal a_source  : std_logic_vector(TL_SOURCE_WIDTH - 1 downto 0) := (others => '0');
  signal a_address : std_logic_vector(TL_ADDR_WIDTH - 1 downto 0)   := (others => '0');
  signal a_mask    : std_logic_vector(TL_MASK_WIDTH - 1 downto 0)   := (others => '1');
  signal a_data    : std_logic_vector(TL_DATA_WIDTH - 1 downto 0)   := (others => '0');
  signal a_corrupt : std_logic                                      := '0';
  signal d_valid   : std_logic;
  signal d_ready   : std_logic                                      := '0';
  signal d_opcode  : std_logic_vector(2 downto 0);
  signal d_param   : std_logic_vector(1 downto 0);
  signal d_size    : std_logic_vector(TL_SIZE_WIDTH - 1 downto 0);
  signal d_source  : std_logic_vector(TL_SOURCE_WIDTH - 1 downto 0);
  signal d_sink    : std_logic;
  signal d_denied  : std_logic;
  signal d_data    : std_logic_vector(TL_DATA_WIDTH - 1 downto 0);
  signal d_corrupt : std_logic;

begin

  clk <= not clk after 5 ns;

  -- Apply bus stimulus to the design under test.
  u_dut : entity work.peripheral_types_design
    port map (
      clk       => clk,
      rst_n     => rst_n,
      a_valid   => a_valid,
      a_ready   => a_ready,
      a_opcode  => a_opcode,
      a_param   => a_param,
      a_size    => a_size,
      a_source  => a_source,
      a_address => a_address,
      a_mask    => a_mask,
      a_data    => a_data,
      a_corrupt => a_corrupt,
      d_valid   => d_valid,
      d_ready   => d_ready,
      d_opcode  => d_opcode,
      d_param   => d_param,
      d_size    => d_size,
      d_source  => d_source,
      d_sink    => d_sink,
      d_denied  => d_denied,
      d_data    => d_data,
      d_corrupt => d_corrupt
    );

  -- Reset and configure the UART before exercising serial loopback.
  p_stimulus : process

    -- Addresses used by the UART stimulus.
    constant REG_RBR_THR_DLL : std_logic_vector(31 downto 0) := x"00000000";
    constant REG_IER_DLM     : std_logic_vector(31 downto 0) := x"00000004";
    constant REG_IIR_FCR     : std_logic_vector(31 downto 0) := x"00000008";
    constant REG_LCR         : std_logic_vector(31 downto 0) := x"0000000C";
    constant REG_LSR         : std_logic_vector(31 downto 0) := x"00000014";
    constant REG_SCR         : std_logic_vector(31 downto 0) := x"0000001C";
    constant BAUD_DIV_LO     : std_logic_vector(7 downto 0)  := x"02";

    -- Readback value used by the transaction checks.
    variable rval   : std_logic_vector(7 downto 0);
    variable got_rx : boolean;
    -- Apply reset and initialize the request signals.

    procedure reset_bus is
    begin

      rst_n   <= '0';
      a_valid <= '0';
      d_ready <= '0';

      for i in 0 to 3 loop

        wait until falling_edge(clk);

      end loop;

      rst_n <= '1';
      wait until falling_edge(clk);

    end procedure reset_bus;

    -- Issue a TileLink write and wait for completion.

    procedure bus_write (
      -- Transaction fields passed by the caller.
      constant ADDR : in std_logic_vector(31 downto 0);
      constant DATA : in std_logic_vector(7 downto 0)
    ) is

      -- Track independent handshake completion.
      variable a_done : boolean := false;
      variable d_done : boolean := false;

    begin

      wait until falling_edge(clk);
      a_valid   <= '1';
      a_opcode  <= OPCODE_TL_A_PUT_FULL_DATA;
      a_source  <= x"1";
      a_address <= ADDR;
      a_mask    <= "1111";
      a_data    <= x"000000" & DATA;
      d_ready   <= '1';

      for cycle_index in 0 to 31 loop

        exit when a_done and d_done;
        wait until rising_edge(clk);

        if a_valid = '1' and a_ready = '1' then a_done := true; end if;

        if d_valid = '1' and d_ready = '1' then
          -- Require a successful TileLink response.
          a_bus_write_d_opcode : assert d_opcode = OPCODE_TL_D_ACCESS_ACK and d_denied = '0'
            report "TL UART write error" severity failure;
          d_done := true;
        end if;

        wait until falling_edge(clk);

        if a_done then a_valid <= '0'; end if;

      end loop;

      d_ready <= '0';
      -- Bound the wait for transaction completion.
      a_bus_write_a_done : assert a_done and d_done report "TL UART write timeout" severity failure;

    end procedure bus_write;

    -- Issue a TileLink read and wait for completion.

    procedure bus_read (
      -- Transaction fields passed by the caller.
      constant ADDR : in  std_logic_vector(31 downto 0);
      -- Readback value used by the transaction checks.
      variable rval : out std_logic_vector(7 downto 0)
    ) is

      -- Track independent handshake completion.
      variable a_done : boolean := false;
      variable d_done : boolean := false;

    begin

      wait until falling_edge(clk);
      a_valid   <= '1';
      a_opcode  <= OPCODE_TL_A_GET;
      a_source  <= x"2";
      a_address <= ADDR;
      a_mask    <= "1111";
      a_data    <= (others => '0');
      d_ready   <= '1';

      for cycle_index in 0 to 31 loop

        exit when a_done and d_done;
        wait until rising_edge(clk);

        if a_valid = '1' and a_ready = '1' then a_done := true; end if;

        if d_valid = '1' and d_ready = '1' then
          -- Require a successful TileLink response.
          a_bus_read_d_opcode : assert d_opcode = OPCODE_TL_D_ACCESS_ACK_DATA and d_denied = '0'
            report "TL UART read error" severity failure;
          rval   := d_data(7 downto 0);
          d_done := true;
        end if;

        wait until falling_edge(clk);

        if a_done then a_valid <= '0'; end if;

      end loop;

      d_ready <= '0';
      -- Bound the wait for transaction completion.
      a_bus_read_a_done : assert a_done and d_done report "TL UART read timeout" severity failure;

    end procedure bus_read;

  begin

    reset_bus;
    bus_write(REG_LCR, x"83");
    bus_read (REG_LCR, rval);
    check_uart_byte("LCR DLAB=1", rval, x"83");
    bus_write(REG_RBR_THR_DLL, BAUD_DIV_LO);
    bus_read (REG_RBR_THR_DLL, rval);
    check_uart_byte("DLL", rval, BAUD_DIV_LO);
    bus_write(REG_IER_DLM, x"00");
    bus_read (REG_IER_DLM, rval);
    check_uart_byte("DLM", rval, x"00");
    bus_write(REG_LCR, x"03");
    bus_read (REG_LCR, rval);
    check_uart_byte("LCR DLAB=0", rval, x"03");
    bus_write(REG_SCR, x"5A");
    bus_read (REG_SCR, rval);
    check_uart_byte("SCR", rval, x"5A");
    bus_write(REG_IIR_FCR, x"07");
    -- Loopback 0xA5
    bus_write(REG_RBR_THR_DLL, x"A5");
    got_rx := false;

    for poll_index in 0 to 3999 loop

      bus_read(REG_LSR, rval);

      if rval(0) = '1' then got_rx := true; exit; end if;

    end loop;

    -- Require receive data before the polling limit.
    a_got_rx_a5 : assert got_rx report "TL UART RX timeout for 0xA5" severity failure;
    bus_read(REG_RBR_THR_DLL, rval);
    check_uart_byte("RX 0xA5", rval, x"A5");
    -- Loopback 0x5A
    bus_write(REG_RBR_THR_DLL, x"5A");
    got_rx := false;

    for poll_index in 0 to 3999 loop

      bus_read(REG_LSR, rval);

      if rval(0) = '1' then got_rx := true; exit; end if;

    end loop;

    -- Require receive data before the polling limit.
    a_got_rx_5a : assert got_rx report "TL UART RX timeout for 0x5A" severity failure;
    bus_read(REG_RBR_THR_DLL, rval);
    check_uart_byte("RX 0x5A", rval, x"5A");
    report "Peripheral procedures TL UART PASS" severity note;
    finish;
    wait;

  end process p_stimulus;

end architecture test;
