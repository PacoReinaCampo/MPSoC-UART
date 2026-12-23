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
--              AMBA4 AHB-Lite Bus Interface                                  --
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
  use work.peripheral_ahb4_pkg.all;

-- UART with an AHB4 register interface.

entity peripheral_uart_ahb4 is
  generic (
    -- Bus widths used for address, data and control fields.
    HADDR_SIZE : integer := 32;
    HDATA_SIZE : integer := 32
  );
  port (
    -- AHB-Lite Slave Interface
    hreset_n  : in    std_logic;
    hclk      : in    std_logic;
    hsel      : in    std_logic;
    haddr     : in    std_logic_vector(HADDR_SIZE - 1 downto 0);
    hwdata    : in    std_logic_vector(HDATA_SIZE - 1 downto 0);
    hrdata    : out   std_logic_vector(HDATA_SIZE - 1 downto 0);
    hwrite    : in    std_logic;
    hsize     : in    std_logic_vector(2 downto 0);
    hburst    : in    std_logic_vector(2 downto 0);
    hprot     : in    std_logic_vector(3 downto 0);
    htrans    : in    std_logic_vector(1 downto 0);
    hmastlock : in    std_logic;
    hreadyout : out   std_logic;
    hready    : in    std_logic;
    hresp     : out   std_logic;

    -- UART signals
    rx_i    : in    std_logic; -- Receiver input
    tx_o    : out   std_logic; -- Transmitter output
    event_o : out   std_logic  -- Interrupt/event output
  );
end entity peripheral_uart_ahb4;

-- Connect the AHB4 register bank to transmit, receive and interrupt logic.

architecture rtl of peripheral_uart_ahb4 is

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

  -- AHB-Lite pipelined address phase registers
  signal ahb_valid_q : std_logic;
  signal ahb_write_q : std_logic;
  signal ahb_addr_q  : std_logic_vector(2 downto 0);

  -- Next and current UART register contents.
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
  signal cfg_div_i : std_logic_vector(15 downto 0);

  -- Receive FIFO payload and status.
  signal data_rx_fifo_i : std_logic_vector(8 downto 0);

