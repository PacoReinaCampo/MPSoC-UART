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
--              Types PERIPHERAL UART Model Package                           --
--              UART Reference & Verification Helpers                         --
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
  use work.peripheral_bb_pkg.all;

-- Reference definitions for the BackBone UART checks.
package peripheral_types_model_pkg is

  -- One test case including expected response data.

  type uart_tx_t is record
    -- Operation, payload and expected response fields.
    is_write : boolean;
    addr     : std_logic_vector(13 downto 0);
    we       : std_logic_vector(1 downto 0);
    wdata    : std_logic_vector(15 downto 0);
    exp_data : std_logic_vector(15 downto 0);
  end record;

  -- Ordered list of transaction records.

  type uart_cases_t is array (natural range <>) of uart_tx_t;

  -- Case 0 - BAUD = 0x0002
  -- Case 1 - readback BAUD
  -- Case 2 - BAUD_LO = 0x5A
  -- Case 3 - readback BAUD
  -- Case 4 - restore BAUD = 0x0002
  -- Case 5 - CTRL = EN
  constant UART_TEST_VECTOR : uart_cases_t(0 to 5) := ((true,  "00000001000001", "11", x"0002", x"0000"), (false, "00000001000001", "00", x"0000", x"0002"), (true,  "00000001000001", "01", x"005A", x"0000"), (false, "00000001000001", "00", x"0000", x"005A"), (true,  "00000001000001", "11", x"0002", x"0000"), (true,  "00000001000000", "01", x"0001", x"0000"));

end package peripheral_types_model_pkg;
