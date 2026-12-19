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
//              TileLink Bus Interface                                        //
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

module peripheral_uart_tl #(
  parameter TL_AW    = 32,
  parameter TL_DW    = 32,
  parameter TL_SRCW  = 8,
  parameter TL_SINKW = 1,
  parameter TL_DBW   = TL_DW / 8,
  parameter TL_SZW   = 2
) (
  // Global Signals
  input  logic                clk_i,
  input  logic                rstn_i,

  // TileLink Channel A (Request)
  input  logic [         2:0] a_opcode_i,
  input  logic [         2:0] a_param_i,
  input  logic [TL_SZW  -1:0] a_size_i,
  input  logic [TL_SRCW -1:0] a_source_i,
  input  logic [TL_AW   -1:0] a_address_i,
  input  logic [TL_DBW  -1:0] a_mask_i,
  input  logic [TL_DW   -1:0] a_data_i,
  input  logic                a_corrupt_i,
  input  logic                a_valid_i,
  output logic                a_ready_o,

  // TileLink Channel D (Response)
  output logic [         2:0] d_opcode_o,
  output logic [         1:0] d_param_o,
  output logic [TL_SZW  -1:0] d_size_o,
  output logic [TL_SRCW -1:0] d_source_o,
  output logic [TL_SINKW-1:0] d_sink_o,
  output logic                d_denied_o,
  output logic [TL_DW   -1:0] d_data_o,
  output logic                d_corrupt_o,
  output logic                d_valid_o,
  input  logic                d_ready_i,

  // UART Signals
  input  logic                rx_i,    // Receiver input
  output logic                tx_o,    // Transmitter output
  output logic                event_o  // Interrupt/event output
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

  // TileLink Channel D Response Registers
  logic [         2:0] d_opcode_q;
  logic [         1:0] d_param_q;
  logic [TL_SZW  -1:0] d_size_q;
  logic [TL_SRCW -1:0] d_source_q;
  logic [TL_SINKW-1:0] d_sink_q;
  logic                d_denied_q;
  logic [TL_DW   -1:0] d_data_q;
  logic                d_corrupt_q;
  logic                d_valid_q;

  logic                tl_req_fire;
  logic                tl_is_put;
  logic                tl_is_get;
  logic                tl_valid_op;
  logic                tl_wr_en;
  logic                tl_rd_en;
  logic [         2:0] register_adr;
  logic [         7:0] rd_data_comb;

  // UART Core Signals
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
    .clk_i          (clk_i),
    .rstn_i         (rstn_i),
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
    .clk_i          (clk_i),
    .rstn_i         (rstn_i),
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
    .clk_i (clk_i),
    .rstn_i(rstn_i),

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
    .clk_i (clk_i),
    .rstn_i(rstn_i),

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
    .clk_i (clk_i),
    .rstn_i(rstn_i),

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

  // Native TileLink TL-UL Handshake & Decode
  assign a_ready_o    = ~d_valid_q;
  assign tl_req_fire  = a_valid_i && a_ready_o;
  assign tl_is_put    = (a_opcode_i == peripheral_tl_pkg::TL_A_PUT_FULL_DATA) || (a_opcode_i == peripheral_tl_pkg::TL_A_PUT_PARTIAL_DATA);
  assign tl_is_get    = (a_opcode_i == peripheral_tl_pkg::TL_A_GET);
  assign tl_valid_op  = tl_is_put || tl_is_get;
  assign tl_wr_en     = tl_req_fire && ~a_corrupt_i && tl_is_put && a_mask_i[0];
  assign tl_rd_en     = tl_req_fire && ~a_corrupt_i && tl_is_get;
  assign register_adr = a_address_i[4:2];

  assign d_opcode_o   = d_opcode_q;
  assign d_param_o    = d_param_q;
  assign d_size_o     = d_size_q;
  assign d_source_o   = d_source_q;
  assign d_sink_o     = d_sink_q;
  assign d_denied_o   = d_denied_q;
  assign d_data_o     = d_data_q;
  assign d_corrupt_o  = d_corrupt_q;
  assign d_valid_o    = d_valid_q;

  always @(posedge clk_i, negedge rstn_i) begin
    if (~rstn_i) begin
      d_opcode_q  <= peripheral_tl_pkg::TL_D_ACCESS_ACK;
      d_param_q   <= 2'b00;
      d_size_q    <= {TL_SZW{1'b0}};
      d_source_q  <= {TL_SRCW{1'b0}};
      d_sink_q    <= {TL_SINKW{1'b0}};
      d_denied_q  <= 1'b0;
      d_data_q    <= {TL_DW{1'b0}};
      d_corrupt_q <= 1'b0;
      d_valid_q   <= 1'b0;
    end else begin
      if (tl_req_fire) begin
        d_opcode_q  <= tl_is_get ? peripheral_tl_pkg::TL_D_ACCESS_ACK_DATA : peripheral_tl_pkg::TL_D_ACCESS_ACK;
        d_param_q   <= 2'b00;
        d_size_q    <= a_size_i;
        d_source_q  <= a_source_i;
        d_sink_q    <= {TL_SINKW{1'b0}};
        d_denied_q  <= a_corrupt_i || ~tl_valid_op;
        d_corrupt_q <= tl_is_get && (a_corrupt_i || ~tl_valid_op);
        d_data_q    <= tl_rd_en ? {{(TL_DW - 8) {1'b0}}, rd_data_comb} : {TL_DW{1'b0}};
        d_valid_q   <= 1'b1;
      end else if (d_valid_q && d_ready_i) begin
        d_valid_q <= 1'b0;
      end
    end
  end

  // UART Registers

  // register write and update logic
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
    if (tl_wr_en) begin
      case (register_adr)
        THR: begin  // either THR or DLL
          if (regs_q[LCR][7]) begin  // Divisor Latch Access Bit (DLAB)
            regs_n[DLL+'d8] = a_data_i[7:0];
          end else begin
            fifo_tx_data  = a_data_i[7:0];
            fifo_tx_valid = 1'b1;
          end
        end
        IER: begin  // either IER or DLM
          if (regs_q[LCR][7]) begin  // Divisor Latch Access Bit (DLAB)
            regs_n[DLM+'d8] = a_data_i[7:0];
          end else begin
            regs_n[IER] = a_data_i[7:0];
          end
        end
        LCR: begin
          regs_n[LCR] = a_data_i[7:0];
        end
        FCR: begin  // write only register, fifo control register
          rx_fifo_clr_n   = a_data_i[1];
          tx_fifo_clr_n   = a_data_i[2];
          trigger_level_n = a_data_i[7:6];
        end
        MCR: begin
          regs_n[MCR] = a_data_i[7:0];
        end
        SCR: begin
          regs_n[SCR] = a_data_i[7:0];
        end
        default: begin
        end
      endcase
    end
  end

  // register read logic
  always @(*) begin
    rd_data_comb  = 8'h00;
    fifo_rx_ready = 1'b0;
    clr_int       = 4'b0;
    if (tl_rd_en) begin
      case (register_adr)
        RBR: begin  // either RBR or DLL
          if (regs_q[LCR][7]) begin  // Divisor Latch Access Bit (DLAB)
            rd_data_comb = regs_q[DLL+'d8];
          end else begin
            fifo_rx_ready = 1'b1;
            rd_data_comb  = fifo_rx_data[7:0];
            clr_int       = 4'b1000;  // clear Received Data Available interrupt
          end
        end
        LSR: begin  // Line Status Register
          rd_data_comb = regs_q[LSR];
          clr_int      = 4'b1100;  // clear parity interrupt error
        end
        LCR: begin  // Line Control Register
          rd_data_comb = regs_q[LCR];
        end
        IER: begin  // either IER or DLM
          if (regs_q[LCR][7]) begin  // Divisor Latch Access Bit (DLAB)
            rd_data_comb = regs_q[DLM+'d8];
          end else begin
            rd_data_comb = regs_q[IER];
          end
        end
        IIR: begin  // interrupt identification register read only
          rd_data_comb = {1'b1, 1'b1, 2'b0, IIR_o};
          clr_int      = 4'b0100;  // clear Transmitter Holding Register Empty
        end
        MCR: begin
          rd_data_comb = regs_q[MCR];
        end
        MSR: begin
          rd_data_comb = regs_q[MSR];
        end
        SCR: begin
          rd_data_comb = regs_q[SCR];
        end
        default: begin
        end
      endcase
    end
  end

  // synchronous part
  always @(posedge clk_i, negedge rstn_i) begin
    if (~rstn_i) begin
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
endmodule
