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
--              Types BFM Design Template                                     --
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

-- Component interface for the TileLink test target.
package peripheral_types_design_pkg is

  component peripheral_types_design is
    generic (
      -- Memory addressing and storage capacity.
      MEM_DEPTH : positive := 64
    );
    port (
      -- TileLink clock, reset and bus signals.
      clk   : in    std_logic;
      rst_n : in    std_logic;

      -- Channel A (Master -> Slave)
      a_valid   : in    std_logic;
      a_ready   : out   std_logic;
      a_opcode  : in    std_logic_vector(2 downto 0);
      a_param   : in    std_logic_vector(2 downto 0);
      a_size    : in    std_logic_vector(TL_SIZE_WIDTH - 1 downto 0);
      a_source  : in    std_logic_vector(TL_SOURCE_WIDTH - 1 downto 0);
      a_address : in    std_logic_vector(TL_ADDR_WIDTH - 1 downto 0);
      a_mask    : in    std_logic_vector(TL_MASK_WIDTH - 1 downto 0);
      a_data    : in    std_logic_vector(TL_DATA_WIDTH - 1 downto 0);
      a_corrupt : in    std_logic;

      -- Channel D (Slave -> Master)
      d_valid   : out   std_logic;
      d_ready   : in    std_logic;
      d_opcode  : out   std_logic_vector(2 downto 0);
      d_param   : out   std_logic_vector(1 downto 0);
      d_size    : out   std_logic_vector(TL_SIZE_WIDTH - 1 downto 0);
      d_source  : out   std_logic_vector(TL_SOURCE_WIDTH - 1 downto 0);
      d_sink    : out   std_logic;
      d_denied  : out   std_logic;
      d_data    : out   std_logic_vector(TL_DATA_WIDTH - 1 downto 0);
      d_corrupt : out   std_logic
    );
  end component peripheral_types_design;

end package peripheral_types_design_pkg;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.peripheral_tl_pkg.all;

-- TileLink target driven by the bus testbench.

entity peripheral_types_design is
  generic (
    -- Memory addressing and storage capacity.
    MEM_DEPTH : positive := 64
  );
  port (
    -- TileLink clock, reset and bus signals.
    clk   : in    std_logic;
    rst_n : in    std_logic;

    -- Channel A (Master -> Slave)
    a_valid   : in    std_logic;
    a_ready   : out   std_logic;
    a_opcode  : in    std_logic_vector(2 downto 0);
    a_param   : in    std_logic_vector(2 downto 0);
    a_size    : in    std_logic_vector(TL_SIZE_WIDTH - 1 downto 0);
    a_source  : in    std_logic_vector(TL_SOURCE_WIDTH - 1 downto 0);
    a_address : in    std_logic_vector(TL_ADDR_WIDTH - 1 downto 0);
    a_mask    : in    std_logic_vector(TL_MASK_WIDTH - 1 downto 0);
    a_data    : in    std_logic_vector(TL_DATA_WIDTH - 1 downto 0);
    a_corrupt : in    std_logic;

    -- Channel D (Slave -> Master)
    d_valid   : out   std_logic;
    d_ready   : in    std_logic;
    d_opcode  : out   std_logic_vector(2 downto 0);
    d_param   : out   std_logic_vector(1 downto 0);
    d_size    : out   std_logic_vector(TL_SIZE_WIDTH - 1 downto 0);
    d_source  : out   std_logic_vector(TL_SOURCE_WIDTH - 1 downto 0);
    d_sink    : out   std_logic;
    d_denied  : out   std_logic;
    d_data    : out   std_logic_vector(TL_DATA_WIDTH - 1 downto 0);
    d_corrupt : out   std_logic
  );
end entity peripheral_types_design;

-- Store writes and drive TileLink read responses.

