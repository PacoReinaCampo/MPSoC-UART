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
--              Procedures PERIPHERAL UART Model Package                      --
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

  -- Compare uart word values and identify the failing test.

  procedure check_uart_word (
    -- Diagnostic context and values to compare.
    constant LABEL_S : in string;
    constant DUT_VAL : in std_logic_vector(15 downto 0);
    constant EXP_VAL : in std_logic_vector(15 downto 0)
  );

  -- Compare uart byte values and identify the failing test.

  procedure check_uart_byte (
    -- Diagnostic context and values to compare.
    constant LABEL_S : in string;
    constant DUT_VAL : in std_logic_vector(7 downto 0);
    constant EXP_VAL : in std_logic_vector(7 downto 0)
  );

end package peripheral_types_model_pkg;

-- Implement the shared BackBone verification routines.

package body peripheral_types_model_pkg is

  -- Compare uart word values and identify the failing test.

  procedure check_uart_word (
    -- Diagnostic context and values to compare.
    constant LABEL_S : in string;
    constant DUT_VAL : in std_logic_vector(15 downto 0);
    constant EXP_VAL : in std_logic_vector(15 downto 0)
  ) is
  begin

    -- Compare the observed UART data with the expected value.
    a_check_uart_word_dut_val : assert DUT_VAL = EXP_VAL
      report "BB UART word mismatch in " & LABEL_S &
             " dut=" & to_hstring(DUT_VAL) & " exp=" & to_hstring(EXP_VAL)
      severity failure;

  end procedure check_uart_word;

  -- Compare uart byte values and identify the failing test.

  procedure check_uart_byte (
    -- Diagnostic context and values to compare.
    constant LABEL_S : in string;
    constant DUT_VAL : in std_logic_vector(7 downto 0);
    constant EXP_VAL : in std_logic_vector(7 downto 0)
  ) is
  begin

    -- Compare the observed UART data with the expected value.
    a_check_uart_byte_dut_val : assert DUT_VAL = EXP_VAL
      report "BB UART byte mismatch in " & LABEL_S &
             " dut=" & to_hstring(DUT_VAL) & " exp=" & to_hstring(EXP_VAL)
      severity failure;

  end procedure check_uart_byte;

end package body peripheral_types_model_pkg;
