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
--              WishBone B4 Bus Interface                                     --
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

-- Reference definitions for the Wishbone bus checks.
package peripheral_osvvm_model_pkg is

  component peripheral_osvvm_model is
    generic (
      -- Memory addressing and storage capacity.
      MEM_DEPTH : positive := 64
    );
    port (
      -- Wishbone clock, reset and bus signals.
      wb_clk_i : in    std_logic;
      wb_rst_i : in    std_logic;

      -- Address selection and bus transfer controls.
      wb_adr_i : in    std_logic_vector(WB_ADDR_WIDTH - 1 downto 0);
      wb_dat_i : in    std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
      wb_sel_i : in    std_logic_vector(WB_SEL_WIDTH - 1 downto 0);
      wb_we_i  : in    std_logic;
      wb_cyc_i : in    std_logic;
      wb_stb_i : in    std_logic;
      wb_cti_i : in    std_logic_vector(2 downto 0);
      wb_bte_i : in    std_logic_vector(1 downto 0);

      -- Readback and response interface.
      wb_dat_o : out   std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
      wb_ack_o : out   std_logic;
      wb_err_o : out   std_logic;
      wb_rty_o : out   std_logic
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

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.peripheral_wb_pkg.all;

-- Reference target for Wishbone transfer checks.

entity peripheral_osvvm_model is
  generic (
    -- Memory addressing and storage capacity.
    MEM_DEPTH : positive := 64
  );
  port (
    -- Wishbone clock, reset and bus signals.
    wb_clk_i : in    std_logic;
    wb_rst_i : in    std_logic;

    -- Address selection and bus transfer controls.
    wb_adr_i : in    std_logic_vector(WB_ADDR_WIDTH - 1 downto 0);
    wb_dat_i : in    std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
    wb_sel_i : in    std_logic_vector(WB_SEL_WIDTH - 1 downto 0);
    wb_we_i  : in    std_logic;
    wb_cyc_i : in    std_logic;
    wb_stb_i : in    std_logic;
    wb_cti_i : in    std_logic_vector(2 downto 0);
    wb_bte_i : in    std_logic_vector(1 downto 0);

    -- Readback and response interface.
    wb_dat_o : out   std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
    wb_ack_o : out   std_logic;
    wb_err_o : out   std_logic;
    wb_rty_o : out   std_logic
  );
end entity peripheral_osvvm_model;

-- Store writes and drive Wishbone read responses.

architecture behavioral of peripheral_osvvm_model is

  -- Word storage for the bus target.

  type mem_t is array (0 to MEM_DEPTH - 1) of std_logic_vector(WB_DATA_WIDTH - 1 downto 0);

  -- Storage indexed by the decoded word address.
  signal memory  : mem_t                                        := (others => (others => '0'));
  signal dat_o_q : std_logic_vector(WB_DATA_WIDTH - 1 downto 0) := (others => '0');
  signal ack_o_q : std_logic                                    := '0';
  signal err_o_q : std_logic                                    := '0';

begin

  wb_dat_o <= dat_o_q;
  wb_ack_o <= ack_o_q;
  wb_err_o <= err_o_q;
  wb_rty_o <= '0';

  -- Service bus requests and maintain the target response state.
  p_bus_transactions : process (wb_clk_i, wb_rst_i)

    -- Address decoding and word selection.
    variable idx      : integer range 0 to MEM_DEPTH - 1;
    variable addr_oob : boolean;
    variable word_v   : std_logic_vector(WB_DATA_WIDTH - 1 downto 0);

  begin

    if wb_rst_i = '1' then
      memory  <= (others => (others => '0'));
      dat_o_q <= (others => '0');
      ack_o_q <= '0';
      err_o_q <= '0';
    elsif rising_edge(wb_clk_i) then
      ack_o_q <= '0';
      err_o_q <= '0';
      if wb_cyc_i = '1' and wb_stb_i = '1' and ack_o_q = '0' and err_o_q = '0' then
        addr_oob := (wb_adr_i(WB_ADDR_WIDTH - 1 downto 8) /= x"000000");
        idx      := to_integer(unsigned(wb_adr_i(7 downto 2)));
        if addr_oob then
          err_o_q <= '1';
          dat_o_q <= (others => '0');
        else
          ack_o_q <= '1';
          if wb_we_i = '1' then
            word_v := memory(idx);

            for byte_lane in 0 to WB_SEL_WIDTH - 1 loop

              if wb_sel_i(byte_lane) = '1' then
                word_v(8 * byte_lane + 7 downto 8 * byte_lane) := wb_dat_i(8 * byte_lane + 7 downto 8 * byte_lane);
              end if;

            end loop;

            memory(idx) <= word_v;
          else
            dat_o_q <= memory(idx);
          end if;
        end if;
      end if;
    end if;

  end process p_bus_transactions;

end architecture behavioral;
