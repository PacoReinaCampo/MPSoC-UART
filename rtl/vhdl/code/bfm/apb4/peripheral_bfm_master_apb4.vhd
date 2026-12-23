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
--              AMBA4 APB4 Bus Interface                                      --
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

-- APB4 master interface declaration for bus modeling.

entity peripheral_bfm_master_apb4 is
  generic (
    -- Bus widths used for address, data and control fields.
    APB_ADDR_WIDTH : integer := 12;
    APB_DATA_WIDTH : integer := 32
  );
  port (
    -- Global Signals
    pclk     : in    std_logic;
    preset_n : in    std_logic;

    -- APB4 Master Interface
    paddr   : out   std_logic_vector(APB_ADDR_WIDTH - 1 downto 0);
    pwdata  : out   std_logic_vector(APB_DATA_WIDTH - 1 downto 0);
    pwrite  : out   std_logic;
    psel    : out   std_logic;
    penable : out   std_logic;
    prdata  : in    std_logic_vector(APB_DATA_WIDTH - 1 downto 0);
    pready  : in    std_logic;
    pslverr : in    std_logic
  );
end entity peripheral_bfm_master_apb4;

-- Interface stub with no bus drivers.

architecture rtl of peripheral_bfm_master_apb4 is

begin

end architecture rtl;
