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
--              AMBA4 AXI4 Bus Interface                                      --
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
  use ieee.numeric_std.all;
  use ieee.math_real.all;
  use work.vhdl_pkg.all;
  use work.peripheral_axi4_pkg.all;

-- UART with an AXI4 register interface.

entity peripheral_uart_axi4 is
  generic (
    -- Bus widths used for address, data and control fields.
    AXI_ID_WIDTH   : integer := 4;
    AXI_ADDR_WIDTH : integer := 32;
    AXI_DATA_WIDTH : integer := 32;
    AXI_STRB_WIDTH : integer := 4
  );
  port (
    -- Global Signals
    aclk    : in    std_logic;
    aresetn : in    std_logic;

    -- Write Address Channel
    awid     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    awaddr   : in    std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    awlen    : in    std_logic_vector(7 downto 0);
    awsize   : in    std_logic_vector(2 downto 0);
    awburst  : in    std_logic_vector(1 downto 0);
    awlock   : in    std_logic;
    awcache  : in    std_logic_vector(3 downto 0);
    awprot   : in    std_logic_vector(2 downto 0);
    awqos    : in    std_logic_vector(3 downto 0);
    awregion : in    std_logic_vector(3 downto 0);
    awvalid  : in    std_logic;
    awready  : out   std_logic;

    -- Write Data Channel
    wdata  : in    std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
    wstrb  : in    std_logic_vector(AXI_STRB_WIDTH - 1 downto 0);
    wlast  : in    std_logic;
    wvalid : in    std_logic;
    wready : out   std_logic;

    -- Write Response Channel
    bid    : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    bresp  : out   std_logic_vector(1 downto 0);
    bvalid : out   std_logic;
    bready : in    std_logic;

    -- Read Address Channel
    arid     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    araddr   : in    std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    arlen    : in    std_logic_vector(7 downto 0);
    arsize   : in    std_logic_vector(2 downto 0);
    arburst  : in    std_logic_vector(1 downto 0);
    arlock   : in    std_logic;
    arcache  : in    std_logic_vector(3 downto 0);
    arprot   : in    std_logic_vector(2 downto 0);
    arqos    : in    std_logic_vector(3 downto 0);
    arregion : in    std_logic_vector(3 downto 0);
    arvalid  : in    std_logic;
    arready  : out   std_logic;

    -- Read Data Channel
    rid    : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    rdata  : out   std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
    rresp  : out   std_logic_vector(1 downto 0);
    rlast  : out   std_logic;
    rvalid : out   std_logic;
    rready : in    std_logic;

    -- UART Signals
    rx_i    : in    std_logic; -- Receiver input
    tx_o    : out   std_logic; -- Transmitter output
    event_o : out   std_logic  -- Interrupt/event output
  );
end entity peripheral_uart_axi4;

-- Connect the AXI4 register bank to transmit, receive and interrupt logic.

