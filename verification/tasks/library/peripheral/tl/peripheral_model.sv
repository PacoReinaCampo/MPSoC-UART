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
//              Tasks PERIPHERAL UART Model Interface                         //
//              UART Bus Tasks & Loopback Verification                        //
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

// Drive TileLink transactions and check responses from the UART.
interface peripheral_design_if (
  // Bus clock supplied by the testbench.
  input logic clk
);
  // UART register offsets, including aliases controlled by DLAB.
  localparam [31:0] REG_RBR_THR_DLL = 32'h0000_0000;
  localparam [31:0] REG_IER_DLM = 32'h0000_0004;
  localparam [31:0] REG_IIR_FCR = 32'h0000_0008;
  localparam [31:0] REG_LCR = 32'h0000_000C;
  localparam [31:0] REG_LSR = 32'h0000_0014;
  localparam [31:0] REG_SCR = 32'h0000_001C;

  // Reset and channel A request fields.
  logic                       rst_n;
  logic                       a_valid;
  logic                       a_ready;
  logic [                2:0] a_opcode;
  logic [                2:0] a_param;
  logic [  TL_SIZE_WIDTH-1:0] a_size;
  logic [TL_SOURCE_WIDTH-1:0] a_source;
  logic [  TL_ADDR_WIDTH-1:0] a_address;
  logic [  TL_MASK_WIDTH-1:0] a_mask;
  logic [  TL_DATA_WIDTH-1:0] a_data;
  logic                       a_corrupt;
  logic                       d_valid;
  logic                       d_ready;
  logic [                2:0] d_opcode;
  logic [                1:0] d_param;
  logic [  TL_SIZE_WIDTH-1:0] d_size;
  logic [TL_SOURCE_WIDTH-1:0] d_source;
  logic                       d_sink;
  logic                       d_denied;
  logic [  TL_DATA_WIDTH-1:0] d_data;
  logic                       d_corrupt;

  // Initialize the bus and release reset on a falling clock edge.
  task automatic reset_bus;
    rst_n     = 1'b0;
    a_valid   = 1'b0;
    a_opcode  = TL_A_GET;
    a_param   = 3'd0;
    a_size    = 2'd2;
    a_source  = '0;
    a_address = '0;
    a_mask    = 4'hF;
    a_data    = '0;
    a_corrupt = 1'b0;
    d_ready   = 1'b0;
    repeat (4) @(negedge clk);
    rst_n = 1'b1;
    repeat (2) @(negedge clk);
  endtask

  // Wait for the full-word put acknowledgement with the matching source ID.
  task automatic tl_write(input logic [TL_SOURCE_WIDTH-1:0] src,  // Source ID.
                          input logic [31:0] addr,  // Target address.
                          input logic [31:0] wdata  // Write payload.
                            );
    // Timeout counter and transfer completion flags.
    int cycles;
    bit a_done;
    bit d_done;
    @(negedge clk);
    a_valid   = 1'b1;
    a_opcode  = TL_A_PUT_FULL_DATA;
    a_param   = 3'd0;
    a_size    = 2'd2;
    a_source  = src;
    a_address = addr;
    a_mask    = 4'b1111;
    a_data    = wdata;
    a_corrupt = 1'b0;
    d_ready   = 1'b1;
    a_done    = 1'b0;
    d_done    = 1'b0;
    for (cycles = 0; cycles < 32 && !(a_done && d_done); cycles = cycles + 1) begin
      @(posedge clk);
      if (a_valid && a_ready) a_done = 1'b1;
      if (d_valid && d_ready) begin
        d_done = 1'b1;
        if (d_opcode !== TL_D_ACCESS_ACK || d_source !== src || d_denied !== 1'b0)
          $fatal(1, "TL UART write D-channel error at %h", addr);
      end
      @(negedge clk);
      if (a_done) a_valid = 1'b0;
    end
    d_ready = 1'b0;
    if (!(a_done && d_done)) $fatal(1, "TL UART write timeout at %h", addr);
  endtask

  // Fetch a word and check the response opcode and source ID.
  task automatic tl_read(input logic [TL_SOURCE_WIDTH-1:0] src,  // Source ID.
                         input logic [31:0] addr,  // Target address.
                         output logic [31:0] rdata_out  // Returned word.
                           );
    // Timeout counter and transfer completion flags.
    int cycles;
    bit a_done;
    bit d_done;
    @(negedge clk);
    a_valid   = 1'b1;
    a_opcode  = TL_A_GET;
    a_param   = 3'd0;
    a_size    = 2'd2;
    a_source  = src;
    a_address = addr;
    a_mask    = 4'b1111;
    a_data    = '0;
    a_corrupt = 1'b0;
    d_ready   = 1'b1;
    a_done    = 1'b0;
    d_done    = 1'b0;
    for (cycles = 0; cycles < 32 && !(a_done && d_done); cycles = cycles + 1) begin
      @(posedge clk);
      if (a_valid && a_ready) a_done = 1'b1;
      if (d_valid && d_ready) begin
        d_done = 1'b1;
        if (d_opcode !== TL_D_ACCESS_ACK_DATA || d_source !== src || d_denied !== 1'b0)
          $fatal(1, "TL UART read D-channel error at %h", addr);
        rdata_out = d_data;
      end
      @(negedge clk);
      if (a_done) a_valid = 1'b0;
    end
    d_ready = 1'b0;
    if (!(a_done && d_done)) $fatal(1, "TL UART read timeout at %h", addr);
  endtask

  // Compare the returned TileLink data with the expected value.
  task automatic tl_read_check(input logic [TL_SOURCE_WIDTH-1:0] src,  // Source ID.
                               input logic [31:0] addr,  // Target address.
                               input logic [31:0] expected  // Expected readback.
                                 );
    // Readback value used for the comparison.
    logic [31:0] rval;
    tl_read(src, addr, rval);
    if (rval !== expected) $fatal(1, "TL UART read at %h returned %h, expected %h", addr, rval, expected);
  endtask

  // Transmit a byte, poll for receive completion and check the returned data.
  task automatic loopback_byte(
  // Byte expected on the receive path.
                               input logic [7:0] tx_byte);
    // Status and data samples for bounded receive polling.
    logic [31:0] lsr_val;
    logic [31:0] rx_val;
    int          polls;
    bit          got_rx;
    tl_write(4'd8, REG_RBR_THR_DLL, {24'h0, tx_byte});
    got_rx = 1'b0;
    for (polls = 0; polls < 4000 && !got_rx; polls = polls + 1) begin
      tl_read(4'd9, REG_LSR, lsr_val);
      if (lsr_val[0]) got_rx = 1'b1;
    end
    if (!got_rx) $fatal(1, "TL UART RX timeout waiting for byte %h", tx_byte);
    tl_read(4'd10, REG_RBR_THR_DLL, rx_val);
    if (rx_val[7:0] !== tx_byte) $fatal(1, "TL UART loopback mismatch: got %h expected %h", rx_val[7:0], tx_byte);
  endtask

  // Reset the bus and exercise the UART registers and serial loopback.
  task automatic run;
    // Start each directed sequence from idle bus signals.
    reset_bus();
    tl_write(4'd1, REG_LCR, 32'h0000_0083);
    tl_read_check(4'd2, REG_LCR, 32'h0000_0083);
    tl_write(4'd3, REG_RBR_THR_DLL, 32'h0000_0002);
    tl_read_check(4'd4, REG_RBR_THR_DLL, 32'h0000_0002);
    tl_write(4'd5, REG_IER_DLM, 32'h0000_0000);
    tl_read_check(4'd6, REG_IER_DLM, 32'h0000_0000);
    tl_write(4'd7, REG_LCR, 32'h0000_0003);
    tl_read_check(4'd8, REG_LCR, 32'h0000_0003);
    tl_write(4'd9, REG_SCR, 32'h0000_005A);
    tl_read_check(4'd10, REG_SCR, 32'h0000_005A);
    tl_write(4'd11, REG_IIR_FCR, 32'h0000_0007);
    loopback_byte(8'hA5);
    loopback_byte(8'h5A);
  endtask
endinterface
