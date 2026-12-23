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

// Declare the AXI4 master port contract without driving transactions.
module peripheral_bfm_master_axi4 #(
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
  output logic [AXI_ID_WIDTH  -1:0] awid,
  output logic [AXI_ADDR_WIDTH-1:0] awaddr,
  output logic [               7:0] awlen,
  output logic [               2:0] awsize,
  output logic [               1:0] awburst,
  output logic                      awlock,
  output logic [               3:0] awcache,
  output logic [               2:0] awprot,
  output logic [               3:0] awqos,
  output logic [               3:0] awregion,
  output logic                      awvalid,
  input  logic                      awready,

  // Write Data Channel
  output logic [AXI_DATA_WIDTH-1:0] wdata,
  output logic [AXI_STRB_WIDTH-1:0] wstrb,
  output logic                      wlast,
  output logic                      wvalid,
  input  logic                      wready,

  // Write Response Channel
  input  logic [AXI_ID_WIDTH  -1:0] bid,
  input  logic [               1:0] bresp,
  input  logic                      bvalid,
  output logic                      bready,

  // Read Address Channel
  output logic [AXI_ID_WIDTH  -1:0] arid,
  output logic [AXI_ADDR_WIDTH-1:0] araddr,
  output logic [               7:0] arlen,
  output logic [               2:0] arsize,
  output logic [               1:0] arburst,
  output logic                      arlock,
  output logic [               3:0] arcache,
  output logic [               2:0] arprot,
  output logic [               3:0] arqos,
  output logic [               3:0] arregion,
  output logic                      arvalid,
  input  logic                      arready,

  // Read Data Channel
  input  logic [AXI_ID_WIDTH  -1:0] rid,
  input  logic [AXI_DATA_WIDTH-1:0] rdata,
  input  logic [               1:0] rresp,
  input  logic                      rlast,
  input  logic                      rvalid,
  output logic                      rready
);
endmodule  // peripheral_bfm_master_axi4
