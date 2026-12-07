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
//              AMBA4 APB4 Bus Interface                                      //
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

class peripheral_uvm_sequence extends uvm_sequence #(peripheral_uvm_sequence_item);
  `uvm_object_utils(peripheral_uvm_sequence)
  int count = 8;

  function new(string name = "peripheral_uvm_sequence");
    super.new(name);
  endfunction

  task send_wr_rd(input logic [31:0] a, input logic [31:0] d);
    peripheral_uvm_sequence_item wr_item, rd_item;
    wr_item = peripheral_uvm_sequence_item::type_id::create("wr_item");
    start_item(wr_item);
    wr_item.addr     = a;
    wr_item.wdata    = d;
    wr_item.strb     = 4'b1111;
    wr_item.is_write = 1'b1;
    finish_item(wr_item);

    rd_item = peripheral_uvm_sequence_item::type_id::create("rd_item");
    start_item(rd_item);
    rd_item.addr     = a;
    rd_item.wdata    = '0;
    rd_item.strb     = 4'b1111;
    rd_item.is_write = 1'b0;
    finish_item(rd_item);
  endtask

  task body();
    send_wr_rd(32'h0000_000C, 32'h0000_0083);
    send_wr_rd(32'h0000_0000, 32'h0000_0002);
    send_wr_rd(32'h0000_0004, 32'h0000_0000);
    send_wr_rd(32'h0000_000C, 32'h0000_0003);
    send_wr_rd(32'h0000_0004, 32'h0000_0005);
    send_wr_rd(32'h0000_001C, 32'h0000_005A);
    send_wr_rd(32'h0000_001C, 32'h0000_00A5);
    send_wr_rd(32'h0000_0004, 32'h0000_0000);
  endtask
endclass
