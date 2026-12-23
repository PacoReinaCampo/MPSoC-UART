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
//              TileLink Bus Interface                                        //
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

// Declare the TL slave port contract without driving transactions.
module peripheral_bfm_slave_tl #(
  parameter TL_AW    = 32,                         // Address width in bits
  parameter TL_DW    = 32,                         // Data width in bits
  parameter TL_SRCW  = 8,                          // Source id width in bits
  parameter TL_SINKW = 1,                          // Sink id width in bits
  parameter TL_DBW   = (TL_DW >> 3),               // Data mask width in bits
  parameter TL_SZW   = $clog2($clog2(TL_DBW) + 1)  // Size width in bits
) (
  // Global Signals
  input logic clk,
  input logic rstn,

  // Channel A Signals (Mandatory)
  input  logic [         2:0] a_opcode,
  input  logic [         2:0] a_param,
  input  logic [TL_SZW  -1:0] a_size,
  input  logic [TL_SRCW -1:0] a_source,
  input  logic [TL_AW   -1:0] a_address,
  input  logic [TL_DBW  -1:0] a_mask,
  input  logic [TL_DW   -1:0] a_data,
  input  logic                a_corrupt,
  input  logic                a_valid,
  output logic                a_ready,

  // Channel B Signals (TL-C only)
  output logic [         2:0] b_opcode,
  output logic [         1:0] b_param,
  output logic [TL_SZW  -1:0] b_size,
  output logic [TL_SRCW -1:0] b_source,
  output logic [TL_AW   -1:0] b_address,
  output logic [TL_DBW  -1:0] b_mask,
  output logic [TL_DW   -1:0] b_data,
  output logic                b_corrupt,
  output logic                b_valid,
  input  logic                b_ready,

  // Channel C Signals (TL-C only)
  input  logic [         2:0] c_opcode,
  input  logic [         2:0] c_param,
  input  logic [TL_SZW  -1:0] c_size,
  input  logic [TL_SRCW -1:0] c_source,
  input  logic [TL_AW   -1:0] c_address,
  input  logic [TL_DW   -1:0] c_data,
  input  logic                c_corrupt,
  input  logic                c_valid,
  output logic                c_ready,

  // Channel D Signals (Mandatory)
  output logic [         2:0] d_opcode,
  output logic [         1:0] d_param,
  output logic [TL_SZW  -1:0] d_size,
  output logic [TL_SRCW -1:0] d_source,
  output logic [TL_SINKW-1:0] d_sink,
  output logic                d_denied,
  output logic [TL_DW   -1:0] d_data,
  output logic                d_corrupt,
  output logic                d_valid,
  input  logic                d_ready,

  // Channel E Signals (TL-C only)
  input  logic [TL_SINKW-1:0] e_sink,
  input  logic                e_valid,
  output logic                e_ready
);
endmodule  // peripheral_bfm_slave_tl
