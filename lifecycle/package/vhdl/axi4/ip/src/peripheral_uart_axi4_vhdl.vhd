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
--              AMBA4 AXI4 Bus Interface                                      --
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

-- Expose the AXI4 UART through the packaged IP port map.

entity peripheral_uart_axi4_vhdl is
  port (
    -- Global Signals
    s_axi_aclk    : in    std_logic;
    s_axi_aresetn : in    std_logic;

    -- Write Address Channel
    s_axi_awid     : in    std_logic_vector(3 downto 0);
    s_axi_awaddr   : in    std_logic_vector(11 downto 0);
    s_axi_awlen    : in    std_logic_vector(7 downto 0);
    s_axi_awsize   : in    std_logic_vector(2 downto 0);
    s_axi_awburst  : in    std_logic_vector(1 downto 0);
    s_axi_awlock   : in    std_logic;
    s_axi_awcache  : in    std_logic_vector(3 downto 0);
    s_axi_awprot   : in    std_logic_vector(2 downto 0);
    s_axi_awqos    : in    std_logic_vector(3 downto 0);
    s_axi_awregion : in    std_logic_vector(3 downto 0);
    s_axi_awvalid  : in    std_logic;
    s_axi_awready  : out   std_logic;

    -- Write Data Channel
    s_axi_wdata  : in    std_logic_vector(31 downto 0);
    s_axi_wstrb  : in    std_logic_vector(3 downto 0);
    s_axi_wlast  : in    std_logic;
    s_axi_wvalid : in    std_logic;
    s_axi_wready : out   std_logic;

    -- Write Response Channel
    s_axi_bid    : out   std_logic_vector(3 downto 0);
    s_axi_bresp  : out   std_logic_vector(1 downto 0);
    s_axi_bvalid : out   std_logic;
    s_axi_bready : in    std_logic;

    -- Read Address Channel
    s_axi_arid     : in    std_logic_vector(3 downto 0);
    s_axi_araddr   : in    std_logic_vector(11 downto 0);
    s_axi_arlen    : in    std_logic_vector(7 downto 0);
    s_axi_arsize   : in    std_logic_vector(2 downto 0);
    s_axi_arburst  : in    std_logic_vector(1 downto 0);
    s_axi_arlock   : in    std_logic;
    s_axi_arcache  : in    std_logic_vector(3 downto 0);
    s_axi_arprot   : in    std_logic_vector(2 downto 0);
    s_axi_arqos    : in    std_logic_vector(3 downto 0);
    s_axi_arregion : in    std_logic_vector(3 downto 0);
    s_axi_arvalid  : in    std_logic;
    s_axi_arready  : out   std_logic;

    -- Read Data Channel
    s_axi_rid    : out   std_logic_vector(3 downto 0);
    s_axi_rdata  : out   std_logic_vector(31 downto 0);
    s_axi_rresp  : out   std_logic_vector(1 downto 0);
    s_axi_rlast  : out   std_logic;
    s_axi_rvalid : out   std_logic;
    s_axi_rready : in    std_logic;

    -- UART Signals
    rx_i    : in    std_logic; -- Receiver input
    tx_o    : out   std_logic; -- Transmitter output
    event_o : out   std_logic  -- Interrupt/event output
  );
end entity peripheral_uart_axi4_vhdl;

-- Map physical pins to the native core interface.

architecture rtl of peripheral_uart_axi4_vhdl is

begin

  -- Each UART register occupies the low byte of a 32-bit AXI word.
  u_peripheral_uart_axi4 : entity work.peripheral_uart_axi4
    generic map (
      AXI_ADDR_WIDTH => 12
    )
    port map (
      aclk     => s_axi_aclk,
      aresetn  => s_axi_aresetn,
      awid     => s_axi_awid,
      awaddr   => s_axi_awaddr,
      awlen    => s_axi_awlen,
      awsize   => s_axi_awsize,
      awburst  => s_axi_awburst,
      awlock   => s_axi_awlock,
      awcache  => s_axi_awcache,
      awprot   => s_axi_awprot,
      awqos    => s_axi_awqos,
      awregion => s_axi_awregion,
      awvalid  => s_axi_awvalid,
      awready  => s_axi_awready,
      wdata    => s_axi_wdata,
      wstrb    => s_axi_wstrb,
      wlast    => s_axi_wlast,
      wvalid   => s_axi_wvalid,
      wready   => s_axi_wready,
      bid      => s_axi_bid,
      bresp    => s_axi_bresp,
      bvalid   => s_axi_bvalid,
      bready   => s_axi_bready,
      arid     => s_axi_arid,
      araddr   => s_axi_araddr,
      arlen    => s_axi_arlen,
      arsize   => s_axi_arsize,
      arburst  => s_axi_arburst,
      arlock   => s_axi_arlock,
      arcache  => s_axi_arcache,
      arprot   => s_axi_arprot,
      arqos    => s_axi_arqos,
      arregion => s_axi_arregion,
      arvalid  => s_axi_arvalid,
      arready  => s_axi_arready,
      rid      => s_axi_rid,
      rdata    => s_axi_rdata,
      rresp    => s_axi_rresp,
      rlast    => s_axi_rlast,
      rvalid   => s_axi_rvalid,
      rready   => s_axi_rready,
      rx_i     => rx_i,
      tx_o     => tx_o,
      event_o  => event_o
    );

end architecture rtl;
