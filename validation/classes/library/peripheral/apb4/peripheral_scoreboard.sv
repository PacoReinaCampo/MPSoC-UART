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

class peripheral_scoreboard;
  int compare_cnt;
  int errors;
  logic [7:0] reg_dll, reg_dlm, reg_ier, reg_lcr, reg_mcr, reg_scr;
  mailbox #(peripheral_transaction) monitor_to_scoreboard;

  function new(mailbox #(peripheral_transaction) monitor_to_scoreboard);
    this.monitor_to_scoreboard = monitor_to_scoreboard;
    compare_cnt = 0;
    errors      = 0;
    reg_dll     = 8'h00;
    reg_dlm     = 8'h00;
    reg_ier     = 8'h00;
    reg_lcr     = 8'h00;
    reg_mcr     = 8'h00;
    reg_scr     = 8'h00;
  endfunction

  task run();
    peripheral_transaction tr;
    forever begin
      monitor_to_scoreboard.get(tr);
      begin
        logic [2:0] reg_idx;
        logic [7:0] exp_byte;
        reg_idx = tr.addr[4:2];
        if (tr.err !== 1'b0) begin
          errors++;
          $fatal(1, "APB4 UART unexpected bus error at %h", tr.addr);
        end
        if (tr.is_write) begin
          case (reg_idx)
            3'd0: if (reg_lcr[7]) reg_dll = tr.wdata[7:0];
            3'd1: if (reg_lcr[7]) reg_dlm = tr.wdata[7:0]; else reg_ier = tr.wdata[7:0];
            3'd3: reg_lcr = tr.wdata[7:0];
            3'd4: reg_mcr = tr.wdata[7:0];
            3'd7: reg_scr = tr.wdata[7:0];
            default: ;
          endcase
        end else begin
          case (reg_idx)
            3'd0: exp_byte = reg_lcr[7] ? reg_dll : tr.rdata[7:0];
            3'd1: exp_byte = reg_lcr[7] ? reg_dlm : reg_ier;
            3'd3: exp_byte = reg_lcr;
            3'd4: exp_byte = reg_mcr;
            3'd7: exp_byte = reg_scr;
            default: exp_byte = tr.rdata[7:0];
          endcase
          if (tr.rdata[7:0] !== exp_byte) begin
            errors++;
            $fatal(1, "APB4 UART read mismatch at %h: got %h expected %h", tr.addr, tr.rdata[7:0], exp_byte);
          end
        end
        compare_cnt++;
      end
    end
  endtask
endclass
