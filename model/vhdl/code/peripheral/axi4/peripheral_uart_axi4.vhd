-- UART register, FIFO, and serial-line model for AXI4.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- UART with an AXI4 register interface.

entity peripheral_uart_axi4 is
  generic (
    -- Clock frequency in hertz, serial defaults, FIFO depths and address mapping.
    CLOCK_HZ      : integer               := 50000000;
    DEFAULT_BAUD  : integer               := 115200;
    TX_DEPTH      : integer               := 16;
    RX_DEPTH      : integer               := 16;
    DEFAULT_FRAME : integer               := 8;
    ID_WIDTH      : integer               := 4;
    BASE_ADDR     : unsigned(31 downto 0) := x"00000000"
  );
  port (
    -- AXI4 clock, reset and bus signals.
    aclk    : in    std_logic;
    aresetn : in    std_logic;

    -- Serial pins and interrupt output.
    uart_rx : in    std_logic;
    uart_tx : out   std_logic;
    irq     : out   std_logic;

    -- AXI4 write address channel (AW).
    awid     : in    std_logic_vector(ID_WIDTH - 1 downto 0);
    awaddr   : in    std_logic_vector(31 downto 0);
    awlen    : in    std_logic_vector(7 downto 0);
    awsize   : in    std_logic_vector(2 downto 0);
    awburst  : in    std_logic_vector(1 downto 0);
    awlock   : in    std_logic;
    awcache  : in    std_logic_vector(3 downto 0);
    awprot   : in    std_logic_vector(2 downto 0);
    awqos    : in    std_logic_vector(3 downto 0);
    awregion : in    std_logic_vector(3 downto 0);
    awvalid  : in    std_logic;
    awready  : out   std_logic;

    -- AXI4 write data channel (W).
    wdata  : in    std_logic_vector(31 downto 0);
    wstrb  : in    std_logic_vector(3 downto 0);
    wlast  : in    std_logic;
    wvalid : in    std_logic;
    wready : out   std_logic;

    -- AXI4 write response channel (B).
    bid    : out   std_logic_vector(ID_WIDTH - 1 downto 0);
    bresp  : out   std_logic_vector(1 downto 0);
    bvalid : out   std_logic;
    bready : in    std_logic;

    -- AXI4 read address channel (AR).
    arid     : in    std_logic_vector(ID_WIDTH - 1 downto 0);
    araddr   : in    std_logic_vector(31 downto 0);
    arlen    : in    std_logic_vector(7 downto 0);
    arsize   : in    std_logic_vector(2 downto 0);
    arburst  : in    std_logic_vector(1 downto 0);
    arlock   : in    std_logic;
    arcache  : in    std_logic_vector(3 downto 0);
    arprot   : in    std_logic_vector(2 downto 0);
    arqos    : in    std_logic_vector(3 downto 0);
    arregion : in    std_logic_vector(3 downto 0);
    arvalid  : in    std_logic;
    arready  : out   std_logic;

    -- AXI4 read data channel (R).
    rid    : out   std_logic_vector(ID_WIDTH - 1 downto 0);
    rdata  : out   std_logic_vector(31 downto 0);
    rresp  : out   std_logic_vector(1 downto 0);
    rlast  : out   std_logic;
    rvalid : out   std_logic;
    rready : in    std_logic
  );
end entity peripheral_uart_axi4;

-- Compute serial timing, FIFO updates and bus responses from the current state.

