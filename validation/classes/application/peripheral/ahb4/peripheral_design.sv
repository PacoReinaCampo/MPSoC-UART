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
//              AMBA4 AHB-Lite Bus Interface                                  //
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

import peripheral_ahb4_pkg::*;

// Wrap the AHB4 UART with serial TX connected to RX for loopback tests.
module peripheral_design #(
  // Address and data widths. The UART wrapper ignores MEM_DEPTH.
  parameter HADDR_WIDTH = 32,
  parameter HDATA_WIDTH = 32,
  parameter MEM_DEPTH   = 64
) (
  // AHB4 bus with active-low HRESETn.
  input logic hclk,
  input logic hresetn,

  // Select the transfer and supply address, control and write data.
  input logic                   hsel,
  input logic [HADDR_WIDTH-1:0] haddr,
  input logic [            1:0] htrans,
  input logic                   hwrite,
  input logic [            2:0] hsize,
  input logic [            2:0] hburst,
  input logic [            3:0] hprot,
  input logic                   hmastlock,
  input logic [HDATA_WIDTH-1:0] hwdata,
  input logic                   hready,

  // Completion, response status and read data.
  output logic                   hreadyout,
  output logic                   hresp,
  output logic [HDATA_WIDTH-1:0] hrdata
);

  // Serial feedback path and interrupt status.
  logic uart_tx_rx_loopback;
  logic uart_event_o;

  // Feed the transmitted serial stream back to the receiver.
  peripheral_uart_ahb4 #(
    .HADDR_SIZE(HADDR_WIDTH),
    .HDATA_SIZE(HDATA_WIDTH)
  ) u_uart (
    .hreset_n (hresetn),
    .hclk     (hclk),
    .hsel     (hsel),
    .haddr    (haddr),
    .hwdata   (hwdata),
    .hrdata   (hrdata),
    .hwrite   (hwrite),
    .hsize    (hsize),
    .hburst   (hburst),
    .hprot    (hprot),
    .htrans   (htrans),
    .hmastlock(hmastlock),
    .hreadyout(hreadyout),
    .hready   (hready),
    .hresp    (hresp),
    .rx_i     (uart_tx_rx_loopback),
    .tx_o     (uart_tx_rx_loopback),
    .event_o  (uart_event_o)
  );

endmodule
