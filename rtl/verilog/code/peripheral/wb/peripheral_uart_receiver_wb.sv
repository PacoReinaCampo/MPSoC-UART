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
//              WishBone Bus Interface                                        //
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
//   Jacob Gorban <gorban@opencores.org>
//   Igor Mohor <igorm@opencores.org>
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

`include "peripheral_uart_pkg.sv"

// Receive serial frames with oversampling, timeout and break detection.
module peripheral_uart_receiver_wb (
  // Clock and associated data and control pins.
  input       clk,
  input       wb_rst_i,
  input [7:0] lcr,
  input       rf_pop,
  input       srx_pad_i,
  input       enable,
  input       rx_reset,
  input       lsr_mask,

  // Receive timeout, FIFO status and serial state.
  output reg [                     9:0] counter_t,
  output     [`UART_FIFO_COUNTER_W-1:0] rf_count,
  output     [`UART_FIFO_REC_WIDTH-1:0] rf_data_out,
  output                                rf_overrun,
  output                                rf_error_bit,
  output reg [                     3:0] rstate,
  output                                rf_push_pulse
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Serial frame phase encodings.
  parameter STATE_IDLE = 4'd0;
  parameter STATE_REC_START = 4'd1;
  parameter STATE_REC_BIT = 4'd2;
  parameter STATE_REC_PARITY = 4'd3;
  parameter STATE_REC_STOP = 4'd4;
  parameter STATE_CHECK_PARITY = 4'd5;
  parameter STATE_REC_PREPARE = 4'd6;
  parameter STATE_END_BIT = 4'd7;
  parameter STATE_CALC_PARITY = 4'd8;
  parameter STATE_WAIT1 = 4'd9;
  parameter STATE_PUSH = 4'd10;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Receive timing, bit index and captured frame status.
  reg [3:0] rcounter16;
  reg [2:0] rbit_counter;
  reg [7:0] rshift;  // receiver shift register
  reg       rparity;  // received parity
  reg       rparity_error;
  reg       rframing_error;  // framing error flag
  reg       rparity_xor;
  reg [7:0] counter_b;  // counts the 0 (low) signals
  reg       rf_push_q;

  // RX FIFO signals
  reg [`UART_FIFO_REC_WIDTH-1:0] rf_data_in;
  reg                            rf_push;

  // Indicates a sustained low receive level.
  wire break_error;

  // Midpoint and terminal count detection for receive sampling.
  wire rcounter16_eq_7;
  wire rcounter16_eq_0;

  // Next count for the receive oversampling timer.
  wire [3:0] rcounter16_minus_1;

  // value to be set to timeout counter
  reg [9:0] toc_value;

  // value to be set to break counter
  wire [7:0] brc_value;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  assign break_error = (counter_b == 0);

  assign rcounter16_eq_7 = (rcounter16 == 4'd7);
  assign rcounter16_eq_0 = (rcounter16 == 4'd0);

  assign rcounter16_minus_1 = rcounter16 - 3'd1;

  // RX FIFO instance
  peripheral_uart_rfifo_wb #(
    .FIFO_WIDTH    (`UART_FIFO_REC_WIDTH),
    .FIFO_DEPTH    (16),
    .FIFO_POINTER_W(4),
    .FIFO_COUNTER_W(5)
  ) u_uart_rfifo_wb (
    .clk         (clk),
    .wb_rst_i    (wb_rst_i),
    .data_in     (rf_data_in),
    .data_out    (rf_data_out),
    .push        (rf_push_pulse),
    .pop         (rf_pop),
    .overrun     (rf_overrun),
    .count       (rf_count),
    .error_bit   (rf_error_bit),
    .fifo_reset  (rx_reset),
    .reset_status(lsr_mask)
  );

  // Sample the serial frame and pass data and error flags to the receive queue.
  always @(posedge clk or posedge wb_rst_i) begin : p_receive_frame
    if (wb_rst_i) begin
      rstate         <= STATE_IDLE;
      rcounter16     <= 0;
      rbit_counter   <= 0;
      rparity_xor    <= 1'b0;
      rframing_error <= 1'b0;
      rparity_error  <= 1'b0;
      rparity        <= 1'b0;
      rshift         <= 0;
      rf_push        <= 1'b0;
      rf_data_in     <= 0;
    end else if (enable) begin
      case (rstate)
        STATE_IDLE: begin
          rf_push    <= 1'b0;
          rf_data_in <= 0;
          rcounter16 <= 4'b1110;
          if (srx_pad_i == 1'b0 & ~break_error) begin  // detected a pulse (start bit?)
            rstate <= STATE_REC_START;
          end
        end
        STATE_REC_START: begin
          rf_push <= 1'b0;
          if (rcounter16_eq_7) begin  // check the pulse
            if (srx_pad_i == 1'b1) begin  // no start bit
              rstate <= STATE_IDLE;
            end else begin  // start bit detected
              rstate <= STATE_REC_PREPARE;
            end
          end
          rcounter16 <= rcounter16_minus_1;
        end
        STATE_REC_PREPARE: begin
          case (lcr[1:0])  // number of bits in a word UART_LC_BITS
            2'b00: rbit_counter <= 3'b100;
            2'b01: rbit_counter <= 3'b101;
            2'b10: rbit_counter <= 3'b110;
            2'b11: rbit_counter <= 3'b111;
          endcase
          if (rcounter16_eq_0) begin
            rstate     <= STATE_REC_BIT;
            rcounter16 <= 4'b1110;
            rshift     <= 0;
          end else begin
            rstate <= STATE_REC_PREPARE;
          end
          rcounter16 <= rcounter16_minus_1;
        end
        STATE_REC_BIT: begin
          if (rcounter16_eq_0) begin
            rstate <= STATE_END_BIT;
          end
          if (rcounter16_eq_7)  // read the bit
            case (lcr[1:0])  // number of bits in a word UART_LC_BITS
              2'b00: rshift[4:0] <= {srx_pad_i, rshift[4:1]};
              2'b01: rshift[5:0] <= {srx_pad_i, rshift[5:1]};
              2'b10: rshift[6:0] <= {srx_pad_i, rshift[6:1]};
              2'b11: rshift[7:0] <= {srx_pad_i, rshift[7:1]};
            endcase
          rcounter16 <= rcounter16_minus_1;
        end
        STATE_END_BIT: begin
          if (rbit_counter == 3'b0) begin  // no more bits in word
            if (lcr[`UART_LC_PE]) begin  // choose state based on parity
              rstate <= STATE_REC_PARITY;
            end else begin
              rstate        <= STATE_REC_STOP;
              rparity_error <= 1'b0;  // no parity - no error :)
            end
          end else begin  // else we have more bits to read
            rstate       <= STATE_REC_BIT;
            rbit_counter <= rbit_counter - 3'd1;
          end
          rcounter16 <= 4'b1110;
        end
        STATE_REC_PARITY: begin
          if (rcounter16_eq_7) begin  // read the parity
            rparity <= srx_pad_i;
            rstate  <= STATE_CALC_PARITY;
          end
          rcounter16 <= rcounter16_minus_1;
        end
        STATE_CALC_PARITY: begin  // rcounter equals 6
          rcounter16  <= rcounter16_minus_1;
          rparity_xor <= ^{rshift, rparity};  // calculate parity on all incoming data
          rstate      <= STATE_CHECK_PARITY;
        end
        STATE_CHECK_PARITY: begin  // rcounter equals 5
          case ({
            lcr[`UART_LC_EP], lcr[`UART_LC_SP]
          })
            2'b00: rparity_error <= rparity_xor == 0;  // no error if parity 1
            2'b01: rparity_error <= ~rparity;  // parity should sticked to 1
            2'b10: rparity_error <= rparity_xor == 1;  // error if parity is odd
            2'b11: rparity_error <= rparity;  // parity should be sticked to 0
          endcase
          rcounter16 <= rcounter16_minus_1;
          rstate     <= STATE_WAIT1;
        end
        STATE_WAIT1:
        if (rcounter16_eq_0) begin
          rstate     <= STATE_REC_STOP;
          rcounter16 <= 4'b1110;
        end else begin
          rcounter16 <= rcounter16_minus_1;
        end
        STATE_REC_STOP: begin
          if (rcounter16_eq_7) begin  // read the parity
            rframing_error <= !srx_pad_i;  // no framing error if input is 1 (stop bit)
            rstate         <= STATE_PUSH;
          end
          rcounter16 <= rcounter16_minus_1;
        end
        STATE_PUSH: begin
          // $display($time, ": received: %b", rf_data_in);
          if (srx_pad_i | break_error) begin
            if (break_error) begin
              rf_data_in <= {8'b0, 3'b100};  // break input (empty character) to receiver FIFO
            end else begin
              rf_data_in <= {rshift, 1'b0, rparity_error, rframing_error};
            end
            rf_push <= 1'b1;
            rstate  <= STATE_IDLE;
          end else
            if (~rframing_error) begin  // There's always a framing before break_error -> wait for break or srx_pad_i
            rf_data_in <= {rshift, 1'b0, rparity_error, rframing_error};
            rf_push    <= 1'b1;
            rcounter16 <= 4'b1110;
            rstate     <= STATE_REC_START;
          end
        end
        default: begin
          rstate <= STATE_IDLE;
        end
      endcase
    end  // if (enable)
  end  // always of receiver

  // Retain the push level for single-cycle edge detection.
  always @(posedge clk or posedge wb_rst_i) begin : p_fifo_push_history
    if (wb_rst_i) begin
      rf_push_q <= 0;
    end else begin
      rf_push_q <= rf_push;
    end
  end

  assign rf_push_pulse = rf_push & ~rf_push_q;

  // Break condition detection.
  // The receive state machine uses the frame length selected by the line control register.
  always @(lcr) begin : p_timeout_length
    case (lcr[3:0])
      4'b0000:                            toc_value = 447;  // 7 bits
      4'b0100:                            toc_value = 479;  // 7.5 bits
      4'b0001, 4'b1000:                   toc_value = 511;  // 8 bits
      4'b1100:                            toc_value = 543;  // 8.5 bits
      4'b0010, 4'b0101, 4'b1001:          toc_value = 575;  // 9 bits
      4'b0011, 4'b0110, 4'b1010, 4'b1101: toc_value = 639;  // 10 bits
      4'b0111, 4'b1011, 4'b1110:          toc_value = 703;  // 11 bits
      4'b1111:                            toc_value = 767;  // 12 bits
    endcase  // case(lcr[3:0])
  end
  assign brc_value = toc_value[9:2];  // Break detection spans one character rather than four.

  // Measure the duration of a continuous low level on the receive pin.
  always @(posedge clk or posedge wb_rst_i) begin : p_break_timer
    if (wb_rst_i) begin
      counter_b <= 8'd159;
    end else if (srx_pad_i) begin
      counter_b <= brc_value;  // character time length - 1
    end else if (enable & counter_b != 8'b0) begin  // only work on enable times  break not reached.
      counter_b <= counter_b - 8'd1;  // decrement break counter
    end
  end  // always of break condition detection

  // Timeout condition detection
  always @(posedge clk or posedge wb_rst_i) begin : p_timeout_timer
    if (wb_rst_i) begin
      counter_t <= 10'd639;  // 10 bits for the default 8N1
    end else if (rf_push_pulse || rf_pop ||
                 rf_count == 0) begin  // counter is reset when RX FIFO is empty, accessed or above trigger level
      counter_t <= toc_value;
    end else if (enable && counter_t != 10'b0) begin  // we don't want to underflow
      counter_t <= counter_t - 10'd1;
    end
  end
endmodule
