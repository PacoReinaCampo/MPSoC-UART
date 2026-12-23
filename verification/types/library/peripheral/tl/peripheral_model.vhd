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
--              TileLink TL-UL Bus Interface                                  --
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
  use work.peripheral_tl_pkg.all;

-- Reference definitions for the TileLink UART checks.
package peripheral_types_model_pkg is

  -- One test case including expected response data.

  type uart_tx_t is record
    -- Operation, payload and expected response fields.
    is_write : boolean;
    addr     : std_logic_vector(31 downto 0);
    wdata    : std_logic_vector(7 downto 0);
    exp_data : std_logic_vector(7 downto 0);
  end record;

  -- Ordered list of transaction records.

  type uart_cases_t is array (natural range <>) of uart_tx_t;

  -- Case 0 - LCR = 0x83 (DLAB=1, 8N1)
  -- Case 1 - readback LCR
  -- Case 2 - DLL = 0x02
  -- Case 3 - readback DLL
  -- Case 4 - DLM = 0x00
  -- Case 5 - readback DLM
  -- Case 6 - LCR = 0x03 (DLAB=0, 8N1)
  -- Case 7 - readback LCR
  -- Case 8 - SCR = 0x5A
  -- Case 9 - readback SCR
  -- Case 10 - FCR = 0x07 (FIFO enable/reset)
  constant UART_TEST_VECTOR : uart_cases_t(0 to 10) := ((true,  x"0000000C", x"83", x"00"), (false, x"0000000C", x"00", x"83"), (true,  x"00000000", x"02", x"00"), (false, x"00000000", x"00", x"02"), (true,  x"00000004", x"00", x"00"), (false, x"00000004", x"00", x"00"), (true,  x"0000000C", x"03", x"00"), (false, x"0000000C", x"00", x"03"), (true,  x"0000001C", x"5A", x"00"), (false, x"0000001C", x"00", x"5A"), (true,  x"00000008", x"07", x"00"));

end package peripheral_types_model_pkg;
