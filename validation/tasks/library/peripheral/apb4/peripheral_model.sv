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

// Drive APB4 transactions and check responses from the UART.
interface peripheral_design_if (
  // Bus clock supplied by the testbench.
  input logic pclk
);
  // UART register offsets, including aliases controlled by DLAB.
  localparam [31:0] REG_RBR_THR_DLL = 32'h0000_0000;
  localparam [31:0] REG_IER_DLM = 32'h0000_0004;
  localparam [31:0] REG_IIR_FCR = 32'h0000_0008;
  localparam [31:0] REG_LCR = 32'h0000_000C;
  localparam [31:0] REG_LSR = 32'h0000_0014;
  localparam [31:0] REG_SCR = 32'h0000_001C;

  // Reset, setup and access controls, write strobes and slave response.
  logic                  presetn;
  logic [PADDR_SIZE-1:0] paddr;
  logic [           2:0] pprot;
  logic                  psel;
  logic                  penable;
  logic                  pwrite;
  logic [PDATA_SIZE-1:0] pwdata;
  logic [PSTRB_SIZE-1:0] pstrb;
  logic                  pready;
  logic [PDATA_SIZE-1:0] prdata;
  logic                  pslverr;

  // Initialize the bus and release reset on a falling clock edge.
  task automatic reset_bus;
    presetn = 1'b0;
    paddr   = '0;
    pprot   = PPROT_NORMAL;
    psel    = 1'b0;
    penable = 1'b0;
    pwrite  = 1'b0;
    pwdata  = '0;
    pstrb   = '0;
    repeat (4) @(negedge pclk);
    presetn = 1'b1;
    repeat (2) @(negedge pclk);
  endtask

  // Issue a single write and check the response.
  task automatic write_word(input logic [PADDR_SIZE-1:0] address,  // Target address.
                            input logic [PDATA_SIZE-1:0] value  // Write payload.
                              );
    // Timeout counter and transfer completion flags.
    int cycles;
    bit responded;
    @(negedge pclk);
    paddr   = address;
    pprot   = PPROT_NORMAL;
    pwrite  = 1'b1;
    pstrb   = 4'b1111;
    pwdata  = value;
    psel    = 1'b1;
    penable = 1'b0;
    @(negedge pclk);
    penable   = 1'b1;
    responded = 1'b0;
    for (cycles = 0; cycles < 16 && !responded; cycles = cycles + 1) begin
      @(posedge pclk);
      if (pready === 1'b1) begin
        responded = 1'b1;
        if (pslverr !== PSLVERR_OKAY) $fatal(1, "APB4 UART write error at %h", address);
      end
    end
    if (!responded) $fatal(1, "APB4 UART write timeout at %h", address);
    @(negedge pclk);
    psel    = 1'b0;
    penable = 1'b0;
  endtask

  // Read one word and check the response.
  task automatic read_word(input logic [PADDR_SIZE-1:0] address,  // Target address.
                           output logic [PDATA_SIZE-1:0] data_out  // Sampled readback.
                             );
    // Timeout counter and transfer completion flags.
    int cycles;
    bit responded;
    @(negedge pclk);
    paddr   = address;
    pprot   = PPROT_NORMAL;
    pwrite  = 1'b0;
    pstrb   = 4'b0000;
    pwdata  = '0;
    psel    = 1'b1;
    penable = 1'b0;
    @(negedge pclk);
    penable   = 1'b1;
    responded = 1'b0;
    for (cycles = 0; cycles < 16 && !responded; cycles = cycles + 1) begin
      @(posedge pclk);
      if (pready === 1'b1) begin
        responded = 1'b1;
        if (pslverr !== PSLVERR_OKAY) $fatal(1, "APB4 UART read error at %h", address);
        data_out = prdata;
      end
    end
    if (!responded) $fatal(1, "APB4 UART read timeout at %h", address);
    @(negedge pclk);
    psel    = 1'b0;
    penable = 1'b0;
  endtask

  // Compare register readback with the expected value.
  task automatic read_check(input logic [PADDR_SIZE-1:0] address,  // Target address.
                            input logic [PDATA_SIZE-1:0] expected  // Expected readback.
                              );
    // Readback value used for the comparison.
    logic [PDATA_SIZE-1:0] rval;
    read_word(address, rval);
    if (rval !== expected) $fatal(1, "APB4 UART read at %h returned %h, expected %h", address, rval, expected);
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
    write_word(REG_RBR_THR_DLL, {24'h0, tx_byte});
    got_rx = 1'b0;
    for (polls = 0; polls < 4000 && !got_rx; polls = polls + 1) begin
      read_word(REG_LSR, lsr_val);
      if (lsr_val[0]) got_rx = 1'b1;
    end
    if (!got_rx) $fatal(1, "APB4 UART RX timeout waiting for byte %h", tx_byte);
    read_word(REG_RBR_THR_DLL, rx_val);
    if (rx_val[7:0] !== tx_byte) $fatal(1, "APB4 UART loopback mismatch: got %h expected %h", rx_val[7:0], tx_byte);
  endtask

  // Reset the bus and exercise the UART registers and serial loopback.
  task automatic run;
    // Start each directed sequence from idle bus signals.
    reset_bus();
    write_word(REG_LCR, 32'h0000_0083);
    read_check(REG_LCR, 32'h0000_0083);
    write_word(REG_RBR_THR_DLL, 32'h0000_0002);
    read_check(REG_RBR_THR_DLL, 32'h0000_0002);
    write_word(REG_IER_DLM, 32'h0000_0000);
    read_check(REG_IER_DLM, 32'h0000_0000);
    write_word(REG_LCR, 32'h0000_0003);
    read_check(REG_LCR, 32'h0000_0003);
    write_word(REG_SCR, 32'h0000_005A);
    read_check(REG_SCR, 32'h0000_005A);
    write_word(REG_IIR_FCR, 32'h0000_0007);
    loopback_byte(8'hA5);
    loopback_byte(8'h5A);
  endtask
endinterface
