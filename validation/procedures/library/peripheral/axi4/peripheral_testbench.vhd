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
--              Procedures PERIPHERAL UART Testbench                          --
--              UART Bus & Loopback Testbench                                 --
--              AMBA4 AXI4 Bus Interface                                      --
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
  use std.env.all;
  use work.peripheral_axi4_pkg.all;
  use work.peripheral_types_design_pkg.all;
  use work.peripheral_types_model_pkg.all;

-- Self-checking AXI4 UART testbench.

entity peripheral_types_testbench is
end entity peripheral_types_testbench;

-- Drive timed bus requests and check UART readback and loopback.

architecture test of peripheral_types_testbench is

  -- AXI4 clock, reset and bus signals.
  signal aclk     : std_logic                     := '0';
  signal aresetn  : std_logic                     := '0';
  signal awid     : std_logic_vector(3 downto 0)  := (others => '0');
  signal awaddr   : std_logic_vector(31 downto 0) := (others => '0');
  signal awlen    : std_logic_vector(7 downto 0)  := (others => '0');
  signal awsize   : std_logic_vector(2 downto 0)  := AXI_BURST_SIZE_WORD;
  signal awburst  : std_logic_vector(1 downto 0)  := AXI_BURST_TYPE_INCR;
  signal awlock   : std_logic                     := '0';
  signal awcache  : std_logic_vector(3 downto 0)  := (others => '0');
  signal awprot   : std_logic_vector(2 downto 0)  := AXI_PROTECTION_NORMAL;
  signal awqos    : std_logic_vector(3 downto 0)  := (others => '0');
  signal awregion : std_logic_vector(3 downto 0)  := (others => '0');
  signal awvalid  : std_logic                     := '0';
  signal awready  : std_logic;
  signal wdata    : std_logic_vector(31 downto 0) := (others => '0');
  signal wstrb    : std_logic_vector(3 downto 0)  := (others => '0');
  signal wlast    : std_logic                     := '0';
  signal wvalid   : std_logic                     := '0';
  signal wready   : std_logic;
  signal bid      : std_logic_vector(3 downto 0);
  signal bresp    : std_logic_vector(1 downto 0);
  signal bvalid   : std_logic;
  signal bready   : std_logic                     := '0';
  signal arid     : std_logic_vector(3 downto 0)  := (others => '0');
  signal araddr   : std_logic_vector(31 downto 0) := (others => '0');
  signal arlen    : std_logic_vector(7 downto 0)  := (others => '0');
  signal arsize   : std_logic_vector(2 downto 0)  := AXI_BURST_SIZE_WORD;
  signal arburst  : std_logic_vector(1 downto 0)  := AXI_BURST_TYPE_INCR;
  signal arlock   : std_logic                     := '0';
  signal arcache  : std_logic_vector(3 downto 0)  := (others => '0');
  signal arprot   : std_logic_vector(2 downto 0)  := AXI_PROTECTION_NORMAL;
  signal arqos    : std_logic_vector(3 downto 0)  := (others => '0');
  signal arregion : std_logic_vector(3 downto 0)  := (others => '0');
  signal arvalid  : std_logic                     := '0';
  signal arready  : std_logic;
  signal rid      : std_logic_vector(3 downto 0);
  signal rdata    : std_logic_vector(31 downto 0);
  signal rresp    : std_logic_vector(1 downto 0);
  signal rlast    : std_logic;
  signal rvalid   : std_logic;
  signal rready   : std_logic                     := '0';