architecture rtl of peripheral_uart_axi4 is

  -- Little-endian register offsets in bytes from BASE_ADDR.
  constant REG_DATA       : integer := 0;
  constant REG_STATUS     : integer := 4;
  constant REG_CONTROL    : integer := 8;
  constant REG_BAUD       : integer := 12;
  constant REG_FRAME      : integer := 16;
  constant REG_IRQ_ENABLE : integer := 20;
  constant REG_IRQ_STATUS : integer := 24;
  constant REG_FIFO_LEVEL : integer := 28;
  constant REG_ERRORS     : integer := 32;

  -- Register access results translated by the bus interface.
  constant RESP_OKAY   : integer := 0;
  constant RESP_SLVERR : integer := 2;
  constant RESP_DECERR : integer := 3;

  -- Receive state machine, including recovery after a low stop bit.
  constant STATE_RX_IDLE      : integer := 0;
  constant STATE_RX_START     : integer := 1;
  constant STATE_RX_DATA      : integer := 2;
  constant STATE_RX_PARITY    : integer := 3;
  constant STATE_RX_STOP      : integer := 4;
  constant STATE_RX_WAIT_HIGH : integer := 5;

  -- AXI4 protocol constants.
  constant AXI_FIXED : integer := 0;
  constant AXI_INCR  : integer := 1;
  constant AXI_WRAP  : integer := 2;

  -- Transfer size encodings and register and bus geometry.
  constant SIZE_BYTE      : integer := 0;
  constant SIZE_HALFWORD  : integer := 1;
  constant SIZE_WORD      : integer := 2;
  constant REGISTER_WIDTH : integer := 32;
  constant REGISTER_COUNT : integer := 9;
  constant BUS_BYTE_LANES : integer := 4;
  constant BUS_DATA_WIDTH : integer := 32;
  constant BUS_ADDR_WIDTH : integer := 32;

  -- Representation of a bus word.

  subtype word_t is unsigned(31 downto 0);

  -- Highest base address that leaves space for every register.
  constant BASE_MAX : word_t := x"FFFFFFDC";

  -- Persistent state for the UART and its bus interface.

  type tx_fifo_t is array (0 to TX_DEPTH - 1) of integer range 0 to 511;

  -- Received words awaiting software reads.

  type rx_fifo_t is array (0 to RX_DEPTH - 1) of word_t;

  -- Fields retained between bus cycles.

  type state_t is record
    -- Queued transmit and receive words with occupancy tracking.
    tx_fifo : tx_fifo_t;
    rx_fifo : rx_fifo_t;

    -- UART configuration, interrupt enables, and sticky error flags.
    control    : integer;
    baud       : integer;
    frame      : integer;
    irq_enable : integer;
    errors     : integer;

    -- TX and RX FIFO read pointers, write pointers, and occupancy counts.
    tr : integer;
    tw : integer;
    tc : integer;
    rr : integer;
    rw : integer;
    rc : integer;

    -- Transmitter output, timing, and current frame.
    tx_line   : integer;
    tx_busy   : integer;
    tx_phase  : integer;
    tx_frame  : integer;
    tx_length : integer;
    tx_index  : integer;

    -- Receiver state, timing, and partial frame.
    rx_state : integer;
    rx_phase : integer;
    rx_data  : integer;
    rx_index : integer;
    rx_stops : integer;
    rx_pe    : integer;
    rx_fe    : integer;

    -- AXI4 write burst address, beat counters, ID, and accumulated response.
    aw_active  : integer;
    aw_address : word_t;
    aw_count   : integer;
    aw_left    : integer;
    aw_size    : integer;
    aw_burst   : integer;
    aw_ident   : integer;
    aw_error   : integer;
    aw_bad     : integer;

    -- Buffered AXI4 write-data beat and byte strobes.
    w_pending : integer;
    w_value   : word_t;
    w_mask    : integer;
    w_last    : integer;

    -- Buffered AXI4 write response.
    b_pending : integer;
    b_ident   : integer;
    b_error   : integer;

    -- AXI4 read burst address, beat counters, and ID.
    ar_active  : integer;
    ar_address : word_t;
    ar_count   : integer;
    ar_left    : integer;
    ar_size    : integer;
    ar_burst   : integer;
    ar_ident   : integer;
    ar_bad     : integer;

    -- Buffered AXI4 read response beat.
    r_pending : integer;
    r_value   : word_t;
    r_ident   : integer;
    r_error   : integer;
    r_last    : integer;
  end record;

  -- Read data and completion status for one register access.

  type result_t is record
    -- Read data and error indicator.
    data : word_t;
    err  : integer;
  end record;

  -- Conversions, bit extraction, and bitwise operations for 32-bit register values.
  -- Operands for the bit calculation.

  function word (
    -- Integer input to the conversion.
    n : integer
  ) return word_t is
  begin

    return to_unsigned(n, 32);

  end function word;

  -- Convert a bounded unsigned quantity to an integer.

  function uint_small (
    -- Value to convert.
    v : word_t
  ) return integer is
  begin

    return to_integer(v);

  end function uint_small;

  -- Shift a word left by the requested number of bits.

  function shl (
    -- Operands for the bit calculation.
    v : word_t;
    n : integer
  ) return word_t is
  begin

    return shift_left(v, n);

  end function shl;

  -- Compute a power of two for bit selection.

  function pow2 (
    -- Exponent for the bit weight.
    n : integer
  ) return integer is
  begin

    return to_integer(shift_left(to_unsigned(1, 32), n));

  end function pow2;

  -- Extract an unsigned field by position and width.

  function field (
    -- Operands for the bit calculation.
    v : word_t;
    lo : integer;
    width : integer
  ) return integer is
  begin

    return to_integer(shift_right(v, lo) and to_unsigned(pow2(width) - 1, 32));

  end function field;

  -- Test a selected bit in the integer operand.

  function bitval (
    -- Operands for the bit calculation.
    n : integer;
    k : integer
  ) return integer is
  begin

    return to_integer(shift_right(to_unsigned(n, 32), k) and to_unsigned(1, 32));

  end function bitval;

  -- Test a selected bit in the integer operand.

  function has (
    -- Operands for the bit calculation.
    n : integer;
    k : integer
  ) return boolean is
  begin

    return bitval(n, k) = 1;

  end function has;

  -- Combine the integer operands bit by bit.

  function iand (
    -- Operands for the bit calculation.
    a : integer;
    b : integer
  ) return integer is
  begin

    return to_integer(to_unsigned(a, 32) and to_unsigned(b, 32));

  end function iand;

  -- Combine the integer operands bit by bit.

  function ior (
    -- Operands for the bit calculation.
    a : integer;
    b : integer
  ) return integer is
  begin

    return to_integer(to_unsigned(a, 32) or to_unsigned(b, 32));

  end function ior;

  -- Convert single-bit ports to and from the integer values used by the model.
  -- Operands for the bit calculation.

  function bit_in (
    -- Value to convert.
    v : std_logic
  ) return integer is
  begin

    if v = '1' then
      return 1;
    end if;

    return 0;

  end function bit_in;

  -- Convert a single bit between logic and integer representations.

  function bit_out (
    -- Value to convert.
    v : integer
  ) return std_logic is
  begin

    if v /= 0 then
      return '1';
    end if;

    return '0';

  end function bit_out;

  -- Map a byte address to its 32-bit register offset. Return -1 outside the register window.

  function decode (
    -- Address of the requested register.
    addr : word_t
  ) return integer is

    -- Address decoding and word selection.
    variable delta : word_t;

  begin

    if (addr < BASE_ADDR) then
      return (-1);
    end if;

    delta := (addr - BASE_ADDR);

    if (delta > word(35)) then
      return (-1);
    end if;

    return ((uint_small(delta) / 4) * 4);

  end function decode;

  -- Select byte lanes from the address and transfer size. Return zero for an invalid size or alignment.

  function lanes (
    -- Transfer fields used for address or payload decoding.
    addr : word_t;
    size : integer
  ) return integer is

    -- Least significant bit position.
    variable lo : integer;
    variable n  : integer;

  begin

    if ((size < 0) or (size > 2)) then
      return 0;
    end if;

    lo := field(addr, 0, 2);
    n  := pow2(size);

    if (iand(lo, (n - 1)) /= 0) then
      return 0;
    end if;

    return ((pow2(n) - 1) * pow2(lo));

  end function lanes;

  -- Expand each selected byte lane into eight mask bits for register reads and writes.
  -- Operands for the bit calculation.

  function byte_mask (
    -- Mask of enabled byte lanes.
    m : integer
  ) return word_t is

    -- Working value for the conversion.
    variable v : word_t;

  begin

    v := word(0);

    for element_index in 0 to 4 - 1 loop

      if has(m, element_index) then
        v := (v or shl(word(255), (8 * element_index)));
      end if;

    end loop;

    return v;

  end function byte_mask;

  -- Compute the parity bit over the configured data width. Mode 2 selects odd parity.

  function parity_bit (
    -- Payload, encoded width and parity selection.
    data : integer;
    width : integer;
    mode : integer
  ) return integer is

    -- Intermediate value for the calculation.
    variable p : integer;

  begin

    p := 0;

    for element_index in 0 to 9 - 1 loop

      if (element_index < width) then
        p := ((p + bitval(data, element_index)) mod 2);
      end if;

    end loop;

    if (mode = 2) then
      p := (1 - p);
    end if;

    return p;

  end function parity_bit;

  -- Advance a circular FIFO pointer, wrapping at the configured depth.

  function next_ptr (
    -- Current pointer and circular buffer depth.
    p : integer;
    depth : integer
  ) return integer is
  begin

    if (p = (depth - 1)) then
      return 0;
    end if;

    return (p + 1);

  end function next_ptr;

  -- Report FIFO availability, TX and RX activity, sticky errors, and complete TX drain.

  function status_value (
    -- State of the UART and its bus interface.
    s : state_t
  ) return integer is

    -- Working value for the conversion.
    variable v : integer;

  begin

    v := 0;

    if (s.rc > 0) then
      v := (v + 1);
    end if;

    if (s.tc < TX_DEPTH) then
      v := (v + 2);
    end if;

    if (s.tc = 0) then
      v := (v + 4);
    end if;

    if (s.tx_busy = 1) then
      v := (v + 8);
    end if;

    if ((s.rx_state /= STATE_RX_IDLE) and (s.rx_state /= STATE_RX_WAIT_HIGH)) then
      v := (v + 16);
    end if;

    if (s.rc = RX_DEPTH) then
      v := (v + 32);
    end if;

    if (s.errors /= 0) then
      v := (v + 64);
    end if;

    if ((s.tc = 0) and (s.tx_busy = 0)) then
      v := (v + 128);
    end if;

    return v;

  end function status_value;

  -- Report raw interrupt causes for RX data, TX FIFO empty, TX drain, and sticky errors.

  function irq_value (
    -- State of the UART and its bus interface.
    s : state_t
  ) return integer is

    -- Working value for the conversion.
    variable v : integer;

  begin

    v := 0;

    if (s.rc > 0) then
      v := (v + 1);
    end if;

    if (s.tc = 0) then
      v := (v + 2);
    end if;

    if ((s.tc = 0) and (s.tx_busy = 0)) then
      v := (v + 4);
    end if;

    if (s.errors /= 0) then
      v := (v + 8);
    end if;

    return v;

  end function irq_value;

  -- Read a register value without side effects, including a look at the oldest RX entry.

  function peek_reg (
    -- UART state and inputs for this update.
    s : state_t;
    offset : integer
  ) return word_t is
  begin

    if (offset = REG_DATA) then
      if (s.rc > 0) then
        return s.rx_fifo(s.rr);
      end if;
      return word(0);
    end if;

    if (offset = REG_STATUS) then
      return word(status_value(s));
    end if;

    if (offset = REG_CONTROL) then
      return word(s.control);
    end if;

    if (offset = REG_BAUD) then
      return word(s.baud);
    end if;

    if (offset = REG_FRAME) then
      return word(s.frame);
    end if;

    if (offset = REG_IRQ_ENABLE) then
      return word(s.irq_enable);
    end if;

    if (offset = REG_IRQ_STATUS) then
      return word(irq_value(s));
    end if;

    if (offset = REG_FIFO_LEVEL) then
      -- FIFO_LEVEL packs TX occupancy in the low half and RX occupancy in the high half.
      return (word(s.tc) or shl(word(s.rc), 16));
    end if;

    if (offset = REG_ERRORS) then
      return word(s.errors);
    end if;

    return word(0);

  end function peek_reg;

  -- Cancel the current transmission and drive the line idle. Queued TX entries are retained.

  procedure abort_tx (
    -- State of the UART and its bus interface.
    variable s : inout state_t
  ) is
  begin

    s.tx_line   := 1;
    s.tx_busy   := 0;
    s.tx_phase  := 0;
    s.tx_index  := 0;
    s.tx_length := 0;
    s.tx_frame  := 0;

  end procedure abort_tx;

  -- Discard the partial RX frame and return the receiver to idle. Queued RX entries are retained.

  procedure abort_rx (
    -- State of the UART and its bus interface.
    variable s : inout state_t
  ) is
  begin

    s.rx_state := STATE_RX_IDLE;
    s.rx_phase := 0;
    s.rx_data  := 0;
    s.rx_index := 0;
    s.rx_stops := 0;
    s.rx_pe    := 0;
    s.rx_fe    := 0;

  end procedure abort_rx;

  -- Apply byte enables, register access rules, and FIFO side effects for one bus access.

  procedure access_reg (
    -- Working copy of the modeled state.
    variable s : inout state_t;
    -- Transfer fields used for address or payload decoding.
    addr : in word_t;
    wr   : in integer;
    data : in word_t;
    mask : in integer;
    -- Intermediate result of the operation.
    variable result : out result_t
  ) is

    -- Address decoding and word selection.
    variable offset : integer;
    variable value  : word_t;
    variable m      : word_t;
    variable width  : integer;
    variable parity : integer;

  begin

    -- Reject unmapped addresses before any side effects. A DATA read pops an available RX entry.
    result.data := word(0);
    result.err  := RESP_OKAY;
    offset      := decode(addr);

    if (offset < 0) then
      result.err := RESP_DECERR;
      return;
    end if;

    m := byte_mask(mask);

    if (wr = 0) then
      result.data := (peek_reg(s, offset) and m);
      if ((offset = REG_DATA) and (s.rc > 0)) then
        s.rr := next_ptr(s.rr, RX_DEPTH);
        s.rc := (s.rc - 1);
      end if;
      return;
    end if;

    if (mask = 0) then
      return;
    end if;

    -- A DATA write queues one character when a relevant byte lane is enabled.
    if (offset = REG_DATA) then
      width := (s.frame mod 16);
      if (has(mask, 0) or ((width = 9) and has(mask, 1))) then
        if (s.tc = TX_DEPTH) then
          s.errors := ior(s.errors, 8);
        else
          s.tx_fifo(s.tw) := field((data and m), 0, width);
          s.tw            := next_ptr(s.tw, TX_DEPTH);
          s.tc            := (s.tc + 1);
        end if;
      end if;
      return;
    end if;

    -- Writing a one to a selected error bit clears it.
    if (offset = REG_ERRORS) then
      s.errors := iand(s.errors, (15 - field((data and m), 0, 4)));
      return;
    end if;

    if ((offset = REG_STATUS) or (offset = REG_IRQ_STATUS) or (offset = REG_FIFO_LEVEL)) then
      result.err := RESP_SLVERR;
      return;
    end if;

    -- Merge enabled bytes before validating control and configuration writes.
    value := ((peek_reg(s, offset) and (not m)) or (data and m));

    if (offset = REG_CONTROL) then
      if (value > word(7)) then
        result.err := RESP_SLVERR;
        return;
      end if;
      -- CONTROL bits 0, 1, and 2 enable TX, RX, and internal loopback respectively.
      s.control := uint_small(value);
      if (not has(s.control, 0)) then
        abort_tx(s);
      end if;
      if (not has(s.control, 1)) then
        abort_rx(s);
      end if;
    end if;

    if (offset = REG_IRQ_ENABLE) then
      s.irq_enable := field(value, 0, 4);
    end if;

    -- Change baud or framing only when TX and RX are idle and both FIFOs are empty.
    if ((offset = REG_BAUD) or (offset = REG_FRAME)) then
      if ((s.tx_busy = 1) or (s.tc /= 0) or (s.rx_state /= STATE_RX_IDLE) or (s.rc /= 0)) then
        result.err := RESP_SLVERR;
        return;
      end if;
      if (offset = REG_BAUD) then
        if ((value = word(0)) or (value > word((CLOCK_HZ / 8)))) then
          result.err := RESP_SLVERR;
          return;
        end if;
        s.baud := uint_small(value);
      else
        -- FRAME encodes data width in bits 3:0, parity in bits 5:4, and two stop bits in bit 6.
        width  := field(value, 0, 4);
        parity := field(value, 4, 2);
        if ((value > word(127)) or (width < 5) or (width > 9) or (parity = 3)) then
          result.err := RESP_SLVERR;
          return;
        end if;
        s.frame := uint_small(value);
      end if;
      abort_tx(s);
      abort_rx(s);
    end if;

  end procedure access_reg;

  -- Pop one TX entry and pack the start bit, LSB-first data, optional parity, and stop bits.

  procedure start_tx (
    -- State of the UART and its bus interface.
    variable s : inout state_t
  ) is

    -- Frame data, length and parity information.
    variable data  : integer;
    variable width : integer;
    variable mode  : integer;
    variable stops : integer;

  begin

    data        := s.tx_fifo(s.tr);
    s.tr        := next_ptr(s.tr, TX_DEPTH);
    s.tc        := (s.tc - 1);
    width       := (s.frame mod 16);
    mode        := ((s.frame / 16) mod 4);
    stops       := (1 + bitval(s.frame, 6));
    s.tx_frame  := (2 * data);
    s.tx_length := (1 + width);

    if (mode /= 0) then
      s.tx_frame  := (s.tx_frame + (parity_bit(data, width, mode) * pow2(s.tx_length)));
      s.tx_length := (s.tx_length + 1);
    end if;

    s.tx_frame  := (s.tx_frame + ((pow2(stops) - 1) * pow2(s.tx_length)));
    s.tx_length := (s.tx_length + stops);
    s.tx_index  := 0;
    s.tx_line   := 0;
    s.tx_busy   := 1;

  end procedure start_tx;

  -- Latch receive errors and enqueue the completed frame if the RX FIFO has room.

  procedure finish_rx (
    -- Working copy of the modeled state.
    variable s : inout state_t;
    -- Serial input sampled for this update.
    line : in integer
  ) is

    -- Working value for the conversion.
    variable v : word_t;

  begin

    if (s.rx_pe = 1) then
      s.errors := ior(s.errors, 1);
    end if;

    if (s.rx_fe = 1) then
      s.errors := ior(s.errors, 2);
    end if;

    if (s.rc = RX_DEPTH) then
      s.errors := ior(s.errors, 4);
    else
      -- DATA bit 31 marks a valid entry. Bits 9 and 10 carry parity and framing errors.
      v               := (shl(word(1), 31) or word(((s.rx_data + (512 * s.rx_pe)) + (1024 * s.rx_fe))));
      s.rx_fifo(s.rw) := v;
      s.rw            := next_ptr(s.rw, RX_DEPTH);
      s.rc            := (s.rc + 1);
    end if;

    -- Wait for the line to return high if the final stop sample was low.
    abort_rx(s);

    if (line = 0) then
      s.rx_state := STATE_RX_WAIT_HIGH;
    end if;

  end procedure finish_rx;

  -- Advance the independent receive and transmit timing on each peripheral clock.

  procedure tick_uart (
    -- Working copy of the modeled state.
    variable s : inout state_t;
    -- Serial input sampled for this update.
    rx : in integer
  ) is

    -- Sampled serial line value.
    variable line      : integer;
    variable threshold : integer;
    variable width     : integer;
    variable mode      : integer;
    variable stops     : integer;

  begin

    -- In loopback, sample TX before advancing the transmitter for this clock.
    line := rx;

    if has(s.control, 2) then
      line := s.tx_line;
    end if;

    width := (s.frame mod 16);
    mode  := ((s.frame / 16) mod 4);
    stops := (1 + bitval(s.frame, 6));

    -- Receive a frame by sampling near the center of each bit.
    if has(s.control, 1) then
      if (s.rx_state = STATE_RX_WAIT_HIGH) then
        if (line = 1) then
          s.rx_state := STATE_RX_IDLE;
        end if;
      else
        if (s.rx_state = STATE_RX_IDLE) then
          if (line = 0) then
            abort_rx(s);
            s.rx_state := STATE_RX_START;
          end if;
        else
          -- Use a half-bit delay to confirm the start bit and full-bit delays thereafter.
          s.rx_phase := (s.rx_phase + (2 * s.baud));
          threshold  := (2 * CLOCK_HZ);
          if (s.rx_state = STATE_RX_START) then
            threshold := CLOCK_HZ;
          end if;
          if (s.rx_phase >= threshold) then
            s.rx_phase := (s.rx_phase - threshold);
            if (s.rx_state = STATE_RX_START) then
              if (line = 1) then
                abort_rx(s);
              else
                s.rx_state := STATE_RX_DATA;
              end if;
            else
              if (s.rx_state = STATE_RX_DATA) then
                s.rx_data  := (s.rx_data + (line * pow2(s.rx_index)));
                s.rx_index := (s.rx_index + 1);
                if (s.rx_index = width) then
                  s.rx_state := STATE_RX_STOP;
                  if (mode /= 0) then
                    s.rx_state := STATE_RX_PARITY;
                  end if;
                end if;
              else
                if (s.rx_state = STATE_RX_PARITY) then
                  if (line /= parity_bit(s.rx_data, width, mode)) then
                    s.rx_pe := 1;
                  end if;
                  s.rx_state := STATE_RX_STOP;
                else
                  if (line = 0) then
                    s.rx_fe := 1;
                  end if;
                  s.rx_stops := (s.rx_stops + 1);
                  if (s.rx_stops = stops) then
                    finish_rx(s, line);
                  end if;
                end if;
              end if;
            end if;
          end if;
        end if;
      end if;
    end if;

    -- Shift TX at each baud boundary and carry the phase remainder into queued frames.
    if has(s.control, 0) then
      if (s.tx_busy = 0) then
        if (s.tc > 0) then
          s.tx_phase := 0;
          start_tx(s);
        end if;
      else
        s.tx_phase := (s.tx_phase + s.baud);
        if (s.tx_phase >= CLOCK_HZ) then
          s.tx_phase := (s.tx_phase - CLOCK_HZ);
          s.tx_index := (s.tx_index + 1);
          if (s.tx_index < s.tx_length) then
            s.tx_line := bitval(s.tx_frame, s.tx_index);
          else
            if (s.tc > 0) then
              start_tx(s);
            else
              abort_tx(s);
            end if;
          end if;
        end if;
      end if;
    end if;

  end procedure tick_uart;

  -- Check burst size, alignment, lock, type, and applicable length and 4 KiB boundary rules.

  function burst_ok (
    -- Transfer fields used for address or payload decoding.
    addr : word_t;
    count : integer;
    size : integer;
    burst : integer;
    lock_bit : integer
  ) return boolean is

    -- Address increment for the next transfer.
    variable step : integer;
    variable low  : integer;

  begin

    if ((lanes(addr, size) = 0) or (lock_bit /= 0) or (burst > 2)) then
      return false;
    end if;

    step := pow2(size);
    low  := field(addr, 0, 12);

    if (burst = AXI_FIXED) then
      return ((count <= 16) and ((low + step) <= 4096));
    end if;

    if (burst = AXI_INCR) then
      return ((low + (count * step)) <= 4096);
    end if;

    return ((count = 2) or (count = 4) or (count = 8) or (count = 16));

  end function burst_ok;

  -- Compute the next beat address for FIXED, INCR, and WRAP bursts.

  function burst_next (
    -- Transfer fields used for address or payload decoding.
    addr : word_t;
    count : integer;
    size : integer;
    burst : integer
  ) return word_t is

    -- Address increment for the next transfer.
    variable step : integer;
    variable span : integer;

  begin

    if ((burst = AXI_FIXED) or (size > 2)) then
      return addr;
    end if;

    step := pow2(size);
    span := (count * step);

    if ((burst = AXI_WRAP) and (span > 0)) then
      if (iand(field(addr, 0, 12), (span - 1)) = (span - step)) then
        return (addr - word((span - step)));
      end if;
    end if;

    return (addr + word(step));

  end function burst_next;

  -- Clear the FIFOs and pending bus state, restore UART defaults, and idle the TX line.

  function reset_state return state_t is

    -- Working copy of the modeled state.
    variable s : state_t;

  begin

    s.control    := 0;
    s.baud       := 0;
    s.frame      := 0;
    s.irq_enable := 0;
    s.errors     := 0;
    s.tr         := 0;
    s.tw         := 0;
    s.tc         := 0;
    s.rr         := 0;
    s.rw         := 0;
    s.rc         := 0;
    s.tx_line    := 0;
    s.tx_busy    := 0;
    s.tx_phase   := 0;
    s.tx_frame   := 0;
    s.tx_length  := 0;
    s.tx_index   := 0;
    s.rx_state   := 0;
    s.rx_phase   := 0;
    s.rx_data    := 0;
    s.rx_index   := 0;
    s.rx_stops   := 0;
    s.rx_pe      := 0;
    s.rx_fe      := 0;
    s.aw_active  := 0;
    s.aw_address := word(0);
    s.aw_count   := 0;
    s.aw_left    := 0;
    s.aw_size    := 0;
    s.aw_burst   := 0;
    s.aw_ident   := 0;
    s.aw_error   := 0;
    s.aw_bad     := 0;
    s.w_pending  := 0;
    s.w_value    := word(0);
    s.w_mask     := 0;
    s.w_last     := 0;
    s.b_pending  := 0;
    s.b_ident    := 0;
    s.b_error    := 0;
    s.ar_active  := 0;
    s.ar_address := word(0);
    s.ar_count   := 0;
    s.ar_left    := 0;
    s.ar_size    := 0;
    s.ar_burst   := 0;
    s.ar_ident   := 0;
    s.ar_bad     := 0;
    s.r_pending  := 0;
    s.r_value    := word(0);
    s.r_ident    := 0;
    s.r_error    := 0;
    s.r_last     := 0;

    -- Clear both FIFO memories.
    for element_index in 0 to TX_DEPTH - 1 loop

      s.tx_fifo(element_index) := 0;

    end loop;

    for element_index in 0 to RX_DEPTH - 1 loop

      s.rx_fifo(element_index) := word(0);

    end loop;

    -- Enable TX and RX with loopback disabled and the line idle high.
    s.control := 3;
    s.baud    := DEFAULT_BAUD;
    s.frame   := DEFAULT_FRAME;
    s.tx_line := 1;
    return s;

  end function reset_state;

  -- Registered state and its combinational successor.
  signal current_state : state_t := reset_state;
  signal next_state    : state_t := reset_state;

