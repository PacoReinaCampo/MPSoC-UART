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

module peripheral_uart_ahb4 #(
  parameter HADDR_SIZE = 32,
  parameter HDATA_SIZE = 32
) (
  // AHB-Lite Slave Interface
  input  logic                  HRESETn,
  input  logic                  HCLK,
  input  logic                  HSEL,
  input  logic [HADDR_SIZE-1:0] HADDR,
  input  logic [HDATA_SIZE-1:0] HWDATA,
  output logic [HDATA_SIZE-1:0] HRDATA,
  input  logic                  HWRITE,
  input  logic [           2:0] HSIZE,
  input  logic [           2:0] HBURST,
  input  logic [           3:0] HPROT,
  input  logic [           1:0] HTRANS,
  input  logic                  HMASTLOCK,
  output logic                  HREADYOUT,
  input  logic                  HREADY,
  output logic                  HRESP,

  // UART signals
  input  logic rx_i,    // Receiver input
  output logic tx_o,    // Transmitter output
  output logic event_o  // Interrupt/event output
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // register addresses
  parameter RBR = 3'h0, THR = 3'h0, DLL = 3'h0, IER = 3'h1, DLM = 3'h1, IIR = 3'h2;
  parameter FCR = 3'h2, LCR = 3'h3, MCR = 3'h4, LSR = 3'h5, MSR = 3'h6, SCR = 3'h7;

  parameter TX_FIFO_DEPTH = 16;  // in bytes
  parameter RX_FIFO_DEPTH = 16;  // in bytes

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // AHB-Lite pipelined address phase registers
  logic       ahb_valid_q;
  logic       ahb_write_q;
  logic [2:0] ahb_addr_q;

  logic [7:0] regs_q          [0:9];
  logic [7:0] regs_n          [0:9];
  logic [1:0] trigger_level_n, trigger_level_q;

  // receive buffer register, read only
  logic [7:0] rx_data;
  logic       parity_error;
  logic [3:0] IIR_o;
  logic [3:0] clr_int;

  // tx flow control
  logic       tx_ready;

  // rx flow control
  logic       rx_valid;

  logic tx_fifo_clr_n, tx_fifo_clr_q;
  logic rx_fifo_clr_n, rx_fifo_clr_q;

  logic                           fifo_tx_valid;
  logic                           tx_valid;
  logic                           fifo_rx_valid;
  logic                           fifo_rx_ready;
  logic                           rx_ready;

  logic [                    7:0] fifo_tx_data;
  logic [                    8:0] fifo_rx_data;

  logic [                    7:0] tx_data;
  logic [$clog2(TX_FIFO_DEPTH):0] tx_elements;
  logic [$clog2(RX_FIFO_DEPTH):0] rx_elements;

  integer                         i;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  peripheral_uart_rx peripheral_uart_rx_i (
    .clk_i          (HCLK),
    .rstn_i         (HRESETn),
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

  peripheral_uart_tx peripheral_uart_tx_i (
    .clk_i          (HCLK),
    .rstn_i         (HRESETn),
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

  peripheral_uart_fifo #(
    .DATA_WIDTH  (9),
    .BUFFER_DEPTH(RX_FIFO_DEPTH)
  ) uart_rx_fifo_i (
    .clk_i (HCLK),
    .rstn_i(HRESETn),

    .clr_i(rx_fifo_clr_q),

    .elements_o(rx_elements),

    .data_o (fifo_rx_data),
    .valid_o(fifo_rx_valid),
    .ready_i(fifo_rx_ready),

    .valid_i(rx_valid),
    .data_i ({parity_error, rx_data}),
    .ready_o(rx_ready)
  );

  peripheral_uart_fifo #(
    .DATA_WIDTH  (8),
    .BUFFER_DEPTH(TX_FIFO_DEPTH)
  ) uart_tx_fifo_i (
    .clk_i (HCLK),
    .rstn_i(HRESETn),

    .clr_i(tx_fifo_clr_q),

    .elements_o(tx_elements),

    .data_o (tx_data),
    .valid_o(tx_valid),
    .ready_i(tx_ready),

    .valid_i(fifo_tx_valid),
    .data_i (fifo_tx_data),
    .ready_o()
  );

  peripheral_uart_interrupt #(
    .TX_FIFO_DEPTH(TX_FIFO_DEPTH),
    .RX_FIFO_DEPTH(RX_FIFO_DEPTH)
  ) peripheral_uart_interrupt_i (
    .clk_i (HCLK),
    .rstn_i(HRESETn),

    .IER_i(regs_q[IER][2:0]),  // interrupt enable register
    .RDA_i(regs_n[LSR][0]),    // receiver data available
    .CTI_i(1'b0),              // character timeout indication

    .error_i        (regs_n[LSR][2]),
    .rx_elements_i  (rx_elements),
    .tx_elements_i  (tx_elements),
    .trigger_level_i(trigger_level_q),

    .clr_int_i(clr_int),  // one hot

    .interrupt_o(event_o),
    .IIR_o      (IIR_o)
  );

  // Native AHB-Lite Address Phase Latch
  always @(posedge HCLK, negedge HRESETn) begin
    if (~HRESETn) begin
      ahb_valid_q <= 1'b0;
      ahb_write_q <= 1'b0;
      ahb_addr_q  <= 3'b000;
    end else if (HREADY) begin
      ahb_valid_q <= HSEL && ((HTRANS == peripheral_ahb4_pkg::HTRANS_NONSEQ) || (HTRANS == peripheral_ahb4_pkg::HTRANS_SEQ));
      ahb_write_q <= HWRITE;
      ahb_addr_q  <= HADDR[4:2];
    end
  end

  // UART Registers

  // register write and update logic (AHB Data Phase)
  always @(*) begin
    for (i = 0; i < 10; i = i + 1) begin
      regs_n[i] = regs_q[i];
    end
    trigger_level_n = trigger_level_q;
    fifo_tx_valid   = 1'b0;
    fifo_tx_data    = 8'h00;
    tx_fifo_clr_n   = 1'b0;  // self clearing
    rx_fifo_clr_n   = 1'b0;  // self clearing
    // rx status
    regs_n[LSR][0]  = fifo_rx_valid;  // rx fifo has data
    // parity error on receiving part has occurred
    regs_n[LSR][2]  = fifo_rx_valid & fifo_rx_data[8];  // parity error is detected when element is retrieved
    // tx status register
    regs_n[LSR][5]  = ~(|tx_elements);  // fifo is empty
    regs_n[LSR][6]  = tx_ready & ~(|tx_elements);  // shift register and fifo are empty
    if (ahb_valid_q && ahb_write_q) begin
      case (ahb_addr_q)
        THR: begin  // either THR or DLL
          if (regs_q[LCR][7]) begin  // Divisor Latch Access Bit (DLAB)
            regs_n[DLL+'d8] = HWDATA[7:0];
          end else begin
            fifo_tx_data  = HWDATA[7:0];
            fifo_tx_valid = 1'b1;
          end
        end
        IER: begin  // either IER or DLM
          if (regs_q[LCR][7]) begin  // Divisor Latch Access Bit (DLAB)
            regs_n[DLM+'d8] = HWDATA[7:0];
          end else begin
            regs_n[IER] = HWDATA[7:0];
          end
        end
        LCR: begin
          regs_n[LCR] = HWDATA[7:0];
        end
        FCR: begin  // write only register, fifo control register
          rx_fifo_clr_n   = HWDATA[1];
          tx_fifo_clr_n   = HWDATA[2];
          trigger_level_n = HWDATA[7:6];
        end
        MCR: begin
          regs_n[MCR] = HWDATA[7:0];
        end
        SCR: begin
          regs_n[SCR] = HWDATA[7:0];
        end
        default: begin
        end
      endcase
    end
  end

  // register read logic (AHB Data Phase)
  always @(*) begin
    HRDATA        = {HDATA_SIZE{1'b0}};
    fifo_rx_ready = 1'b0;
    clr_int       = 4'b0;
    if (ahb_valid_q && !ahb_write_q) begin
      case (ahb_addr_q)
        RBR: begin  // either RBR or DLL
          if (regs_q[LCR][7]) begin  // Divisor Latch Access Bit (DLAB)
            HRDATA = {{(HDATA_SIZE - 8) {1'b0}}, regs_q[DLL+'d8]};
          end else begin
            fifo_rx_ready = 1'b1;
            HRDATA        = {{(HDATA_SIZE - 8) {1'b0}}, fifo_rx_data[7:0]};
            clr_int       = 4'b1000;  // clear Received Data Available interrupt
          end
        end
        LSR: begin  // Line Status Register
          HRDATA  = {{(HDATA_SIZE - 8) {1'b0}}, regs_q[LSR]};
          clr_int = 4'b1100;  // clear parity interrupt error
        end
        LCR: begin  // Line Control Register
          HRDATA = {{(HDATA_SIZE - 8) {1'b0}}, regs_q[LCR]};
        end
        IER: begin  // either IER or DLM
          if (regs_q[LCR][7]) begin  // Divisor Latch Access Bit (DLAB)
            HRDATA = {{(HDATA_SIZE - 8) {1'b0}}, regs_q[DLM+'d8]};
          end else begin
            HRDATA = {{(HDATA_SIZE - 8) {1'b0}}, regs_q[IER]};
          end
        end
        IIR: begin  // interrupt identification register read only
          HRDATA  = {{(HDATA_SIZE - 8) {1'b0}}, 1'b1, 1'b1, 2'b0, IIR_o};
          clr_int = 4'b0100;  // clear Transmitter Holding Register Empty
        end
        MCR: begin
          HRDATA = {{(HDATA_SIZE - 8) {1'b0}}, regs_q[MCR]};
        end
        MSR: begin
          HRDATA = {{(HDATA_SIZE - 8) {1'b0}}, regs_q[MSR]};
        end
        SCR: begin
          HRDATA = {{(HDATA_SIZE - 8) {1'b0}}, regs_q[SCR]};
        end
        default: begin
        end
      endcase
    end
  end

  // synchronous part
  always @(posedge HCLK, negedge HRESETn) begin
    if (~HRESETn) begin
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
        regs_q[i] <= regs_n[i];
      end
      trigger_level_q <= trigger_level_n;
      tx_fifo_clr_q   <= tx_fifo_clr_n;
      rx_fifo_clr_q   <= rx_fifo_clr_n;
    end
  end

  // Zero-wait-state AHB-Lite slave response
  assign HREADYOUT = 1'b1;
  assign HRESP     = peripheral_ahb4_pkg::HRESP_OKAY;
endmodule
