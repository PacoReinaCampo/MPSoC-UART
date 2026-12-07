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
--              Osvvm PERIPHERAL UART Design Wrapper                          --
--              UART Top-Level Loopback Wrapper                               --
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
use work.peripheral_ahb4_pkg.all;

package peripheral_osvvm_design_pkg is

  component peripheral_osvvm_design is
    generic (
      MEM_DEPTH : positive := 64
    );
    port (
      hclk      : in  std_logic;
      hresetn   : in  std_logic;
      hsel      : in  std_logic;
      haddr     : in  std_logic_vector(31 downto 0);
      hwdata    : in  std_logic_vector(31 downto 0);
      hwrite    : in  std_logic;
      hsize     : in  std_logic_vector(2 downto 0);
      hburst    : in  std_logic_vector(2 downto 0);
      hprot     : in  std_logic_vector(3 downto 0);
      htrans    : in  std_logic_vector(1 downto 0);
      hmastlock : in  std_logic;
      hready    : in  std_logic;
      hrdata    : out std_logic_vector(31 downto 0);
      hreadyout : out std_logic;
      hresp     : out std_logic
    );
  end component peripheral_osvvm_design;

end package peripheral_osvvm_design_pkg;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.peripheral_ahb4_pkg.all;

entity peripheral_osvvm_design is
    generic (
      MEM_DEPTH : positive := 64
    );
    port (
      hclk      : in  std_logic;
      hresetn   : in  std_logic;
      hsel      : in  std_logic;
      haddr     : in  std_logic_vector(31 downto 0);
      hwdata    : in  std_logic_vector(31 downto 0);
      hwrite    : in  std_logic;
      hsize     : in  std_logic_vector(2 downto 0);
      hburst    : in  std_logic_vector(2 downto 0);
      hprot     : in  std_logic_vector(3 downto 0);
      htrans    : in  std_logic_vector(1 downto 0);
      hmastlock : in  std_logic;
      hready    : in  std_logic;
      hrdata    : out std_logic_vector(31 downto 0);
      hreadyout : out std_logic;
      hresp     : out std_logic
    );
end entity peripheral_osvvm_design;

architecture rtl of peripheral_osvvm_design is
  signal uart_loopback : std_logic;
  signal uart_event_o  : std_logic;
begin
  dut_uart : entity work.peripheral_uart_ahb4
    generic map (
      HADDR_SIZE => 32,
      HDATA_SIZE => 32
    )
    port map (
      HRESETn   => hresetn,
      HCLK      => hclk,
      HSEL      => hsel,
      HADDR     => haddr,
      HWDATA    => hwdata,
      HRDATA    => hrdata,
      HWRITE    => hwrite,
      HSIZE     => hsize,
      HBURST    => hburst,
      HPROT     => hprot,
      HTRANS    => htrans,
      HMASTLOCK => hmastlock,
      HREADYOUT => hreadyout,
      HREADY    => hready,
      HRESP     => hresp,
      rx_i      => uart_loopback,
      tx_o      => uart_loopback,
      event_o   => uart_event_o
    );
end architecture rtl;
