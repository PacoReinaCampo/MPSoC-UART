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
--              TileLink Bus Interface                                        --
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

-- TileLink master interface declaration for bus modeling.

entity peripheral_bfm_master_tl is
  generic (
    -- Bus widths used for address, data and control fields.
    TL_AW    : integer := 32;
    TL_DW    : integer := 32;
    TL_SRCW  : integer := 8;
    TL_SINKW : integer := 1;
    TL_DBW   : integer := 4;
    TL_SZW   : integer := 2
  );
  port (
    -- Global Signals
    clk   : in    std_logic;
    rst_n : in    std_logic;

    -- Channel A Signals (Mandatory)
    a_opcode  : out   std_logic_vector(2 downto 0);
    a_param   : out   std_logic_vector(2 downto 0);
    a_size    : out   std_logic_vector(TL_SZW - 1 downto 0);
    a_source  : out   std_logic_vector(TL_SRCW - 1 downto 0);
    a_address : out   std_logic_vector(TL_AW - 1 downto 0);
    a_mask    : out   std_logic_vector(TL_DBW - 1 downto 0);
    a_data    : out   std_logic_vector(TL_DW - 1 downto 0);
    a_corrupt : out   std_logic;
    a_valid   : out   std_logic;
    a_ready   : in    std_logic;

    -- Channel B Signals (TL-C only)
    b_opcode  : in    std_logic_vector(2 downto 0);
    b_param   : in    std_logic_vector(1 downto 0);
    b_size    : in    std_logic_vector(TL_SZW - 1 downto 0);
    b_source  : in    std_logic_vector(TL_SRCW - 1 downto 0);
    b_address : in    std_logic_vector(TL_AW - 1 downto 0);
    b_mask    : in    std_logic_vector(TL_DBW - 1 downto 0);
    b_data    : in    std_logic_vector(TL_DW - 1 downto 0);
    b_corrupt : in    std_logic;
    b_valid   : in    std_logic;
    b_ready   : out   std_logic;

    -- Channel C Signals (TL-C only)
    c_opcode  : out   std_logic_vector(2 downto 0);
    c_param   : out   std_logic_vector(2 downto 0);
    c_size    : out   std_logic_vector(TL_SZW - 1 downto 0);
    c_source  : out   std_logic_vector(TL_SRCW - 1 downto 0);
    c_address : out   std_logic_vector(TL_AW - 1 downto 0);
    c_data    : out   std_logic_vector(TL_DW - 1 downto 0);
    c_corrupt : out   std_logic;
    c_valid   : out   std_logic;
    c_ready   : in    std_logic;

    -- Channel D Signals (Mandatory)
    d_opcode  : in    std_logic_vector(2 downto 0);
    d_param   : in    std_logic_vector(1 downto 0);
    d_size    : in    std_logic_vector(TL_SZW - 1 downto 0);
    d_source  : in    std_logic_vector(TL_SRCW - 1 downto 0);
    d_sink    : in    std_logic_vector(TL_SINKW - 1 downto 0);
    d_denied  : in    std_logic;
    d_data    : in    std_logic_vector(TL_DW - 1 downto 0);
    d_corrupt : in    std_logic;
    d_valid   : in    std_logic;
    d_ready   : out   std_logic;

    -- Channel E Signals (TL-C only)
    e_sink  : out   std_logic_vector(TL_SINKW - 1 downto 0);
    e_valid : out   std_logic;
    e_ready : in    std_logic
  );
end entity peripheral_bfm_master_tl;

-- Interface stub with no bus drivers.

architecture rtl of peripheral_bfm_master_tl is

begin

end architecture rtl;
