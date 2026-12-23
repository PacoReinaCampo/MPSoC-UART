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
//              WishBone Bus Interface                                        //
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

import peripheral_wb_pkg::*;

// Wrap the Wishbone UART with serial TX connected to RX for loopback tests.
module peripheral_design #(
  // Memory depth retained for bus model compatibility.
  parameter MEM_DEPTH = 64
) (
  // Wishbone bus with active-high reset.
  input logic wb_clk_i,
  input logic wb_rst_i,

  // Address, data and transfer controls.
  input logic [WB_ADDR_WIDTH-1:0] wb_adr_i,
  input logic [WB_DATA_WIDTH-1:0] wb_dat_i,
  input logic [ WB_SEL_WIDTH-1:0] wb_sel_i,
  input logic                     wb_we_i,
  input logic                     wb_cyc_i,
  input logic                     wb_stb_i,
  input logic [              2:0] wb_cti_i,
  input logic [              1:0] wb_bte_i,

  // Read data and termination signals.
  output logic [WB_DATA_WIDTH-1:0] wb_dat_o,
  output logic                     wb_ack_o,
  output logic                     wb_err_o,
  output logic                     wb_rty_o
);

  // UART data, loopback and status signals for the byte-wide register interface.
  logic [7:0] uart_dat_o;
  logic       uart_tx_rx_loopback;
  logic       uart_int_o;
  logic       uart_rts_o;
  logic       uart_dtr_o;
  logic       uart_baud_o;

  assign wb_dat_o = {24'h000000, uart_dat_o};
  assign wb_err_o = 1'b0;
  assign wb_rty_o = 1'b0;

  // Feed the transmitted serial stream back to the receiver.
  peripheral_uart_wb #(
    .SIM  (0),
    .DEBUG(0)
  ) u_uart (
    .wb_clk_i (wb_clk_i),
    .wb_rst_i (wb_rst_i),
    .wb_adr_i (wb_adr_i[2:0]),
    .wb_dat_i (wb_dat_i[7:0]),
    .wb_dat_o (uart_dat_o),
    .wb_we_i  (wb_we_i),
    .wb_stb_i (wb_stb_i),
    .wb_cyc_i (wb_cyc_i),
    .wb_sel_i (wb_sel_i),
    .wb_ack_o (wb_ack_o),
    .int_o    (uart_int_o),
    .srx_pad_i(uart_tx_rx_loopback),
    .stx_pad_o(uart_tx_rx_loopback),
    .rts_pad_o(uart_rts_o),
    .cts_pad_i(1'b1),
    .dtr_pad_o(uart_dtr_o),
    .dsr_pad_i(1'b1),
    .ri_pad_i (1'b0),
    .dcd_pad_i(1'b1),
    .baud_o   (uart_baud_o)
  );

endmodule
