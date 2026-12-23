// UART register, FIFO, and serial-line model for AXI4.

module peripheral_uart_axi4 #(
  // Clock rate, default framing, FIFO capacities and register base.
  parameter int          CLOCK_HZ      = 50000000,
  parameter int          DEFAULT_BAUD  = 115200,
  parameter int          TX_DEPTH      = 16,
  parameter int          RX_DEPTH      = 16,
  parameter int          DEFAULT_FRAME = 8,
  parameter int          ID_WIDTH      = 4,
  parameter logic [31:0] BASE_ADDR     = 32'h00000000
) (
  // AXI clock and active-low reset.
  input logic aclk,
  input logic aresetn,

  // Serial pins and interrupt output.
  input  logic uart_rx,
  output logic uart_tx,
  output logic irq,

  // AXI4 write address channel (AW).
  input  logic [ID_WIDTH - 1:0] awid,
  input  logic [          31:0] awaddr,
  input  logic [           7:0] awlen,
  input  logic [           2:0] awsize,
  input  logic [           1:0] awburst,
  input  logic                  awlock,
  input  logic [           3:0] awcache,
  input  logic [           2:0] awprot,
  input  logic [           3:0] awqos,
  input  logic [           3:0] awregion,
  input  logic                  awvalid,
  output logic                  awready,

  // AXI4 write data channel (W).
  input  logic [31:0] wdata,
  input  logic [ 3:0] wstrb,
  input  logic        wlast,
  input  logic        wvalid,
  output logic        wready,

  // AXI4 write response channel (B).
  output logic [ID_WIDTH - 1:0] bid,
  output logic [           1:0] bresp,
  output logic                  bvalid,
  input  logic                  bready,

  // AXI4 read address channel (AR).
  input  logic [ID_WIDTH - 1:0] arid,
  input  logic [          31:0] araddr,
  input  logic [           7:0] arlen,
  input  logic [           2:0] arsize,
  input  logic [           1:0] arburst,
  input  logic                  arlock,
  input  logic [           3:0] arcache,
  input  logic [           2:0] arprot,
  input  logic [           3:0] arqos,
  input  logic [           3:0] arregion,
  input  logic                  arvalid,
  output logic                  arready,

  // AXI4 read data channel (R).
  output logic [ID_WIDTH - 1:0] rid,
  output logic [          31:0] rdata,
  output logic [           1:0] rresp,
  output logic                  rlast,
  output logic                  rvalid,
  input  logic                  rready
);
  // Largest base that leaves space for every UART register.
  localparam logic [31:0] BASE_MAX = 32'hFFFFFFDC;

  // Little-endian register offsets in bytes from BASE_ADDR.
  localparam int REG_DATA = 0;
  localparam int REG_STATUS = 4;
  localparam int REG_CONTROL = 8;
  localparam int REG_BAUD = 12;
  localparam int REG_FRAME = 16;
  localparam int REG_IRQ_ENABLE = 20;
  localparam int REG_IRQ_STATUS = 24;
  localparam int REG_FIFO_LEVEL = 28;
  localparam int REG_ERRORS = 32;

  // Register access results translated by the bus interface.
  localparam int RESP_OKAY = 0;
  localparam int RESP_SLVERR = 2;
  localparam int RESP_DECERR = 3;

  // Receive state machine, including recovery after a low stop bit.
  localparam int STATE_RX_IDLE = 0;
  localparam int STATE_RX_START = 1;
  localparam int STATE_RX_DATA = 2;
  localparam int STATE_RX_PARITY = 3;
  localparam int STATE_RX_STOP = 4;
  localparam int STATE_RX_WAIT_HIGH = 5;

  // AXI4 protocol constants.
  localparam int AXI_FIXED = 0;
  localparam int AXI_INCR = 1;
  localparam int AXI_WRAP = 2;

  // Transfer size encodings and register and bus geometry.
  localparam int SIZE_BYTE = 0;
  localparam int SIZE_HALFWORD = 1;
  localparam int SIZE_WORD = 2;
  localparam int REGISTER_WIDTH = 32;
  localparam int REGISTER_COUNT = 9;
  localparam int BUS_BYTE_LANES = 4;
  localparam int BUS_DATA_WIDTH = 32;
  localparam int BUS_ADDR_WIDTH = 32;

  // Unsigned bus word used for address and payload arithmetic.
  typedef logic [31:0] word_t;

  // Persistent state for the UART and its bus interface.
  typedef struct packed {
    // Transmit and receive FIFO storage, organized as 32-bit entries.
    logic [TX_DEPTH - 1:0][31:0] tx_fifo;
    logic [RX_DEPTH - 1:0][31:0] rx_fifo;

    // UART configuration, interrupt enables, and sticky error flags.
    logic signed [31:0] control;
    logic signed [31:0] baud;
    logic signed [31:0] frame;
    logic signed [31:0] irq_enable;
    logic signed [31:0] errors;

    // TX and RX FIFO read pointers, write pointers, and occupancy counts.
    logic signed [31:0] tr;
    logic signed [31:0] tw;
    logic signed [31:0] tc;
    logic signed [31:0] rr;
    logic signed [31:0] rw;
    logic signed [31:0] rc;

    // Transmitter output, timing, and current frame.
    logic signed [31:0] tx_line;
    logic signed [31:0] tx_busy;
    logic signed [31:0] tx_phase;
    logic signed [31:0] tx_frame;
    logic signed [31:0] tx_length;
    logic signed [31:0] tx_index;

    // Receiver state, timing, and partial frame.
    logic signed [31:0] rx_state;
    logic signed [31:0] rx_phase;
    logic signed [31:0] rx_data;
    logic signed [31:0] rx_index;
    logic signed [31:0] rx_stops;
    logic signed [31:0] rx_pe;
    logic signed [31:0] rx_fe;

    // AXI4 write burst address, beat counters, ID, and accumulated response.
    logic signed [31:0] aw_active;
    word_t aw_address;
    logic signed [31:0] aw_count;
    logic signed [31:0] aw_left;
    logic signed [31:0] aw_size;
    logic signed [31:0] aw_burst;
    logic signed [31:0] aw_ident;
    logic signed [31:0] aw_error;
    logic signed [31:0] aw_bad;

    // Buffered AXI4 write-data beat and byte strobes.
    logic signed [31:0] w_pending;
    word_t w_value;
    logic signed [31:0] w_mask;
    logic signed [31:0] w_last;

    // Buffered AXI4 write response.
    logic signed [31:0] b_pending;
    logic signed [31:0] b_ident;
    logic signed [31:0] b_error;

    // AXI4 read burst address, beat counters, and ID.
    logic signed [31:0] ar_active;
    word_t ar_address;
    logic signed [31:0] ar_count;
    logic signed [31:0] ar_left;
    logic signed [31:0] ar_size;
    logic signed [31:0] ar_burst;
    logic signed [31:0] ar_ident;
    logic signed [31:0] ar_bad;

    // Buffered AXI4 read response beat.
    logic signed [31:0] r_pending;
    word_t r_value;
    logic signed [31:0] r_ident;
    logic signed [31:0] r_error;
    logic signed [31:0] r_last;
  } state_t;

  // Read data and completion status for one register access.
  // Return the read value and the bus response code together.
  typedef struct packed {
    // Payload and access status.
    word_t data;
    int    err;
  } result_t;

  // Store current state and the proposed update for the next clock edge.
  state_t current_state;
  state_t next_state;

  // Conversions, bit extraction, and bitwise operations for 32-bit register values.
  function automatic word_t word(
    input int n  // Integer before conversion.
      );
    return word_t'(n);
  endfunction

  // Convert a bounded unsigned word to an integer.
  function automatic int uint_small(
    input word_t v  // Bounded unsigned value.
      );
    return int'(v);
  endfunction

  // Shift a word left by the requested number of bits.
  function automatic word_t shl(input word_t v,  // Source word.
                                input int n  // Left shift distance.
                                  );
    return v << n;
  endfunction

  // Return two raised to the specified exponent.
  function automatic int pow2(
    input int n  // Exponent for the power of two.
      );
    return 32'd1 << n;
  endfunction

  // Right-justify the requested bit field.
  function automatic int field(input word_t v,  // Source word.
                               input int lo,  // Least significant bit.
                               input int width  // Field width in bits.
                                 );
    return int'((v >> lo) & ((32'h1 << width) - 1));
  endfunction

  // Extract one bit and return its integer value.
  function automatic int bitval(input int n,  // Source integer.
                                input int k  // Bit position.
                                  );
    return (n >> k) & 1;
  endfunction

  // Test whether the selected bit is set.
  function automatic bit has(input int n,  // Source integer.
                             input int k  // Bit position.
                               );
    return bitval(n, k) == 1;
  endfunction

  // Combine the two integer operands with bitwise AND.
  function automatic int iand(input int a,  // Left operand.
                              input int b  // Right operand.
                                );
    return a & b;
  endfunction

  // Combine the two integer operands with bitwise OR.
  function automatic int ior(input int a,  // Left operand.
                             input int b  // Right operand.
                               );
    return a | b;
  endfunction

  // Map a byte address to its 32-bit register offset. Return -1 outside the register window.
  function automatic int decode(
    input word_t addr  // Byte address.
      );
    // Byte displacement from the configured base address.
    word_t delta;
    if ((addr < BASE_ADDR)) begin
      return (-1);
    end
    delta = (addr - BASE_ADDR);
    if ((delta > word(35))) begin
      return (-1);
    end
    return ((uint_small(delta) / 4) * 4);
  endfunction

  // Select byte lanes from the address and transfer size. Return zero for an invalid size or alignment.
  function automatic int lanes(input word_t addr,  // Byte address.
                               input int size  // Transfer size code.
                                 );
    // First byte lane and transfer length.
    int lo;
    int n;
    if (((size < 0) || (size > 2))) begin
      return 0;
    end
    lo = field(addr, 0, 2);
    n  = pow2(size);
    if ((iand(lo, (n - 1)) != 0)) begin
      return 0;
    end
    return ((pow2(n) - 1) * pow2(lo));
  endfunction

  // Expand each selected byte lane into eight mask bits for register reads and writes.
  function automatic word_t byte_mask(
    input int m  // Enabled byte lanes.
      );
    // Accumulate the intermediate result before returning it.
    word_t v;
    v = word(0);
    for (int k = 0; k < 4; k++) begin
      if (has(m, k)) begin
        v = (v | shl(word(255), (8 * k)));
      end
    end
    return v;
  endfunction

  // Compute the parity bit over the configured data width. Mode 2 selects odd parity.
  function automatic int parity_bit(input int data,  // Transfer payload.
                                    input int width,  // Field width in bits.
                                    input int mode  // Parity selection.
                                      );
    // Accumulate the parity of the selected payload bits.
    int p;
    p = 0;
    for (int k = 0; k < 9; k++) begin
      if ((k < width)) begin
        p = ((p + bitval(data, k)) % 2);
      end
    end
    if ((mode == 2)) begin
      p = (1 - p);
    end
    return p;
  endfunction

  // Advance a circular FIFO pointer, wrapping at the configured depth.
  function automatic int next_ptr(input int p,  // Current FIFO position.
                                  input int depth  // FIFO capacity.
                                    );
    if ((p == (depth - 1))) begin
      return 0;
    end
    return (p + 1);
  endfunction

  // Report FIFO availability, TX and RX activity, sticky errors, and complete TX drain.
  function automatic int status_value(
    input state_t s  // UART state for this operation.
      );
    // Accumulate the intermediate result before returning it.
    int v;
    v = 0;
    if ((s.rc > 0)) begin
      v = (v + 1);
    end
    if ((s.tc < TX_DEPTH)) begin
      v = (v + 2);
    end
    if ((s.tc == 0)) begin
      v = (v + 4);
    end
    if ((s.tx_busy == 1)) begin
      v = (v + 8);
    end
    if (((s.rx_state != STATE_RX_IDLE) && (s.rx_state != STATE_RX_WAIT_HIGH))) begin
      v = (v + 16);
    end
    if ((s.rc == RX_DEPTH)) begin
      v = (v + 32);
    end
    if ((s.errors != 0)) begin
      v = (v + 64);
    end
    if (((s.tc == 0) && (s.tx_busy == 0))) begin
      v = (v + 128);
    end
    return v;
  endfunction

  // Report raw interrupt causes for RX data, TX FIFO empty, TX drain, and sticky errors.
  function automatic int irq_value(
    input state_t s  // UART state for this operation.
      );
    // Accumulate the intermediate result before returning it.
    int v;
    v = 0;
    if ((s.rc > 0)) begin
      v = (v + 1);
    end
    if ((s.tc == 0)) begin
      v = (v + 2);
    end
    if (((s.tc == 0) && (s.tx_busy == 0))) begin
      v = (v + 4);
    end
    if ((s.errors != 0)) begin
      v = (v + 8);
    end
    return v;
  endfunction

  // Read a register value without side effects, including a look at the oldest RX entry.
  function automatic word_t peek_reg(input state_t s,  // UART state.
                                     input int offset  // Register byte offset.
                                       );
    if ((offset == REG_DATA)) begin
      if ((s.rc > 0)) begin
        return s.rx_fifo[s.rr];
      end
      return word(0);
    end
    if ((offset == REG_STATUS)) begin
      return word(status_value(s));
    end
    if ((offset == REG_CONTROL)) begin
      return word(s.control);
    end
    if ((offset == REG_BAUD)) begin
      return word(s.baud);
    end
    if ((offset == REG_FRAME)) begin
      return word(s.frame);
    end
    if ((offset == REG_IRQ_ENABLE)) begin
      return word(s.irq_enable);
    end
    if ((offset == REG_IRQ_STATUS)) begin
      return word(irq_value(s));
    end
    if ((offset == REG_FIFO_LEVEL)) begin
      // FIFO_LEVEL packs TX occupancy in the low half and RX occupancy in the high half.
      return (word(s.tc) | shl(word(s.rc), 16));
    end
    if ((offset == REG_ERRORS)) begin
      return word(s.errors);
    end
    return word(0);
  endfunction

  // Cancel the current transmission and drive the line idle. Queued TX entries are retained.
  task automatic abort_tx(
    inout state_t s  // UART state for this operation.
      );
    s.tx_line   = 1;
    s.tx_busy   = 0;
    s.tx_phase  = 0;
    s.tx_index  = 0;
    s.tx_length = 0;
    s.tx_frame  = 0;
  endtask

  // Discard the partial RX frame and return the receiver to idle. Queued RX entries are retained.
  task automatic abort_rx(
    inout state_t s  // UART state for this operation.
      );
    s.rx_state = STATE_RX_IDLE;
    s.rx_phase = 0;
    s.rx_data  = 0;
    s.rx_index = 0;
    s.rx_stops = 0;
    s.rx_pe    = 0;
    s.rx_fe    = 0;
  endtask

  // Apply byte enables, register access rules, and FIFO side effects for one bus access.
  task automatic access_reg(inout state_t s,  // UART state.
                            input word_t addr,  // Byte address.
                            input int wr,  // Write request.
                            input word_t data,  // Transfer payload.
                            input int mask,  // Selected byte lanes.
                            output result_t result  // Returned data and status.
                              );
    // Register offset, mask and decoded frame settings.
    int    offset;
    word_t value;
    word_t m;
    int    width;
    int    parity;
    // Reject unmapped addresses before any side effects. A DATA read pops an available RX entry.
    result.data = word(0);
    result.err  = RESP_OKAY;
    offset      = decode(addr);
    if ((offset < 0)) begin
      result.err = RESP_DECERR;
      return;
    end
    m = byte_mask(mask);
    if ((wr == 0)) begin
      result.data = (peek_reg(s, offset) & m);
      if (((offset == REG_DATA) && (s.rc > 0))) begin
        s.rr = next_ptr(s.rr, RX_DEPTH);
        s.rc = (s.rc - 1);
      end
      return;
    end
    // A write with no enabled byte lanes has no side effects.
    if ((mask == 0)) begin
      return;
    end

    // A DATA write queues one character when a relevant byte lane is enabled.
    if ((offset == REG_DATA)) begin
      width = (s.frame % 16);
      if ((has(mask, 0) || ((width == 9) && has(mask, 1)))) begin
        if ((s.tc == TX_DEPTH)) begin
          s.errors = ior(s.errors, 8);
        end else begin
          s.tx_fifo[s.tw] = field((data & m), 0, width);
          s.tw            = next_ptr(s.tw, TX_DEPTH);
          s.tc            = (s.tc + 1);
        end
      end
      return;
    end

    // Writing a one to a selected error bit clears it.
    if ((offset == REG_ERRORS)) begin
      s.errors = iand(s.errors, (15 - field((data & m), 0, 4)));  // Match four sticky flags.
      return;
    end
    if (((offset == REG_STATUS) || (offset == REG_IRQ_STATUS) || (offset == REG_FIFO_LEVEL))) begin
      result.err = RESP_SLVERR;
      return;
    end

    // Merge enabled bytes before validating control and configuration writes.
    value = ((peek_reg(s, offset) & (~m)) | (data & m));
    if ((offset == REG_CONTROL)) begin
      if ((value > word(7))) begin
        result.err = RESP_SLVERR;
        return;
      end
      // CONTROL bits 0, 1, and 2 enable TX, RX, and internal loopback respectively.
      s.control = uint_small(value);
      if ((!has(s.control, 0))) begin
        // Disabling TX cancels the frame in progress.
        abort_tx(s);
      end
      if ((!has(s.control, 1))) begin
        // Discard the partial receive frame.
        abort_rx(s);
      end
    end
    if ((offset == REG_IRQ_ENABLE)) begin
      s.irq_enable = field(value, 0, 4);
    end

    // Change baud or framing only when TX and RX are idle and both FIFOs are empty.
    if (((offset == REG_BAUD) || (offset == REG_FRAME))) begin
      if (((s.tx_busy == 1) || (s.tc != 0) || (s.rx_state != STATE_RX_IDLE) || (s.rc != 0))) begin
        result.err = RESP_SLVERR;
        return;
      end
      if ((offset == REG_BAUD)) begin
        if (((value == word(0)) || (value > word((CLOCK_HZ / 8))))) begin
          result.err = RESP_SLVERR;
          return;
        end
        s.baud = uint_small(value);
      end else begin
        // FRAME encodes data width in bits 3:0, parity in bits 5:4, and two stop bits in bit 6.
        width  = field(value, 0, 4);
        parity = field(value, 4, 2);
        if (((value > word(127)) || (width < 5) || (width > 9) || (parity == 3))) begin
          result.err = RESP_SLVERR;
          return;
        end
        s.frame = uint_small(value);
      end
      abort_tx(s);
      // Discard the partial receive frame.
      abort_rx(s);
    end
  endtask

  // Pop one TX entry and pack the start bit, LSB-first data, optional parity, and stop bits.
  task automatic start_tx(
    inout state_t s  // UART state for this operation.
      );
    // Payload, bit count, parity mode and stop interval count.
    int data;
    int width;
    int mode;
    int stops;
    data        = s.tx_fifo[s.tr];
    s.tr        = next_ptr(s.tr, TX_DEPTH);
    s.tc        = (s.tc - 1);
    width       = (s.frame % 16);
    mode        = ((s.frame / 16) % 4);
    stops       = (1 + bitval(s.frame, 6));
    s.tx_frame  = (2 * data);
    s.tx_length = (1 + width);
    if ((mode != 0)) begin
      s.tx_frame  = (s.tx_frame + (parity_bit(data, width, mode) * pow2(s.tx_length)));
      s.tx_length = (s.tx_length + 1);
    end
    s.tx_frame  = (s.tx_frame + ((pow2(stops) - 1) * pow2(s.tx_length)));
    s.tx_length = (s.tx_length + stops);
    s.tx_index  = 0;
    s.tx_line   = 0;
    s.tx_busy   = 1;
  endtask

  // Latch receive errors and enqueue the completed frame if the RX FIFO has room.
  task automatic finish_rx(inout state_t s,  // UART state.
                           input int line  // Sampled serial level.
                             );
    // Accumulate the intermediate result before returning it.
    word_t v;
    if ((s.rx_pe == 1)) begin
      s.errors = ior(s.errors, 1);
    end
    if ((s.rx_fe == 1)) begin
      s.errors = ior(s.errors, 2);
    end
    if ((s.rc == RX_DEPTH)) begin
      s.errors = ior(s.errors, 4);
    end else begin
      // DATA bit 31 marks a valid entry. Bits 9 and 10 carry parity and framing errors.
      v               = (shl(word(1), 31) | word(((s.rx_data + (512 * s.rx_pe)) + (1024 * s.rx_fe))));
      s.rx_fifo[s.rw] = v;
      s.rw            = next_ptr(s.rw, RX_DEPTH);
      s.rc            = (s.rc + 1);
    end

    // Wait for the line to return high if the final stop sample was low.
    // Discard the partial receive frame.
    abort_rx(s);
    if ((line == 0)) begin
      s.rx_state = STATE_RX_WAIT_HIGH;
    end
  endtask

  // Advance the independent receive and transmit timing on each peripheral clock.
  task automatic tick_uart(inout state_t s,  // UART state.
                           input int rx  // Serial input level.
                             );
    // Sampled serial line, timing threshold and active frame format.
    int line;
    int threshold;
    int width;
    int mode;
    int stops;
    // In loopback, sample TX before advancing the transmitter for this clock.
    line = rx;
    if (has(s.control, 2)) begin
      line = s.tx_line;
    end
    width = (s.frame % 16);
    mode  = ((s.frame / 16) % 4);
    stops = (1 + bitval(s.frame, 6));

    // Receive a frame by sampling near the center of each bit.
    if (has(s.control, 1)) begin
      if ((s.rx_state == STATE_RX_WAIT_HIGH)) begin
        if ((line == 1)) begin
          s.rx_state = STATE_RX_IDLE;
        end
      end else begin
        if ((s.rx_state == STATE_RX_IDLE)) begin
          if ((line == 0)) begin
            // Discard the partial receive frame.
            abort_rx(s);
            s.rx_state = STATE_RX_START;
          end
        end else begin
          // Use a half-bit delay to confirm the start bit and full-bit delays thereafter.
          s.rx_phase = (s.rx_phase + (2 * s.baud));
          threshold  = (2 * CLOCK_HZ);
          if ((s.rx_state == STATE_RX_START)) begin
            threshold = CLOCK_HZ;
          end
          if ((s.rx_phase >= threshold)) begin
            s.rx_phase = (s.rx_phase - threshold);
            if ((s.rx_state == STATE_RX_START)) begin
              if ((line == 1)) begin
                // Discard the partial receive frame.
                abort_rx(s);
              end else begin
                s.rx_state = STATE_RX_DATA;
              end
            end else begin
              if ((s.rx_state == STATE_RX_DATA)) begin
                s.rx_data  = (s.rx_data + (line * pow2(s.rx_index)));
                s.rx_index = (s.rx_index + 1);
                if ((s.rx_index == width)) begin
                  s.rx_state = STATE_RX_STOP;
                  if ((mode != 0)) begin
                    s.rx_state = STATE_RX_PARITY;
                  end
                end
              end else begin
                if ((s.rx_state == STATE_RX_PARITY)) begin
                  if ((line != parity_bit(s.rx_data, width, mode))) begin
                    s.rx_pe = 1;
                  end
                  s.rx_state = STATE_RX_STOP;
                end else begin
                  if ((line == 0)) begin
                    s.rx_fe = 1;
                  end
                  s.rx_stops = (s.rx_stops + 1);
                  if ((s.rx_stops == stops)) begin
                    finish_rx(s, line);
                  end
                end
              end
            end
          end
        end
      end
    end

    // Shift TX at each baud boundary and carry the phase remainder into queued frames.
    if (has(s.control, 0)) begin
      if ((s.tx_busy == 0)) begin
        if ((s.tc > 0)) begin
          s.tx_phase = 0;
          start_tx(s);
        end
      end else begin
        s.tx_phase = (s.tx_phase + s.baud);
        if ((s.tx_phase >= CLOCK_HZ)) begin
          s.tx_phase = (s.tx_phase - CLOCK_HZ);
          s.tx_index = (s.tx_index + 1);
          if ((s.tx_index < s.tx_length)) begin
            s.tx_line = bitval(s.tx_frame, s.tx_index);
          end else begin
            if ((s.tc > 0)) begin
              start_tx(s);
            end else begin
              // Disabling TX cancels the frame in progress.
              abort_tx(s);
            end
          end
        end
      end
    end
  endtask

  // Check burst size, alignment, lock, type, and applicable length and 4 KiB boundary rules.
  function automatic bit burst_ok(input word_t addr,  // Byte address.
                                  input int count,  // Beat count.
                                  input int size,  // Transfer size code.
                                  input int burst,  // Burst type.
                                  input int lock_bit  // Exclusive access flag.
                                    );
    int step;
    int low;
    if (((lanes(addr, size) == 0) || (lock_bit != 0) || (burst > 2))) begin
      return 1'b0;
    end
    step = pow2(size);
    low  = field(addr, 0, 12);
    if ((burst == AXI_FIXED)) begin
      return ((count <= 16) && ((low + step) <= 4096));
    end
    if ((burst == AXI_INCR)) begin
      return ((low + (count * step)) <= 4096);
    end
    return ((count == 2) || (count == 4) || (count == 8) || (count == 16));
  endfunction

  // Compute the next beat address for FIXED, INCR, and WRAP bursts.
  function automatic word_t burst_next(input word_t addr,  // Byte address.
                                       input int count,  // Beat count.
                                       input int size,  // Transfer size code.
                                       input int burst  // Burst type.
                                         );
    int step;
    int span;
    if (((burst == AXI_FIXED) || (size > 2))) begin
      return addr;
    end
    step = pow2(size);
    span = (count * step);
    if (((burst == AXI_WRAP) && (span > 0))) begin
      if ((iand(field(addr, 0, 12), (span - 1)) == (span - step))) begin
        return (addr - word((span - step)));
      end
    end
    return (addr + word(step));
  endfunction

  // Clear the FIFOs and pending bus state, restore UART defaults, and idle the TX line.
  function automatic state_t reset_state();
    state_t s;
    s.control    = 0;
    s.baud       = 0;
    s.frame      = 0;
    s.irq_enable = 0;
    s.errors     = 0;
    s.tr         = 0;
    s.tw         = 0;
    s.tc         = 0;
    s.rr         = 0;
    s.rw         = 0;
    s.rc         = 0;
    s.tx_line    = 0;
    s.tx_busy    = 0;
    s.tx_phase   = 0;
    s.tx_frame   = 0;
    s.tx_length  = 0;
    s.tx_index   = 0;
    s.rx_state   = 0;
    s.rx_phase   = 0;
    s.rx_data    = 0;
    s.rx_index   = 0;
    s.rx_stops   = 0;
    s.rx_pe      = 0;
    s.rx_fe      = 0;
    s.aw_active  = 0;
    s.aw_address = word(0);
    s.aw_count   = 0;
    s.aw_left    = 0;
    s.aw_size    = 0;
    s.aw_burst   = 0;
    s.aw_ident   = 0;
    s.aw_error   = 0;
    s.aw_bad     = 0;
    s.w_pending  = 0;
    s.w_value    = word(0);
    s.w_mask     = 0;
    s.w_last     = 0;
    s.b_pending  = 0;
    s.b_ident    = 0;
    s.b_error    = 0;
    s.ar_active  = 0;
    s.ar_address = word(0);
    s.ar_count   = 0;
    s.ar_left    = 0;
    s.ar_size    = 0;
    s.ar_burst   = 0;
    s.ar_ident   = 0;
    s.ar_bad     = 0;
    s.r_pending  = 0;
    s.r_value    = word(0);
    s.r_ident    = 0;
    s.r_error    = 0;
    s.r_last     = 0;

    // Clear both FIFO memories.
    for (int k = 0; k < TX_DEPTH; k++) begin
      s.tx_fifo[k] = 0;
    end
    for (int k = 0; k < RX_DEPTH; k++) begin
      s.rx_fifo[k] = word(0);
    end

    // Enable TX and RX with loopback disabled and the line idle high.
    s.control = 3;
    s.baud    = DEFAULT_BAUD;
    s.frame   = DEFAULT_FRAME;
    s.tx_line = 1;
    return s;
  endfunction

