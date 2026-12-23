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

`include "peripheral_model.sv"

import peripheral_ahb4_pkg::*;

// Connect the AHB4 memory model to the class-based test harness.
module peripheral_testbench;
  // Two-state clock starts low.
  bit hclk;

  // Toggle the clock every five simulation time units.
  always begin : p_clock
    #5 hclk = ~hclk;
  end

  // Share the test clock and transaction signals with the test components.
  peripheral_design_if u_bus (hclk);

  // Connect the memory model to the AHB4 interface.
  peripheral_design u_dut (
    .hclk     (u_bus.hclk),
    .hresetn  (u_bus.hresetn),
    .hsel     (u_bus.hsel),
    .haddr    (u_bus.haddr),
    .htrans   (u_bus.htrans),
    .hwrite   (u_bus.hwrite),
    .hsize    (u_bus.hsize),
    .hburst   (u_bus.hburst),
    .hprot    (u_bus.hprot),
    .hmastlock(u_bus.hmastlock),
    .hwdata   (u_bus.hwdata),
    .hready   (u_bus.hready),
    .hreadyout(u_bus.hreadyout),
    .hresp    (u_bus.hresp),
    .hrdata   (u_bus.hrdata)
  );

  // Start the class-based test with the shared interface.
  peripheral_test u_test (u_bus);

  // Capture the complete testbench hierarchy for waveform analysis.
  initial begin : p_trace
    $dumpfile("dump.vcd");
    $dumpvars(0, peripheral_testbench);
  end
endmodule
