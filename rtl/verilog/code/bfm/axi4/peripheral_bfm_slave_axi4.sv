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
//              Peripheral-BFM for MPSoC                                      //
//              Bus Functional Model for MPSoC                                //
//              AMBA4 AXI4 Bus Interface                                      //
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

// Declare the AXI4 slave port contract without driving transactions.
module peripheral_bfm_slave_axi4 #(
  // AXI identifier, address and data widths in bits.
  parameter AXI_ID_WIDTH   = 4,
  parameter AXI_ADDR_WIDTH = 32,
  parameter AXI_DATA_WIDTH = 32,
  parameter AXI_STRB_WIDTH = AXI_DATA_WIDTH / 8
) (
  // Global Signals
  input logic aclk,
  input logic aresetn,

  // Write Address Channel
  input  logic [AXI_ID_WIDTH  -1:0] awid,
  input  logic [AXI_ADDR_WIDTH-1:0] awaddr,
  input  logic [               7:0] awlen,
  input  logic [               2:0] awsize,
  input  logic [               1:0] awburst,
  input  logic                      awlock,
  input  logic [               3:0] awcache,
  input  logic [               2:0] awprot,
  input  logic [               3:0] awqos,
  input  logic [               3:0] awregion,
  input  logic                      awvalid,
  output logic                      awready,

  // Write Data Channel
  input  logic [AXI_DATA_WIDTH-1:0] wdata,
  input  logic [AXI_STRB_WIDTH-1:0] wstrb,
  input  logic                      wlast,
  input  logic                      wvalid,
  output logic                      wready,

  // Write Response Channel
  output logic [AXI_ID_WIDTH  -1:0] bid,
  output logic [               1:0] bresp,
  output logic                      bvalid,
  input  logic                      bready,

  // Read Address Channel
  input  logic [AXI_ID_WIDTH  -1:0] arid,
  input  logic [AXI_ADDR_WIDTH-1:0] araddr,
  input  logic [               7:0] arlen,
  input  logic [               2:0] arsize,
  input  logic [               1:0] arburst,
  input  logic                      arlock,
  input  logic [               3:0] arcache,
  input  logic [               2:0] arprot,
  input  logic [               3:0] arqos,
  input  logic [               3:0] arregion,
  input  logic                      arvalid,
  output logic                      arready,

  // Read Data Channel
  output logic [AXI_ID_WIDTH  -1:0] rid,
  output logic [AXI_DATA_WIDTH-1:0] rdata,
  output logic [               1:0] rresp,
  output logic                      rlast,
  output logic                      rvalid,
  input  logic                      rready
);
endmodule  // peripheral_bfm_slave_axi4
