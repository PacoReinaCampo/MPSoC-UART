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
--              WishBone Bus Interface                                        --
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
  use work.peripheral_wb_pkg.all;
  use work.peripheral_osvvm_design_pkg.all;
  use work.peripheral_osvvm_model_pkg.all;

-- Self-checking Wishbone UART testbench.

entity peripheral_osvvm_testbench is
end entity peripheral_osvvm_testbench;

-- Drive timed bus requests and check UART readback and loopback.

architecture test of peripheral_osvvm_testbench is

  -- Wishbone clock, reset and bus signals.
  signal wb_clk_i : std_logic                                    := '0';
  signal wb_rst_i : std_logic                                    := '1';
  signal wb_adr_i : std_logic_vector(WB_ADDR_WIDTH - 1 downto 0) := (others => '0');
  signal wb_dat_i : std_logic_vector(WB_DATA_WIDTH - 1 downto 0) := (others => '0');
  signal wb_sel_i : std_logic_vector(WB_SEL_WIDTH - 1 downto 0)  := (others => '1');
  signal wb_we_i  : std_logic                                    := READING;
  signal wb_cyc_i : std_logic                                    := '0';
  signal wb_stb_i : std_logic                                    := '0';
  signal wb_cti_i : std_logic_vector(2 downto 0)                 := CTI_CLASSIC;
  signal wb_bte_i : std_logic_vector(1 downto 0)                 := BTE_LINEAR;
  signal wb_dat_o : std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
  signal wb_ack_o : std_logic;
  signal wb_err_o : std_logic;
  signal wb_rty_o : std_logic;

begin

  wb_clk_i <= not wb_clk_i after 5 ns;

  -- Apply bus stimulus to the design under test.
  u_dut : entity work.peripheral_osvvm_design
    port map (
      wb_clk_i => wb_clk_i,
      wb_rst_i => wb_rst_i,
      wb_adr_i => wb_adr_i,
      wb_dat_i => wb_dat_i,
      wb_sel_i => wb_sel_i,
      wb_we_i  => wb_we_i,
      wb_cyc_i => wb_cyc_i,
      wb_stb_i => wb_stb_i,
      wb_cti_i => wb_cti_i,
      wb_bte_i => wb_bte_i,
      wb_dat_o => wb_dat_o,
      wb_ack_o => wb_ack_o,
      wb_err_o => wb_err_o,
      wb_rty_o => wb_rty_o
    );

  -- Reset and configure the UART before exercising serial loopback.
  p_stimulus : process

    -- Addresses used by the UART stimulus.
    constant REG_RBR_THR_DLL : std_logic_vector(31 downto 0) := x"00000000";
    constant REG_IER_DLM     : std_logic_vector(31 downto 0) := x"00000001";
    constant REG_IIR_FCR     : std_logic_vector(31 downto 0) := x"00000002";
    constant REG_LCR         : std_logic_vector(31 downto 0) := x"00000003";
    constant REG_LSR         : std_logic_vector(31 downto 0) := x"00000005";
    constant REG_SCR         : std_logic_vector(31 downto 0) := x"00000007";
    constant BAUD_DIV_LO     : std_logic_vector(7 downto 0)  := x"01";

    -- Per-scenario coverage counts.
    variable cov    : bus_cov_bins_t := init_bus_cov;
    variable rval   : std_logic_vector(7 downto 0);
    variable got_rx : boolean;
    -- Apply reset and initialize the request signals.

    procedure reset_bus is
    begin

      wb_rst_i <= '1';
      wb_cyc_i <= '0';
      wb_stb_i <= '0';
      wb_we_i  <= READING;

      for i in 0 to 3 loop

        wait until falling_edge(wb_clk_i);

      end loop;

      wb_rst_i <= '0';
      wait until falling_edge(wb_clk_i);

    end procedure reset_bus;

    -- Issue a Wishbone write and wait for completion.

    procedure bus_write (
      -- Transaction fields passed by the caller.
      constant ADDR : in std_logic_vector(31 downto 0);
      constant DATA : in std_logic_vector(7 downto 0)
    ) is

      -- Track independent handshake completion.
      variable done : boolean := false;

    begin

      wait until falling_edge(wb_clk_i);
      wb_adr_i <= ADDR;
      wb_dat_i <= x"000000" & DATA;
      wb_sel_i <= "1111";
      wb_we_i  <= WRITING;
      wb_cyc_i <= '1';
      wb_stb_i <= '1';

      for cycle_index in 0 to 15 loop

        wait until rising_edge(wb_clk_i);
        wait for 1 ns;

        if wb_ack_o = '1' then done := true; exit; end if;

      end loop;

      -- Bound the wait for transaction completion.
      a_bus_write_done : assert done report "WB UART write timeout" severity failure;
      wait until falling_edge(wb_clk_i);
      wb_cyc_i <= '0';
      wb_stb_i <= '0';
      wait until rising_edge(wb_clk_i);

    end procedure bus_write;

    -- Issue a Wishbone read and wait for completion.

    procedure bus_read (
      -- Transaction fields passed by the caller.
      constant ADDR : in  std_logic_vector(31 downto 0);
      -- Readback value used by the transaction checks.
      variable rval : out std_logic_vector(7 downto 0)
    ) is

      -- Track independent handshake completion.
      variable done : boolean := false;

    begin

      wait until falling_edge(wb_clk_i);
      wb_adr_i <= ADDR;
      wb_dat_i <= (others => '0');
      wb_sel_i <= "1111";
      wb_we_i  <= READING;
      wb_cyc_i <= '1';
      wb_stb_i <= '1';

      for cycle_index in 0 to 15 loop

        wait until rising_edge(wb_clk_i);
        wait for 1 ns;

        if wb_ack_o = '1' then
          rval := wb_dat_o(7 downto 0);
          done := true;
          exit;
        end if;

      end loop;

      -- Bound the wait for transaction completion.
      a_bus_read_done : assert done report "WB UART read timeout" severity failure;
      wait until falling_edge(wb_clk_i);
      wb_cyc_i <= '0';
      wb_stb_i <= '0';
      wait until rising_edge(wb_clk_i);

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
    a_rval_5a : assert rval = x"5A" report "WB UART SCR mismatch" severity failure;
    mark_bus_bin(cov, COV_BIN_REG_RW);
    bus_write(REG_RBR_THR_DLL, x"A5");
    mark_bus_bin(cov, COV_BIN_TX_LOOPBACK);
    got_rx := false;

    for poll_index in 0 to 3999 loop

      bus_read(REG_LSR, rval);

      if rval(0) = '1' then got_rx := true; exit; end if;

    end loop;

    -- Require receive data before the polling limit.
    a_got_rx : assert got_rx report "WB UART RX timeout" severity failure;
    bus_read(REG_RBR_THR_DLL, rval);
    -- Compare register readback with the programmed value.
    a_rval_a5 : assert rval = x"A5" report "WB UART loopback mismatch" severity failure;
    mark_bus_bin(cov, COV_BIN_RX_VERIFY);
    -- Require every planned coverage bin to be hit.
    a_all_bus_bins_covered : assert all_bus_bins_covered(cov)
      report "OSVVM WB UART coverage incomplete" severity failure;
    report "Peripheral osvvm WB UART PASS" severity note;
    finish;
    wait;

  end process p_stimulus;

end architecture test;
