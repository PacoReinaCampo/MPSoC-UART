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
--              openMSP430 BackBone Bus Interface                             --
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
use work.peripheral_bb_pkg.all;
use work.peripheral_types_design_pkg.all;
use work.peripheral_types_model_pkg.all;

entity peripheral_types_testbench is
end entity peripheral_types_testbench;

architecture test of peripheral_types_testbench is
  signal mclk     : std_logic := '0';
  signal puc_rst  : std_logic := '1';
  signal per_addr : std_logic_vector(BB_ADDR_WIDTH - 1 downto 0) := (others => '0');
  signal per_din  : std_logic_vector(BB_DATA_WIDTH - 1 downto 0) := (others => '0');
  signal per_en   : std_logic := '0';
  signal per_we   : std_logic_vector(BB_WE_WIDTH - 1 downto 0)   := (others => '0');
  signal per_dout : std_logic_vector(BB_DATA_WIDTH - 1 downto 0);
begin
  mclk <= not mclk after 5 ns;

  dut : entity work.peripheral_types_design
    port map (
      per_dout => per_dout, mclk => mclk, per_addr => per_addr,
      per_din => per_din, per_en => per_en, per_we => per_we, puc_rst => puc_rst
    );

  stimulus : process
    variable word_v : std_logic_vector(15 downto 0);
    variable got_rx : boolean;
    constant REG_CTRL_STATUS : std_logic_vector(13 downto 0) := "00000001000000"; -- 14'h0040
    constant REG_BAUD        : std_logic_vector(13 downto 0) := "00000001000001"; -- 14'h0041
    constant REG_DATA_TX_RX  : std_logic_vector(13 downto 0) := "00000001000010"; -- 14'h0042

    procedure reset_bus is
    begin
      puc_rst  <= '1';
      per_en   <= '0';
      per_we   <= "00";
      per_addr <= (others => '0');
      per_din  <= (others => '0');
      for i in 0 to 3 loop
        wait until falling_edge(mclk);
      end loop;
      puc_rst <= '0';
      wait until falling_edge(mclk);
    end procedure;

    procedure bb_write(
      constant addr : in std_logic_vector(13 downto 0);
      constant data : in std_logic_vector(15 downto 0);
      constant we   : in std_logic_vector(1 downto 0)
    ) is
    begin
      wait until falling_edge(mclk);
      per_addr <= addr;
      per_din  <= data;
      per_en   <= '1';
      per_we   <= we;
      wait until rising_edge(mclk);
      wait until falling_edge(mclk);
      per_en <= '0';
      per_we <= "00";
    end procedure;

    procedure bb_read(
      constant addr : in  std_logic_vector(13 downto 0);
      variable rval : out std_logic_vector(15 downto 0)
    ) is
    begin
      wait until falling_edge(mclk);
      per_addr <= addr;
      per_din  <= (others => '0');
      per_en   <= '1';
      per_we   <= "00";
      wait for 1 ns;
      rval := per_dout;
      wait until rising_edge(mclk);
      wait until falling_edge(mclk);
      per_en <= '0';
    end procedure;
  begin
    reset_bus;
    bb_write(REG_BAUD, x"0002", "11");
    bb_read (REG_BAUD, word_v);
    check_uart_word("BAUD", word_v, x"0002");
    bb_write(REG_CTRL_STATUS, x"0001", "01");
    for c in 0 to 39 loop
      wait until rising_edge(mclk);
    end loop;
    -- Loopback 0xA5
    bb_write(REG_CTRL_STATUS, x"F000", "10");
    bb_write(REG_DATA_TX_RX,  x"00A5", "01");
    got_rx := false;
    for p in 0 to 3999 loop
      bb_read(REG_CTRL_STATUS, word_v);
      if word_v(12) = '1' then got_rx := true; exit; end if;
    end loop;
    assert got_rx report "BB UART RX timeout for 0xA5" severity failure;
    bb_read(REG_DATA_TX_RX, word_v);
    check_uart_byte("RX 0xA5", word_v(15 downto 8), x"A5");
    -- Loopback 0x5A
    bb_write(REG_CTRL_STATUS, x"F000", "10");
    bb_write(REG_DATA_TX_RX,  x"005A", "01");
    got_rx := false;
    for p in 0 to 3999 loop
      bb_read(REG_CTRL_STATUS, word_v);
      if word_v(12) = '1' then got_rx := true; exit; end if;
    end loop;
    assert got_rx report "BB UART RX timeout for 0x5A" severity failure;
    bb_read(REG_DATA_TX_RX, word_v);
    check_uart_byte("RX 0x5A", word_v(15 downto 8), x"5A");
    report "Peripheral procedures BB UART PASS" severity note;
    finish;
    wait;
  end process;
end architecture test;
