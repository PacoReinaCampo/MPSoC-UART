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
//              UVM BFM Design Template                                       //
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

import peripheral_apb4_pkg::*;

// Provide a APB4 memory model for directed and randomized accesses.
module peripheral_design #(
  // Number of words in the bus model.
  parameter MEM_DEPTH = 64
) (
  // APB4 bus with active-low PRESETn.
  input logic pclk,
  input logic presetn,

  // Address, access controls and write data.
  input logic [PADDR_SIZE-1:0] paddr,
  input logic [           2:0] pprot,
  input logic                  psel,
  input logic                  penable,
  input logic                  pwrite,
  input logic [PDATA_SIZE-1:0] pwdata,
  input logic [PSTRB_SIZE-1:0] pstrb,

  // Transfer completion, returned data and error status.
  output logic                  pready,
  output logic [PDATA_SIZE-1:0] prdata,
  output logic                  pslverr
);

  // Word storage cleared by the bus reset.
  logic [PDATA_SIZE-1:0] memory[0:MEM_DEPTH-1];

  // Word index and range checks for the selected memory address.
  wire [5:0] word_idx = paddr[7:2];
  wire       addr_oob = (paddr[PADDR_SIZE-1:8] != '0);

  // Loop indices for clearing storage and applying writes.
  integer word_index;
  integer byte_index;

  // Prepare the response in setup and commit enabled byte lanes in the access phase.
  always @(posedge pclk or negedge presetn) begin : p_bus_transfer
    if (!presetn) begin
      for (word_index = 0; word_index < MEM_DEPTH; word_index = word_index + 1) begin
        memory[word_index] <= '0;
      end
      pready  <= 1'b0;
      prdata  <= '0;
      pslverr <= PSLVERR_OKAY;
    end else begin
      if (psel && !penable) begin
        // SETUP phase: prepare 0-wait-state response for ACCESS phase
        pready  <= 1'b1;
        pslverr <= addr_oob ? PSLVERR_ERROR : PSLVERR_OKAY;
        if (!pwrite) begin
          prdata <= addr_oob ? '0 : memory[word_idx];
        end
      end else if (psel && penable && pready) begin
        // ACCESS phase completes on this rising edge
        if (pwrite && !addr_oob) begin
          for (byte_index = 0; byte_index < PSTRB_SIZE; byte_index = byte_index + 1) begin
            if (pstrb[byte_index]) begin
              memory[word_idx][8*byte_index+:8] <= pwdata[8*byte_index+:8];
            end
          end
        end
        pready  <= 1'b0;
        pslverr <= PSLVERR_OKAY;
      end else begin
        pready  <= 1'b0;
        pslverr <= PSLVERR_OKAY;
      end
    end
  end

endmodule
