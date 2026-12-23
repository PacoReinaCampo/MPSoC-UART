////////////////////////////////////////////////////////////////////////////////
//                                            __ _      _     _               //
//                                           / _(_)    | |   | |              //
//                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              //
//               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              //
//              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              //
//               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              //
//                  | |                                                       //
//                  |_|                                                       //
//                                                                            //
//                                                                            //
//              Peripheral-UART for MPSoC                                     //
//              Universal Asynchronous Receiver-Transmitter for MPSoC         //
//              AMBA4 AHB-Lite Bus Interface                                  //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 2018-2019 by the author(s)
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.
//
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

// Connect the AHB4 bus to the UART register bank and serial datapath.
module peripheral_uart_ahb4 #(
  // AHB address and data widths in bits.
  parameter HADDR_SIZE = 32,
  parameter HDATA_SIZE = 32
) (
  // AHB-Lite Slave Interface
  input  logic                  hreset_n,
  input  logic                  hclk,
  input  logic                  hsel,
  input  logic [HADDR_SIZE-1:0] haddr,
  input  logic [HDATA_SIZE-1:0] hwdata,
  output logic [HDATA_SIZE-1:0] hrdata,
  input  logic                  hwrite,
  input  logic [           2:0] hsize,
  input  logic [           2:0] hburst,
  input  logic [           3:0] hprot,
  input  logic [           1:0] htrans,
  input  logic                  hmastlock,
  output logic                  hreadyout,
  input  logic                  hready,
  output logic                  hresp,

  // UART signals
  input  logic rx_i,    // Receiver input
  output logic tx_o,    // Transmitter output
  output logic event_o  // Interrupt/event output
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // register addresses
  parameter RBR = 3'h0;
  parameter THR = 3'h0;
  parameter DLL = 3'h0;
  parameter IER = 3'h1;
  parameter DLM = 3'h1;
  parameter IIR = 3'h2;
  parameter FCR = 3'h2;
  parameter LCR = 3'h3;
  parameter MCR = 3'h4;
  parameter LSR = 3'h5;
  parameter MSR = 3'h6;
  parameter SCR = 3'h7;

  parameter TX_FIFO_DEPTH = 16;  // in bytes
  parameter RX_FIFO_DEPTH = 16;  // in bytes

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // AHB-Lite pipelined address phase registers
  logic       ahb_valid_q;
  logic       ahb_write_q;
  logic [2:0] ahb_addr_q;

  // Registered values and pending updates for the UART register bank.
  logic [7:0] regs_q          [0:9];
  logic [7:0] regs_d          [0:9];
  logic [1:0] trigger_level_d;
  logic [1:0] trigger_level_q;

  // receive buffer register, read only
  logic [7:0] rx_data;
  logic       parity_error;
  logic [3:0] iir_o;
  logic [3:0] clr_int;

  // tx flow control
  logic tx_ready;

  // rx flow control
  logic rx_valid;

  // Staged and registered FIFO clear requests.
  logic tx_fifo_clr_d;
  logic tx_fifo_clr_q;
  logic rx_fifo_clr_d;
  logic rx_fifo_clr_q;

  // Valid and ready handshakes between the transmit and receive queues.
  logic fifo_tx_valid;
  logic tx_valid;
  logic fifo_rx_valid;
  logic fifo_rx_ready;
  logic rx_ready;

  // Payload buses between serial logic and FIFO storage.
  logic [7:0] fifo_tx_data;
  logic [8:0] fifo_rx_data;

  // Serial payload and queue occupancy counters.
  logic [                    7:0] tx_data;
  logic [$clog2(TX_FIFO_DEPTH):0] tx_elements;
  logic [$clog2(RX_FIFO_DEPTH):0] rx_elements;

  // Index for copying the UART register bank.
  integer i;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Sample serial data and deliver received bytes with parity status.
  peripheral_uart_rx u_uart_rx (
    .clk_i          (hclk),
    .rstn_i         (hreset_n),
    .rx_i           (rx_i),
    .cfg_en_i       (1'b1),
    .cfg_div_i      ({regs_q[DLM+'d8], regs_q[DLL+'d8]}),
    .cfg_parity_en_i(regs_q[LCR][3]),
    .cfg_bits_i     (regs_q[LCR][1:0]),
    .busy_o         (),
    .err_o          (parity_error),
    .err_clr_i      (rx_valid & rx_ready),
    .rx_data_o      (rx_data),
    .rx_valid_o     (rx_valid),
    .rx_ready_i     (rx_ready)
  );

  // Serialize the next available byte using the programmed frame format.
  peripheral_uart_tx u_uart_tx (
    .clk_i          (hclk),
    .rstn_i         (hreset_n),
    .tx_o           (tx_o),
    .busy_o         (),
    .cfg_en_i       (1'b1),
    .cfg_div_i      ({regs_q[DLM+'d8], regs_q[DLL+'d8]}),
    .cfg_parity_en_i(regs_q[LCR][3]),
    .cfg_bits_i     (regs_q[LCR][1:0]),
    .cfg_stop_bits_i(regs_q[LCR][2]),

    .tx_data_i (tx_data),
    .tx_valid_i(tx_valid),
    .tx_ready_o(tx_ready)
  );

  // Buffer received bytes and their error indication until read.
  peripheral_uart_fifo #(
    .DATA_WIDTH  (9),
    .BUFFER_DEPTH(RX_FIFO_DEPTH)
  ) u_uart_rx_fifo (
    .clk_i (hclk),
    .rstn_i(hreset_n),

    .clr_i(rx_fifo_clr_q),

    .elements_o(rx_elements),

    .data_o (fifo_rx_data),
    .valid_o(fifo_rx_valid),
    .ready_i(fifo_rx_ready),

    .valid_i(rx_valid),
    .data_i ({parity_error, rx_data}),
    .ready_o(rx_ready)
  );

  // Buffer software writes while serial transmission is busy.
  peripheral_uart_fifo #(
    .DATA_WIDTH  (8),
    .BUFFER_DEPTH(TX_FIFO_DEPTH)
  ) u_uart_tx_fifo (
    .clk_i (hclk),
    .rstn_i(hreset_n),

    .clr_i(tx_fifo_clr_q),

    .elements_o(tx_elements),

    .data_o (tx_data),
    .valid_o(tx_valid),
    .ready_i(tx_ready),

    .valid_i(fifo_tx_valid),
    .data_i (fifo_tx_data),
    .ready_o()
  );

  // Select interrupt requests using FIFO levels and enabled causes.
  peripheral_uart_interrupt #(
    .TX_FIFO_DEPTH(TX_FIFO_DEPTH),
    .RX_FIFO_DEPTH(RX_FIFO_DEPTH)
  ) u_uart_interrupt (
    .clk_i (hclk),
    .rstn_i(hreset_n),

    .ier_i(regs_q[IER][2:0]),  // interrupt enable register
    .rda_i(regs_d[LSR][0]),    // receiver data available
    .cti_i(1'b0),              // character timeout indication

    .error_i        (regs_d[LSR][2]),
    .rx_elements_i  (rx_elements),
    .tx_elements_i  (tx_elements),
    .trigger_level_i(trigger_level_q),

    .clr_int_i(clr_int),  // one hot

    .interrupt_o(event_o),
    .iir_o      (iir_o)
  );

  // Native AHB-Lite Address Phase Latch
  always @(posedge hclk, negedge hreset_n) begin : p_address_phase
    if (~hreset_n) begin
      ahb_valid_q <= 1'b0;
      ahb_write_q <= 1'b0;
      ahb_addr_q  <= 3'b000;
    end else if (hready) begin
      ahb_valid_q <= hsel &&
        ((htrans == peripheral_ahb4_pkg::HTRANS_NONSEQ) || (htrans == peripheral_ahb4_pkg::HTRANS_SEQ));
      ahb_write_q <= hwrite;
      ahb_addr_q <= haddr[4:2];
    end
  end

  // UART Registers

  // register write and update logic (AHB Data Phase)
  always @(*) begin : p_register_write
    for (i = 0; i < 10; i = i + 1) begin
      regs_d[i] = regs_q[i];
    end
    trigger_level_d = trigger_level_q;
    fifo_tx_valid   = 1'b0;
    fifo_tx_data    = 8'h00;
    tx_fifo_clr_d   = 1'b0;  // self clearing
    rx_fifo_clr_d   = 1'b0;  // self clearing
    // rx status
    regs_d[LSR][0]  = fifo_rx_valid;  // rx fifo has data
    // parity error on receiving part has occurred
    regs_d[LSR][2]  = fifo_rx_valid & fifo_rx_data[8];  // parity error is detected when element is retrieved
    // tx status register
    regs_d[LSR][5]  = ~(|tx_elements);  // fifo is empty
    regs_d[LSR][6]  = tx_ready & ~(|tx_elements);  // shift register and fifo are empty
    if (ahb_valid_q && ahb_write_q) begin
      case (ahb_addr_q)
        THR: begin  // either THR or DLL
          if (regs_q[LCR][7]) begin  // Divisor Latch Access Bit (DLAB)
            regs_d[DLL+'d8] = hwdata[7:0];
          end else begin
            fifo_tx_data  = hwdata[7:0];
            fifo_tx_valid = 1'b1;
          end
        end
        IER: begin  // either IER or DLM
          if (regs_q[LCR][7]) begin  // Divisor Latch Access Bit (DLAB)
            regs_d[DLM+'d8] = hwdata[7:0];
          end else begin
            regs_d[IER] = hwdata[7:0];
          end
        end
        LCR: begin
          regs_d[LCR] = hwdata[7:0];
        end
        FCR: begin  // write only register, fifo control register
          rx_fifo_clr_d   = hwdata[1];
          tx_fifo_clr_d   = hwdata[2];
          trigger_level_d = hwdata[7:6];
        end
        MCR: begin
          regs_d[MCR] = hwdata[7:0];
        end
        SCR: begin
          regs_d[SCR] = hwdata[7:0];
        end
        default: begin
        end
      endcase
    end
  end

  // register read logic (AHB Data Phase)
  always @(*) begin : p_register_read
    hrdata        = {HDATA_SIZE{1'b0}};
    fifo_rx_ready = 1'b0;
    clr_int       = 4'b0;
    if (ahb_valid_q && !ahb_write_q) begin
      case (ahb_addr_q)
        RBR: begin  // either RBR or DLL
          if (regs_q[LCR][7]) begin  // Divisor Latch Access Bit (DLAB)
            hrdata = {{(HDATA_SIZE - 8) {1'b0}}, regs_q[DLL+'d8]};
          end else begin
            fifo_rx_ready = 1'b1;
            hrdata        = {{(HDATA_SIZE - 8) {1'b0}}, fifo_rx_data[7:0]};
            clr_int       = 4'b1000;  // clear Received Data Available interrupt
          end
        end
        LSR: begin  // Line Status Register
          hrdata  = {{(HDATA_SIZE - 8) {1'b0}}, regs_q[LSR]};
          clr_int = 4'b1100;  // clear parity interrupt error
        end
        LCR: begin  // Line Control Register
          hrdata = {{(HDATA_SIZE - 8) {1'b0}}, regs_q[LCR]};
        end
        IER: begin  // either IER or DLM
          if (regs_q[LCR][7]) begin  // Divisor Latch Access Bit (DLAB)
            hrdata = {{(HDATA_SIZE - 8) {1'b0}}, regs_q[DLM+'d8]};
          end else begin
            hrdata = {{(HDATA_SIZE - 8) {1'b0}}, regs_q[IER]};
          end
        end
        IIR: begin  // interrupt identification register read only
          hrdata  = {{(HDATA_SIZE - 8) {1'b0}}, 1'b1, 1'b1, 2'b0, iir_o};
          clr_int = 4'b0100;  // clear Transmitter Holding Register Empty
        end
        MCR: begin
          hrdata = {{(HDATA_SIZE - 8) {1'b0}}, regs_q[MCR]};
        end
        MSR: begin
          hrdata = {{(HDATA_SIZE - 8) {1'b0}}, regs_q[MSR]};
        end
        SCR: begin
          hrdata = {{(HDATA_SIZE - 8) {1'b0}}, regs_q[SCR]};
        end
        default: begin
        end
      endcase
    end
  end

  // synchronous part
  always @(posedge hclk, negedge hreset_n) begin : p_register_bank
    if (~hreset_n) begin
      regs_q[RBR]     <= 8'h00;
      regs_q[IER]     <= 8'h00;
      regs_q[IIR]     <= 8'h01;
      regs_q[LCR]     <= 8'h00;
      regs_q[MCR]     <= 8'h00;
      regs_q[LSR]     <= 8'h60;
      regs_q[MSR]     <= 8'h00;
      regs_q[SCR]     <= 8'h00;
      regs_q[DLM+'d8] <= 8'h00;
      regs_q[DLL+'d8] <= 8'h00;
      trigger_level_q <= 2'b00;
      tx_fifo_clr_q   <= 1'b0;
      rx_fifo_clr_q   <= 1'b0;
    end else begin
      for (i = 0; i < 10; i = i + 1) begin
        regs_q[i] <= regs_d[i];
      end
      trigger_level_q <= trigger_level_d;
      tx_fifo_clr_q   <= tx_fifo_clr_d;
      rx_fifo_clr_q   <= rx_fifo_clr_d;
    end
  end

  // Zero-wait-state AHB-Lite slave response
  assign hreadyout = 1'b1;
  assign hresp     = peripheral_ahb4_pkg::HRESP_OKAY;
endmodule
