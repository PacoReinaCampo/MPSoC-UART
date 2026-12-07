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
--              AMBA4 AHB-Lite Bus Interface                                  --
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
use work.peripheral_ahb4_pkg.all;
use work.peripheral_types_design_pkg.all;
use work.peripheral_types_model_pkg.all;

entity peripheral_types_testbench is
end entity peripheral_types_testbench;

architecture test of peripheral_types_testbench is
  signal hclk      : std_logic := '0';
  signal hresetn   : std_logic := '0';
  signal hsel      : std_logic := '0';
  signal haddr     : std_logic_vector(31 downto 0) := (others => '0');
  signal hwdata    : std_logic_vector(31 downto 0) := (others => '0');
  signal hwrite    : std_logic := '0';
  signal hsize     : std_logic_vector(2 downto 0)  := HSIZE_WORD;
  signal hburst    : std_logic_vector(2 downto 0)  := HBURST_SINGLE;
  signal hprot     : std_logic_vector(3 downto 0)  := HPROT_DATA;
  signal htrans    : std_logic_vector(1 downto 0)  := HTRANS_IDLE;
  signal hmastlock : std_logic := '0';
  signal hready    : std_logic := '1';
  signal hrdata    : std_logic_vector(31 downto 0);
  signal hreadyout : std_logic;
  signal hresp     : std_logic;
begin
  hclk   <= not hclk after 5 ns;
  hready <= hreadyout;

  dut : entity work.peripheral_types_design
    port map (
      hclk => hclk, hresetn => hresetn, hsel => hsel, haddr => haddr,
      hwdata => hwdata, hwrite => hwrite, hsize => hsize, hburst => hburst,
      hprot => hprot, htrans => htrans, hmastlock => hmastlock, hready => hready,
      hrdata => hrdata, hreadyout => hreadyout, hresp => hresp
    );

  stimulus : process
    constant REG_RBR_THR_DLL : std_logic_vector(31 downto 0) := x"00000000";
    constant REG_IER_DLM     : std_logic_vector(31 downto 0) := x"00000004";
    constant REG_IIR_FCR     : std_logic_vector(31 downto 0) := x"00000008";
    constant REG_LCR         : std_logic_vector(31 downto 0) := x"0000000C";
    constant REG_LSR         : std_logic_vector(31 downto 0) := x"00000014";
    constant REG_SCR         : std_logic_vector(31 downto 0) := x"0000001C";
    constant BAUD_DIV_LO     : std_logic_vector(7 downto 0)  := x"02";
    variable rval   : std_logic_vector(7 downto 0);
    variable got_rx : boolean;
    procedure reset_bus is
    begin
      hresetn <= '0';
      hsel    <= '0';
      htrans  <= HTRANS_IDLE;
      hwrite  <= '0';
      haddr   <= (others => '0');
      hwdata  <= (others => '0');
      hsize   <= HSIZE_WORD;
      for i in 0 to 3 loop
        wait until falling_edge(hclk);
      end loop;
      hresetn <= '1';
      wait until falling_edge(hclk);
    end procedure;

    procedure bus_write(
      constant addr : in std_logic_vector(31 downto 0);
      constant data : in std_logic_vector(7 downto 0)
    ) is
    begin
      wait until falling_edge(hclk);
      hsel   <= '1';
      htrans <= HTRANS_NONSEQ;
      hwrite <= '1';
      haddr  <= addr;
      hsize  <= HSIZE_WORD;
      wait until rising_edge(hclk);
      wait until falling_edge(hclk);
      hsel   <= '0';
      htrans <= HTRANS_IDLE;
      hwrite <= '0';
      hwdata <= x"000000" & data;
      wait until rising_edge(hclk);
      while hreadyout /= '1' loop
        wait until rising_edge(hclk);
      end loop;
      assert hresp = HRESP_OKAY report "AHB4 UART write error" severity failure;
      wait until falling_edge(hclk);
    end procedure;

    procedure bus_read(
      constant addr : in  std_logic_vector(31 downto 0);
      variable rval : out std_logic_vector(7 downto 0)
    ) is
    begin
      wait until falling_edge(hclk);
      hsel   <= '1';
      htrans <= HTRANS_NONSEQ;
      hwrite <= '0';
      haddr  <= addr;
      hsize  <= HSIZE_WORD;
      wait until rising_edge(hclk);
      wait until falling_edge(hclk);
      hsel   <= '0';
      htrans <= HTRANS_IDLE;
      wait until rising_edge(hclk);
      while hreadyout /= '1' loop
        wait until rising_edge(hclk);
      end loop;
      assert hresp = HRESP_OKAY report "AHB4 UART read error" severity failure;
      rval := hrdata(7 downto 0);
      wait until falling_edge(hclk);
    end procedure;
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
    for p in 0 to 3999 loop
      bus_read(REG_LSR, rval);
      if rval(0) = '1' then got_rx := true; exit; end if;
    end loop;
    assert got_rx report "AHB4 UART RX timeout for 0xA5" severity failure;
    bus_read(REG_RBR_THR_DLL, rval);
    check_uart_byte("RX 0xA5", rval, x"A5");
    -- Loopback 0x5A
    bus_write(REG_RBR_THR_DLL, x"5A");
    got_rx := false;
    for p in 0 to 3999 loop
      bus_read(REG_LSR, rval);
      if rval(0) = '1' then got_rx := true; exit; end if;
    end loop;
    assert got_rx report "AHB4 UART RX timeout for 0x5A" severity failure;
    bus_read(REG_RBR_THR_DLL, rval);
    check_uart_byte("RX 0x5A", rval, x"5A");
    report "Peripheral procedures AHB4 UART PASS" severity note;
    finish;
    wait;
  end process;
end architecture test;
