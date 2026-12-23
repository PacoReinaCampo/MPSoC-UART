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
--              MPSoC-NoC Verification Template                               --
--              Types BFM Testbench                                           --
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
  use work.peripheral_apb4_pkg.all;
  use work.peripheral_types_design_pkg.all;
  use work.peripheral_types_model_pkg.all;

-- Self-checking APB4 bus testbench.

entity peripheral_types_testbench is
end entity peripheral_types_testbench;

-- Drive timed bus requests and check the target against the reference model.

architecture test of peripheral_types_testbench is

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

  -- Compare the target response with the reference model.
  signal pready_dut  : std_logic;
  signal pready_ref  : std_logic;
  signal prdata_dut  : std_logic_vector(PDATA_SIZE - 1 downto 0);
  signal prdata_ref  : std_logic_vector(PDATA_SIZE - 1 downto 0);
  signal pslverr_dut : std_logic;
  signal pslverr_ref : std_logic;

begin

  pclk <= not pclk after 5 ns;

  -- Apply bus stimulus to the design under test.
  u_dut : entity work.peripheral_types_design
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
      pready   => pready_dut,
      prdata   => prdata_dut,
      pslverr  => pslverr_dut
    );

  -- Run the reference target on the same request signals.
  u_model : entity work.peripheral_types_model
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
      pready   => pready_ref,
      prdata   => prdata_ref,
      pslverr  => pslverr_ref
    );

  -- Reset both targets and compare the results of bus transactions.
  p_stimulus : process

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
      wait until falling_edge(pclk);
      wait until falling_edge(pclk);
      preset_n <= '1';
      wait until falling_edge(pclk);

    end procedure reset_bus;

    -- Issue a APB4 write and wait for completion.

    procedure apb_write (
      -- Transaction fields passed by the caller.
      constant ADDR    : in std_logic_vector(PADDR_SIZE - 1 downto 0);
      constant DATA    : in std_logic_vector(PDATA_SIZE - 1 downto 0);
      constant STRB    : in std_logic_vector(PSTRB_SIZE - 1 downto 0);
      constant EXP_ERR : in std_logic
    ) is
    begin

      wait until falling_edge(pclk);
      paddr   <= ADDR;
      pwdata  <= DATA;
      pstrb   <= STRB;
      pwrite  <= '1';
      psel    <= '1';
      penable <= '0';
      wait until falling_edge(pclk);
      penable <= '1';
      wait until rising_edge(pclk);

      while pready_dut /= '1' loop

        wait until rising_edge(pclk);

      end loop;

      -- Check that both targets agree on transfer timing.
      a_apb_write_pready : assert pready_dut = pready_ref
        report "APB4 pready mismatch" severity failure;
      -- Check the error response for this write.
      a_apb_write_pslverr : assert pslverr_dut = EXP_ERR and pslverr_ref = EXP_ERR
        report "APB4 write err mismatch" severity failure;
      wait until falling_edge(pclk);
      psel    <= '0';
      penable <= '0';

    end procedure apb_write;

    -- Issue a APB4 read and wait for completion.

    procedure apb_read (
      -- Transaction fields passed by the caller.
      constant ADDR     : in std_logic_vector(PADDR_SIZE - 1 downto 0);
      constant EXP_DATA : in std_logic_vector(PDATA_SIZE - 1 downto 0);
      constant EXP_ERR  : in std_logic
    ) is
    begin

      wait until falling_edge(pclk);
      paddr   <= ADDR;
      pwdata  <= (others => '0');
      pstrb   <= (others => '0');
      pwrite  <= '0';
      psel    <= '1';
      penable <= '0';
      wait until falling_edge(pclk);
      penable <= '1';
      wait until rising_edge(pclk);

      while pready_dut /= '1' loop

        wait until rising_edge(pclk);

      end loop;

      -- Check that both targets agree on transfer timing.
      a_apb_read_pready : assert pready_dut = pready_ref
        report "APB4 pready mismatch" severity failure;
      -- Check the error response for this read.
      a_apb_read_pslverr : assert pslverr_dut = EXP_ERR and pslverr_ref = EXP_ERR
        report "APB4 read err mismatch" severity failure;

      if EXP_ERR = PSLVERR_OKAY then
        -- Check the APB4 response against the expected transaction result.
        a_apb_read_prdata : assert prdata_dut = EXP_DATA and prdata_ref = EXP_DATA
          report "APB4 read data mismatch" severity failure;
      end if;

      wait until falling_edge(pclk);
      psel    <= '0';
      penable <= '0';

    end procedure apb_read;

  begin

    reset_bus;

    for i in BUS_TEST_VECTOR'range loop

      if BUS_TEST_VECTOR(i).is_write then
        apb_write(BUS_TEST_VECTOR(i).addr, BUS_TEST_VECTOR(i).wdata,
                  BUS_TEST_VECTOR(i).strb, BUS_TEST_VECTOR(i).exp_err);
      else
        apb_read(BUS_TEST_VECTOR(i).addr, BUS_TEST_VECTOR(i).exp_data,
                 BUS_TEST_VECTOR(i).exp_err);
      end if;

    end loop;

    report "Peripheral types APB4 template PASS" severity note;
    finish;
    wait;

  end process p_stimulus;

end architecture test;