begin

  ------------------------------------------------------------------------------
  -- Module Body
  ------------------------------------------------------------------------------

  -- Recover data and parity from the serial input.
  u_peripheral_uart_rx : peripheral_uart_rx
    port map (
      clk_i           => hclk,
      rstn_i          => hreset_n,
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
      clk_i           => hclk,
      rstn_i          => hreset_n,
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
      clk_i  => hclk,
      rstn_i => hreset_n,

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
      clk_i  => hclk,
      rstn_i => hreset_n,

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
      clk_i  => hclk,
      rstn_i => hreset_n,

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

  -- Native AHB-Lite Address Phase Latch
  p_ahb_address : process (hclk, hreset_n)
  begin

    if (hreset_n = '0') then
      ahb_valid_q <= '0';
      ahb_write_q <= '0';
      ahb_addr_q  <= (others => '0');
    elsif (rising_edge(hclk)) then
      if (hready = '1') then
        ahb_valid_q <= hsel and to_stdlogic((htrans = HTRANS_NONSEQ) or (htrans = HTRANS_SEQ));
        ahb_write_q <= hwrite;
        ahb_addr_q  <= haddr(4 downto 2);
      end if;
    end if;

  end process p_ahb_address;

  -- UART Registers

  -- register write and update logic (AHB Data Phase)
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

    if (ahb_valid_q = '1' and ahb_write_q = '1') then

      case (ahb_addr_q) is

        when HTHR =>

          -- either THR or DLL
          -- Divisor Latch Access Bit (DLAB)
          if (regs_q(LCR)(7) = '1') then
            regs_next(DLL + 8) <= hwdata(7 downto 0);
          else
            fifo_tx_data  <= hwdata(7 downto 0);
            fifo_tx_valid <= '1';
          end if;

        when HIER =>

          -- either IER or DLM
          -- Divisor Latch Access Bit (DLAB)
          if (regs_q(LCR)(7) = '1') then
            regs_next(DLM + 8) <= hwdata(7 downto 0);
          else
            regs_next(IER) <= hwdata(7 downto 0);
          end if;

        when HLCR =>

          regs_next(LCR) <= hwdata(7 downto 0);

        when HFCR =>

          -- write only register, fifo control register
          rx_fifo_clr_next   <= hwdata(1);
          tx_fifo_clr_next   <= hwdata(2);
          trigger_level_next <= hwdata(7 downto 6);

        when HMCR =>

          regs_next(MCR) <= hwdata(7 downto 0);

        when HSCR =>

          regs_next(SCR) <= hwdata(7 downto 0);

        when others =>

          null;

      end case;

    end if;

  end process p_write_registers;

  -- register read logic (AHB Data Phase)
  p_read_registers : process (all)
  begin

    hrdata        <= (others => '0');
    fifo_rx_ready <= '0';
    clr_int       <= (others => '0');

    if (ahb_valid_q = '1' and ahb_write_q = '0') then

      case (ahb_addr_q) is

        when HRBR =>

          -- either RBR or DLL
          -- Divisor Latch Access Bit (DLAB)
          if (regs_q(LCR)(7) = '1') then
            hrdata <= (std_logic_vector(to_unsigned(0, HDATA_SIZE - 8)) & regs_q(DLL + 8));
          else
            fifo_rx_ready <= '1';
            hrdata        <= (std_logic_vector(to_unsigned(0, HDATA_SIZE - 8)) & fifo_rx_data(7 downto 0));
            clr_int       <= "1000"; -- clear Received Data Available interrupt
          end if;

        when HLSR =>

          -- Line Status Register
          hrdata  <= (std_logic_vector(to_unsigned(0, HDATA_SIZE - 8)) & regs_q(LSR));
          clr_int <= "1100"; -- clear parity interrupt error

        when HLCR =>

          -- Line Control Register
          hrdata <= (std_logic_vector(to_unsigned(0, HDATA_SIZE - 8)) & regs_q(LCR));

        when HIER =>

          -- either IER or DLM
          -- Divisor Latch Access Bit (DLAB)
          if (regs_q(LCR)(7) = '1') then
            hrdata <= (std_logic_vector(to_unsigned(0, HDATA_SIZE - 8)) & regs_q(DLM + 8));
          else
            hrdata <= (std_logic_vector(to_unsigned(0, HDATA_SIZE - 8)) & regs_q(IER));
          end if;

        when HIIR =>

          -- interrupt identification register read only
          hrdata  <= (std_logic_vector(to_unsigned(0, HDATA_SIZE - 8)) & "1100" & iir_o);
          clr_int <= "0100"; -- clear Transmitter Holding Register Empty

        when HMCR =>

          hrdata <= (std_logic_vector(to_unsigned(0, HDATA_SIZE - 8)) & regs_q(MCR));

        when HMSR =>

          hrdata <= (std_logic_vector(to_unsigned(0, HDATA_SIZE - 8)) & regs_q(MSR));

        when HSCR =>

          hrdata <= (std_logic_vector(to_unsigned(0, HDATA_SIZE - 8)) & regs_q(SCR));

        when others =>

          null;

      end case;

    end if;

  end process p_read_registers;

  -- synchronous part
  p_capture_registers : process (hclk, hreset_n)
  begin

    if (hreset_n = '0') then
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
    elsif (rising_edge(hclk)) then
      regs_q          <= regs_next;
      trigger_level_q <= trigger_level_next;
      tx_fifo_clr_q   <= tx_fifo_clr_next;
      rx_fifo_clr_q   <= rx_fifo_clr_next;
    end if;

  end process p_capture_registers;

  -- Zero-wait-state AHB-Lite slave response
  hreadyout <= '1';
  hresp     <= HRESP_OKAY;

end architecture rtl;
