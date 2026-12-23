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
--              Osvvm PERIPHERAL UART Model Package                           --
--              UART Reference & Verification Helpers                         --
--              WishBone Bus Interface                                        --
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

library osvvm;
  use osvvm.CoveragePkg.all;
  use work.peripheral_wb_pkg.all;

-- Reference definitions for the Wishbone UART checks.
package peripheral_osvvm_model_pkg is

  -- Indices of required coverage bins.
  constant COV_BIN_CONFIG      : natural := 0;
  constant COV_BIN_REG_RW      : natural := 1;
  constant COV_BIN_TX_LOOPBACK : natural := 2;
  constant COV_BIN_RX_VERIFY   : natural := 3;

  -- Coverage records indexed by scenario.

  subtype bus_cov_bins_t is CovBinType(0 to 3);

  -- Initialize a counting bin for each required scenario.

  function init_bus_cov return bus_cov_bins_t;
  -- Count a completed scenario.

  procedure mark_bus_bin (
    -- Per-scenario coverage counts.
    variable bins : inout bus_cov_bins_t;
    -- Index of the bin to increment.
    constant IDX : in natural
  );
  -- Check that every required scenario reached its minimum count.

  function all_bus_bins_covered (
    -- Counts and thresholds for each scenario.
    bins : bus_cov_bins_t
  ) return boolean;

end package peripheral_osvvm_model_pkg;

-- Implement the shared Wishbone verification routines.

package body peripheral_osvvm_model_pkg is

  -- Initialize a counting bin for each required scenario.

  function init_bus_cov return bus_cov_bins_t is

    -- Per-scenario coverage counts.
    variable res : bus_cov_bins_t;

  begin

    for i in res'range loop

      res(i) := (
                  BinVal  => (1 => (i, i)),
                  Action  => COV_COUNT,
                  Count   => 0,
                  AtLeast => 1,
                  Weight  => 1
                );

    end loop;

    return res;

  end function init_bus_cov;

  -- Count a completed scenario.

  procedure mark_bus_bin (
    -- Per-scenario coverage counts.
    variable bins : inout bus_cov_bins_t;
    -- Index of the bin to increment.
    constant IDX : in natural
  ) is
  begin

    bins(IDX).Count := bins(IDX).Count + 1;

  end procedure mark_bus_bin;

  -- Check that every required scenario reached its minimum count.

  function all_bus_bins_covered (
    -- Counts and thresholds for each scenario.
    bins : bus_cov_bins_t
  ) return boolean is
  begin

    for i in bins'range loop

      if bins(i).Count < bins(i).AtLeast then
        return false;
      end if;

    end loop;

    return true;

  end function all_bus_bins_covered;

end package body peripheral_osvvm_model_pkg;
