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
//              AHB4 Bus Interface                                            //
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

module peripheral_uart_ahb4_verilog (
  // Common and peripheral signals
  input  wire         HRESETn,
  input  wire         HCLK,
  input  wire         rx_i,
  output wire         tx_o,
  output wire         event_o,

  // AHB4 slave interface
  input  wire [ 31:0] s_ahb4_haddr,
  input  wire         s_ahb4_hsel,
  input  wire [ 31:0] s_ahb4_hwdata,
  output wire [ 31:0] s_ahb4_hrdata,
  input  wire         s_ahb4_hwrite,
  input  wire [  2:0] s_ahb4_hsize,
  input  wire [  2:0] s_ahb4_hburst,
  input  wire [  3:0] s_ahb4_hprot,
  input  wire [  1:0] s_ahb4_htrans,
  input  wire         s_ahb4_hmastlock,
  input  wire         s_ahb4_hready,
  output wire         s_ahb4_hreadyout,
  output wire         s_ahb4_hresp
);

  peripheral_uart_ahb4 u_peripheral (
    .HADDR                  (s_ahb4_haddr),
    .HRESETn                (HRESETn),
    .HCLK                   (HCLK),
    .HSEL                   (s_ahb4_hsel),
    .HWDATA                 (s_ahb4_hwdata),
    .HRDATA                 (s_ahb4_hrdata),
    .HWRITE                 (s_ahb4_hwrite),
    .HSIZE                  (s_ahb4_hsize),
    .HBURST                 (s_ahb4_hburst),
    .HPROT                  (s_ahb4_hprot),
    .HTRANS                 (s_ahb4_htrans),
    .HMASTLOCK              (s_ahb4_hmastlock),
    .HREADY                 (s_ahb4_hready),
    .HREADYOUT              (s_ahb4_hreadyout),
    .HRESP                  (s_ahb4_hresp),
    .rx_i                   (rx_i),
    .tx_o                   (tx_o),
    .event_o                (event_o)
  );

endmodule
