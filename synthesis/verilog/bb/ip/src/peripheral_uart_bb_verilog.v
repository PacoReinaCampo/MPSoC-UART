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
//              BB Bus Interface                                              //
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

module peripheral_uart_bb_verilog (
  // Common and peripheral signals
  output wire         irq_uart_rx,
  output wire         irq_uart_tx,
  output wire         uart_txd,
  input  wire         mclk,
  input  wire         puc_rst,
  input  wire         smclk_en,
  input  wire         uart_rxd,

  // BB slave interface
  output wire [ 15:0] s_bb_dout,
  input  wire [ 13:0] s_bb_addr,
  input  wire [ 15:0] s_bb_din,
  input  wire         s_bb_en,
  input  wire [  1:0] s_bb_we
);

  peripheral_uart_bb u_peripheral (
    .irq_uart_rx            (irq_uart_rx),
    .irq_uart_tx            (irq_uart_tx),
    .per_dout               (s_bb_dout),
    .uart_txd               (uart_txd),
    .mclk                   (mclk),
    .per_addr               (s_bb_addr),
    .per_din                (s_bb_din),
    .per_en                 (s_bb_en),
    .per_we                 (s_bb_we),
    .puc_rst                (puc_rst),
    .smclk_en               (smclk_en),
    .uart_rxd               (uart_rxd)
  );

endmodule
