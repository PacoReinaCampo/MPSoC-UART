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
--              Procedures BFM Model Package & Reference                      --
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
  use work.peripheral_apb4_pkg.all;

-- Reference definitions for the APB4 bus checks.
package peripheral_types_model_pkg is

  component peripheral_types_model is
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
  end component peripheral_types_model;

  -- Compare apb4 word values and identify the failing test.

  procedure check_apb4_word (
    -- Diagnostic context and values to compare.
    constant LABEL_S : in string;
    constant DUT_VAL : in std_logic_vector(PDATA_SIZE - 1 downto 0);
    constant REF_VAL : in std_logic_vector(PDATA_SIZE - 1 downto 0);
    constant EXP_VAL : in std_logic_vector(PDATA_SIZE - 1 downto 0);
    constant DUT_ERR : in std_logic;
    constant REF_ERR : in std_logic;
    constant EXP_ERR : in std_logic
  );

end package peripheral_types_model_pkg;

-- Implement the shared APB4 verification routines.

package body peripheral_types_model_pkg is

  -- Compare apb4 word values and identify the failing test.

  procedure check_apb4_word (
    -- Diagnostic context and values to compare.
    constant LABEL_S : in string;
    constant DUT_VAL : in std_logic_vector(PDATA_SIZE - 1 downto 0);
    constant REF_VAL : in std_logic_vector(PDATA_SIZE - 1 downto 0);
    constant EXP_VAL : in std_logic_vector(PDATA_SIZE - 1 downto 0);
    constant DUT_ERR : in std_logic;
    constant REF_ERR : in std_logic;
    constant EXP_ERR : in std_logic
  ) is
  begin

    -- Check the APB4 response against the expected transaction result.
    a_check_apb4_word_dut_err : assert DUT_ERR = EXP_ERR and REF_ERR = EXP_ERR
      report "APB4 pslverr mismatch in " & LABEL_S severity failure;

    if EXP_ERR = PSLVERR_OKAY then
      -- Check the APB4 response against the expected transaction result.
      a_check_apb4_word_dut_val : assert DUT_VAL = EXP_VAL and REF_VAL = EXP_VAL
        report "APB4 prdata mismatch in " & LABEL_S &
               " dut=" & to_hstring(DUT_VAL) & " exp=" & to_hstring(EXP_VAL)
        severity failure;
    end if;

  end procedure check_apb4_word;

end package body peripheral_types_model_pkg;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.peripheral_apb4_pkg.all;

-- Reference target for APB4 transfer checks.

entity peripheral_types_model is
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
end entity peripheral_types_model;

-- Store writes and drive APB4 read responses.

architecture behavioral of peripheral_types_model is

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
