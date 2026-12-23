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
--              MPSoC-NoC Verification Template                               --
--              Osvvm BFM Model Package & Reference                           --
--              AMBA4 APB4 Bus Interface                                      --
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
  use work.peripheral_apb4_pkg.all;

-- Reference definitions for the APB4 bus checks.
package peripheral_osvvm_model_pkg is

  component peripheral_osvvm_model is
    generic (
      -- Memory addressing and storage capacity.
      MEM_DEPTH : positive := 64
    );
    port (
      -- APB4 clock, reset and bus signals.
      pclk     : in    std_logic;
      preset_n : in    std_logic;

      -- Address selection and bus transfer controls.
      paddr   : in    std_logic_vector(PADDR_SIZE - 1 downto 0);
      pprot   : in    std_logic_vector(2 downto 0);
      psel    : in    std_logic;
      penable : in    std_logic;
      pwrite  : in    std_logic;
      pwdata  : in    std_logic_vector(PDATA_SIZE - 1 downto 0);
      pstrb   : in    std_logic_vector(PSTRB_SIZE - 1 downto 0);

      -- Readback and response interface.
      pready  : out   std_logic;
      prdata  : out   std_logic_vector(PDATA_SIZE - 1 downto 0);
      pslverr : out   std_logic
    );
  end component peripheral_osvvm_model;

  -- Indices of required coverage bins.
  constant COV_BIN_FULL_WRITE : natural := 0;
  constant COV_BIN_PART_WRITE : natural := 1;
  constant COV_BIN_READBACK   : natural := 2;
  constant COV_BIN_CORNER     : natural := 3;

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

-- Implement the shared APB4 verification routines.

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

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.peripheral_apb4_pkg.all;

-- Reference target for APB4 transfer checks.

entity peripheral_osvvm_model is
  generic (
    -- Memory addressing and storage capacity.
    MEM_DEPTH : positive := 64
  );
  port (
    -- APB4 clock, reset and bus signals.
    pclk     : in    std_logic;
    preset_n : in    std_logic;

    -- Address selection and bus transfer controls.
    paddr   : in    std_logic_vector(PADDR_SIZE - 1 downto 0);
    pprot   : in    std_logic_vector(2 downto 0);
    psel    : in    std_logic;
    penable : in    std_logic;
    pwrite  : in    std_logic;
    pwdata  : in    std_logic_vector(PDATA_SIZE - 1 downto 0);
    pstrb   : in    std_logic_vector(PSTRB_SIZE - 1 downto 0);

    -- Readback and response interface.
    pready  : out   std_logic;
    prdata  : out   std_logic_vector(PDATA_SIZE - 1 downto 0);
    pslverr : out   std_logic
  );
end entity peripheral_osvvm_model;

-- Store writes and drive APB4 read responses.

architecture behavioral of peripheral_osvvm_model is

  -- Word storage for the bus target.

  type mem_t is array (0 to MEM_DEPTH - 1) of std_logic_vector(PDATA_SIZE - 1 downto 0);

  -- Storage indexed by the decoded word address.
  signal memory    : mem_t                                     := (others => (others => '0'));
  signal pready_q  : std_logic                                 := '0';
  signal prdata_q  : std_logic_vector(PDATA_SIZE - 1 downto 0) := (others => '0');
  signal pslverr_q : std_logic                                 := PSLVERR_OKAY;

begin

  pready  <= pready_q;
  prdata  <= prdata_q;
  pslverr <= pslverr_q;

  -- Service bus requests and maintain the target response state.
  p_bus_transactions : process (pclk, preset_n)

    -- Address decoding and word selection.
    variable idx      : integer range 0 to MEM_DEPTH - 1;
    variable addr_oob : boolean;
    variable word_v   : std_logic_vector(PDATA_SIZE - 1 downto 0);

  begin

    if preset_n = '0' then
      memory    <= (others => (others => '0'));
      pready_q  <= '0';
      prdata_q  <= (others => '0');
      pslverr_q <= PSLVERR_OKAY;
    elsif rising_edge(pclk) then
      addr_oob := (paddr(PADDR_SIZE - 1 downto 8) /= x"000000");
      idx      := to_integer(unsigned(paddr(7 downto 2)));
      if psel = '1' and penable = '0' then
        -- APB4 SETUP phase
        pready_q <= '1';
        if addr_oob then
          pslverr_q <= PSLVERR_ERROR;
          if pwrite = '0' then
            prdata_q <= (others => '0');
          end if;
        else
          pslverr_q <= PSLVERR_OKAY;
          if pwrite = '0' then
            prdata_q <= memory(idx);
          end if;
        end if;
      elsif psel = '1' and penable = '1' and pready_q = '1' then
        -- APB4 ACCESS phase
        if pwrite = '1' and not addr_oob then
          word_v := memory(idx);

          for byte_lane in 0 to PSTRB_SIZE - 1 loop

            if pstrb(byte_lane) = '1' then
              word_v(8 * byte_lane + 7 downto 8 * byte_lane) := pwdata(8 * byte_lane + 7 downto 8 * byte_lane);
            end if;

          end loop;

          memory(idx) <= word_v;
        end if;
        pready_q  <= '0';
        pslverr_q <= PSLVERR_OKAY;
      else
        pready_q  <= '0';
        pslverr_q <= PSLVERR_OKAY;
      end if;
    end if;

  end process p_bus_transactions;

end architecture behavioral;