begin

  aclk <= not aclk after 5 ns;

  -- Apply bus stimulus to the design under test.
  u_dut : entity work.peripheral_types_design
    port map (
      aclk     => aclk,
      aresetn  => aresetn,
      awid     => awid,
      awaddr   => awaddr,
      awlen    => awlen,
      awsize   => awsize,
      awburst  => awburst,
      awlock   => awlock,
      awcache  => awcache,
      awprot   => awprot,
      awqos    => awqos,
      awregion => awregion,
      awvalid  => awvalid,
      awready  => awready,
      wdata    => wdata,
      wstrb    => wstrb,
      wlast    => wlast,
      wvalid   => wvalid,
      wready   => wready,
      bid      => bid,
      bresp    => bresp,
      bvalid   => bvalid,
      bready   => bready,
      arid     => arid,
      araddr   => araddr,
      arlen    => arlen,
      arsize   => arsize,
      arburst  => arburst,
      arlock   => arlock,
      arcache  => arcache,
      arprot   => arprot,
      arqos    => arqos,
      arregion => arregion,
      arvalid  => arvalid,
      arready  => arready,
      rid      => rid,
      rdata    => rdata,
      rresp    => rresp,
      rlast    => rlast,
      rvalid   => rvalid,
      rready   => rready
    );

  -- Reset and configure the UART before exercising serial loopback.
  p_stimulus : process

    -- Addresses used by the UART stimulus.
    constant REG_RBR_THR_DLL : std_logic_vector(31 downto 0) := x"00000000";
    constant REG_IER_DLM     : std_logic_vector(31 downto 0) := x"00000004";
    constant REG_IIR_FCR     : std_logic_vector(31 downto 0) := x"00000008";
    constant REG_LCR         : std_logic_vector(31 downto 0) := x"0000000C";
    constant REG_LSR         : std_logic_vector(31 downto 0) := x"00000014";
    constant REG_SCR         : std_logic_vector(31 downto 0) := x"0000001C";
    constant BAUD_DIV_LO     : std_logic_vector(7 downto 0)  := x"02";

    -- Readback value used by the transaction checks.
    variable rval   : std_logic_vector(7 downto 0);
    variable got_rx : boolean;
    -- Apply reset and initialize the request signals.

    procedure reset_bus is
    begin

      aresetn <= '0';
      awvalid <= '0';
      wvalid  <= '0';
      wlast   <= '0';
      bready  <= '0';
      arvalid <= '0';
      rready  <= '0';

      for i in 0 to 3 loop

        wait until falling_edge(aclk);

      end loop;

      aresetn <= '1';
      wait until falling_edge(aclk);

    end procedure reset_bus;

    -- Issue a AXI4 write and wait for completion.

    procedure bus_write (
      -- Transaction fields passed by the caller.
      constant ADDR : in std_logic_vector(31 downto 0);
      constant DATA : in std_logic_vector(7 downto 0)
    ) is

      -- Track independent handshake completion.
      variable aw_done : boolean := false;
      variable w_done  : boolean := false;
      variable b_done  : boolean := false;

    begin

      wait until falling_edge(aclk);
      awid    <= x"1";
      awaddr  <= ADDR;
      awvalid <= '1';
      wdata   <= x"000000" & DATA;
      wstrb   <= "1111";
      wlast   <= '1';
      wvalid  <= '1';
      bready  <= '1';

      for cycle_index in 0 to 31 loop

        exit when aw_done and w_done and b_done;
        wait until rising_edge(aclk);

        if awvalid = '1' and awready = '1' then aw_done := true; end if;

        if wvalid = '1' and wready = '1' then w_done := true; end if;

        if bvalid = '1' and bready = '1' then
          -- Require a successful AXI4 response.
          a_bus_write_bresp : assert bresp = AXI_RESPONSE_OKAY
            report "AXI4 UART write resp error" severity failure;
          b_done := true;
        end if;

        wait until falling_edge(aclk);

        if aw_done then awvalid <= '0'; end if;

        if w_done  then wvalid <= '0'; wlast <= '0'; end if;

      end loop;

      bready <= '0';
      -- Bound the wait for transaction completion.
      a_bus_write_aw_done : assert aw_done and w_done and b_done
        report "AXI4 UART write timeout" severity failure;

    end procedure bus_write;

    -- Issue a AXI4 read and wait for completion.

    procedure bus_read (
      -- Transaction fields passed by the caller.
      constant ADDR : in  std_logic_vector(31 downto 0);
      -- Readback value used by the transaction checks.
      variable rval : out std_logic_vector(7 downto 0)
    ) is

      -- Track independent handshake completion.
      variable ar_done : boolean := false;
      variable r_done  : boolean := false;

    begin

      wait until falling_edge(aclk);
      arid    <= x"2";
      araddr  <= ADDR;
      arvalid <= '1';
      rready  <= '1';

      for cycle_index in 0 to 31 loop

        exit when ar_done and r_done;
        wait until rising_edge(aclk);

        if arvalid = '1' and arready = '1' then ar_done := true; end if;

        if rvalid = '1' and rready = '1' then
          -- Require a successful AXI4 response.
          a_bus_read_rresp : assert rresp = AXI_RESPONSE_OKAY
            report "AXI4 UART read resp error" severity failure;
          rval   := rdata(7 downto 0);
          r_done := true;
        end if;

        wait until falling_edge(aclk);

        if ar_done then arvalid <= '0'; end if;

      end loop;

      rready <= '0';
      -- Bound the wait for transaction completion.
      a_bus_read_ar_done : assert ar_done and r_done report "AXI4 UART read timeout" severity failure;

    end procedure bus_read;

  begin

    reset_bus;
    bus_write(REG_LCR, x"83");
    bus_read (REG_LCR, rval);
    check_uart_byte("LCR DLAB=1", rval, x"83");
    bus_write(REG_RBR_THR_DLL, BAUD_DIV_LO);
    bus_read (REG_RBR_THR_DLL, rval);
    check_uart_byte("DLL", rval, BAUD_DIV_LO);
    bus_write(REG_IER_DLM, x"00");
    bus_read (REG_IER_DLM, rval);
    check_uart_byte("DLM", rval, x"00");
    bus_write(REG_LCR, x"03");
    bus_read (REG_LCR, rval);
    check_uart_byte("LCR DLAB=0", rval, x"03");
    bus_write(REG_SCR, x"5A");
    bus_read (REG_SCR, rval);
    check_uart_byte("SCR", rval, x"5A");
    bus_write(REG_IIR_FCR, x"07");
    -- Loopback 0xA5
    bus_write(REG_RBR_THR_DLL, x"A5");
    got_rx := false;

    for poll_index in 0 to 3999 loop

      bus_read(REG_LSR, rval);

      if rval(0) = '1' then got_rx := true; exit; end if;

    end loop;

    -- Require receive data before the polling limit.
    a_got_rx_a5 : assert got_rx report "AXI4 UART RX timeout for 0xA5" severity failure;
    bus_read(REG_RBR_THR_DLL, rval);
    check_uart_byte("RX 0xA5", rval, x"A5");
    -- Loopback 0x5A
    bus_write(REG_RBR_THR_DLL, x"5A");
    got_rx := false;

    for poll_index in 0 to 3999 loop

      bus_read(REG_LSR, rval);

      if rval(0) = '1' then got_rx := true; exit; end if;

    end loop;

    -- Require receive data before the polling limit.
    a_got_rx_5a : assert got_rx report "AXI4 UART RX timeout for 0x5A" severity failure;
    bus_read(REG_RBR_THR_DLL, rval);
    check_uart_byte("RX 0x5A", rval, x"5A");
    report "Peripheral procedures AXI4 UART PASS" severity note;
    finish;
    wait;

  end process p_stimulus;

end architecture test;
