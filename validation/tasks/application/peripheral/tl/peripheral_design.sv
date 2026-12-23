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
//              Tasks PERIPHERAL UART Design Wrapper                          //
//              UART Top-Level Loopback Wrapper                               //
//              TileLink TL-UL Bus Interface                                  //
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

import peripheral_tl_pkg::*;

// Wrap the TileLink UART with serial TX connected to RX for loopback tests.
module peripheral_design #(
  // Memory depth retained for bus model compatibility.
  parameter MEM_DEPTH = 64
) (
  // TileLink bus with active-low reset.
  input logic clk,
  input logic rst_n,

  // Channel A (Master -> Slave)
  input  logic                       a_valid,
  output logic                       a_ready,
  input  logic [                2:0] a_opcode,
  input  logic [                2:0] a_param,
  input  logic [  TL_SIZE_WIDTH-1:0] a_size,
  input  logic [TL_SOURCE_WIDTH-1:0] a_source,
  input  logic [  TL_ADDR_WIDTH-1:0] a_address,
  input  logic [  TL_MASK_WIDTH-1:0] a_mask,
  input  logic [  TL_DATA_WIDTH-1:0] a_data,
  input  logic                       a_corrupt,

  // Channel D (Slave -> Master)
  output logic                       d_valid,
  input  logic                       d_ready,
  output logic [                2:0] d_opcode,
  output logic [                1:0] d_param,
  output logic [  TL_SIZE_WIDTH-1:0] d_size,
  output logic [TL_SOURCE_WIDTH-1:0] d_source,
  output logic                       d_sink,
  output logic                       d_denied,
  output logic [  TL_DATA_WIDTH-1:0] d_data,
  output logic                       d_corrupt
);

  // Serial feedback path and interrupt status.
  logic uart_tx_rx_loopback;
  logic uart_event_o;

  // Feed the transmitted serial stream back to the receiver.
  peripheral_uart_tl #(
    .TL_AW   (TL_ADDR_WIDTH),
    .TL_DW   (TL_DATA_WIDTH),
    .TL_SRCW (TL_SOURCE_WIDTH),
    .TL_SINKW(1),
    .TL_DBW  (TL_MASK_WIDTH),
    .TL_SZW  (TL_SIZE_WIDTH)
  ) u_uart (
    .clk_i      (clk),
    .rstn_i     (rst_n),
    .a_opcode_i (a_opcode),
    .a_param_i  (a_param),
    .a_size_i   (a_size),
    .a_source_i (a_source),
    .a_address_i(a_address),
    .a_mask_i   (a_mask),
    .a_data_i   (a_data),
    .a_corrupt_i(a_corrupt),
    .a_valid_i  (a_valid),
    .a_ready_o  (a_ready),
    .d_opcode_o (d_opcode),
    .d_param_o  (d_param),
    .d_size_o   (d_size),
    .d_source_o (d_source),
    .d_sink_o   (d_sink),
    .d_denied_o (d_denied),
    .d_data_o   (d_data),
    .d_corrupt_o(d_corrupt),
    .d_valid_o  (d_valid),
    .d_ready_i  (d_ready),
    .rx_i       (uart_tx_rx_loopback),
    .tx_o       (uart_tx_rx_loopback),
    .event_o    (uart_event_o)
  );

endmodule
