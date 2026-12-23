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
--              Procedures PERIPHERAL UART Design Wrapper                     --
--              UART Top-Level Loopback Wrapper                               --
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

-- Component interface for the APB4 test target.
package peripheral_types_design_pkg is

  component peripheral_types_design is
    generic (
      -- Memory addressing and storage capacity.
      MEM_DEPTH : positive := 64
    );
    port (
      -- APB4 clock, reset and bus signals.
      pclk     : in    std_logic;
      preset_n : in    std_logic;
      paddr    : in    std_logic_vector(PADDR_SIZE - 1 downto 0);
      pprot    : in    std_logic_vector(2 downto 0);
      psel     : in    std_logic;
      penable  : in    std_logic;
      pwrite   : in    std_logic;
      pwdata   : in    std_logic_vector(PDATA_SIZE - 1 downto 0);
      pstrb    : in    std_logic_vector(PSTRB_SIZE - 1 downto 0);
      pready   : out   std_logic;
      prdata   : out   std_logic_vector(PDATA_SIZE - 1 downto 0);
      pslverr  : out   std_logic
    );
  end component peripheral_types_design;

end package peripheral_types_design_pkg;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.peripheral_apb4_pkg.all;

-- APB4 UART wrapper with a serial loopback path.

entity peripheral_types_design is
  generic (
    -- Memory addressing and storage capacity.
    MEM_DEPTH : positive := 64
  );
  port (
    -- APB4 clock, reset and bus signals.
    pclk     : in    std_logic;
    preset_n : in    std_logic;
    paddr    : in    std_logic_vector(PADDR_SIZE - 1 downto 0);
    pprot    : in    std_logic_vector(2 downto 0);
    psel     : in    std_logic;
    penable  : in    std_logic;
    pwrite   : in    std_logic;
    pwdata   : in    std_logic_vector(PDATA_SIZE - 1 downto 0);
    pstrb    : in    std_logic_vector(PSTRB_SIZE - 1 downto 0);
    pready   : out   std_logic;
    prdata   : out   std_logic_vector(PDATA_SIZE - 1 downto 0);
    pslverr  : out   std_logic
  );
end entity peripheral_types_design;

-- Feed transmitted data back to the receiver.

architecture rtl of peripheral_types_design is

  -- Route the serial output back to the receiver.
  signal uart_loopback : std_logic;
  signal uart_event_o  : std_logic;

begin

  -- Connect the UART core to the loopback test interface.
  u_dut_uart : entity work.peripheral_uart_apb4
    generic map (
      APB_ADDR_WIDTH => 12,
      APB_DATA_WIDTH => PDATA_SIZE
    )
    port map (
      clk     => pclk,
      rst_n   => preset_n,
      paddr   => paddr(11 downto 0),
      pwdata  => pwdata,
      pwrite  => pwrite,
      psel    => psel,
      penable => penable,
      prdata  => prdata,
      pready  => pready,
      pslverr => pslverr,
      rx_i    => uart_loopback,
      tx_o    => uart_loopback,
      event_o => uart_event_o
    );

end architecture rtl;
