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
//              Classes PERIPHERAL UART Scoreboard Class                      //
//              UART Register Reference Checker                               //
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

// Track writes to the UART and compare observed reads with the predicted data.
class peripheral_scoreboard;
  // Comparison and error counters for the end-of-test checks.
  int compare_cnt;
  int errors;
  // Expected control, divisor and transmit data fields.
  logic [7:0] reg_ctrl;
  logic [15:0] reg_baud;
  logic [7:0] reg_data_tx;
  // FIFO of observed transfers awaiting comparison.
  mailbox #(peripheral_transaction) monitor_to_scoreboard;

  // Bind the monitor mailbox and initialize the reference state.
  function new(
  // Observation mailbox shared with the scoreboard.
               input mailbox#(peripheral_transaction) monitor_to_scoreboard);
    this.monitor_to_scoreboard = monitor_to_scoreboard;
    compare_cnt                = 0;
    errors                     = 0;
    reg_ctrl                   = 8'h00;
    reg_baud                   = 16'h0000;
    reg_data_tx                = 8'h00;
  endfunction

  // Check each observed transaction as it leaves the monitor mailbox.
  task run();
    // Current transaction from the monitor.
    peripheral_transaction tr;
    forever begin
      // Wait for the next transfer before updating the reference state.
      monitor_to_scoreboard.get(tr);
      begin
        if (tr.is_write) begin
          if (tr.addr == 14'h0040 && tr.strb[0]) reg_ctrl = tr.wdata[7:0] & 8'h73;
          if (tr.addr == 14'h0041) begin
            if (tr.strb[0]) reg_baud[7:0] = tr.wdata[7:0];
            if (tr.strb[1]) reg_baud[15:8] = tr.wdata[15:8];
          end
          if (tr.addr == 14'h0042 && tr.strb[0]) reg_data_tx = tr.wdata[7:0];
        end else begin
          if (tr.addr == 14'h0040 && tr.rdata[7:0] !== reg_ctrl) begin
            errors++;
            $fatal(1, "BB UART CTRL mismatch: got %h expected %h", tr.rdata[7:0], reg_ctrl);
          end
          if (tr.addr == 14'h0041 && tr.rdata !== reg_baud) begin
            errors++;
            $fatal(1, "BB UART BAUD mismatch: got %h expected %h", tr.rdata, reg_baud);
          end
          if (tr.addr == 14'h0042 && tr.rdata[7:0] !== reg_data_tx) begin
            errors++;
            $fatal(1, "BB UART DATA_TX mismatch: got %h expected %h", tr.rdata[7:0], reg_data_tx);
          end
        end
        compare_cnt++;
      end
    end
  endtask
endclass
