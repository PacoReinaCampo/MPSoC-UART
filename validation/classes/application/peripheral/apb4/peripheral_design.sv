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
//              AMBA4 APB4 Bus Interface                                      //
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

import peripheral_apb4_pkg::*;

module peripheral_design #(
  parameter MEM_DEPTH = 64
) (
  input  logic                  pclk,
  input  logic                  presetn,

  input  logic [PADDR_SIZE-1:0] paddr,
  input  logic [           2:0] pprot,
  input  logic                  psel,
  input  logic                  penable,
  input  logic                  pwrite,
  input  logic [PDATA_SIZE-1:0] pwdata,
  input  logic [PSTRB_SIZE-1:0] pstrb,

  output logic                  pready,
  output logic [PDATA_SIZE-1:0] prdata,
  output logic                  pslverr
);

  logic uart_tx_rx_loopback;
  logic uart_event_o;

  peripheral_uart_apb4 #(
    .APB_ADDR_WIDTH(12),
    .APB_DATA_WIDTH(PDATA_SIZE)
  ) dut_uart (
    .CLK    (pclk),
    .RSTN   (presetn),
    .PADDR  (paddr[11:0]),
    .PWDATA (pwdata),
    .PWRITE (pwrite),
    .PSEL   (psel),
    .PENABLE(penable),
    .PRDATA (prdata),
    .PREADY (pready),
    .PSLVERR(pslverr),
    .rx_i   (uart_tx_rx_loopback),
    .tx_o   (uart_tx_rx_loopback),
    .event_o(uart_event_o)
  );

endmodule
