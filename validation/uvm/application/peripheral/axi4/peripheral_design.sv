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
//              Uvm PERIPHERAL UART Design Wrapper                            //
//              UART Top-Level Loopback Wrapper                               //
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

// Wrap the AXI4 UART with serial TX connected to RX for loopback tests.
module peripheral_design #(
  // Transaction ID, address, data and byte-enable widths. The UART wrapper ignores MEM_DEPTH.
  parameter ID_WIDTH   = 4,
  parameter ADDR_WIDTH = 32,
  parameter DATA_WIDTH = 32,
  parameter STRB_WIDTH = DATA_WIDTH / 8,
  parameter MEM_DEPTH  = 64
) (
  // Rising-edge bus clock and active-low reset.
  input logic aclk,
  input logic aresetn,

  // Write Address Channel (AXI4)
  input  logic [  ID_WIDTH-1:0] awid,
  input  logic [ADDR_WIDTH-1:0] awaddr,
  input  logic [           7:0] awlen,
  input  logic [           2:0] awsize,
  input  logic [           1:0] awburst,
  input  logic                  awlock,
  input  logic [           3:0] awcache,
  input  logic [           2:0] awprot,
  input  logic [           3:0] awqos,
  input  logic [           3:0] awregion,
  input  logic                  awvalid,
  output logic                  awready,

  // Write Data Channel (AXI4)
  input  logic [DATA_WIDTH-1:0] wdata,
  input  logic [STRB_WIDTH-1:0] wstrb,
  input  logic                  wlast,
  input  logic                  wvalid,
  output logic                  wready,

  // Write Response Channel
  output logic [ID_WIDTH-1:0] bid,
  output logic [         1:0] bresp,
  output logic                bvalid,
  input  logic                bready,

  // Read Address Channel (AXI4)
  input  logic [  ID_WIDTH-1:0] arid,
  input  logic [ADDR_WIDTH-1:0] araddr,
  input  logic [           7:0] arlen,
  input  logic [           2:0] arsize,
  input  logic [           1:0] arburst,
  input  logic                  arlock,
  input  logic [           3:0] arcache,
  input  logic [           2:0] arprot,
  input  logic [           3:0] arqos,
  input  logic [           3:0] arregion,
  input  logic                  arvalid,
  output logic                  arready,

  // Read Data Channel
  output logic [  ID_WIDTH-1:0] rid,
  output logic [DATA_WIDTH-1:0] rdata,
  output logic [           1:0] rresp,
  output logic                  rlast,
  output logic                  rvalid,
  input  logic                  rready
);

  // Serial feedback path and interrupt status.
  logic uart_tx_rx_loopback;
  logic uart_event_o;

  // Feed the transmitted serial stream back to the receiver.
  peripheral_uart_axi4 #(
    .AXI_ID_WIDTH  (ID_WIDTH),
    .AXI_ADDR_WIDTH(ADDR_WIDTH),
    .AXI_DATA_WIDTH(DATA_WIDTH),
    .AXI_STRB_WIDTH(STRB_WIDTH)
  ) u_uart (
    .aclk    (aclk),
    .aresetn (aresetn),
    .awid    (awid),
    .awaddr  (awaddr),
    .awlen   (awlen),
    .awsize  (awsize),
    .awburst (awburst),
    .awlock  (awlock),
    .awcache (awcache),
    .awprot  (awprot),
    .awqos   (awqos),
    .awregion(awregion),
    .awvalid (awvalid),
    .awready (awready),
    .wdata   (wdata),
    .wstrb   (wstrb),
    .wlast   (wlast),
    .wvalid  (wvalid),
    .wready  (wready),
    .bid     (bid),
    .bresp   (bresp),
    .bvalid  (bvalid),
    .bready  (bready),
    .arid    (arid),
    .araddr  (araddr),
    .arlen   (arlen),
    .arsize  (arsize),
    .arburst (arburst),
    .arlock  (arlock),
    .arcache (arcache),
    .arprot  (arprot),
    .arqos   (arqos),
    .arregion(arregion),
    .arvalid (arvalid),
    .arready (arready),
    .rid     (rid),
    .rdata   (rdata),
    .rresp   (rresp),
    .rlast   (rlast),
    .rvalid  (rvalid),
    .rready  (rready),
    .rx_i    (uart_tx_rx_loopback),
    .tx_o    (uart_tx_rx_loopback),
    .event_o (uart_event_o)
  );

endmodule