begin

  -- Validate UART timing, FIFO ranges, and the bus address configuration.
  a_clock_hz_range : assert ((CLOCK_HZ >= 8) and (CLOCK_HZ <= 900000000))
    report "Invalid UART or bus generic" severity failure;
  -- Check supported values for default baud.
  a_default_baud_range : assert ((DEFAULT_BAUD > 0)
    and (DEFAULT_BAUD <= (CLOCK_HZ / 8)))
    report "Invalid UART or bus generic" severity failure;
  -- Check the supported tx depth range.
  a_tx_depth_range : assert ((TX_DEPTH >= 1) and (TX_DEPTH <= 65535))
    report "Invalid UART or bus generic" severity failure;
  -- Check supported values for rx depth.
  a_rx_depth_range : assert ((RX_DEPTH >= 1) and (RX_DEPTH <= 65535))
    report "Invalid UART or bus generic" severity failure;
  -- Check supported values for default frame.
  a_default_frame_range : assert ((DEFAULT_FRAME >= 0)
    and (DEFAULT_FRAME <= 127)
    and ((DEFAULT_FRAME mod 16) >= 5)
    and ((DEFAULT_FRAME mod 16) <= 9)
    and (((DEFAULT_FRAME / 16) mod 4) /= 3))
    report "Invalid UART or bus generic" severity failure;
  -- Require a word-aligned base address.
  a_base_alignment : assert (field(BASE_ADDR, 0, 2) = 0)
    report "Invalid UART or bus generic" severity failure;
  -- Reject windows that would wrap the address space.
  a_base_address_range : assert (BASE_ADDR <= BASE_MAX)
    report "Invalid UART or bus generic" severity failure;
  -- Check supported values for id width.
  a_id_width_range : assert ((ID_WIDTH >= 1) and (ID_WIDTH <= 16))
    report "Invalid UART or bus generic" severity failure;

  -- Drive bus and UART outputs and compute the next state from the current clock cycle.
  p_next_logic : process (all)

    -- Working copy of the modeled state.
    variable s          : state_t;
    variable res        : result_t;
    variable expected   : integer;
    variable mask       : integer;
    variable p_aresetn  : integer;
    variable p_uart_rx  : integer;
    variable p_uart_tx  : integer;
    variable p_irq      : integer;
    variable p_awid     : integer;
    variable p_awaddr   : word_t;
    variable p_awlen    : integer;
    variable p_awsize   : integer;
    variable p_awburst  : integer;
    variable p_awlock   : integer;
    variable p_awcache  : integer;
    variable p_awprot   : integer;
    variable p_awqos    : integer;
    variable p_awregion : integer;
    variable p_awvalid  : integer;
    variable p_awready  : integer;
    variable p_wdata    : word_t;
    variable p_wstrb    : integer;
    variable p_wlast    : integer;
    variable p_wvalid   : integer;
    variable p_wready   : integer;
    variable p_bid      : integer;
    variable p_bresp    : integer;
    variable p_bvalid   : integer;
    variable p_bready   : integer;
    variable p_arid     : integer;
    variable p_araddr   : word_t;
    variable p_arlen    : integer;
    variable p_arsize   : integer;
    variable p_arburst  : integer;
    variable p_arlock   : integer;
    variable p_arcache  : integer;
    variable p_arprot   : integer;
    variable p_arqos    : integer;
    variable p_arregion : integer;
    variable p_arvalid  : integer;
    variable p_arready  : integer;
    variable p_rid      : integer;
    variable p_rdata    : word_t;
    variable p_rresp    : integer;
    variable p_rlast    : integer;
    variable p_rvalid   : integer;
    variable p_rready   : integer;

  begin

    p_aresetn  := bit_in(aresetn);
    p_uart_rx  := bit_in(uart_rx);
    p_uart_tx  := 0;
    p_irq      := 0;
    p_awid     := to_integer(unsigned(awid));
    p_awaddr   := unsigned(awaddr);
    p_awlen    := to_integer(unsigned(awlen));
    p_awsize   := to_integer(unsigned(awsize));
    p_awburst  := to_integer(unsigned(awburst));
    p_awlock   := bit_in(awlock);
    p_awcache  := to_integer(unsigned(awcache));
    p_awprot   := to_integer(unsigned(awprot));
    p_awqos    := to_integer(unsigned(awqos));
    p_awregion := to_integer(unsigned(awregion));
    p_awvalid  := bit_in(awvalid);
    p_awready  := 0;
    p_wdata    := unsigned(wdata);
    p_wstrb    := to_integer(unsigned(wstrb));
    p_wlast    := bit_in(wlast);
    p_wvalid   := bit_in(wvalid);
    p_wready   := 0;
    p_bid      := 0;
    p_bresp    := 0;
    p_bvalid   := 0;
    p_bready   := bit_in(bready);
    p_arid     := to_integer(unsigned(arid));
    p_araddr   := unsigned(araddr);
    p_arlen    := to_integer(unsigned(arlen));
    p_arsize   := to_integer(unsigned(arsize));
    p_arburst  := to_integer(unsigned(arburst));
    p_arlock   := bit_in(arlock);
    p_arcache  := to_integer(unsigned(arcache));
    p_arprot   := to_integer(unsigned(arprot));
    p_arqos    := to_integer(unsigned(arqos));
    p_arregion := to_integer(unsigned(arregion));
    p_arvalid  := bit_in(arvalid);
    p_arready  := 0;
    p_rid      := 0;
    p_rdata    := word(0);
    p_rresp    := 0;
    p_rlast    := 0;
    p_rvalid   := 0;
    p_rready   := bit_in(rready);
    s          := current_state;
    res.data   := word(0);
    res.err    := RESP_OKAY;
    p_uart_tx  := 1;

    if (p_aresetn = 0) then
      s := reset_state;
    else
      -- Drive TX from the stored line value and mask the raw interrupt causes.
      p_uart_tx := s.tx_line;
      if (iand(irq_value(s), s.irq_enable) /= 0) then
        p_irq := 1;
      end if;

      -- Independent address and data buffers feed a register port that gives writes priority.
      -- The model accepts cache, protection, QoS, and region attributes as sideband inputs.
      if ((s.aw_active = 0) and (s.b_pending = 0)) then
        p_awready := 1;
      end if;
      if ((s.w_pending = 0) and (s.b_pending = 0)) then
        p_wready := 1;
      end if;
      if ((s.ar_active = 0) and (s.r_pending = 0)) then
        p_arready := 1;
      end if;

      -- Hold B and R responses until their respective handshakes.
      p_bvalid := s.b_pending;
      p_bid    := s.b_ident;
      p_bresp  := s.b_error;
      p_rvalid := s.r_pending;
      p_rid    := s.r_ident;
      p_rdata  := s.r_value;
      p_rresp  := s.r_error;
      p_rlast  := s.r_last;
      if ((p_bvalid = 1) and (p_bready = 1)) then
        s.b_pending := 0;
      end if;
      if ((p_rvalid = 1) and (p_rready = 1)) then
        s.r_pending := 0;
      end if;

      -- Capture independent AW, W, and AR handshakes.
      if ((p_awready = 1) and (p_awvalid = 1)) then
        s.aw_active  := 1;
        s.aw_address := p_awaddr;
        s.aw_count   := (p_awlen + 1);
        s.aw_left    := s.aw_count;
        s.aw_size    := p_awsize;
        s.aw_burst   := p_awburst;
        s.aw_ident   := p_awid;
        s.aw_error   := RESP_OKAY;
        s.aw_bad     := 0;
        if (not burst_ok(p_awaddr, s.aw_count, p_awsize, p_awburst, p_awlock)) then
          s.aw_bad   := 1;
          s.aw_error := RESP_SLVERR;
        end if;
      end if;
      if ((p_wready = 1) and (p_wvalid = 1)) then
        s.w_pending := 1;
        s.w_value   := p_wdata;
        s.w_mask    := p_wstrb;
        s.w_last    := p_wlast;
      end if;
      if ((p_arready = 1) and (p_arvalid = 1)) then
        s.ar_active  := 1;
        s.ar_address := p_araddr;
        s.ar_count   := (p_arlen + 1);
        s.ar_left    := s.ar_count;
        s.ar_size    := p_arsize;
        s.ar_burst   := p_arburst;
        s.ar_ident   := p_arid;
        s.ar_bad     := 0;
        if (not burst_ok(p_araddr, s.ar_count, p_arsize, p_arburst, p_arlock)) then
          s.ar_bad := 1;
        end if;
      end if;

      -- Service one write beat, checking WLAST and byte strobes before register access.
      if ((s.aw_active = 1) and (s.w_pending = 1)) then
        expected := 0;
        if (s.aw_left = 1) then
          expected := 1;
        end if;
        mask := lanes(s.aw_address, s.aw_size);
        if ((s.w_last /= expected) or (iand(s.w_mask, (15 - mask)) /= 0)) then
          if (s.aw_error < RESP_SLVERR) then
            s.aw_error := RESP_SLVERR;
          end if;
        else
          if (s.aw_bad = 0) then
            access_reg(s, s.aw_address, 1, s.w_value, s.w_mask, res);
            if (res.err > s.aw_error) then
              s.aw_error := res.err;
            end if;
          end if;
        end if;
        s.w_pending := 0;
        s.aw_left   := (s.aw_left - 1);
        if ((expected = 1) or (s.w_last = 1)) then
          s.b_pending := 1;
          s.b_ident   := s.aw_ident;
          s.b_error   := s.aw_error;
          s.aw_active := 0;
        else
          s.aw_address := burst_next(s.aw_address, s.aw_count, s.aw_size, s.aw_burst);
        end if;
      else
        -- Fill a free R response slot when the register port is available.
        if ((s.ar_active = 1) and (s.r_pending = 0)) then
          s.r_value := word(0);
          s.r_error := RESP_SLVERR;
          if (s.ar_bad = 0) then
            access_reg(s, s.ar_address, 0, word(0), lanes(s.ar_address, s.ar_size), res);
            s.r_value := res.data;
            s.r_error := res.err;
          end if;
          s.r_ident   := s.ar_ident;
          s.r_pending := 1;
          s.r_last    := 0;
          s.ar_left   := (s.ar_left - 1);
          if (s.ar_left = 0) then
            s.r_last    := 1;
            s.ar_active := 0;
          else
            s.ar_address := burst_next(s.ar_address, s.ar_count, s.ar_size, s.ar_burst);
          end if;
        end if;
      end if;

      -- Advance UART timing after applying any register access for this cycle.
      tick_uart(s, p_uart_rx);
    end if;

    -- Publish the updated state and interface outputs.
    next_state <= s;
    uart_tx    <= bit_out(p_uart_tx);
    irq        <= bit_out(p_irq);
    awready    <= bit_out(p_awready);
    wready     <= bit_out(p_wready);
    bid        <= std_logic_vector(to_unsigned(p_bid, ID_WIDTH));
    bresp      <= std_logic_vector(to_unsigned(p_bresp, 2));
    bvalid     <= bit_out(p_bvalid);
    arready    <= bit_out(p_arready);
    rid        <= std_logic_vector(to_unsigned(p_rid, ID_WIDTH));
    rdata      <= std_logic_vector(p_rdata);
    rresp      <= std_logic_vector(to_unsigned(p_rresp, 2));
    rlast      <= bit_out(p_rlast);
    rvalid     <= bit_out(p_rvalid);

  end process p_next_logic;

  -- Commit the next state on the clock edge and apply the interface reset.
  p_registers : process (aclk, aresetn)
  begin

    if aresetn = '0' then
      current_state <= reset_state;
    elsif rising_edge(aclk) then
      current_state <= next_state;
    end if;

  end process p_registers;

end architecture rtl;
