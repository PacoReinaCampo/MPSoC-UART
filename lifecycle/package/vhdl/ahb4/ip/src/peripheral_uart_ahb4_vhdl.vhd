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
--              AHB4 Bus Interface                                            --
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

-- Expose the AHB4 UART through the packaged IP port map.

entity peripheral_uart_ahb4_vhdl is
  port (
    -- Common and peripheral signals
    hreset_n : in    std_logic;
    hclk     : in    std_logic;
    rx_i     : in    std_logic;
    tx_o     : out   std_logic;
    event_o  : out   std_logic;

    -- AHB4 slave interface
    s_ahb4_haddr     : in    std_logic_vector(31 downto 0);
    s_ahb4_hsel      : in    std_logic;
    s_ahb4_hwdata    : in    std_logic_vector(31 downto 0);
    s_ahb4_hrdata    : out   std_logic_vector(31 downto 0);
    s_ahb4_hwrite    : in    std_logic;
    s_ahb4_hsize     : in    std_logic_vector(2 downto 0);
    s_ahb4_hburst    : in    std_logic_vector(2 downto 0);
    s_ahb4_hprot     : in    std_logic_vector(3 downto 0);
    s_ahb4_htrans    : in    std_logic_vector(1 downto 0);
    s_ahb4_hmastlock : in    std_logic;
    s_ahb4_hready    : in    std_logic;
    s_ahb4_hreadyout : out   std_logic;
    s_ahb4_hresp     : out   std_logic
  );
end entity peripheral_uart_ahb4_vhdl;

-- Map physical pins to the native core interface.

architecture rtl of peripheral_uart_ahb4_vhdl is

begin

  -- Bind the packaged interface to the UART core.
  u_peripheral : entity work.peripheral_uart_ahb4
    port map (
      haddr     => s_ahb4_haddr,
      hreset_n  => hreset_n,
      hclk      => hclk,
      hsel      => s_ahb4_hsel,
      hwdata    => s_ahb4_hwdata,
      hrdata    => s_ahb4_hrdata,
      hwrite    => s_ahb4_hwrite,
      hsize     => s_ahb4_hsize,
      hburst    => s_ahb4_hburst,
      hprot     => s_ahb4_hprot,
      htrans    => s_ahb4_htrans,
      hmastlock => s_ahb4_hmastlock,
      hready    => s_ahb4_hready,
      hreadyout => s_ahb4_hreadyout,
      hresp     => s_ahb4_hresp,
      rx_i      => rx_i,
      tx_o      => tx_o,
      event_o   => event_o
    );

end architecture rtl;
