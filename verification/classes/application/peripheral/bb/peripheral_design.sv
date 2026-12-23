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
//              MPSoC-UART Verification                                       //
//              Classes PERIPHERAL UART Design Wrapper                        //
//              UART Top-Level Loopback Wrapper                               //
//              openMSP430 BackBone Bus Interface                             //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 2022-2025 by the author(s)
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

import peripheral_bb_pkg::*;

// Wrap the Backbone UART with serial TX connected to RX for loopback tests.
module peripheral_design #(
  // Base address retained for compatibility with the bus model.
  parameter [14:0] BASE_ADDR = 15'h0080
) (
  // Backbone bus with active-high peripheral reset.
  output logic [BB_DATA_WIDTH-1:0] per_dout,
  input  logic                     mclk,
  input  logic [BB_ADDR_WIDTH-1:0] per_addr,
  input  logic [BB_DATA_WIDTH-1:0] per_din,
  input  logic                     per_en,
  input  logic [  BB_WE_WIDTH-1:0] per_we,
  input  logic                     puc_rst
);

  // Serial feedback path and interrupt status.
  logic uart_tx_rx_loopback;
  logic irq_uart_rx;
  logic irq_uart_tx;

  // Feed the transmitted serial stream back to the receiver.
  peripheral_uart_bb u_uart (
    .irq_uart_rx(irq_uart_rx),
    .irq_uart_tx(irq_uart_tx),
    .per_dout   (per_dout),
    .uart_txd   (uart_tx_rx_loopback),
    .mclk       (mclk),
    .per_addr   (per_addr),
    .per_din    (per_din),
    .per_en     (per_en),
    .per_we     (per_we),
    .puc_rst    (puc_rst),
    .smclk_en   (1'b1),
    .uart_rxd   (uart_tx_rx_loopback)
  );

endmodule
