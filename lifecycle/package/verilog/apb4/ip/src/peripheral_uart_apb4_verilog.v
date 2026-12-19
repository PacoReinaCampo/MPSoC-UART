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
//              APB4 Bus Interface                                            //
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

module peripheral_uart_apb4_verilog (
  // Common and peripheral signals
  input  wire         CLK,
  input  wire         RSTN,
  input  wire         rx_i,
  output wire         tx_o,
  output wire         event_o,

  // APB4 slave interface
  input  wire [ 31:0] s_apb4_paddr,
  input  wire [ 31:0] s_apb4_pwdata,
  input  wire         s_apb4_pwrite,
  input  wire         s_apb4_psel,
  input  wire         s_apb4_penable,
  output wire [ 31:0] s_apb4_prdata,
  output wire         s_apb4_pready,
  output wire         s_apb4_pslverr
);

  peripheral_uart_apb4 u_peripheral (
    .CLK                    (CLK),
    .RSTN                   (RSTN),
    .PADDR                  (s_apb4_paddr[11:0]),
    .PWDATA                 (s_apb4_pwdata),
    .PWRITE                 (s_apb4_pwrite),
    .PSEL                   (s_apb4_psel),
    .PENABLE                (s_apb4_penable),
    .PRDATA                 (s_apb4_prdata),
    .PREADY                 (s_apb4_pready),
    .PSLVERR                (s_apb4_pslverr),
    .rx_i                   (rx_i),
    .tx_o                   (tx_o),
    .event_o                (event_o)
  );

endmodule
