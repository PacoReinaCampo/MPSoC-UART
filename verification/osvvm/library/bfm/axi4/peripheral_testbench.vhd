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
--              Osvvm BFM Testbench                                           --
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

library osvvm;
  use osvvm.CoveragePkg.all;
  use work.peripheral_axi4_pkg.all;
  use work.peripheral_osvvm_design_pkg.all;
  use work.peripheral_osvvm_model_pkg.all;

-- Self-checking AXI4 bus testbench.

entity peripheral_osvvm_testbench is
end entity peripheral_osvvm_testbench;

-- Drive timed bus requests and check the target against the reference model.

architecture test of peripheral_osvvm_testbench is

  -- AXI4 clock, reset and bus signals.
  signal aclk    : std_logic := '0';
  signal aresetn : std_logic := '0';

  -- AXI write address and burst attributes.
  signal awid        : std_logic_vector(3 downto 0)  := (others => '0');
  signal awaddr      : std_logic_vector(31 downto 0) := (others => '0');
  signal awlen       : std_logic_vector(7 downto 0)  := (others => '0');
  signal awsize      : std_logic_vector(2 downto 0)  := AXI_BURST_SIZE_WORD;
  signal awburst     : std_logic_vector(1 downto 0)  := AXI_BURST_TYPE_INCR;
  signal awlock      : std_logic                     := '0';
  signal awcache     : std_logic_vector(3 downto 0)  := (others => '0');
  signal awprot      : std_logic_vector(2 downto 0)  := AXI_PROTECTION_NORMAL;
  signal awqos       : std_logic_vector(3 downto 0)  := (others => '0');
  signal awregion    : std_logic_vector(3 downto 0)  := (others => '0');
  signal awvalid     : std_logic                     := '0';
  signal awready_dut : std_logic;
  signal awready_ref : std_logic;

  -- AXI write data and byte enables.
  signal wdata      : std_logic_vector(31 downto 0) := (others => '0');
  signal wstrb      : std_logic_vector(3 downto 0)  := (others => '0');
  signal wlast      : std_logic                     := '0';
  signal wvalid     : std_logic                     := '0';
  signal wready_dut : std_logic;
  signal wready_ref : std_logic;

  -- Write responses from both targets.
  signal bid_dut    : std_logic_vector(3 downto 0);
  signal bid_ref    : std_logic_vector(3 downto 0);
  signal bresp_dut  : std_logic_vector(1 downto 0);
  signal bresp_ref  : std_logic_vector(1 downto 0);
  signal bvalid_dut : std_logic;
  signal bvalid_ref : std_logic;
  signal bready     : std_logic := '0';

  -- AXI read address and burst attributes.
  signal arid        : std_logic_vector(3 downto 0)  := (others => '0');
  signal araddr      : std_logic_vector(31 downto 0) := (others => '0');
  signal arlen       : std_logic_vector(7 downto 0)  := (others => '0');
  signal arsize      : std_logic_vector(2 downto 0)  := AXI_BURST_SIZE_WORD;
  signal arburst     : std_logic_vector(1 downto 0)  := AXI_BURST_TYPE_INCR;
  signal arlock      : std_logic                     := '0';
  signal arcache     : std_logic_vector(3 downto 0)  := (others => '0');
  signal arprot      : std_logic_vector(2 downto 0)  := AXI_PROTECTION_NORMAL;
  signal arqos       : std_logic_vector(3 downto 0)  := (others => '0');
  signal arregion    : std_logic_vector(3 downto 0)  := (others => '0');
  signal arvalid     : std_logic                     := '0';
  signal arready_dut : std_logic;
  signal arready_ref : std_logic;

  -- Read responses from both targets.
  signal rid_dut    : std_logic_vector(3 downto 0);
  signal rid_ref    : std_logic_vector(3 downto 0);
  signal rdata_dut  : std_logic_vector(31 downto 0);
  signal rdata_ref  : std_logic_vector(31 downto 0);
  signal rresp_dut  : std_logic_vector(1 downto 0);
  signal rresp_ref  : std_logic_vector(1 downto 0);
  signal rlast_dut  : std_logic;
  signal rlast_ref  : std_logic;
  signal rvalid_dut : std_logic;
  signal rvalid_ref : std_logic;
  signal rready     : std_logic := '0';

