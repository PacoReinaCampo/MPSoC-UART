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

// Drive Wishbone transactions and check responses from the UART.
interface peripheral_design_if (
  // Bus clock supplied by the testbench.
  input logic wb_clk_i
);
  // UART register offsets, including aliases controlled by DLAB.
  localparam [31:0] REG_RBR_THR_DLL = 32'h0000_0000;
  localparam [31:0] REG_IER_DLM = 32'h0000_0001;
  localparam [31:0] REG_IIR_FCR = 32'h0000_0002;
  localparam [31:0] REG_LCR = 32'h0000_0003;
  localparam [31:0] REG_LSR = 32'h0000_0005;
  localparam [31:0] REG_SCR = 32'h0000_0007;

  // Reset and Wishbone request and response signals.
  logic                     wb_rst_i;
  logic [WB_ADDR_WIDTH-1:0] wb_adr_i;
  logic [WB_DATA_WIDTH-1:0] wb_dat_i;
  logic [ WB_SEL_WIDTH-1:0] wb_sel_i;
  logic                     wb_we_i;
  logic                     wb_cyc_i;
  logic                     wb_stb_i;
  logic [              2:0] wb_cti_i;
  logic [              1:0] wb_bte_i;
  logic [WB_DATA_WIDTH-1:0] wb_dat_o;
  logic                     wb_ack_o;
  logic                     wb_err_o;
  logic                     wb_rty_o;

  // Initialize the bus and release reset on a falling clock edge.
  task automatic reset_bus;
    wb_rst_i = 1'b1;
    wb_adr_i = '0;
    wb_dat_i = '0;
    wb_sel_i = 4'b1111;
    wb_we_i  = READ;
    wb_cyc_i = 1'b0;
    wb_stb_i = 1'b0;
    wb_cti_i = CTI_CLASSIC;
    wb_bte_i = BTE_LINEAR;
    repeat (4) @(negedge wb_clk_i);
    wb_rst_i = 1'b0;
    repeat (2) @(negedge wb_clk_i);
  endtask

  // Write the low data byte at the selected UART address.
  task automatic wb_write(input logic [WB_ADDR_WIDTH-1:0] addr,  // Target address.
                          input logic [7:0] value  // Write payload.
                            );
    // Timeout counter and transfer completion flags.
    int cycles;
    bit done;
    @(negedge wb_clk_i);
    wb_adr_i = addr;
    wb_dat_i = {24'h0, value};
    wb_sel_i = 4'b1111;
    wb_we_i  = WRITE;
    wb_cyc_i = 1'b1;
    wb_stb_i = 1'b1;
    done     = 1'b0;
    for (cycles = 0; cycles < 16 && !done; cycles = cycles + 1) begin
      @(posedge wb_clk_i);
      #1;
      if (wb_ack_o === 1'b1) done = 1'b1;
    end
    if (!done) $fatal(1, "WB UART write timeout at %h", addr);
    @(negedge wb_clk_i);
    wb_cyc_i = 1'b0;
    wb_stb_i = 1'b0;
    @(posedge wb_clk_i);
  endtask

  // Read the low data byte at the selected UART address.
  task automatic wb_read(input logic [WB_ADDR_WIDTH-1:0] addr,  // Target address.
                         output logic [7:0] data_out  // Sampled readback.
                           );
    // Timeout counter and transfer completion flags.
    int cycles;
    bit done;
    @(negedge wb_clk_i);
    wb_adr_i = addr;
    wb_dat_i = '0;
    wb_sel_i = 4'b1111;
    wb_we_i  = READ;
    wb_cyc_i = 1'b1;
    wb_stb_i = 1'b1;
    done     = 1'b0;
    for (cycles = 0; cycles < 16 && !done; cycles = cycles + 1) begin
      @(posedge wb_clk_i);
      #1;
      if (wb_ack_o === 1'b1) begin
        done     = 1'b1;
        data_out = wb_dat_o[7:0];
      end
    end
    if (!done) $fatal(1, "WB UART read timeout at %h", addr);
    @(negedge wb_clk_i);
    wb_cyc_i = 1'b0;
    wb_stb_i = 1'b0;
    @(posedge wb_clk_i);
  endtask

  // Compare the UART readback byte with the expected value.
  task automatic wb_read_check(input logic [WB_ADDR_WIDTH-1:0] addr,  // Target address.
                               input logic [7:0] expected  // Expected readback.
                                 );
    // Readback value used for the comparison.
    logic [7:0] rval;
    wb_read(addr, rval);
    if (rval !== expected) $fatal(1, "WB UART read at %h returned %h, expected %h", addr, rval, expected);
  endtask

  // Transmit a byte, poll for receive completion and check the returned data.
  task automatic loopback_byte(
  // Byte expected on the receive path.
                               input logic [7:0] tx_byte);
    // Status and data samples for bounded receive polling.
    logic [7:0] lsr_val;
    logic [7:0] rx_val;
    int         polls;
    bit         got_rx;
    wb_write(REG_RBR_THR_DLL, tx_byte);
    got_rx = 1'b0;
    for (polls = 0; polls < 4000 && !got_rx; polls = polls + 1) begin
      wb_read(REG_LSR, lsr_val);
      if (lsr_val[0]) got_rx = 1'b1;
    end
    if (!got_rx) $fatal(1, "WB UART RX timeout waiting for byte %h", tx_byte);
    wb_read(REG_RBR_THR_DLL, rx_val);
    if (rx_val !== tx_byte) $fatal(1, "WB UART loopback mismatch: got %h expected %h", rx_val, tx_byte);
  endtask

  // Reset the bus and exercise the UART registers and serial loopback.
  task automatic run;
    // Start each directed sequence from idle bus signals.
    reset_bus();
    wb_write(REG_LCR, 8'h83);
    wb_read_check(REG_LCR, 8'h83);
    wb_write(REG_RBR_THR_DLL, 8'h01);
    wb_read_check(REG_RBR_THR_DLL, 8'h01);
    wb_write(REG_IER_DLM, 8'h00);
    wb_read_check(REG_IER_DLM, 8'h00);
    wb_write(REG_LCR, 8'h03);
    wb_read_check(REG_LCR, 8'h03);
    wb_write(REG_SCR, 8'h5A);
    wb_read_check(REG_SCR, 8'h5A);
    wb_write(REG_IIR_FCR, 8'h07);
    loopback_byte(8'hA5);
    loopback_byte(8'h5A);
  endtask
endinterface
