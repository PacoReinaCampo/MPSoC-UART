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

// Drive AHB4 transactions and check responses from the UART.
interface peripheral_design_if (
  // Bus clock supplied by the testbench.
  input logic hclk
);
  // UART register offsets, including aliases controlled by DLAB.
  localparam [31:0] REG_RBR_THR_DLL = 32'h0000_0000;
  localparam [31:0] REG_IER_DLM = 32'h0000_0004;
  localparam [31:0] REG_IIR_FCR = 32'h0000_0008;
  localparam [31:0] REG_LCR = 32'h0000_000C;
  localparam [31:0] REG_LSR = 32'h0000_0014;
  localparam [31:0] REG_SCR = 32'h0000_001C;

  // Reset, address phase controls and data phase responses.
  logic        hresetn;
  logic        hsel;
  logic [31:0] haddr;
  logic [ 1:0] htrans;
  logic        hwrite;
  logic [ 2:0] hsize;
  logic [ 2:0] hburst;
  logic [ 3:0] hprot;
  logic        hmastlock;
  logic [31:0] hwdata;
  logic        hready;
  logic        hreadyout;
  logic        hresp;
  logic [31:0] hrdata;

  // Initialize the bus and release reset on a falling clock edge.
  task automatic reset_bus;
    hresetn   = 1'b0;
    hsel      = 1'b0;
    haddr     = 32'h0;
    htrans    = HTRANS_IDLE;
    hwrite    = 1'b0;
    hsize     = HSIZE_WORD;
    hburst    = HBURST_SINGLE;
    hprot     = HPROT_DATA;
    hmastlock = 1'b0;
    hwdata    = 32'h0;
    hready    = 1'b1;
    repeat (4) @(negedge hclk);
    hresetn = 1'b1;
    repeat (2) @(negedge hclk);
  endtask

  // Drive the address and data phases of a transfer with the requested size.
  task automatic write_transfer(input logic [31:0] address,  // Target address.
                                input logic [31:0] data,  // Write payload.
                                input logic [2:0] size  // Transfer size.
                                  );
    @(negedge hclk);
    hsel   = 1'b1;
    haddr  = address;
    htrans = HTRANS_NONSEQ;
    hwrite = 1'b1;
    hsize  = size;
    hready = hreadyout;
    @(posedge hclk);
    @(negedge hclk);
    hsel   = 1'b0;
    htrans = HTRANS_IDLE;
    hwdata = data;
    hready = hreadyout;
    @(posedge hclk);
    if (hreadyout !== 1'b1 || hresp !== HRESP_OKAY)
      $fatal(1, "AHB4 UART write at %h failed (hreadyout=%b hresp=%b)", address, hreadyout, hresp);
  endtask

  // Read one word and check the response.
  task automatic read_word(input logic [31:0] address,  // Target address.
                           output logic [31:0] data_out  // Sampled readback.
                             );
    @(negedge hclk);
    hsel   = 1'b1;
    haddr  = address;
    htrans = HTRANS_NONSEQ;
    hwrite = 1'b0;
    hsize  = HSIZE_WORD;
    hready = hreadyout;
    @(posedge hclk);
    @(negedge hclk);
    hsel   = 1'b0;
    htrans = HTRANS_IDLE;
    hready = hreadyout;
    @(posedge hclk);
    if (hreadyout !== 1'b1 || hresp !== HRESP_OKAY)
      $fatal(1, "AHB4 UART read at %h failed (hreadyout=%b hresp=%b)", address, hreadyout, hresp);
    data_out = hrdata;
  endtask

  // Compare the read response with the expected word.
  task automatic read_transfer(input logic [31:0] address,  // Target address.
                               input logic [31:0] expected  // Expected readback.
                                 );
    // Readback value used for the comparison.
    logic [31:0] rval;
    read_word(address, rval);
    if (rval !== expected) $fatal(1, "AHB4 UART read at %h returned %h, expected %h", address, rval, expected);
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
    write_transfer(REG_RBR_THR_DLL, {24'h0, tx_byte}, HSIZE_WORD);
    got_rx = 1'b0;
    for (polls = 0; polls < 4000 && !got_rx; polls = polls + 1) begin
      read_word(REG_LSR, lsr_val);
      if (lsr_val[0]) got_rx = 1'b1;
    end
    if (!got_rx) $fatal(1, "AHB4 UART RX timeout waiting for byte %h", tx_byte);
    read_word(REG_RBR_THR_DLL, rx_val);
    if (rx_val[7:0] !== tx_byte) $fatal(1, "AHB4 UART loopback mismatch: got %h expected %h", rx_val[7:0], tx_byte);
  endtask

  // Reset the bus and exercise the UART registers and serial loopback.
  task automatic run;
    // Start each directed sequence from idle bus signals.
    reset_bus();
    // Configure baud divisor = 2, 8N1
    write_transfer(REG_LCR, 32'h0000_0083, HSIZE_WORD);
    read_transfer(REG_LCR, 32'h0000_0083);
    write_transfer(REG_RBR_THR_DLL, 32'h0000_0002, HSIZE_WORD);
    read_transfer(REG_RBR_THR_DLL, 32'h0000_0002);
    write_transfer(REG_IER_DLM, 32'h0000_0000, HSIZE_WORD);
    read_transfer(REG_IER_DLM, 32'h0000_0000);
    write_transfer(REG_LCR, 32'h0000_0003, HSIZE_WORD);
    read_transfer(REG_LCR, 32'h0000_0003);
    // Scratch register check & FIFO reset
    write_transfer(REG_SCR, 32'h0000_005A, HSIZE_WORD);
    read_transfer(REG_SCR, 32'h0000_005A);
    write_transfer(REG_IIR_FCR, 32'h0000_0007, HSIZE_WORD);
    // Serial TX->RX loopback
    loopback_byte(8'hA5);
    loopback_byte(8'h5A);
  endtask
endinterface