architecture rtl of peripheral_uart_axi4 is

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------

  component peripheral_uart_rx
    port (
      -- Clock, reset and transfer signals.
      clk_i           : in    std_logic;
      rstn_i          : in    std_logic;
      rx_i            : in    std_logic;
      cfg_div_i       : in    std_logic_vector(15 downto 0);
      cfg_en_i        : in    std_logic;
      cfg_parity_en_i : in    std_logic;
      cfg_bits_i      : in    std_logic_vector(1 downto 0);
      busy_o          : out   std_logic;
      err_o           : out   std_logic;
      err_clr_i       : in    std_logic;
      rx_data_o       : out   std_logic_vector(7 downto 0);
      rx_valid_o      : out   std_logic;
      rx_ready_i      : in    std_logic
    );
  end component peripheral_uart_rx;

  component peripheral_uart_tx
    port (
      -- Clock, reset and transfer signals.
      clk_i           : in    std_logic;
      rstn_i          : in    std_logic;
      tx_o            : out   std_logic;
      busy_o          : out   std_logic;
      cfg_en_i        : in    std_logic;
      cfg_div_i       : in    std_logic_vector(15 downto 0);
      cfg_parity_en_i : in    std_logic;
      cfg_bits_i      : in    std_logic_vector(1 downto 0);
      cfg_stop_bits_i : in    std_logic;
      tx_data_i       : in    std_logic_vector(7 downto 0);
      tx_valid_i      : in    std_logic;
      tx_ready_o      : out   std_logic
    );
  end component peripheral_uart_tx;

  component peripheral_uart_fifo
    generic (
      -- Payload width and FIFO storage dimensions.
      DATA_WIDTH       : integer := 32;
      BUFFER_DEPTH     : integer := 2;
      LOG_BUFFER_DEPTH : integer := 4
    );
    port (
      -- Clock, reset and transfer signals.
      clk_i  : in    std_logic;
      rstn_i : in    std_logic;

      -- Synchronous FIFO clear.
      clr_i : in    std_logic;

      -- Number of entries currently stored.
      elements_o : out   std_logic_vector(LOG_BUFFER_DEPTH downto 0);

      -- Read data and output handshake.
      data_o  : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      valid_o : out   std_logic;
      ready_i : in    std_logic;

      -- Input handshake and data path.
      valid_i : in    std_logic;
      data_i  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
      ready_o : out   std_logic
    );
  end component peripheral_uart_fifo;

  component peripheral_uart_interrupt
    generic (
      -- FIFO depths used to size the occupancy counters.
      TX_FIFO_DEPTH : integer := 32;
      RX_FIFO_DEPTH : integer := 32
    );
    port (
      -- Clock, reset and transfer signals.
      clk_i  : in    std_logic;
      rstn_i : in    std_logic;

      -- registers
      ier_i : in    std_logic_vector(2 downto 0); -- interrupt enable register
      rda_i : in    std_logic;                    -- receiver data available
      cti_i : in    std_logic;                    -- character timeout indication

      -- control logic
      error_i         : in    std_logic;
      rx_elements_i   : in    std_logic_vector(integer(log2(real(RX_FIFO_DEPTH))) downto 0);
      tx_elements_i   : in    std_logic_vector(integer(log2(real(TX_FIFO_DEPTH))) downto 0);
      trigger_level_i : in    std_logic_vector(1 downto 0);

      clr_int_i : in    std_logic_vector(3 downto 0); -- one hot

      interrupt_o : out   std_logic;
      iir_o       : out   std_logic_vector(3 downto 0)
    );
  end component peripheral_uart_interrupt;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------

  -- register addresses
  constant HRBR : std_logic_vector(2 downto 0) := "000";
  constant HTHR : std_logic_vector(2 downto 0) := "000";
  constant HDLL : std_logic_vector(2 downto 0) := "000";
  constant HIER : std_logic_vector(2 downto 0) := "001";
  constant HDLM : std_logic_vector(2 downto 0) := "001";
  constant HIIR : std_logic_vector(2 downto 0) := "010";
  constant HFCR : std_logic_vector(2 downto 0) := "010";
  constant HLCR : std_logic_vector(2 downto 0) := "011";
  constant HMCR : std_logic_vector(2 downto 0) := "100";
  constant HLSR : std_logic_vector(2 downto 0) := "101";
  constant HMSR : std_logic_vector(2 downto 0) := "110";
  constant HSCR : std_logic_vector(2 downto 0) := "111";

  -- Register indices for read, write and divisor access.
  constant RBR : integer := 0;
  constant THR : integer := 0;
  constant DLL : integer := 0;
  constant IER : integer := 1;
  constant DLM : integer := 1;
  constant IIR : integer := 2;
  constant FCR : integer := 2;
  constant LCR : integer := 3;
  constant MCR : integer := 4;
  constant LSR : integer := 5;
  constant MSR : integer := 6;
  constant SCR : integer := 7;

  constant TX_FIFO_DEPTH : integer := 16; -- in bytes
  constant RX_FIFO_DEPTH : integer := 16; -- in bytes

  ------------------------------------------------------------------------------
  -- Variables
  ------------------------------------------------------------------------------

  -- AXI4 Write Channel State
  signal aw_active_q : std_logic;
  signal aw_id_q     : std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
  signal aw_addr_q   : std_logic_vector(2 downto 0);
  signal aw_len_q    : std_logic_vector(7 downto 0);
  signal aw_mask_q   : std_logic_vector(2 downto 0);
  signal bid_q       : std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
  signal bresp_q     : std_logic_vector(1 downto 0);
  signal bvalid_q    : std_logic;
  signal awready_s   : std_logic;
  signal wready_s    : std_logic;

  -- AXI4 Read Channel State
  signal ar_active_q : std_logic;
  signal ar_id_q     : std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
  signal ar_addr_q   : std_logic_vector(2 downto 0);
  signal ar_len_q    : std_logic_vector(7 downto 0);
  signal ar_mask_q   : std_logic_vector(2 downto 0);
  signal rid_q       : std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
  signal rdata_q     : std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
  signal rresp_q     : std_logic_vector(1 downto 0);
  signal rlast_q     : std_logic;
  signal rvalid_q    : std_logic;
  signal arready_s   : std_logic;

  -- Register access strobes from the AXI channels.
  signal axi_wr_en    : std_logic;
  signal axi_rd_en    : std_logic;
  signal rd_data_comb : std_logic_vector(7 downto 0);

  -- UART Core Signals
  signal regs_next          : std_logic_matrix_t(9 downto 0)(7 downto 0);
  signal regs_q             : std_logic_matrix_t(9 downto 0)(7 downto 0);
  signal trigger_level_next : std_logic_vector(1 downto 0);
  signal trigger_level_q    : std_logic_vector(1 downto 0);

  -- receive buffer register, read only
  signal rx_data      : std_logic_vector(7 downto 0);
  signal parity_error : std_logic;
  signal iir_o        : std_logic_vector(3 downto 0);
  signal clr_int      : std_logic_vector(3 downto 0);

  -- tx flow control
  signal tx_ready : std_logic;

  -- rx flow control
  signal rx_valid   : std_logic;
  signal rx_err_clr : std_logic;

  -- FIFO clear requests and their registered values.
  signal tx_fifo_clr_next : std_logic;
  signal tx_fifo_clr_q    : std_logic;
  signal rx_fifo_clr_next : std_logic;
  signal rx_fifo_clr_q    : std_logic;

  -- FIFO transfer handshakes.
  signal fifo_tx_valid : std_logic;
  signal tx_valid      : std_logic;
  signal fifo_rx_valid : std_logic;
  signal fifo_rx_ready : std_logic;
  signal rx_ready      : std_logic;

  -- Data exchanged with the serial datapath.
  signal fifo_tx_data : std_logic_vector(7 downto 0);
  signal fifo_rx_data : std_logic_vector(8 downto 0);

  -- Data exchanged with the serial datapath.
  signal tx_data     : std_logic_vector(7 downto 0);
  signal tx_elements : std_logic_vector(integer(log2(real(TX_FIFO_DEPTH))) downto 0);
  signal rx_elements : std_logic_vector(integer(log2(real(RX_FIFO_DEPTH))) downto 0);

  -- Baud divisor and frame configuration.
  signal cfg_div_i      : std_logic_vector(15 downto 0);
  signal data_rx_fifo_i : std_logic_vector(8 downto 0);

