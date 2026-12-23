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
//              UVM PERIPHERAL UART Scoreboard Class                          //
//              UART Register Reference Checker                               //
//              AMBA4 AXI4 Bus Interface                                      //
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
class peripheral_uvm_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(peripheral_uvm_scoreboard)
  // Analysis endpoint for incoming monitor observations.
  uvm_analysis_imp #(peripheral_uvm_sequence_item, peripheral_uvm_scoreboard) item_collect_export;
  // Expected UART bytes, including the divisor latch selected by DLAB.
  logic [7:0] reg_dll;
  logic [7:0] reg_dlm;
  logic [7:0] reg_ier;
  logic [7:0] reg_lcr;
  logic [7:0] reg_mcr;
  logic [7:0] reg_scr;
  // Comparison and error counters for the end-of-test checks.
  int compare_cnt;
  int errors;
  int expected_cnt;

  // Pass the instance name and parent to the UVM component hierarchy.
  function new(input string name = "scoreboard",  // Factory instance name.
               input uvm_component parent = null  // Parent component.
                 );
    super.new(name, parent);
    item_collect_export = new("item_collect_export", this);
    compare_cnt         = 0;
    errors              = 0;
    expected_cnt        = 16;
    reg_dll             = 8'h00;
    reg_dlm             = 8'h00;
    reg_ier             = 8'h00;
    reg_lcr             = 8'h00;
    reg_mcr             = 8'h00;
    reg_scr             = 8'h00;
  endfunction

  // Update the reference state or check a read in the analysis callback.
  function void write(
  // Transfer published by the monitor.
                      input peripheral_uvm_sequence_item tr);
    // Register selector and predicted UART read byte.
    logic [2:0] reg_idx;
    logic [7:0] exp_byte;
    reg_idx = tr.addr[4:2];
    if (tr.err !== 1'b0) begin
      errors++;
      `uvm_error("SCOREBOARD", $sformatf("AXI4 UART unexpected error at %h", tr.addr))
    end else if (tr.is_write) begin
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
        `uvm_error("SCOREBOARD", $sformatf("AXI4 UART read mismatch at %h: got %h exp %h", tr.addr, tr.rdata[7:0],
                                           exp_byte))
      end
    end
    compare_cnt++;
  endfunction

  // Check both the error count and the number of observed transactions.
  function void check_phase(
  // UVM phase supplied by the scheduler.
                            input uvm_phase phase);
    super.check_phase(phase);
    if (errors != 0 || compare_cnt != expected_cnt)
      `uvm_fatal(get_type_name(), $sformatf(
                 "UVM AXI4 UART check failed: compared=%0d expected=%0d errors=%0d", compare_cnt, expected_cnt, errors))
  endfunction

  // Report the number of comparisons at the end of the test.
  function void report_phase(
  // UVM phase supplied by the scheduler.
                             input uvm_phase phase);
    super.report_phase(phase);
    $display("Peripheral uvm AXI4 UART PASS (%0d transactions)", compare_cnt);
  endfunction
endclass