`ifndef SYNTHESIS
  // Simulation-only independent frame encoder and receive scoreboard.
  class uart_frame_model;
    // Construct the expected frame and return the used length.
    function automatic bit [12:0] encode(input int value,  // Payload to encode.
                                         input int width,  // Field width in bits.
                                         input int parity_mode,  // Parity selection.
                                         input int stop_count,  // Stop bit count.
                                         output int length  // Encoded frame length.
                                           );
      bit [12:0] frame_bits;
      frame_bits    = '1;
      frame_bits[0] = 1'b0;
      for (int k = 0; k < width; k++) frame_bits[k+1] = (value >> k) & 1;
      length = 1 + width;
      if (parity_mode != 0) begin
        frame_bits[length] = ^(value & ((1 << width) - 1)) ^ (parity_mode == 2);
        length++;
      end
      length += stop_count;
      return frame_bits;
    endfunction
    task automatic check_word(input word_t observed,  // Received status and payload.
                              input int expected,  // Expected payload.
                              input int width  // Field width in bits.
                                );
      a_observed :
      assert (observed[31] && !observed[10] && !observed[9] &&
              ((observed & 32'h1ff) == (expected & ((1 << width) - 1))))
      else $error("UART receive mismatch: %08h expected %0h", observed, expected);
    endtask
  endclass
`endif
`ifndef SYNTHESIS
  // Validate UART timing, FIFO ranges, and the bus address configuration.
  initial begin : p_check_parameters
    a_clock_hz :
    assert (((CLOCK_HZ >= 8) && (CLOCK_HZ <= 900000000)))
    else $fatal(1, "Invalid UART or bus parameter");
    a_default_baud :
    assert (((DEFAULT_BAUD > 0) && (DEFAULT_BAUD <= (CLOCK_HZ / 8))))
    else $fatal(1, "Invalid UART or bus parameter");
    a_tx_depth :
    assert (((TX_DEPTH >= 1) && (TX_DEPTH <= 65535)))
    else $fatal(1, "Invalid UART or bus parameter");
    a_rx_depth :
    assert (((RX_DEPTH >= 1) && (RX_DEPTH <= 65535)))
    else $fatal(1, "Invalid UART or bus parameter");
    a_default_frame :
    assert (((DEFAULT_FRAME >= 0) && (DEFAULT_FRAME <= 127) && ((DEFAULT_FRAME % 16) >= 5) &&
             ((DEFAULT_FRAME % 16) <= 9) && (((DEFAULT_FRAME / 16) % 4) != 3)))
    else $fatal(1, "Invalid UART or bus parameter");
    a_base_alignment :
    assert ((field(BASE_ADDR, 0, 2) == 0))
    else $fatal(1, "Invalid UART or bus parameter");
    a_window_bounds :
    assert ((BASE_ADDR <= BASE_MAX))
    else $fatal(1, "Invalid UART or bus parameter");
    a_id_width :
    assert (((ID_WIDTH >= 1) && (ID_WIDTH <= 16)))
    else $fatal(1, "Invalid UART or bus parameter");
  end
`endif

  // Drive bus and UART outputs and compute the next state from the current clock cycle.
  always_comb begin : p_next_logic
    state_t  s;
    result_t res;
    int      expected;
    int      mask;
    int      p_aresetn;
    int      p_uart_rx;
    int      p_uart_tx;
    int      p_irq;
    int      p_awid;
    word_t   p_awaddr;
    int      p_awlen;
    int      p_awsize;
    int      p_awburst;
    int      p_awlock;
    int      p_awcache;
    int      p_awprot;
    int      p_awqos;
    int      p_awregion;
    int      p_awvalid;
    int      p_awready;
    word_t   p_wdata;
    int      p_wstrb;
    int      p_wlast;
    int      p_wvalid;
    int      p_wready;
    int      p_bid;
    int      p_bresp;
    int      p_bvalid;
    int      p_bready;
    int      p_arid;
    word_t   p_araddr;
    int      p_arlen;
    int      p_arsize;
    int      p_arburst;
    int      p_arlock;
    int      p_arcache;
    int      p_arprot;
    int      p_arqos;
    int      p_arregion;
    int      p_arvalid;
    int      p_arready;
    int      p_rid;
    word_t   p_rdata;
    int      p_rresp;
    int      p_rlast;
    int      p_rvalid;
    int      p_rready;

    p_aresetn  = int'(aresetn);
    p_uart_rx  = int'(uart_rx);
    p_uart_tx  = 0;
    p_irq      = 0;
    p_awid     = int'(awid);
    p_awaddr   = awaddr;
    p_awlen    = int'(awlen);
    p_awsize   = int'(awsize);
    p_awburst  = int'(awburst);
    p_awlock   = int'(awlock);
    p_awcache  = int'(awcache);
    p_awprot   = int'(awprot);
    p_awqos    = int'(awqos);
    p_awregion = int'(awregion);
    p_awvalid  = int'(awvalid);
    p_awready  = 0;
    p_wdata    = wdata;
    p_wstrb    = int'(wstrb);
    p_wlast    = int'(wlast);
    p_wvalid   = int'(wvalid);
    p_wready   = 0;
    p_bid      = 0;
    p_bresp    = 0;
    p_bvalid   = 0;
    p_bready   = int'(bready);
    p_arid     = int'(arid);
    p_araddr   = araddr;
    p_arlen    = int'(arlen);
    p_arsize   = int'(arsize);
    p_arburst  = int'(arburst);
    p_arlock   = int'(arlock);
    p_arcache  = int'(arcache);
    p_arprot   = int'(arprot);
    p_arqos    = int'(arqos);
    p_arregion = int'(arregion);
    p_arvalid  = int'(arvalid);
    p_arready  = 0;
    p_rid      = 0;
    p_rdata    = word(0);
    p_rresp    = 0;
    p_rlast    = 0;
    p_rvalid   = 0;
    p_rready   = int'(rready);
    s          = current_state;
    res.data   = word(0);
    res.err    = RESP_OKAY;
    p_uart_tx  = 1;
    if ((p_aresetn == 0)) begin
      s = reset_state();
    end else begin
      // Drive TX from the stored line value and mask the raw interrupt causes.
      p_uart_tx = s.tx_line;
      if ((iand(irq_value(s), s.irq_enable) != 0)) begin
        p_irq = 1;
      end

      // Independent address and data buffers feed a register port that gives writes priority.
      // The model accepts cache, protection, QoS, and region attributes as sideband inputs.
      if (((s.aw_active == 0) && (s.b_pending == 0))) begin
        p_awready = 1;
      end
      if (((s.w_pending == 0) && (s.b_pending == 0))) begin
        p_wready = 1;
      end
      if (((s.ar_active == 0) && (s.r_pending == 0))) begin
        p_arready = 1;
      end

      // Hold B and R responses until their respective handshakes.
      p_bvalid = s.b_pending;
      p_bid    = s.b_ident;
      p_bresp  = s.b_error;
      p_rvalid = s.r_pending;
      p_rid    = s.r_ident;
      p_rdata  = s.r_value;
      p_rresp  = s.r_error;
      p_rlast  = s.r_last;
      if (((p_bvalid == 1) && (p_bready == 1))) begin
        s.b_pending = 0;
      end
      if (((p_rvalid == 1) && (p_rready == 1))) begin
        s.r_pending = 0;
      end

      // Capture independent AW, W, and AR handshakes.
      if (((p_awready == 1) && (p_awvalid == 1))) begin
        s.aw_active  = 1;
        s.aw_address = p_awaddr;
        s.aw_count   = (p_awlen + 1);
        s.aw_left    = s.aw_count;
        s.aw_size    = p_awsize;
        s.aw_burst   = p_awburst;
        s.aw_ident   = p_awid;
        s.aw_error   = RESP_OKAY;
        s.aw_bad     = 0;
        if ((!burst_ok(p_awaddr, s.aw_count, p_awsize, p_awburst, p_awlock))) begin
          s.aw_bad   = 1;
          s.aw_error = RESP_SLVERR;
        end
      end
      if (((p_wready == 1) && (p_wvalid == 1))) begin
        s.w_pending = 1;
        s.w_value   = p_wdata;
        s.w_mask    = p_wstrb;
        s.w_last    = p_wlast;
      end
      if (((p_arready == 1) && (p_arvalid == 1))) begin
        s.ar_active  = 1;
        s.ar_address = p_araddr;
        s.ar_count   = (p_arlen + 1);
        s.ar_left    = s.ar_count;
        s.ar_size    = p_arsize;
        s.ar_burst   = p_arburst;
        s.ar_ident   = p_arid;
        s.ar_bad     = 0;
        if ((!burst_ok(p_araddr, s.ar_count, p_arsize, p_arburst, p_arlock))) begin
          s.ar_bad = 1;
        end
      end

      // Service one write beat, checking WLAST and byte strobes before register access.
      if (((s.aw_active == 1) && (s.w_pending == 1))) begin
        expected = 0;
        if ((s.aw_left == 1)) begin
          expected = 1;
        end
        mask = lanes(s.aw_address, s.aw_size);
        if (((s.w_last != expected) || (iand(s.w_mask, (15 - mask)) != 0))) begin
          if ((s.aw_error < RESP_SLVERR)) begin
            s.aw_error = RESP_SLVERR;
          end
        end else begin
          if ((s.aw_bad == 0)) begin
            // Complete one register access for this beat.
            access_reg(s, s.aw_address, 1, s.w_value, s.w_mask, res);
            if ((res.err > s.aw_error)) begin
              s.aw_error = res.err;
            end
          end
        end
        s.w_pending = 0;
        s.aw_left   = (s.aw_left - 1);
        if (((expected == 1) || (s.w_last == 1))) begin
          s.b_pending = 1;
          s.b_ident   = s.aw_ident;
          s.b_error   = s.aw_error;
          s.aw_active = 0;
        end else begin
          // Write burst counters and latched address attributes.
          // Step to the next write beat within this burst.
          s.aw_address = burst_next(s.aw_address, s.aw_count, s.aw_size, s.aw_burst);
        end
      end else begin
        // Fill a free R response slot when the register port is available.
        if (((s.ar_active == 1) && (s.r_pending == 0))) begin
          s.r_value = word(0);
          s.r_error = RESP_SLVERR;
          if ((s.ar_bad == 0)) begin
            // Complete one register access for this beat.
            access_reg(s, s.ar_address, 0, word(0), lanes(s.ar_address, s.ar_size), res);
            s.r_value = res.data;
            s.r_error = res.err;
          end
          s.r_ident   = s.ar_ident;
          s.r_pending = 1;
          s.r_last    = 0;
          s.ar_left   = (s.ar_left - 1);
          if ((s.ar_left == 0)) begin
            s.r_last    = 1;
            s.ar_active = 0;
          end else begin
            // Read burst counters and latched address attributes.
            // Step to the next read beat within this burst.
            s.ar_address = burst_next(s.ar_address, s.ar_count, s.ar_size, s.ar_burst);
          end
        end
      end

      // Advance UART timing after applying any register access for this cycle.
      tick_uart(s, p_uart_rx);
    end

    // Publish the updated state and interface outputs.
    next_state = s;
    uart_tx    = (p_uart_tx != 0);
    irq        = (p_irq != 0);
    awready    = (p_awready != 0);
    wready     = (p_wready != 0);
    bid        = p_bid[ID_WIDTH-1:0];
    bresp      = p_bresp[2-1:0];
    bvalid     = (p_bvalid != 0);
    arready    = (p_arready != 0);
    rid        = p_rid[ID_WIDTH-1:0];
    rdata      = p_rdata;
    rresp      = p_rresp[2-1:0];
    rlast      = (p_rlast != 0);
    rvalid     = (p_rvalid != 0);
  end

  // Commit the next state on the clock edge and apply the interface reset.
  always_ff @(posedge aclk or negedge aresetn) begin : p_state_register
    if (aresetn == 1'b0) current_state <= reset_state();
    else current_state <= next_state;
  end
endmodule
