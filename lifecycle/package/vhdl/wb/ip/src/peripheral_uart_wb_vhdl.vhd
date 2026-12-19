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
--              Peripheral-UART for MPSoC                                     --
--              Universal Asynchronous Receiver-Transmitter for MPSoC         --
--              Wishbone Bus Interface                                        --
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

entity peripheral_uart_wb_vhdl is
  port (
    -- Common and peripheral signals
    wb_clk_i                  : in  std_logic;
    wb_rst_i                  : in  std_logic;
    int_o                     : out std_logic;
    srx_pad_i                 : in  std_logic;
    stx_pad_o                 : out std_logic;
    rts_pad_o                 : out std_logic;
    cts_pad_i                 : in  std_logic;
    dtr_pad_o                 : out std_logic;
    dsr_pad_i                 : in  std_logic;
    ri_pad_i                  : in  std_logic;
    dcd_pad_i                 : in  std_logic;
    baud_o                    : out std_logic;

    -- Wishbone slave interface
    s_wb_adr                  : in  std_logic_vector(2 downto 0);
    s_wb_dat_mosi             : in  std_logic_vector(7 downto 0);
    s_wb_dat_miso             : out std_logic_vector(7 downto 0);
    s_wb_we                   : in  std_logic;
    s_wb_stb                  : in  std_logic;
    s_wb_cyc                  : in  std_logic;
    s_wb_sel                  : in  std_logic_vector(3 downto 0);
    s_wb_ack                  : out std_logic
  );
end entity peripheral_uart_wb_vhdl;

architecture rtl of peripheral_uart_wb_vhdl is
begin

  u_peripheral : entity work.peripheral_uart_wb
    port map (
      wb_clk_i                  => wb_clk_i,
      wb_rst_i                  => wb_rst_i,
      wb_adr_i                  => s_wb_adr,
      wb_dat_i                  => s_wb_dat_mosi,
      wb_dat_o                  => s_wb_dat_miso,
      wb_we_i                   => s_wb_we,
      wb_stb_i                  => s_wb_stb,
      wb_cyc_i                  => s_wb_cyc,
      wb_sel_i                  => s_wb_sel,
      wb_ack_o                  => s_wb_ack,
      int_o                     => int_o,
      srx_pad_i                 => srx_pad_i,
      stx_pad_o                 => stx_pad_o,
      rts_pad_o                 => rts_pad_o,
      cts_pad_i                 => cts_pad_i,
      dtr_pad_o                 => dtr_pad_o,
      dsr_pad_i                 => dsr_pad_i,
      ri_pad_i                  => ri_pad_i,
      dcd_pad_i                 => dcd_pad_i,
      baud_o                    => baud_o
    );

end architecture rtl;
