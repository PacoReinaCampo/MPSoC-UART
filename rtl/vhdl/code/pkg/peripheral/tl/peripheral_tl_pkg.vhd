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
--              Package                                                       --
--              Bus Functional Model                                          --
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

-- TileLink interface constants for the controller and testbench.
package peripheral_tl_pkg is

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------

  -- Bus widths used for address, data and control fields.
  constant TL_AW    : integer := 32;
  constant TL_DW    : integer := 32;
  constant TL_SRCW  : integer := 8;
  constant TL_SINKW : integer := 1;
  constant TL_DBW   : integer := TL_DW / 8;
  constant TL_SZW   : integer := 2;

  -- Bus widths used for address, data and control fields.
  constant TL_ADDR_WIDTH   : integer := 32;
  constant TL_DATA_WIDTH   : integer := 32;
  constant TL_MASK_WIDTH   : integer := TL_DATA_WIDTH / 8;
  constant TL_SIZE_WIDTH   : integer := 2;
  constant TL_SOURCE_WIDTH : integer := 4;

  -- Channel A Opcodes (TL-UL)
  constant OPCODE_TL_A_PUT_FULL_DATA    : std_logic_vector(2 downto 0) := "000";
  constant OPCODE_TL_A_PUT_PARTIAL_DATA : std_logic_vector(2 downto 0) := "001";
  constant OPCODE_TL_A_ARITHMETIC_DATA  : std_logic_vector(2 downto 0) := "010";
  constant OPCODE_TL_A_LOGICAL_DATA     : std_logic_vector(2 downto 0) := "011";
  constant OPCODE_TL_A_GET              : std_logic_vector(2 downto 0) := "100";
  constant OPCODE_TL_A_INTENT           : std_logic_vector(2 downto 0) := "101";
  constant OPCODE_TL_A_ACQUIRE_BLOCK    : std_logic_vector(2 downto 0) := "110";
  constant OPCODE_TL_A_ACQUIRE_PERM     : std_logic_vector(2 downto 0) := "111";

  -- Channel D Opcodes (TL-UL)
  constant OPCODE_TL_D_ACCESS_ACK      : std_logic_vector(2 downto 0) := "000";
  constant OPCODE_TL_D_ACCESS_ACK_DATA : std_logic_vector(2 downto 0) := "001";
  constant OPCODE_TL_D_HINT_ACK        : std_logic_vector(2 downto 0) := "010";
  constant OPCODE_TL_D_GRANT           : std_logic_vector(2 downto 0) := "100";
  constant OPCODE_TL_D_GRANT_DATA      : std_logic_vector(2 downto 0) := "101";
  constant OPCODE_TL_D_RELEASE_ACK     : std_logic_vector(2 downto 0) := "110";

end package peripheral_tl_pkg;
