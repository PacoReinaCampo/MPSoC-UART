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
//              UVM PERIPHERAL UART Sequence Class                            //
//              UART Register Configuration & Readback Sequence               //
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

// Sequence Backbone writes and readbacks through the UVM sequencer.
class peripheral_uvm_sequence extends uvm_sequence #(peripheral_uvm_sequence_item);
  `uvm_object_utils(peripheral_uvm_sequence)
  // Write and read pair count for stimulus generation.
  int count = 8;

  // Initialize the UVM object with its factory name.
  function new(
  // Object name used by the factory.
               input string name = "peripheral_uvm_sequence");
    super.new(name);
  endfunction

  // Issue a write followed by a read at the same address.
  task send_wr_rd(input logic [13:0] address,  // Target address.
                  input logic [15:0] write_data,  // Write payload.
                  input logic [1:0] byte_enable  // Active byte lanes.
                    );
    // Use distinct items for the write and its readback.
    peripheral_uvm_sequence_item wr_item;
    peripheral_uvm_sequence_item rd_item;
    wr_item = peripheral_uvm_sequence_item::type_id::create("wr_item");
    start_item(wr_item);
    wr_item.addr     = address;
    wr_item.wdata    = write_data;
    wr_item.strb     = byte_enable;
    wr_item.is_write = 1'b1;
    finish_item(wr_item);

    rd_item = peripheral_uvm_sequence_item::type_id::create("rd_item");
    start_item(rd_item);
    rd_item.addr     = address;
    rd_item.wdata    = '0;
    rd_item.strb     = 2'b00;
    rd_item.is_write = 1'b0;
    finish_item(rd_item);
  endtask

  // Run the directed UART register sequence.
  task body();
    send_wr_rd(14'h0041, 16'h0002, 2'b11);
    send_wr_rd(14'h0041, 16'h005A, 2'b01);
    send_wr_rd(14'h0041, 16'hA500, 2'b10);
    send_wr_rd(14'h0041, 16'h0002, 2'b11);
    send_wr_rd(14'h0040, 16'h0001, 2'b01);
    send_wr_rd(14'h0040, 16'h0053, 2'b01);
    send_wr_rd(14'h0040, 16'h0001, 2'b01);
    send_wr_rd(14'h0042, 16'h00A5, 2'b01);
  endtask
endclass
