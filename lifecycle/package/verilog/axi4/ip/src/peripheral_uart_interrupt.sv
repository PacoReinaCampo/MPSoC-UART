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
//              Peripheral-UART for MPSoC                                     //
//              Universal Asynchronous Receiver-Transmitter for MPSoC         //
//              AMBA4 AXI4 Bus Interface                                      //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 2018-2019 by the author(s)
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

// Prioritize line errors, receive requests and transmit-empty interrupts.
module peripheral_uart_interrupt #(
  // Transmit and receive FIFO capacities in bytes.
  parameter TX_FIFO_DEPTH = 32,
  parameter RX_FIFO_DEPTH = 32
) (
  // Clock and active-low asynchronous reset.
  input logic clk_i,
  input logic rstn_i,

  // registers
  input logic [2:0] ier_i,  // interrupt enable register
  input logic       rda_i,  // receiver data available
  input logic       cti_i,  // character timeout indication

  // control logic
  input logic                           error_i,
  input logic [$clog2(RX_FIFO_DEPTH):0] rx_elements_i,
  input logic [$clog2(TX_FIFO_DEPTH):0] tx_elements_i,
  input logic [                    1:0] trigger_level_i,

  input logic [3:0] clr_int_i,  // one hot

  output logic       interrupt_o,
  output logic [3:0] iir_o
);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Selected interrupt cause and its registered value.
  logic [3:0] iir_d;
  logic [3:0] iir_q;
  logic       trigger_level_reached;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Compare FIFO occupancy against the programmable receive threshold.
  always @(*) begin : p_rx_threshold
    trigger_level_reached = 1'b0;
    case (trigger_level_i)
      2'b00: begin
        if ($unsigned(rx_elements_i) >= 1) begin
          trigger_level_reached = 1'b1;
        end
      end
      2'b01: begin
        if ($unsigned(rx_elements_i) >= 4) begin
          trigger_level_reached = 1'b1;
        end
      end
      2'b10: begin
        if ($unsigned(rx_elements_i) >= 8) begin
          trigger_level_reached = 1'b1;
        end
      end
      2'b11: begin
        if ($unsigned(rx_elements_i) >= 14) begin
          trigger_level_reached = 1'b1;
        end
      end
      default: begin
      end
    endcase
  end

  // Apply software clears before prioritizing line errors, receive requests and TX empty.
  always @(*) begin : p_prioritize_interrupts
    // Re-evaluate the receive interrupt from the current FIFO level.
    if (iir_q == 4'b1000) begin
      iir_d = 4'b0001;
    end else if (clr_int_i == 4'b0) begin
      iir_d = iir_q;
    end else begin
      iir_d = iir_q & ~(clr_int_i);
      if (iir_d[3:1] == 3'b000) begin
        iir_d = 4'b0001;
      end
    end
    // Receiver line status interrupt on: Overrun error, parity error, framing error or break interrupt
    if (ier_i[2] & error_i) begin
      iir_d = 4'b1100;
    end  // Received data available or trigger level reached in FIFO mode
      else if (ier_i[0] & (trigger_level_reached | rda_i)) begin
      iir_d = 4'b1000;
    end  // Character timeout indication
      else if (ier_i[0] & cti_i) begin
      iir_d = 4'b1000;
    end  // Transmitter holding register empty
      else if (ier_i[1] & (tx_elements_i == 0)) begin
      iir_d = 4'b0100;
    end
  end

  // Register the selected interrupt cause, with bit zero high on reset.
  always @(posedge clk_i, negedge rstn_i) begin : p_interrupt_status
    if (~rstn_i) begin
      iir_q <= 4'b0001;
    end else begin
      iir_q <= iir_d;
    end
  end

  assign iir_o       = iir_q;
  assign interrupt_o = ~iir_q[0];
endmodule
