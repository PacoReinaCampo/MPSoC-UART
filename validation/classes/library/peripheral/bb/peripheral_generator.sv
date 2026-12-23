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
//              openMSP430 BackBone Bus Interface                             //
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

// Queue Backbone writes and matching reads for the driver.
class peripheral_generator;
  // Write and read pair count for stimulus generation.
  int count;
  // FIFO of stimulus requests awaiting the driver.
  mailbox #(peripheral_transaction) generator_to_driver;

  // Retain the mailbox that supplies transactions to the driver.
  function new(
  // Stimulus mailbox shared with the generator.
               input mailbox#(peripheral_transaction) generator_to_driver);
    this.generator_to_driver = generator_to_driver;
  endfunction

  // Queue a write followed by a read at the same address.
  task push_wr_rd(input logic [13:0] address,  // Target address.
                  input logic [15:0] write_data,  // Write payload.
                  input logic [1:0] byte_enable  // Active byte lanes.
                    );
    // Separate handles keep the write and read transactions independent.
    peripheral_transaction wr_tr;
    peripheral_transaction rd_tr;
    wr_tr          = new();
    wr_tr.addr     = address;
    wr_tr.wdata    = write_data;
    wr_tr.strb     = byte_enable;
    wr_tr.is_write = 1'b1;
    generator_to_driver.put(wr_tr);

    rd_tr          = new();
    rd_tr.addr     = address;
    rd_tr.wdata    = '0;
    rd_tr.strb     = 2'b00;
    rd_tr.is_write = 1'b0;
    generator_to_driver.put(rd_tr);
  endtask

  // Generate write and read pairs for the selected addresses.
  task run();
    // 1. Write BAUD = 0x0002 (16-bit) & readback
    push_wr_rd(14'h0041, 16'h0002, 2'b11);
    // 2. Write BAUD_LO = 0x5A & readback
    push_wr_rd(14'h0041, 16'h005A, 2'b01);
    // 3. Write BAUD_HI = 0xA5 & readback
    push_wr_rd(14'h0041, 16'hA500, 2'b10);
    // 4. Restore BAUD = 0x0002 & readback
    push_wr_rd(14'h0041, 16'h0002, 2'b11);
    // 5. Write CTRL = 0x0001 (EN=1) & readback
    push_wr_rd(14'h0040, 16'h0001, 2'b01);
    // 6. Write CTRL = 0x0053 & readback
    push_wr_rd(14'h0040, 16'h0053, 2'b01);
    // 7. Write CTRL = 0x0001 & readback
    push_wr_rd(14'h0040, 16'h0001, 2'b01);
    // 8. Write DATA_TX = 0x00A5 & readback
    push_wr_rd(14'h0042, 16'h00A5, 2'b01);
  endtask
endclass
