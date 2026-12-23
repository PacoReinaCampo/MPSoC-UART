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
--              Peripheral-BFM for MPSoC                                      --
--              Bus Functional Model for MPSoC                                --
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
  use ieee.numeric_std.all;

-- AXI4 master interface declaration for bus modeling.

entity peripheral_bfm_master_axi4 is
  generic (
    -- Bus widths used for address, data and control fields.
    AXI_ID_WIDTH   : integer := 4;
    AXI_ADDR_WIDTH : integer := 32;
    AXI_DATA_WIDTH : integer := 32;
    AXI_STRB_WIDTH : integer := 4
  );
  port (
    -- Global Signals
    aclk    : in    std_logic;
    aresetn : in    std_logic;

    -- Write Address Channel
    awid     : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    awaddr   : out   std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    awlen    : out   std_logic_vector(7 downto 0);
    awsize   : out   std_logic_vector(2 downto 0);
    awburst  : out   std_logic_vector(1 downto 0);
    awlock   : out   std_logic;
    awcache  : out   std_logic_vector(3 downto 0);
    awprot   : out   std_logic_vector(2 downto 0);
    awqos    : out   std_logic_vector(3 downto 0);
    awregion : out   std_logic_vector(3 downto 0);
    awvalid  : out   std_logic;
    awready  : in    std_logic;

    -- Write Data Channel
    wdata  : out   std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
    wstrb  : out   std_logic_vector(AXI_STRB_WIDTH - 1 downto 0);
    wlast  : out   std_logic;
    wvalid : out   std_logic;
    wready : in    std_logic;

    -- Write Response Channel
    bid    : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    bresp  : in    std_logic_vector(1 downto 0);
    bvalid : in    std_logic;
    bready : out   std_logic;

    -- Read Address Channel
    arid     : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    araddr   : out   std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    arlen    : out   std_logic_vector(7 downto 0);
    arsize   : out   std_logic_vector(2 downto 0);
    arburst  : out   std_logic_vector(1 downto 0);
    arlock   : out   std_logic;
    arcache  : out   std_logic_vector(3 downto 0);
    arprot   : out   std_logic_vector(2 downto 0);
    arqos    : out   std_logic_vector(3 downto 0);
    arregion : out   std_logic_vector(3 downto 0);
    arvalid  : out   std_logic;
    arready  : in    std_logic;

    -- Read Data Channel
    rid    : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    rdata  : in    std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
    rresp  : in    std_logic_vector(1 downto 0);
    rlast  : in    std_logic;
    rvalid : in    std_logic;
    rready : out   std_logic
  );
end entity peripheral_bfm_master_axi4;

-- Interface stub with no bus drivers.

architecture rtl of peripheral_bfm_master_axi4 is

begin

end architecture rtl;
