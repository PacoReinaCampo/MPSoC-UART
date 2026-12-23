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

// Drive Backbone transactions and check responses from the UART.
interface peripheral_design_if (
  // Bus clock supplied by the testbench.
  input logic mclk
);
  // peripheral_uart_bb base address is 15'h0080 -> word base 14'h0040
  localparam [13:0] UART_BASE_WORD = 14'h0040;
  localparam [13:0] REG_CTRL_STATUS = UART_BASE_WORD + 14'd0;
  localparam [13:0] REG_BAUD = UART_BASE_WORD + 14'd1;
  localparam [13:0] REG_DATA_TX_RX = UART_BASE_WORD + 14'd2;

  // Reset, word address, write strobes and register data.
  logic                     puc_rst;
  logic [BB_ADDR_WIDTH-1:0] per_addr;
  logic [BB_DATA_WIDTH-1:0] per_din;
  logic                     per_en;
  logic [  BB_WE_WIDTH-1:0] per_we;
  logic [BB_DATA_WIDTH-1:0] per_dout;

  // Initialize the bus and release reset on a falling clock edge.
  task automatic reset_bus;
    puc_rst  = 1'b1;
    per_addr = '0;
    per_din  = '0;
    per_en   = 1'b0;
    per_we   = 2'b00;
    repeat (4) @(negedge mclk);
    puc_rst = 1'b0;
    repeat (2) @(negedge mclk);
  endtask

  // Write the selected byte lanes of a 16-bit register.
  task automatic write_reg(input logic [BB_ADDR_WIDTH-1:0] address,  // Target address.
                           input logic [BB_DATA_WIDTH-1:0] value,  // Write payload.
                           input logic [BB_WE_WIDTH-1:0] we  // Byte write enables.
                             );
    @(negedge mclk);
    per_addr = address;
    per_din  = value;
    per_en   = 1'b1;
    per_we   = we;
    @(posedge mclk);
    @(negedge mclk);
    per_en = 1'b0;
    per_we = 2'b00;
  endtask

  // Sample the selected register after the decode delay.
  task automatic read_word(input logic [BB_ADDR_WIDTH-1:0] address,  // Target address.
                           output logic [BB_DATA_WIDTH-1:0] data_out  // Sampled readback.
                             );
    @(negedge mclk);
    per_addr = address;
    per_din  = 16'h0000;
    per_en   = 1'b1;
    per_we   = 2'b00;
    #1;
    data_out = per_dout;
    @(posedge mclk);
    @(negedge mclk);
    per_en = 1'b0;
  endtask

  // Compare register readback with the expected value.
  task automatic read_check(input logic [BB_ADDR_WIDTH-1:0] address,  // Target address.
                            input logic [BB_DATA_WIDTH-1:0] expected  // Expected readback.
                              );
    // Readback value used for the comparison.
    logic [BB_DATA_WIDTH-1:0] rval;
    read_word(address, rval);
    if (rval !== expected) $fatal(1, "BB UART read at %h returned %h, expected %h", address, rval, expected);
  endtask

  // Transmit a byte, poll for receive completion and check the returned data.
  task automatic loopback_byte(
  // Byte expected on the receive path.
                               input logic [7:0] tx_byte);
    // Status and data samples for bounded receive polling.
    logic [15:0] stat_val;
    logic [15:0] data_val;
    int          polls;
    bit          got_rx;
    // Clear pending status flags (W1C in high byte)
    write_reg(REG_CTRL_STATUS, 16'hF000, 2'b10);
    // Write TX byte (low byte of word 2)
    write_reg(REG_DATA_TX_RX, {8'h00, tx_byte}, 2'b01);
    got_rx = 1'b0;
    for (polls = 0; polls < 4000 && !got_rx; polls = polls + 1) begin
      read_word(REG_CTRL_STATUS, stat_val);
      // status_rx_pnd is bit 4 of STATUS (bit 12 of per_dout)
      if (stat_val[12]) got_rx = 1'b1;
    end
    if (!got_rx) $fatal(1, "BB UART RX timeout waiting for byte %h", tx_byte);
    read_word(REG_DATA_TX_RX, data_val);
    if (data_val[15:8] !== tx_byte) $fatal(1, "BB UART loopback mismatch: got %h expected %h", data_val[15:8], tx_byte);
  endtask

  // Reset the bus and exercise the UART registers and serial loopback.
  task automatic run;
    // Start each directed sequence from idle bus signals.
    reset_bus();
    // Configure baudrate = 2 (both bytes) and verify readback
    write_reg(REG_BAUD, 16'h0002, 2'b11);
    read_check(REG_BAUD, 16'h0002);
    // Enable UART (CTRL bit 0 = 1)
    write_reg(REG_CTRL_STATUS, 16'h0001, 2'b01);
    // Wait idle frames for RX synchronizer to settle on high line
    repeat (40) @(posedge mclk);
    // Serial TX->RX loopback
    loopback_byte(8'hA5);
    loopback_byte(8'h5A);
  endtask
endinterface
