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
//              Classes PERIPHERAL UART Generator Class                       //
//              UART Register Configuration & Readback Stimulus               //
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

class peripheral_generator;
  int count;
  mailbox #(peripheral_transaction) generator_to_driver;

  function new(mailbox #(peripheral_transaction) generator_to_driver);
    this.generator_to_driver = generator_to_driver;
  endfunction

  task push_wr_rd(input logic [31:0] a, input logic [31:0] d);
    peripheral_transaction wr_tr, rd_tr;
    wr_tr          = new();
    wr_tr.addr     = a;
    wr_tr.wdata    = d;
    wr_tr.strb     = 4'b1111;
    wr_tr.is_write = 1'b1;
    generator_to_driver.put(wr_tr);

    rd_tr          = new();
    rd_tr.addr     = a;
    rd_tr.wdata    = '0;
    rd_tr.strb     = 4'b1111;
    rd_tr.is_write = 1'b0;
    generator_to_driver.put(rd_tr);
  endtask

  task run();
    // 1. Set DLAB=1, 8N1 (LCR = 0x83) & readback
    push_wr_rd(32'h0000_000C, 32'h0000_0083);
    // 2. Write DLL = 0x02 & readback
    push_wr_rd(32'h0000_0000, 32'h0000_0002);
    // 3. Write DLM = 0x00 & readback
    push_wr_rd(32'h0000_0004, 32'h0000_0000);
    // 4. Clear DLAB=0, 8N1 (LCR = 0x03) & readback
    push_wr_rd(32'h0000_000C, 32'h0000_0003);
    // 5. Write IER = 0x05 & readback
    push_wr_rd(32'h0000_0004, 32'h0000_0005);
    // 6. Write SCR = 0x5A & readback
    push_wr_rd(32'h0000_001C, 32'h0000_005A);
    // 7. Write SCR = 0xA5 & readback
    push_wr_rd(32'h0000_001C, 32'h0000_00A5);
    // 8. Disable interrupts IER = 0x00 & readback
    push_wr_rd(32'h0000_0004, 32'h0000_0000);
  endtask
endclass
