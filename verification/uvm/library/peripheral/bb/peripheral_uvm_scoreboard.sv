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

class peripheral_uvm_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(peripheral_uvm_scoreboard)
  uvm_analysis_imp #(peripheral_uvm_sequence_item, peripheral_uvm_scoreboard) item_collect_export;
  logic [ 7:0] reg_ctrl;
  logic [15:0] reg_baud;
  logic [ 7:0] reg_data_tx;
  int compare_cnt;
  int errors;
  int expected_cnt;

  function new(string name = "scoreboard", uvm_component parent = null);
    super.new(name, parent);
    item_collect_export = new("item_collect_export", this);
    compare_cnt  = 0;
    errors       = 0;
    expected_cnt = 16;
    reg_ctrl     = 8'h00;
    reg_baud     = 16'h0000;
    reg_data_tx  = 8'h00;
  endfunction

  function void write(peripheral_uvm_sequence_item tr);
    if (tr.is_write) begin
      if (tr.addr == 14'h0040 && tr.strb[0]) reg_ctrl = tr.wdata[7:0] & 8'h73;
      if (tr.addr == 14'h0041) begin
        if (tr.strb[0]) reg_baud[ 7:0] = tr.wdata[ 7:0];
        if (tr.strb[1]) reg_baud[15:8] = tr.wdata[15:8];
      end
      if (tr.addr == 14'h0042 && tr.strb[0]) reg_data_tx = tr.wdata[7:0];
    end else begin
      if (tr.addr == 14'h0040 && tr.rdata[7:0] !== reg_ctrl) begin
        errors++;
        `uvm_error("SCOREBOARD", $sformatf("BB UART CTRL mismatch: got %h exp %h", tr.rdata[7:0], reg_ctrl))
      end
      if (tr.addr == 14'h0041 && tr.rdata !== reg_baud) begin
        errors++;
        `uvm_error("SCOREBOARD", $sformatf("BB UART BAUD mismatch: got %h exp %h", tr.rdata, reg_baud))
      end
      if (tr.addr == 14'h0042 && tr.rdata[7:0] !== reg_data_tx) begin
        errors++;
        `uvm_error("SCOREBOARD", $sformatf("BB UART DATA_TX mismatch: got %h exp %h", tr.rdata[7:0], reg_data_tx))
      end
    end
    compare_cnt++;
  endfunction

  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (errors != 0 || compare_cnt != expected_cnt)
      `uvm_fatal(get_type_name(), $sformatf("UVM BB UART check failed: compared=%0d expected=%0d errors=%0d",
                                            compare_cnt, expected_cnt, errors))
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    $display("Peripheral uvm BB UART PASS (%0d transactions)", compare_cnt);
  endfunction
endclass