architecture rtl of peripheral_types_design is

  -- Word storage for the bus target.

  type mem_t is array (0 to MEM_DEPTH - 1) of std_logic_vector(TL_DATA_WIDTH - 1 downto 0);

  -- Storage indexed by the decoded word address.
  signal memory      : mem_t                                          := (others => (others => '0'));
  signal d_valid_q   : std_logic                                      := '0';
  signal d_opcode_q  : std_logic_vector(2 downto 0)                   := OPCODE_TL_D_ACCESS_ACK;
  signal d_param_q   : std_logic_vector(1 downto 0)                   := "00";
  signal d_size_q    : std_logic_vector(TL_SIZE_WIDTH - 1 downto 0)   := (others => '0');
  signal d_source_q  : std_logic_vector(TL_SOURCE_WIDTH - 1 downto 0) := (others => '0');
  signal d_sink_q    : std_logic                                      := '0';
  signal d_denied_q  : std_logic                                      := '0';
  signal d_data_q    : std_logic_vector(TL_DATA_WIDTH - 1 downto 0)   := (others => '0');
  signal d_corrupt_q : std_logic                                      := '0';
  signal a_ready_i   : std_logic;

begin

  a_ready_i <= not d_valid_q;
  a_ready   <= a_ready_i;
  d_valid   <= d_valid_q;
  d_opcode  <= d_opcode_q;
  d_param   <= d_param_q;
  d_size    <= d_size_q;
  d_source  <= d_source_q;
  d_sink    <= d_sink_q;
  d_denied  <= d_denied_q;
  d_data    <= d_data_q;
  d_corrupt <= d_corrupt_q;

  -- Service bus requests and maintain the target response state.
  p_bus_transactions : process (clk, rst_n)

    -- Address decoding and word selection.
    variable idx      : integer range 0 to MEM_DEPTH - 1;
    variable addr_oob : boolean;
    variable word_v   : std_logic_vector(TL_DATA_WIDTH - 1 downto 0);

  begin

    if rst_n = '0' then
      memory      <= (others => (others => '0'));
      d_valid_q   <= '0';
      d_opcode_q  <= OPCODE_TL_D_ACCESS_ACK;
      d_param_q   <= "00";
      d_size_q    <= (others => '0');
      d_source_q  <= (others => '0');
      d_sink_q    <= '0';
      d_denied_q  <= '0';
      d_data_q    <= (others => '0');
      d_corrupt_q <= '0';
    elsif rising_edge(clk) then
      if d_valid_q = '1' and d_ready = '1' then
        d_valid_q <= '0';
      end if;

      if a_valid = '1' and a_ready_i = '1' then
        addr_oob   := (a_address(TL_ADDR_WIDTH - 1 downto 8) /= x"000000");
        idx        := to_integer(unsigned(a_address(7 downto 2)));
        d_valid_q  <= '1';
        d_param_q  <= "00";
        d_size_q   <= a_size;
        d_source_q <= a_source;
        d_sink_q   <= '0';

        case a_opcode is

          when OPCODE_TL_A_PUT_FULL_DATA | OPCODE_TL_A_PUT_PARTIAL_DATA =>

            d_opcode_q  <= OPCODE_TL_D_ACCESS_ACK;
            d_data_q    <= (others => '0');
            d_corrupt_q <= '0';
            if addr_oob or a_corrupt = '1' then
              d_denied_q <= '1';
            else
              d_denied_q <= '0';
              word_v     := memory(idx);

              for byte_lane in 0 to TL_MASK_WIDTH - 1 loop

                if a_mask(byte_lane) = '1' then
                  word_v(8 * byte_lane + 7 downto 8 * byte_lane) := a_data(8 * byte_lane + 7 downto 8 * byte_lane);
                end if;

              end loop;

              memory(idx) <= word_v;
            end if;

          when OPCODE_TL_A_GET =>

            d_opcode_q <= OPCODE_TL_D_ACCESS_ACK_DATA;
            if addr_oob then
              d_denied_q  <= '1';
              d_corrupt_q <= '1';
              d_data_q    <= (others => '0');
            else
              d_denied_q  <= '0';
              d_corrupt_q <= '0';
              d_data_q    <= memory(idx);
            end if;

          when others =>

            d_opcode_q  <= OPCODE_TL_D_ACCESS_ACK;
            d_denied_q  <= '1';
            d_corrupt_q <= '0';
            d_data_q    <= (others => '0');

        end case;

      end if;
    end if;

  end process p_bus_transactions;

end architecture rtl;