begin

  ------------------------------------------------------------------------------
  -- Module Body
  ------------------------------------------------------------------------------

  -- Recover data and parity from the serial input.
  u_peripheral_uart_rx : peripheral_uart_rx
    port map (
      clk_i           => aclk,
      rstn_i          => aresetn,
      rx_i            => rx_i,
      cfg_en_i        => '1',
      cfg_div_i       => cfg_div_i,
      cfg_parity_en_i => regs_q(LCR)(3),
      cfg_bits_i      => regs_q(LCR)(1 downto 0),
      busy_o          => open,
      err_o           => parity_error,
      err_clr_i       => rx_err_clr,
      rx_data_o       => rx_data,
      rx_valid_o      => rx_valid,
      rx_ready_i      => rx_ready
    );

  -- Serialize outgoing frames using the configured line format.
  u_peripheral_uart_tx : peripheral_uart_tx
    port map (
      clk_i           => aclk,
      rstn_i          => aresetn,
      tx_o            => tx_o,
      busy_o          => open,
      cfg_en_i        => '1',
      cfg_div_i       => cfg_div_i,
      cfg_parity_en_i => regs_q(LCR)(3),
      cfg_bits_i      => regs_q(LCR)(1 downto 0),
      cfg_stop_bits_i => regs_q(LCR)(2),

      tx_data_i  => tx_data,
      tx_valid_i => tx_valid,
      tx_ready_o => tx_ready
    );

  rx_err_clr <= rx_valid and rx_ready;
  cfg_div_i  <= regs_q(DLM + 8) & regs_q(DLL + 8);

  -- Queue received data for software reads.
  u_uart_rx_fifo : peripheral_uart_fifo
    generic map (
      DATA_WIDTH       => 9,
      BUFFER_DEPTH     => RX_FIFO_DEPTH,
      LOG_BUFFER_DEPTH => integer(log2(real(RX_FIFO_DEPTH)))
    )
    port map (
      clk_i  => aclk,
      rstn_i => aresetn,

      clr_i => rx_fifo_clr_q,

      elements_o => rx_elements,

      data_o  => fifo_rx_data,
      valid_o => fifo_rx_valid,
      ready_i => fifo_rx_ready,

      valid_i => rx_valid,
      data_i  => data_rx_fifo_i,
      ready_o => rx_ready
    );

  data_rx_fifo_i <= parity_error & rx_data;

  -- Buffer outgoing data until the serializer accepts it.
  u_uart_tx_fifo : peripheral_uart_fifo
    generic map (
      DATA_WIDTH       => 8,
      BUFFER_DEPTH     => TX_FIFO_DEPTH,
      LOG_BUFFER_DEPTH => integer(log2(real(TX_FIFO_DEPTH)))
    )
    port map (
      clk_i  => aclk,
      rstn_i => aresetn,

      clr_i => tx_fifo_clr_q,

      elements_o => tx_elements,

      data_o  => tx_data,
      valid_o => tx_valid,
      ready_i => tx_ready,

      valid_i => fifo_tx_valid,
      data_i  => fifo_tx_data,
      ready_o => open
    );

  -- Combine FIFO status and enabled interrupt sources.
  u_peripheral_uart_interrupt : peripheral_uart_interrupt
    generic map (
      TX_FIFO_DEPTH => TX_FIFO_DEPTH,
      RX_FIFO_DEPTH => RX_FIFO_DEPTH
    )
    port map (
      clk_i  => aclk,
      rstn_i => aresetn,

      ier_i => regs_q(IER)(2 downto 0), -- interrupt enable register
      rda_i => regs_next(LSR)(0),       -- receiver data available
      cti_i => '0',                     -- character timeout indication

      error_i         => regs_next(LSR)(2),
      rx_elements_i   => rx_elements,
      tx_elements_i   => tx_elements,
      trigger_level_i => trigger_level_q,

      clr_int_i => clr_int, -- one hot

      interrupt_o => event_o,
      iir_o       => iir_o
    );

  -- Native AXI4 Write Channel Control
  awready_s <= not aw_active_q and not bvalid_q;
  wready_s  <= aw_active_q and not bvalid_q;
  awready   <= awready_s;
  wready    <= wready_s;
  bid       <= bid_q;
  bresp     <= bresp_q;
  bvalid    <= bvalid_q;
  axi_wr_en <= aw_active_q and wvalid and wready_s and wstrb(0);

  -- Track write address, data beats and completion responses.
  p_axi_write : process (aclk, aresetn)
  begin

    if (aresetn = '0') then
      aw_active_q <= '0';
      aw_id_q     <= (others => '0');
      aw_addr_q   <= (others => '0');
      aw_len_q    <= (others => '0');
      aw_mask_q   <= (others => '0');
      bid_q       <= (others => '0');
      bresp_q     <= AXI_RESPONSE_OKAY;
      bvalid_q    <= '0';
    elsif (rising_edge(aclk)) then
      if (bvalid_q = '1' and bready = '1') then
        bvalid_q <= '0';
      end if;

      if (awvalid = '1' and awready_s = '1') then
        aw_active_q <= '1';
        aw_id_q     <= awid;
        aw_addr_q   <= awaddr(4 downto 2);
        aw_len_q    <= awlen;
        -- Only the varying register bits advance on a WRAP burst.
        case awburst is

          when AXI_BURST_TYPE_INCR => aw_mask_q <= "111";

          when AXI_BURST_TYPE_WRAP => aw_mask_q <= awlen(2 downto 0);

          when others => aw_mask_q <= "000";

        end case;

      elsif (aw_active_q = '1' and wvalid = '1' and wready_s = '1') then
        if (wlast = '1' or aw_len_q = X"00") then
          aw_active_q <= '0';
          bid_q       <= aw_id_q;
          bresp_q     <= AXI_RESPONSE_OKAY;
          bvalid_q    <= '1';
        else
          aw_len_q  <= std_logic_vector(unsigned(aw_len_q) - to_unsigned(1, 8));
          aw_addr_q <= (aw_addr_q and not aw_mask_q) or (std_logic_vector(unsigned(aw_addr_q) + 1) and aw_mask_q);
        end if;
      end if;
    end if;

  end process p_axi_write;

  -- Native AXI4 Read Channel Control
  arready_s <= not ar_active_q and not rvalid_q;
  arready   <= arready_s;
  rid       <= rid_q;
  rdata     <= rdata_q;
  rresp     <= rresp_q;
  rlast     <= rlast_q;
  rvalid    <= rvalid_q;
  axi_rd_en <= ar_active_q and (not rvalid_q or rready);

  -- Track accepted read addresses and hold response data for the master.
  p_axi_read : process (aclk, aresetn)
  begin

    if (aresetn = '0') then
      ar_active_q <= '0';
      ar_id_q     <= (others => '0');
      ar_addr_q   <= (others => '0');
      ar_len_q    <= (others => '0');
      ar_mask_q   <= (others => '0');
      rid_q       <= (others => '0');
      rdata_q     <= (others => '0');
      rresp_q     <= AXI_RESPONSE_OKAY;
      rlast_q     <= '0';
      rvalid_q    <= '0';
    elsif (rising_edge(aclk)) then
      if (arvalid = '1' and arready_s = '1') then
        ar_active_q <= '1';
        ar_id_q     <= arid;
        ar_addr_q   <= araddr(4 downto 2);
        ar_len_q    <= arlen;
        -- Only the varying register bits advance on a WRAP burst.
        case arburst is

          when AXI_BURST_TYPE_INCR => ar_mask_q <= "111";

          when AXI_BURST_TYPE_WRAP => ar_mask_q <= arlen(2 downto 0);

          when others => ar_mask_q <= "000";

        end case;

      end if;

      if (axi_rd_en = '1') then
        rid_q    <= ar_id_q;
        rdata_q  <= std_logic_vector(to_unsigned(0, AXI_DATA_WIDTH - 8)) & rd_data_comb;
        rresp_q  <= AXI_RESPONSE_OKAY;
        rlast_q  <= to_stdlogic(ar_len_q = X"00");
        rvalid_q <= '1';
        if (ar_len_q = X"00") then
          ar_active_q <= '0';
        else
          ar_len_q  <= std_logic_vector(unsigned(ar_len_q) - to_unsigned(1, 8));
          ar_addr_q <= (ar_addr_q and not ar_mask_q) or (std_logic_vector(unsigned(ar_addr_q) + 1) and ar_mask_q);
        end if;
      elsif (rvalid_q = '1' and rready = '1') then
        rvalid_q <= '0';
        rlast_q  <= '0';
      end if;
    end if;

  end process p_axi_read;

  -- UART Registers

  -- register write and update logic
  p_write_registers : process (all)
  begin

    regs_next          <= regs_q;
    trigger_level_next <= trigger_level_q;
    fifo_tx_valid      <= '0';
    fifo_tx_data       <= (others => '0');
    tx_fifo_clr_next   <= '0'; -- self clearing
    rx_fifo_clr_next   <= '0'; -- self clearing
    -- rx status
    regs_next(LSR)(0) <= fifo_rx_valid; -- rx fifo has data
    -- parity error on receiving part has occurred
    regs_next(LSR)(2) <= fifo_rx_valid and fifo_rx_data(8); -- parity error is detected when element is retrieved
    -- tx status register
    regs_next(LSR)(5) <= not reduce_or(tx_elements);              -- fifo is empty
    regs_next(LSR)(6) <= tx_ready and not reduce_or(tx_elements); -- shift register and fifo are empty

    if (axi_wr_en = '1') then

      case (aw_addr_q) is

        when HTHR =>

          -- either THR or DLL
          -- Divisor Latch Access Bit (DLAB)
          if (regs_q(LCR)(7) = '1') then
            regs_next(DLL + 8) <= wdata(7 downto 0);
          else
            fifo_tx_data  <= wdata(7 downto 0);
            fifo_tx_valid <= '1';
          end if;

        when HIER =>

          -- either IER or DLM
          -- Divisor Latch Access Bit (DLAB)
          if (regs_q(LCR)(7) = '1') then
            regs_next(DLM + 8) <= wdata(7 downto 0);
          else
            regs_next(IER) <= wdata(7 downto 0);
          end if;

        when HLCR =>

          regs_next(LCR) <= wdata(7 downto 0);

        when HFCR =>

          -- write only register, fifo control register
          rx_fifo_clr_next   <= wdata(1);
          tx_fifo_clr_next   <= wdata(2);
          trigger_level_next <= wdata(7 downto 6);

        when HMCR =>

          regs_next(MCR) <= wdata(7 downto 0);

        when HSCR =>

          regs_next(SCR) <= wdata(7 downto 0);

        when others =>

          null;

      end case;

    end if;

  end process p_write_registers;

  -- register read logic
  p_read_registers : process (all)
  begin

    rd_data_comb  <= (others => '0');
    fifo_rx_ready <= '0';
    clr_int       <= (others => '0');

    if (axi_rd_en = '1') then

      case (ar_addr_q) is

        when HRBR =>

          -- either RBR or DLL
          -- Divisor Latch Access Bit (DLAB)
          if (regs_q(LCR)(7) = '1') then
            rd_data_comb <= regs_q(DLL + 8);
          else
            fifo_rx_ready <= '1';
            rd_data_comb  <= fifo_rx_data(7 downto 0);
            clr_int       <= "1000"; -- clear Received Data Available interrupt
          end if;

        when HLSR =>

          -- Line Status Register
          rd_data_comb <= regs_q(LSR);
          clr_int      <= "1100"; -- clear parity interrupt error

        when HLCR =>

          -- Line Control Register
          rd_data_comb <= regs_q(LCR);

        when HIER =>

          -- either IER or DLM
          -- Divisor Latch Access Bit (DLAB)
          if (regs_q(LCR)(7) = '1') then
            rd_data_comb <= regs_q(DLM + 8);
          else
            rd_data_comb <= regs_q(IER);
          end if;

        when HIIR =>

          -- interrupt identification register read only
          rd_data_comb <= ("1100" & iir_o);
          clr_int      <= "0100"; -- clear Transmitter Holding Register Empty

        when HMCR =>

          rd_data_comb <= regs_q(MCR);

        when HMSR =>

          rd_data_comb <= regs_q(MSR);

        when HSCR =>

          rd_data_comb <= regs_q(SCR);

        when others =>

          null;

      end case;

    end if;

  end process p_read_registers;

  -- synchronous part
  p_capture_registers : process (aclk, aresetn)
  begin

    if (aresetn = '0') then
      regs_q(RBR)     <= X"00";
      regs_q(IER)     <= X"00";
      regs_q(IIR)     <= X"01";
      regs_q(LCR)     <= X"00";
      regs_q(MCR)     <= X"00";
      regs_q(LSR)     <= X"60";
      regs_q(MSR)     <= X"00";
      regs_q(SCR)     <= X"00";
      regs_q(DLM + 8) <= X"00";
      regs_q(DLL + 8) <= X"00";
      trigger_level_q <= "00";
      tx_fifo_clr_q   <= '0';
      rx_fifo_clr_q   <= '0';
    elsif (rising_edge(aclk)) then
      regs_q          <= regs_next;
      trigger_level_q <= trigger_level_next;
      tx_fifo_clr_q   <= tx_fifo_clr_next;
      rx_fifo_clr_q   <= rx_fifo_clr_next;
    end if;

  end process p_capture_registers;

end architecture rtl;