begin

  aclk <= not aclk after 5 ns;

  -- Apply bus stimulus to the design under test.
  u_dut : entity work.peripheral_osvvm_design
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
      awready  => awready_dut,
      wdata    => wdata,
      wstrb    => wstrb,
      wlast    => wlast,
      wvalid   => wvalid,
      wready   => wready_dut,
      bid      => bid_dut,
      bresp    => bresp_dut,
      bvalid   => bvalid_dut,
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
      arready  => arready_dut,
      rid      => rid_dut,
      rdata    => rdata_dut,
      rresp    => rresp_dut,
      rlast    => rlast_dut,
      rvalid   => rvalid_dut,
      rready   => rready
    );

  -- Run the reference target on the same request signals.
  u_model : entity work.peripheral_osvvm_model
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
      awready  => awready_ref,
      wdata    => wdata,
      wstrb    => wstrb,
      wlast    => wlast,
      wvalid   => wvalid,
      wready   => wready_ref,
      bid      => bid_ref,
      bresp    => bresp_ref,
      bvalid   => bvalid_ref,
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
      arready  => arready_ref,
      rid      => rid_ref,
      rdata    => rdata_ref,
      rresp    => rresp_ref,
      rlast    => rlast_ref,
      rvalid   => rvalid_ref,
      rready   => rready
    );

  -- Reset both targets and compare the results of bus transactions.
  p_stimulus : process

    -- Per-scenario coverage counts.
    variable cov : bus_cov_bins_t := init_bus_cov;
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
      wait until falling_edge(aclk);
      wait until falling_edge(aclk);
      aresetn <= '1';
      wait until falling_edge(aclk);

    end procedure reset_bus;

    -- Issue a AXI4 write and wait for completion.

    procedure axi_write (
      -- Transaction fields passed by the caller.
      constant ID       : in std_logic_vector(3 downto 0);
      constant ADDR     : in std_logic_vector(31 downto 0);
      constant DATA     : in std_logic_vector(31 downto 0);
      constant STRB     : in std_logic_vector(3 downto 0);
      constant EXP_RESP : in std_logic_vector(1 downto 0)
    ) is
    begin

      wait until falling_edge(aclk);
      awid    <= ID;
      awaddr  <= ADDR;
      awlen   <= x"00";
      awsize  <= AXI_BURST_SIZE_WORD;
      awburst <= AXI_BURST_TYPE_INCR;
      awvalid <= '1';
      wait until rising_edge(aclk);

      while awready_dut /= '1' loop

        wait until rising_edge(aclk);

      end loop;

      wait until falling_edge(aclk);
      awvalid <= '0';
      wdata   <= DATA;
      wstrb   <= STRB;
      wlast   <= '1';
      wvalid  <= '1';
      wait until rising_edge(aclk);

      while wready_dut /= '1' loop

        wait until rising_edge(aclk);

      end loop;

      wait until falling_edge(aclk);
      wvalid <= '0';
      wlast  <= '0';
      bready <= '1';
      wait until rising_edge(aclk);

      while bvalid_dut /= '1' loop

        wait until rising_edge(aclk);

      end loop;

      -- Check that both targets agree on transfer timing.
      a_axi_write_bvalid : assert bvalid_dut = bvalid_ref
        report "AXI4 bvalid mismatch" severity failure;
      -- Match the response ID to the accepted write.
      a_axi_write_bid : assert bid_dut = ID and bid_ref = ID and bresp_dut = EXP_RESP and bresp_ref = EXP_RESP
        report "AXI4 B mismatch" severity failure;
      wait until falling_edge(aclk);
      bready <= '0';

    end procedure axi_write;

    -- Issue a AXI4 read and wait for completion.

    procedure axi_read (
      -- Transaction fields passed by the caller.
      constant ID       : in std_logic_vector(3 downto 0);
      constant ADDR     : in std_logic_vector(31 downto 0);
      constant EXP_DATA : in std_logic_vector(31 downto 0);
      constant EXP_RESP : in std_logic_vector(1 downto 0)
    ) is
    begin

      wait until falling_edge(aclk);
      arid    <= ID;
      araddr  <= ADDR;
      arlen   <= x"00";
      arsize  <= AXI_BURST_SIZE_WORD;
      arburst <= AXI_BURST_TYPE_INCR;
      arvalid <= '1';
      wait until rising_edge(aclk);

      while arready_dut /= '1' loop

        wait until rising_edge(aclk);

      end loop;

      wait until falling_edge(aclk);
      arvalid <= '0';
      rready  <= '1';
      wait until rising_edge(aclk);

      while rvalid_dut /= '1' loop

        wait until rising_edge(aclk);

      end loop;

      -- Compare register readback with the programmed value.
      a_axi_read_rvalid : assert rvalid_dut = rvalid_ref and rlast_dut = '1' and rlast_ref = '1'
        report "AXI4 R control mismatch" severity failure;
      -- Check the AXI4 response against the expected transaction result.
      a_axi_read_rid : assert rid_dut = ID and rid_ref = ID and rresp_dut = EXP_RESP and rresp_ref = EXP_RESP
        report "AXI4 R resp mismatch" severity failure;

      if EXP_RESP = AXI_RESPONSE_OKAY then
        -- Check the AXI4 response against the expected transaction result.
        a_axi_read_rdata : assert rdata_dut = EXP_DATA and rdata_ref = EXP_DATA
          report "AXI4 R data mismatch" severity failure;
      end if;

      wait until falling_edge(aclk);
      rready <= '0';

    end procedure axi_read;

    -- Issue a AXI4 burst write and wait for completion.

    procedure axi_burst_write_4 (
      -- Transaction fields passed by the caller.
      constant ID   : in std_logic_vector(3 downto 0);
      constant ADDR : in std_logic_vector(31 downto 0);
      constant SEED : in std_logic_vector(31 downto 0)
    ) is
    begin

      wait until falling_edge(aclk);
      awid    <= ID;
      awaddr  <= ADDR;
      awlen   <= x"03";
      awsize  <= AXI_BURST_SIZE_WORD;
      awburst <= AXI_BURST_TYPE_INCR;
      awvalid <= '1';
      wait until rising_edge(aclk);

      while awready_dut /= '1' loop

        wait until rising_edge(aclk);

      end loop;

      wait until falling_edge(aclk);
      awvalid <= '0';

      for beat in 0 to 3 loop

        wdata <= std_logic_vector(unsigned(SEED) + to_unsigned(beat, 32));
        wstrb <= "1111";

        if beat = 3 then wlast <= '1'; else wlast <= '0'; end if;

        wvalid <= '1';
        wait until rising_edge(aclk);

        while wready_dut /= '1' loop

          wait until rising_edge(aclk);

        end loop;

        wait until falling_edge(aclk);

      end loop;

      wvalid <= '0';
      wlast  <= '0';
      bready <= '1';
      wait until rising_edge(aclk);

      while bvalid_dut /= '1' loop

        wait until rising_edge(aclk);

      end loop;

      -- Check the AXI4 response against the expected transaction result.
      a_axi_burst_write_4_bid : assert bid_dut = ID and bid_ref = ID and
             bresp_dut = AXI_RESPONSE_OKAY and bresp_ref = AXI_RESPONSE_OKAY
        report "AXI4 burst B mismatch" severity failure;
      wait until falling_edge(aclk);
      bready <= '0';

    end procedure axi_burst_write_4;

    -- Issue a AXI4 burst read and wait for completion.

    procedure axi_burst_read_4 (
      -- Transaction fields passed by the caller.
      constant ID   : in std_logic_vector(3 downto 0);
      constant ADDR : in std_logic_vector(31 downto 0);
      constant SEED : in std_logic_vector(31 downto 0)
    ) is

      -- Expected response for this transfer.
      variable exp_v : std_logic_vector(31 downto 0);

    begin

      wait until falling_edge(aclk);
      arid    <= ID;
      araddr  <= ADDR;
      arlen   <= x"03";
      arsize  <= AXI_BURST_SIZE_WORD;
      arburst <= AXI_BURST_TYPE_INCR;
      arvalid <= '1';
      wait until rising_edge(aclk);

      while arready_dut /= '1' loop

        wait until rising_edge(aclk);

      end loop;

      wait until falling_edge(aclk);
      arvalid <= '0';
      rready  <= '1';

      for beat in 0 to 3 loop

        wait until rising_edge(aclk);

        while rvalid_dut /= '1' loop

          wait until rising_edge(aclk);

        end loop;

        exp_v := std_logic_vector(unsigned(SEED) + to_unsigned(beat, 32));
        -- Check the AXI4 response against the expected transaction result.
        a_axi_burst_read_4_rdata : assert rdata_dut = exp_v and rdata_ref = exp_v and
               rid_dut = ID and rid_ref = ID and
               rresp_dut = AXI_RESPONSE_OKAY and rresp_ref = AXI_RESPONSE_OKAY
          report "AXI4 burst R mismatch" severity failure;

        if beat = 3 then
          -- Only the final beat may terminate the burst.
          a_axi_burst_read_4_rlast : assert rlast_dut = '1' and rlast_ref = '1'
            report "AXI4 burst missing RLAST" severity failure;
        else
          -- Only the final beat may terminate the burst.
          a_no_early_rlast : assert rlast_dut = '0' and rlast_ref = '0'
            report "AXI4 burst premature RLAST" severity failure;
        end if;

      end loop;

      wait until falling_edge(aclk);
      rready <= '0';

    end procedure axi_burst_read_4;

  begin

    reset_bus;
    axi_write(x"1", x"00000004", x"12345678", "1111", AXI_RESPONSE_OKAY);
    mark_bus_bin(cov, COV_BIN_FULL_WRITE);
    axi_write(x"2", x"00000004", x"AA00BB00", "1010", AXI_RESPONSE_OKAY);
    mark_bus_bin(cov, COV_BIN_PART_WRITE);
    axi_read (x"3", x"00000004", x"AA34BB78", AXI_RESPONSE_OKAY);
    mark_bus_bin(cov, COV_BIN_READBACK);
    axi_burst_write_4(x"4", x"00000020", x"00001000");
    axi_burst_read_4 (x"5", x"00000020", x"00001000");
    axi_read (x"6", x"00000400", x"00000000", AXI_RESPONSE_SLAVE_ERROR);
    mark_bus_bin(cov, COV_BIN_CORNER);
    -- Require every planned coverage bin to be hit.
    a_all_bus_bins_covered : assert all_bus_bins_covered(cov)
      report "OSVVM AXI4 coverage incomplete" severity failure;
    report "Peripheral osvvm AXI4 template PASS" severity note;
    finish;
    wait;

  end process p_stimulus;

end architecture test;
