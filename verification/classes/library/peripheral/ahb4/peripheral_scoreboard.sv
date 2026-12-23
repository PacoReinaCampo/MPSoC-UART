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

// Track writes to the UART and compare observed reads with the predicted data.
class peripheral_scoreboard;
  // Comparison and error counters for the end-of-test checks.
  int compare_cnt;
  int errors;
  // Expected UART bytes, including the divisor latch selected by DLAB.
  logic [7:0] reg_dll;
  logic [7:0] reg_dlm;
  logic [7:0] reg_ier;
  logic [7:0] reg_lcr;
  logic [7:0] reg_mcr;
  logic [7:0] reg_scr;
  // FIFO of observed transfers awaiting comparison.
  mailbox #(peripheral_transaction) monitor_to_scoreboard;

  // Bind the monitor mailbox and initialize the reference state.
  function new(
  // Observation mailbox shared with the scoreboard.
               input mailbox#(peripheral_transaction) monitor_to_scoreboard);
    this.monitor_to_scoreboard = monitor_to_scoreboard;
    compare_cnt                = 0;
    errors                     = 0;
    reg_dll                    = 8'h00;
    reg_dlm                    = 8'h00;
    reg_ier                    = 8'h00;
    reg_lcr                    = 8'h00;
    reg_mcr                    = 8'h00;
    reg_scr                    = 8'h00;
  endfunction

  // Check each observed transaction as it leaves the monitor mailbox.
  task run();
    // Current transaction from the monitor.
    peripheral_transaction tr;
    forever begin
      // Wait for the next transfer before updating the reference state.
      monitor_to_scoreboard.get(tr);
      begin
        // Register selector and predicted UART read byte.
        logic [2:0] reg_idx;
        logic [7:0] exp_byte;
        reg_idx = tr.addr[4:2];
        if (tr.err !== 1'b0) begin
          errors++;
          $fatal(1, "AHB4 UART unexpected bus error at %h", tr.addr);
        end
        if (tr.is_write) begin
          case (reg_idx)
            3'd0:    if (reg_lcr[7]) reg_dll = tr.wdata[7:0];
            3'd1:    if (reg_lcr[7]) reg_dlm = tr.wdata[7:0];
 else reg_ier = tr.wdata[7:0];
            3'd3:    reg_lcr = tr.wdata[7:0];
            3'd4:    reg_mcr = tr.wdata[7:0];
            3'd7:    reg_scr = tr.wdata[7:0];
            default: ;
          endcase
        end else begin
          case (reg_idx)
            3'd0:    exp_byte = reg_lcr[7] ? reg_dll : tr.rdata[7:0];
            3'd1:    exp_byte = reg_lcr[7] ? reg_dlm : reg_ier;
            3'd3:    exp_byte = reg_lcr;
            3'd4:    exp_byte = reg_mcr;
            3'd7:    exp_byte = reg_scr;
            default: exp_byte = tr.rdata[7:0];
          endcase
          if (tr.rdata[7:0] !== exp_byte) begin
            errors++;
            $fatal(1, "AHB4 UART read mismatch at %h: got %h expected %h", tr.addr, tr.rdata[7:0], exp_byte);
          end
        end
        compare_cnt++;
      end
    end
  endtask
endclass
