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
//              Wishbone Bus Interface                                        //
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

module peripheral_uart_wb_verilog (
  // Common and peripheral signals
  input  wire         wb_clk_i,
  input  wire         wb_rst_i,
  output wire         int_o,
  input  wire         srx_pad_i,
  output wire         stx_pad_o,
  output wire         rts_pad_o,
  input  wire         cts_pad_i,
  output wire         dtr_pad_o,
  input  wire         dsr_pad_i,
  input  wire         ri_pad_i,
  input  wire         dcd_pad_i,
  output wire         baud_o,

  // Wishbone slave interface
  input  wire [  2:0] s_wb_adr,
  input  wire [  7:0] s_wb_dat_mosi,
  output wire [  7:0] s_wb_dat_miso,
  input  wire         s_wb_we,
  input  wire         s_wb_stb,
  input  wire         s_wb_cyc,
  input  wire [  3:0] s_wb_sel,
  output wire         s_wb_ack
);

  peripheral_uart_wb u_peripheral (
    .wb_clk_i               (wb_clk_i),
    .wb_rst_i               (wb_rst_i),
    .wb_adr_i               (s_wb_adr),
    .wb_dat_i               (s_wb_dat_mosi),
    .wb_dat_o               (s_wb_dat_miso),
    .wb_we_i                (s_wb_we),
    .wb_stb_i               (s_wb_stb),
    .wb_cyc_i               (s_wb_cyc),
    .wb_sel_i               (s_wb_sel),
    .wb_ack_o               (s_wb_ack),
    .int_o                  (int_o),
    .srx_pad_i              (srx_pad_i),
    .stx_pad_o              (stx_pad_o),
    .rts_pad_o              (rts_pad_o),
    .cts_pad_i              (cts_pad_i),
    .dtr_pad_o              (dtr_pad_o),
    .dsr_pad_i              (dsr_pad_i),
    .ri_pad_i               (ri_pad_i),
    .dcd_pad_i              (dcd_pad_i),
    .baud_o                 (baud_o)
  );

endmodule
