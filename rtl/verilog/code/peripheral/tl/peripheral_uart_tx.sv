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
//              TileLink Bus Interface                                        //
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

// Transmit a buffered byte with programmable parity and stop intervals.
module peripheral_uart_tx (
  // Clock and active-low asynchronous reset.
  input  logic        clk_i,
  input  logic        rstn_i,
  output logic        tx_o,
  output logic        busy_o,
  input  logic        cfg_en_i,
  input  logic [15:0] cfg_div_i,
  input  logic        cfg_parity_en_i,
  input  logic [ 1:0] cfg_bits_i,
  input  logic        cfg_stop_bits_i,
  input  logic [ 7:0] tx_data_i,
  input  logic        tx_valid_i,
  output logic        tx_ready_o
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Serial frame phase encodings.
  parameter [2:0] STATE_IDLE = 3'b110;
  parameter [2:0] STATE_START_BIT = 3'b101;
  parameter [2:0] STATE_DATA = 3'b100;
  parameter [2:0] STATE_PARITY = 3'b011;
  parameter [2:0] STATE_STOP_BIT_FIRST = 3'b010;
  parameter [2:0] STATE_STOP_BIT_LAST = 3'b001;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Registered serial phase and combinational successor.
  logic [2:0] current_state;
  logic [2:0] next_state;

  // Current and next contents of the serial shift register.
  logic [7:0] shift_data;
  logic [7:0] shift_data_next;

  // Current and next positions in the serial payload.
  logic [2:0] bit_count;
  logic [2:0] bit_count_next;

  // Index of the last payload bit for this frame length.
  logic [2:0] target_bits;

  // Current and next parity accumulators.
  logic parity_bit;
  logic parity_bit_next;

  // Enable payload capture at the selected bit boundary.
  logic sample_data;

  // Baud divider, count enable and end-of-bit indication.
  logic [15:0] baud_cnt;
  logic        baudgen_en;
  logic        bit_done;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  assign busy_o = (current_state != STATE_IDLE);

  // Convert the two-bit length selection to the index of the last data bit.
  always @(*) begin : p_word_length
    case (cfg_bits_i)
      2'b00: target_bits = 3'h4;
      2'b01: target_bits = 3'h5;
      2'b10: target_bits = 3'h6;
      2'b11: target_bits = 3'h7;
    endcase
  end

  // Select the next transmit phase and drive the serial line for the current bit.
  always @(*) begin : p_tx_decode
    next_state      = current_state;
    tx_o            = 1'b1;
    sample_data     = 1'b0;
    bit_count_next  = bit_count;
    shift_data_next = {1'b1, shift_data[7:1]};
    tx_ready_o      = 1'b0;
    baudgen_en      = 1'b0;
    parity_bit_next = parity_bit;
    case (current_state)
      STATE_IDLE: begin
        if (cfg_en_i) begin
          tx_ready_o = 1'b1;
          if (tx_valid_i) begin
            next_state      = STATE_START_BIT;
            sample_data     = 1'b1;
            shift_data_next = tx_data_i;
          end
        end
      end
      STATE_START_BIT: begin
        tx_o            = 1'b0;
        parity_bit_next = 1'b0;
        baudgen_en      = 1'b1;
        if (bit_done) next_state = STATE_DATA;
      end
      STATE_DATA: begin
        tx_o            = shift_data[0];
        baudgen_en      = 1'b1;
        parity_bit_next = parity_bit ^ shift_data[0];
        if (bit_done) begin
          if (bit_count == target_bits) begin
            bit_count_next = 'h0;
            if (cfg_parity_en_i) begin
              next_state = STATE_PARITY;
            end else begin
              next_state = STATE_STOP_BIT_FIRST;
            end
          end else begin
            bit_count_next = bit_count + 1;
            sample_data    = 1'b1;
          end
        end
      end
      STATE_PARITY: begin
        tx_o       = parity_bit;
        baudgen_en = 1'b1;
        if (bit_done) next_state = STATE_STOP_BIT_FIRST;
      end
      STATE_STOP_BIT_FIRST: begin
        tx_o       = 1'b1;
        baudgen_en = 1'b1;
        if (bit_done) begin
          if (cfg_stop_bits_i) begin
            next_state = STATE_STOP_BIT_LAST;
          end else begin
            next_state = STATE_IDLE;
          end
        end
      end
      STATE_STOP_BIT_LAST: begin
        tx_o       = 1'b1;
        baudgen_en = 1'b1;
        if (bit_done) begin
          next_state = STATE_IDLE;
        end
      end
      default: begin
        next_state = STATE_IDLE;
      end
    endcase
  end

  // Register the transmit phase, payload and running parity on the rising clock edge.
  always @(posedge clk_i or negedge rstn_i) begin : p_tx_registers
    if (rstn_i == 1'b0) begin
      current_state <= STATE_IDLE;
      shift_data    <= 8'hFF;
      bit_count     <= 'h0;
      parity_bit    <= 1'b0;
    end else begin
      if (bit_done) begin
        parity_bit <= parity_bit_next;
      end
      if (sample_data) begin
        shift_data <= shift_data_next;
      end
      bit_count <= bit_count_next;
      if (cfg_en_i) begin
        current_state <= next_state;
      end else begin
        current_state <= STATE_IDLE;
      end
    end
  end

  // Count enabled clocks until the configured bit interval expires.
  always @(posedge clk_i or negedge rstn_i) begin : p_baud_timer
    if (rstn_i == 1'b0) begin
      baud_cnt <= 'h0;
      bit_done <= 1'b0;
    end else begin
      if (baudgen_en) begin
        if (baud_cnt == cfg_div_i) begin
          baud_cnt <= 'h0;
          bit_done <= 1'b1;
        end else begin
          baud_cnt <= baud_cnt + 1;
          bit_done <= 1'b0;
        end
      end else begin
        baud_cnt <= 'h0;
        bit_done <= 1'b0;
      end
    end
  end
endmodule
