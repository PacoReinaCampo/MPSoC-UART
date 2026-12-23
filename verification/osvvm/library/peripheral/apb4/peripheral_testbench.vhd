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
--              Osvvm PERIPHERAL UART Testbench                               --
--              UART Bus & Loopback Testbench                                 --
--              AMBA4 APB4 Bus Interface                                      --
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

library osvvm;
  use osvvm.CoveragePkg.all;
  use work.peripheral_apb4_pkg.all;
  use work.peripheral_osvvm_design_pkg.all;
  use work.peripheral_osvvm_model_pkg.all;

-- Self-checking APB4 UART testbench.

entity peripheral_osvvm_testbench is
end entity peripheral_osvvm_testbench;

-- Drive timed bus requests and check UART readback and loopback.

architecture test of peripheral_osvvm_testbench is

  -- APB4 clock, reset and bus signals.
  signal pclk     : std_logic                                 := '0';
  signal preset_n : std_logic                                 := '0';
  signal paddr    : std_logic_vector(PADDR_SIZE - 1 downto 0) := (others => '0');
  signal pprot    : std_logic_vector(2 downto 0)              := PPROT_NORMAL;
  signal psel     : std_logic                                 := '0';
  signal penable  : std_logic                                 := '0';
  signal pwrite   : std_logic                                 := '0';
  signal pwdata   : std_logic_vector(PDATA_SIZE - 1 downto 0) := (others => '0');
  signal pstrb    : std_logic_vector(PSTRB_SIZE - 1 downto 0) := (others => '0');
  signal pready   : std_logic;
  signal prdata   : std_logic_vector(PDATA_SIZE - 1 downto 0);
  signal pslverr  : std_logic;

begin

  pclk <= not pclk after 5 ns;

  -- Apply bus stimulus to the design under test.
  u_dut : entity work.peripheral_osvvm_design
    port map (
      pclk     => pclk,
      preset_n => preset_n,
      paddr    => paddr,
      pprot    => pprot,
      psel     => psel,
      penable  => penable,
      pwrite   => pwrite,
      pwdata   => pwdata,
      pstrb    => pstrb,
      pready   => pready,
      prdata   => prdata,
      pslverr  => pslverr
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

    -- Per-scenario coverage counts.
    variable cov    : bus_cov_bins_t := init_bus_cov;
    variable rval   : std_logic_vector(7 downto 0);
    variable got_rx : boolean;
    -- Apply reset and initialize the request signals.

    procedure reset_bus is
    begin

      preset_n <= '0';
      psel     <= '0';
      penable  <= '0';
      pwrite   <= '0';
      paddr    <= (others => '0');
      pwdata   <= (others => '0');
      pstrb    <= (others => '0');

      for i in 0 to 3 loop

        wait until falling_edge(pclk);

      end loop;

      preset_n <= '1';
      wait until falling_edge(pclk);

    end procedure reset_bus;

    -- Issue a APB4 write and wait for completion.

    procedure bus_write (
      -- Transaction fields passed by the caller.
      constant ADDR : in std_logic_vector(31 downto 0);
      constant DATA : in std_logic_vector(7 downto 0)
    ) is
    begin

      wait until falling_edge(pclk);
      paddr   <= ADDR;
      pwdata  <= x"000000" & DATA;
      pwrite  <= '1';
      pstrb   <= "1111";
      psel    <= '1';
      penable <= '0';
      wait until falling_edge(pclk);
      penable <= '1';
      wait until rising_edge(pclk);

      while pready /= '1' loop

        wait until rising_edge(pclk);

      end loop;

      -- Require a successful APB4 response.
      a_bus_write_pslverr : assert pslverr = PSLVERR_OKAY
        report "APB4 UART write error" severity failure;
      wait until falling_edge(pclk);
      psel    <= '0';
      penable <= '0';

    end procedure bus_write;

    -- Issue a APB4 read and wait for completion.

    procedure bus_read (
      -- Transaction fields passed by the caller.
      constant ADDR : in  std_logic_vector(31 downto 0);
      -- Readback value used by the transaction checks.
      variable rval : out std_logic_vector(7 downto 0)
    ) is
    begin

      wait until falling_edge(pclk);
      paddr   <= ADDR;
      pwdata  <= (others => '0');
      pwrite  <= '0';
      pstrb   <= "0000";
      psel    <= '1';
      penable <= '0';
      wait until falling_edge(pclk);
      penable <= '1';
      wait until rising_edge(pclk);

      while pready /= '1' loop

        wait until rising_edge(pclk);

      end loop;

      -- Require a successful APB4 response.
      a_bus_read_pslverr : assert pslverr = PSLVERR_OKAY
        report "APB4 UART read error" severity failure;
      rval    := prdata(7 downto 0);
      wait until falling_edge(pclk);
      psel    <= '0';
      penable <= '0';

    end procedure bus_read;

  begin

    reset_bus;
    bus_write(REG_LCR, x"83");
    bus_write(REG_RBR_THR_DLL, BAUD_DIV_LO);
    bus_write(REG_IER_DLM, x"00");
    bus_write(REG_LCR, x"03");
    bus_write(REG_IIR_FCR, x"07");
    mark_bus_bin(cov, COV_BIN_CONFIG);
    bus_write(REG_SCR, x"5A");
    bus_read (REG_SCR, rval);
    -- Compare register readback with the programmed value.
    a_rval_5a : assert rval = x"5A" report "APB4 UART SCR mismatch" severity failure;
    mark_bus_bin(cov, COV_BIN_REG_RW);
    bus_write(REG_RBR_THR_DLL, x"A5");
    mark_bus_bin(cov, COV_BIN_TX_LOOPBACK);
    got_rx := false;

    for poll_index in 0 to 3999 loop

      bus_read(REG_LSR, rval);

      if rval(0) = '1' then got_rx := true; exit; end if;

    end loop;

    -- Require receive data before the polling limit.
    a_got_rx : assert got_rx report "APB4 UART RX timeout" severity failure;
    bus_read(REG_RBR_THR_DLL, rval);
    -- Compare register readback with the programmed value.
    a_rval_a5 : assert rval = x"A5" report "APB4 UART loopback mismatch" severity failure;
    mark_bus_bin(cov, COV_BIN_RX_VERIFY);
    -- Require every planned coverage bin to be hit.
    a_all_bus_bins_covered : assert all_bus_bins_covered(cov)
      report "OSVVM APB4 UART coverage incomplete" severity failure;
    report "Peripheral osvvm APB4 UART PASS" severity note;
    finish;
    wait;

  end process p_stimulus;

end architecture test;
