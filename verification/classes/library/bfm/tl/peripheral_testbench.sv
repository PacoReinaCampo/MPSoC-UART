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
//              MPSoC-NoC Verification Template                               //
//              Classes BFM Testbench                                         //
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

`include "peripheral_model.sv"

import peripheral_tl_pkg::*;

// Connect the TileLink memory model to the class-based test harness.
module peripheral_testbench;
  // Two-state clock starts low.
  bit clk;

  // Toggle the clock every five simulation time units.
  always begin : p_clock
    #5 clk = ~clk;
  end

  // Share the test clock and transaction signals with the test components.
  peripheral_design_if u_bus (clk);

  // Connect the memory model to the TileLink interface.
  peripheral_design u_dut (
    .clk      (u_bus.clk),
    .rst_n    (u_bus.rst_n),
    .a_valid  (u_bus.a_valid),
    .a_ready  (u_bus.a_ready),
    .a_opcode (u_bus.a_opcode),
    .a_param  (u_bus.a_param),
    .a_size   (u_bus.a_size),
    .a_source (u_bus.a_source),
    .a_address(u_bus.a_address),
    .a_mask   (u_bus.a_mask),
    .a_data   (u_bus.a_data),
    .a_corrupt(u_bus.a_corrupt),
    .d_valid  (u_bus.d_valid),
    .d_ready  (u_bus.d_ready),
    .d_opcode (u_bus.d_opcode),
    .d_param  (u_bus.d_param),
    .d_size   (u_bus.d_size),
    .d_source (u_bus.d_source),
    .d_sink   (u_bus.d_sink),
    .d_denied (u_bus.d_denied),
    .d_data   (u_bus.d_data),
    .d_corrupt(u_bus.d_corrupt)
  );

  // Start the class-based test with the shared interface.
  peripheral_test u_test (u_bus);

  // Capture the complete testbench hierarchy for waveform analysis.
  initial begin : p_trace
    $dumpfile("dump.vcd");
    $dumpvars(0, peripheral_testbench);
  end
endmodule
