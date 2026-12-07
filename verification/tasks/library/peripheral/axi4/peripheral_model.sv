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
//              AMBA4 AXI4 Bus Interface                                      //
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

import peripheral_axi4_pkg::*;

interface peripheral_design_if (
  input logic aclk
);
  logic        aresetn;
  logic [ 3:0] awid;
  logic [31:0] awaddr;
  logic [ 7:0] awlen;
  logic [ 2:0] awsize;
  logic [ 1:0] awburst;
  logic        awlock;
  logic [ 3:0] awcache;
  logic [ 2:0] awprot;
  logic [ 3:0] awqos;
  logic [ 3:0] awregion;
  logic        awvalid;
  logic        awready;

  logic [31:0] wdata;
  logic [ 3:0] wstrb;
  logic        wlast;
  logic        wvalid;
  logic        wready;

  logic [ 3:0] bid;
  logic [ 1:0] bresp;
  logic        bvalid;
  logic        bready;

  logic [ 3:0] arid;
  logic [31:0] araddr;
  logic [ 7:0] arlen;
  logic [ 2:0] arsize;
  logic [ 1:0] arburst;
  logic        arlock;
  logic [ 3:0] arcache;
  logic [ 2:0] arprot;
  logic [ 3:0] arqos;
  logic [ 3:0] arregion;
  logic        arvalid;
  logic        arready;

  logic [ 3:0] rid;
  logic [31:0] rdata;
  logic [ 1:0] rresp;
  logic        rlast;
  logic        rvalid;
  logic        rready;

  localparam [31:0] REG_RBR_THR_DLL = 32'h0000_0000;
  localparam [31:0] REG_IER_DLM     = 32'h0000_0004;
  localparam [31:0] REG_IIR_FCR     = 32'h0000_0008;
  localparam [31:0] REG_LCR         = 32'h0000_000C;
  localparam [31:0] REG_LSR         = 32'h0000_0014;
  localparam [31:0] REG_SCR         = 32'h0000_001C;

  task automatic reset_bus;
    aresetn  = 1'b0;
    awid     = 4'd0;
    awaddr   = 32'h0;
    awlen    = 8'd0;
    awsize   = AXI_BURST_SIZE_WORD;
    awburst  = AXI_BURST_TYPE_INCR;
    awlock   = 1'b0;
    awcache  = 4'd0;
    awprot   = AXI_PROTECTION_NORMAL;
    awqos    = 4'd0;
    awregion = 4'd0;
    awvalid  = 1'b0;
    wdata    = 32'h0;
    wstrb    = 4'h0;
    wlast    = 1'b0;
    wvalid   = 1'b0;
    bready   = 1'b0;
    arid     = 4'd0;
    araddr   = 32'h0;
    arlen    = 8'd0;
    arsize   = AXI_BURST_SIZE_WORD;
    arburst  = AXI_BURST_TYPE_INCR;
    arlock   = 1'b0;
    arcache  = 4'd0;
    arprot   = AXI_PROTECTION_NORMAL;
    arqos    = 4'd0;
    arregion = 4'd0;
    arvalid  = 1'b0;
    rready   = 1'b0;
    repeat (4) @(negedge aclk);
    aresetn = 1'b1;
    repeat (2) @(negedge aclk);
  endtask

  task automatic write_word(input logic [3:0] id, input logic [31:0] address, input logic [31:0] value);
    int cycles;
    bit aw_done, w_done, b_done;
    @(negedge aclk);
    awid    = id;
    awaddr  = address;
    awlen   = 8'd0;
    awsize  = AXI_BURST_SIZE_WORD;
    awburst = AXI_BURST_TYPE_INCR;
    awvalid = 1'b1;
    wdata   = value;
    wstrb   = 4'b1111;
    wlast   = 1'b1;
    wvalid  = 1'b1;
    bready  = 1'b1;
    aw_done = 1'b0;
    w_done  = 1'b0;
    b_done  = 1'b0;
    for (cycles = 0; cycles < 32 && !(aw_done && w_done && b_done); cycles = cycles + 1) begin
      @(posedge aclk);
      if (awvalid && awready) aw_done = 1'b1;
      if (wvalid  && wready)  w_done  = 1'b1;
      if (bvalid  && bready) begin
        b_done = 1'b1;
        if (bid !== id || bresp !== AXI_RESPONSE_OKAY)
          $fatal(1, "AXI4 UART write resp error at %h: bid=%h bresp=%b", address, bid, bresp);
      end
      @(negedge aclk);
      if (aw_done) awvalid = 1'b0;
      if (w_done)  begin wvalid = 1'b0; wlast = 1'b0; end
    end
    bready = 1'b0;
    if (!(aw_done && w_done && b_done))
      $fatal(1, "AXI4 UART write timeout at %h", address);
  endtask

  task automatic read_word(input logic [3:0] id, input logic [31:0] address, output logic [31:0] data_out);
    int cycles;
    bit ar_done, r_done;
    @(negedge aclk);
    arid    = id;
    araddr  = address;
    arlen   = 8'd0;
    arsize  = AXI_BURST_SIZE_WORD;
    arburst = AXI_BURST_TYPE_INCR;
    arvalid = 1'b1;
    rready  = 1'b1;
    ar_done = 1'b0;
    r_done  = 1'b0;
    for (cycles = 0; cycles < 32 && !(ar_done && r_done); cycles = cycles + 1) begin
      @(posedge aclk);
      if (arvalid && arready) ar_done = 1'b1;
      if (rvalid  && rready) begin
        r_done = 1'b1;
        if (rid !== id || rresp !== AXI_RESPONSE_OKAY || rlast !== 1'b1)
          $fatal(1, "AXI4 UART read resp error at %h: rid=%h rresp=%b rlast=%b", address, rid, rresp, rlast);
        data_out = rdata;
      end
      @(negedge aclk);
      if (ar_done) arvalid = 1'b0;
    end
    rready = 1'b0;
    if (!(ar_done && r_done))
      $fatal(1, "AXI4 UART read timeout at %h", address);
  endtask

  task automatic read_check(input logic [3:0] id, input logic [31:0] address, input logic [31:0] expected);
    logic [31:0] rval;
    read_word(id, address, rval);
    if (rval !== expected)
      $fatal(1, "AXI4 UART read at %h returned %h, expected %h", address, rval, expected);
  endtask

  task automatic loopback_byte(input logic [7:0] tx_byte);
    logic [31:0] lsr_val;
    logic [31:0] rx_val;
    int          polls;
    bit          got_rx;
    write_word(4'h5, REG_RBR_THR_DLL, {24'h0, tx_byte});
    got_rx = 1'b0;
    for (polls = 0; polls < 4000 && !got_rx; polls = polls + 1) begin
      read_word(4'h6, REG_LSR, lsr_val);
      if (lsr_val[0]) got_rx = 1'b1;
    end
    if (!got_rx) $fatal(1, "AXI4 UART RX timeout waiting for byte %h", tx_byte);
    read_word(4'h7, REG_RBR_THR_DLL, rx_val);
    if (rx_val[7:0] !== tx_byte)
      $fatal(1, "AXI4 UART loopback mismatch: got %h expected %h", rx_val[7:0], tx_byte);
  endtask

  task automatic run;
    reset_bus();
    write_word(4'h1, REG_LCR, 32'h0000_0083);
    read_check(4'h1, REG_LCR, 32'h0000_0083);
    write_word(4'h2, REG_RBR_THR_DLL, 32'h0000_0002);
    read_check(4'h2, REG_RBR_THR_DLL, 32'h0000_0002);
    write_word(4'h3, REG_IER_DLM, 32'h0000_0000);
    read_check(4'h3, REG_IER_DLM, 32'h0000_0000);
    write_word(4'h4, REG_LCR, 32'h0000_0003);
    read_check(4'h4, REG_LCR, 32'h0000_0003);
    write_word(4'h5, REG_SCR, 32'h0000_005A);
    read_check(4'h5, REG_SCR, 32'h0000_005A);
    write_word(4'h6, REG_IIR_FCR, 32'h0000_0007);
    loopback_byte(8'hA5);
    loopback_byte(8'h5A);
  endtask
endinterface
