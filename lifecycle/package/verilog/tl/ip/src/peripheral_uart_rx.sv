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

// Receive a UART frame by sampling the start, payload, parity and stop intervals.
module peripheral_uart_rx (
  // Clock and active-low asynchronous reset.
  input  logic        clk_i,
  input  logic        rstn_i,
  input  logic        rx_i,
  input  logic [15:0] cfg_div_i,
  input  logic        cfg_en_i,
  input  logic        cfg_parity_en_i,
  input  logic [ 1:0] cfg_bits_i,
  output logic        busy_o,
  output logic        err_o,
  input  logic        err_clr_i,
  output logic [ 7:0] rx_data_o,
  output logic        rx_valid_o,
  input  logic        rx_ready_i
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Serial frame phase encodings.
  parameter [2:0] STATE_IDLE = 3'b110;
  parameter [2:0] STATE_START_BIT = 3'b101;
  parameter [2:0] STATE_DATA = 3'b100;
  parameter [2:0] STATE_SAVE_DATA = 3'b011;
  parameter [2:0] STATE_PARITY = 3'b010;
  parameter [2:0] STATE_STOP_BIT = 3'b001;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Registered serial phase and combinational successor.
  logic [2:0] current_state;
  logic [2:0] next_state;

  // Current and next contents of the serial shift register.
  logic [7:0] shift_data;
  logic [7:0] shift_data_next;

  // Serial input history for start-bit detection.
  logic [2:0] rx_sync;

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

  // Start-bit timing and receive error control.
  logic start_bit;
  logic set_error;
  logic rx_fall;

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

  // Select the next receive phase and the shift and parity operations.
  always @(*) begin : p_rx_decode
    next_state      = current_state;
    sample_data     = 1'b0;
    bit_count_next  = bit_count;
    shift_data_next = shift_data;
    rx_valid_o      = 1'b0;
    baudgen_en      = 1'b0;
    start_bit       = 1'b0;
    parity_bit_next = parity_bit;
    set_error       = 1'b0;
    case (current_state)
      STATE_IDLE: begin
        if (rx_fall) begin
          next_state = STATE_START_BIT;
          baudgen_en = 1'b1;
          start_bit  = 1'b1;
        end
      end
      STATE_START_BIT: begin
        parity_bit_next = 1'b0;
        baudgen_en      = 1'b1;
        start_bit       = 1'b1;
        if (bit_done) begin
          next_state = STATE_DATA;
        end
      end
      STATE_DATA: begin
        baudgen_en      = 1'b1;
        parity_bit_next = parity_bit ^ rx_sync[2];
        case (cfg_bits_i)
          2'b00: shift_data_next = {3'b000, rx_sync[2], shift_data[4:1]};
          2'b01: shift_data_next = {2'b00, rx_sync[2], shift_data[5:1]};
          2'b10: shift_data_next = {1'b0, rx_sync[2], shift_data[6:1]};
          2'b11: shift_data_next = {rx_sync[2], shift_data[7:1]};
        endcase
        if (bit_done) begin
          sample_data = 1'b1;
          if (bit_count == target_bits) begin
            bit_count_next = 'h0;
            next_state     = STATE_SAVE_DATA;
          end else begin
            bit_count_next = bit_count + 1;
          end
        end
      end
      STATE_SAVE_DATA: begin
        baudgen_en = 1'b1;
        rx_valid_o = 1'b1;
        if (rx_ready_i) begin
          if (cfg_parity_en_i) begin
            next_state = STATE_PARITY;
          end else begin
            next_state = STATE_STOP_BIT;
          end
        end
      end
      STATE_PARITY: begin
        baudgen_en = 1'b1;
        if (bit_done) begin
          if (parity_bit != rx_sync[2]) begin
            set_error = 1'b1;
          end
          next_state = STATE_STOP_BIT;
        end
      end
      STATE_STOP_BIT: begin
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

  // Capture receive progress and the sampled payload on the rising clock edge.
  always @(posedge clk_i or negedge rstn_i) begin : p_rx_registers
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

  assign rx_fall = ~rx_sync[1] & rx_sync[2];

  // Sample the asynchronous serial input before edge detection.
  always @(posedge clk_i or negedge rstn_i) begin : p_rx_synchronizer
    if (rstn_i == 1'b0) begin
      rx_sync <= 3'b111;
    end else begin
      if (cfg_en_i) begin
        rx_sync <= {rx_sync[1:0], rx_i};
      end else begin
        rx_sync <= 3'b111;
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
        if (!start_bit && (baud_cnt == cfg_div_i)) begin
          baud_cnt <= 'h0;
          bit_done <= 1'b1;
        end else if (start_bit && (baud_cnt == {1'b0, cfg_div_i[15:1]})) begin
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

  // Latch a parity fault until explicitly acknowledged.
  always @(posedge clk_i or negedge rstn_i) begin : p_parity_error
    if (rstn_i == 1'b0) begin
      err_o <= 1'b0;
    end else begin
      if (err_clr_i) begin
        err_o <= 1'b0;
      end else begin
        if (set_error) begin
          err_o <= 1'b1;
        end
      end
    end
  end

  assign rx_data_o = shift_data;
endmodule
