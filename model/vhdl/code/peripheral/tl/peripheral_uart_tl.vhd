-- UART register, FIFO, and serial-line model for TileLink UL.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity peripheral_uart_tl is
  generic (
    CLOCK_HZ      : integer               := 50000000;
    DEFAULT_BAUD  : integer               := 115200;
    TX_DEPTH      : integer               := 16;
    RX_DEPTH      : integer               := 16;
    DEFAULT_FRAME : integer               := 8;
    SOURCE_WIDTH  : integer               := 4;
    BASE_ADDR     : unsigned(31 downto 0) := x"00000000"
  );
  port (
    clk       : in  std_logic;
    rst       : in  std_logic;

    -- Serial pins and interrupt output.
    uart_rx   : in  std_logic;
    uart_tx   : out std_logic;
    irq       : out std_logic;

    -- TileLink request channel (A).
    a_valid   : in  std_logic;
    a_ready   : out std_logic;
    a_opcode  : in  std_logic_vector(2 downto 0);
    a_param   : in  std_logic_vector(2 downto 0);
    a_size    : in  std_logic_vector(2 downto 0);
    a_source  : in  std_logic_vector(SOURCE_WIDTH - 1 downto 0);
    a_address : in  std_logic_vector(31 downto 0);
    a_mask    : in  std_logic_vector(3 downto 0);
    a_data    : in  std_logic_vector(31 downto 0);
    a_corrupt : in  std_logic;

    -- TileLink response channel (D).
    d_valid   : out std_logic;
    d_ready   : in  std_logic;
    d_opcode  : out std_logic_vector(2 downto 0);
    d_param   : out std_logic_vector(1 downto 0);
    d_size    : out std_logic_vector(2 downto 0);
    d_source  : out std_logic_vector(SOURCE_WIDTH - 1 downto 0);
    d_sink    : out std_logic;
    d_denied  : out std_logic;
    d_data    : out std_logic_vector(31 downto 0);
    d_corrupt : out std_logic
  );
end entity;

architecture rtl of peripheral_uart_tl is
  subtype word_t is unsigned(31 downto 0);
  constant BASE_MAX           : word_t  := x"FFFFFFDC";

  -- Little-endian register offsets in bytes from BASE_ADDR.
  constant REG_DATA           : integer := 0;
  constant REG_STATUS         : integer := 4;
  constant REG_CONTROL        : integer := 8;
  constant REG_BAUD           : integer := 12;
  constant REG_FRAME          : integer := 16;
  constant REG_IRQ_ENABLE     : integer := 20;
  constant REG_IRQ_STATUS     : integer := 24;
  constant REG_FIFO_LEVEL     : integer := 28;
  constant REG_ERRORS         : integer := 32;

  -- Register access results translated by the bus interface.
  constant RESP_OKAY          : integer := 0;
  constant RESP_SLVERR        : integer := 2;
  constant RESP_DECERR        : integer := 3;

  -- Receive state machine, including recovery after a low stop bit.
  constant RX_IDLE            : integer := 0;
  constant RX_START           : integer := 1;
  constant RX_DATA            : integer := 2;
  constant RX_PARITY          : integer := 3;
  constant RX_STOP            : integer := 4;
  constant RX_WAIT_HIGH       : integer := 5;

  -- TileLink UL protocol constants.
  constant TL_PUT_FULL        : integer := 0;
  constant TL_PUT_PARTIAL     : integer := 1;
  constant TL_GET             : integer := 4;
  constant TL_ACCESS_ACK      : integer := 0;
  constant TL_ACCESS_ACK_DATA : integer := 1;

  -- Transfer size encodings and register and bus geometry.
  constant SIZE_BYTE          : integer := 0;
  constant SIZE_HALFWORD      : integer := 1;
  constant SIZE_WORD          : integer := 2;
  constant REGISTER_WIDTH     : integer := 32;
  constant REGISTER_COUNT     : integer := 9;
  constant BUS_BYTE_LANES     : integer := 4;
  constant BUS_DATA_WIDTH     : integer := 32;
  constant BUS_ADDR_WIDTH     : integer := 32;

  -- Persistent state for the UART and its bus interface.
  type tx_fifo_t is array (0 to TX_DEPTH - 1) of integer range 0 to 511;
  type rx_fifo_t is array (0 to RX_DEPTH - 1) of word_t;
  type state_t is record
    tx_fifo    : tx_fifo_t;
    rx_fifo    : rx_fifo_t;

    -- UART configuration, interrupt enables, and sticky error flags.
    control    : integer;
    baud       : integer;
    frame      : integer;
    irq_enable : integer;
    errors     : integer;

    -- TX and RX FIFO read pointers, write pointers, and occupancy counts.
    tr         : integer;
    tw         : integer;
    tc         : integer;
    rr         : integer;
    rw         : integer;
    rc         : integer;

    -- Transmitter output, timing, and current frame.
    tx_line    : integer;
    tx_busy    : integer;
    tx_phase   : integer;
    tx_frame   : integer;
    tx_length  : integer;
    tx_index   : integer;

    -- Receiver state, timing, and partial frame.
    rx_state   : integer;
    rx_phase   : integer;
    rx_data    : integer;
    rx_index   : integer;
    rx_stops   : integer;
    rx_pe      : integer;
    rx_fe      : integer;

    -- Buffered TileLink D-channel response.
    d_pending  : integer;
    d_op       : integer;
    d_sz       : integer;
    d_src      : integer;
    d_error    : integer;
    d_value    : word_t;
    d_bad      : integer;
  end record;

  -- Read data and completion status for one register access.
  type result_t is record
    data : word_t;
    err  : integer;
  end record;

  -- Conversions, bit extraction, and bitwise operations for 32-bit register values.
  function word(n : integer) return word_t is
  begin
    return to_unsigned(n, 32);
  end function;

  function uint_small(v : word_t) return integer is
  begin
    return to_integer(v);
  end function;

  function shl(v : word_t; n : integer) return word_t is
  begin
    return shift_left(v, n);
  end function;

  function pow2(n : integer) return integer is
  begin
    return to_integer(shift_left(to_unsigned(1, 32), n));
  end function;

  function field(v : word_t; lo, width : integer) return integer is
  begin
    return to_integer(shift_right(v, lo) and to_unsigned(pow2(width) - 1, 32));
  end function;

  function bitval(n, k : integer) return integer is
  begin
    return to_integer(shift_right(to_unsigned(n, 32), k) and to_unsigned(1, 32));
  end function;

  function has(n, k : integer) return boolean is
  begin
    return bitval(n, k) = 1;
  end function;

  function iand(a, b : integer) return integer is
  begin
    return to_integer(to_unsigned(a, 32) and to_unsigned(b, 32));
  end function;

  function ior(a, b : integer) return integer is
  begin
    return to_integer(to_unsigned(a, 32) or to_unsigned(b, 32));
  end function;

  -- Convert single-bit ports to and from the integer values used by the model.
  function bit_in(v : std_logic) return integer is
  begin
    if v = '1' then
      return 1;
    end if;
    return 0;
  end function;

  function bit_out(v : integer) return std_logic is
  begin
    if v /= 0 then
      return '1';
    end if;
    return '0';
  end function;

  -- Map a byte address to its 32-bit register offset. Return -1 outside the register window.
  function decode(addr : word_t) return integer is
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
  end function;

  -- Select byte lanes from the address and transfer size. Return zero for an invalid size or alignment.
  function lanes(addr : word_t; size : integer) return integer is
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
  end function;

  -- Expand each selected byte lane into eight mask bits for register reads and writes.
  function byte_mask(m : integer) return word_t is
    variable v : word_t;
  begin
    v := word(0);
    for k in 0 to 4 - 1 loop
      if has(m, k) then
        v := (v or shl(word(255), (8 * k)));
      end if;
    end loop;
    return v;
  end function;

  -- Compute the parity bit over the configured data width. Mode 2 selects odd parity.
  function parity_bit(data : integer; width : integer; mode : integer) return integer is
    variable p : integer;
  begin
    p := 0;
    for k in 0 to 9 - 1 loop
      if (k < width) then
        p := ((p + bitval(data, k)) mod 2);
      end if;
    end loop;
    if (mode = 2) then
      p := (1 - p);
    end if;
    return p;
  end function;

  -- Advance a circular FIFO pointer, wrapping at the configured depth.
  function next_ptr(p : integer; depth : integer) return integer is
  begin
    if (p = (depth - 1)) then
      return 0;
    end if;
    return (p + 1);
  end function;

  -- Report FIFO availability, TX and RX activity, sticky errors, and complete TX drain.
  function status_value(s : state_t) return integer is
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
    if ((s.rx_state /= RX_IDLE) and (s.rx_state /= RX_WAIT_HIGH)) then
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
  end function;

  -- Report raw interrupt causes for RX data, TX FIFO empty, TX drain, and sticky errors.
  function irq_value(s : state_t) return integer is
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
  end function;

  -- Read a register value without side effects, including a look at the oldest RX entry.
  function peek_reg(s : state_t; offset : integer) return word_t is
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
  end function;

  -- Cancel the current transmission and drive the line idle. Queued TX entries are retained.
  procedure abort_tx(variable s : inout state_t) is
  begin
    s.tx_line   := 1;
    s.tx_busy   := 0;
    s.tx_phase  := 0;
    s.tx_index  := 0;
    s.tx_length := 0;
    s.tx_frame  := 0;
  end procedure;

  -- Discard the partial RX frame and return the receiver to idle. Queued RX entries are retained.
  procedure abort_rx(variable s : inout state_t) is
  begin
    s.rx_state := RX_IDLE;
    s.rx_phase := 0;
    s.rx_data  := 0;
    s.rx_index := 0;
    s.rx_stops := 0;
    s.rx_pe    := 0;
    s.rx_fe    := 0;
  end procedure;

  -- Apply byte enables, register access rules, and FIFO side effects for one bus access.
  procedure access_reg(
    variable s : inout state_t;
    addr : in word_t;
    wr : in integer;
    data : in word_t;
    mask : in integer;
    variable result : out result_t
  ) is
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
      if ((s.tx_busy = 1) or (s.tc /= 0) or (s.rx_state /= RX_IDLE) or (s.rc /= 0)) then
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
  end procedure;

  -- Pop one TX entry and pack the start bit, LSB-first data, optional parity, and stop bits.
  procedure start_tx(variable s : inout state_t) is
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
  end procedure;

  -- Latch receive errors and enqueue the completed frame if the RX FIFO has room.
  procedure finish_rx(variable s : inout state_t; line : in integer) is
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
      s.rx_state := RX_WAIT_HIGH;
    end if;
  end procedure;

  -- Advance the independent receive and transmit timing on each peripheral clock.
  procedure tick_uart(variable s : inout state_t; rx : in integer) is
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
      if (s.rx_state = RX_WAIT_HIGH) then
        if (line = 1) then
          s.rx_state := RX_IDLE;
        end if;
      else
        if (s.rx_state = RX_IDLE) then
          if (line = 0) then
            abort_rx(s);
            s.rx_state := RX_START;
          end if;
        else
          -- Use a half-bit delay to confirm the start bit and full-bit delays thereafter.
          s.rx_phase := (s.rx_phase + (2 * s.baud));
          threshold  := (2 * CLOCK_HZ);
          if (s.rx_state = RX_START) then
            threshold := CLOCK_HZ;
          end if;
          if (s.rx_phase >= threshold) then
            s.rx_phase := (s.rx_phase - threshold);
            if (s.rx_state = RX_START) then
              if (line = 1) then
                abort_rx(s);
              else
                s.rx_state := RX_DATA;
              end if;
            else
              if (s.rx_state = RX_DATA) then
                s.rx_data  := (s.rx_data + (line * pow2(s.rx_index)));
                s.rx_index := (s.rx_index + 1);
                if (s.rx_index = width) then
                  s.rx_state := RX_STOP;
                  if (mode /= 0) then
                    s.rx_state := RX_PARITY;
                  end if;
                end if;
              else
                if (s.rx_state = RX_PARITY) then
                  if (line /= parity_bit(s.rx_data, width, mode)) then
                    s.rx_pe := 1;
                  end if;
                  s.rx_state := RX_STOP;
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
  end procedure;

  -- Clear the FIFOs and pending bus state, restore UART defaults, and idle the TX line.
  function reset_state return state_t is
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
    s.d_pending  := 0;
    s.d_op       := 0;
    s.d_sz       := 0;
    s.d_src      := 0;
    s.d_error    := 0;
    s.d_value    := word(0);
    s.d_bad      := 0;

    -- Clear both FIFO memories.
    for k in 0 to TX_DEPTH - 1 loop
      s.tx_fifo(k) := 0;
    end loop;
    for k in 0 to RX_DEPTH - 1 loop
      s.rx_fifo(k) := word(0);
    end loop;

    -- Enable TX and RX with loopback disabled and the line idle high.
    s.control := 3;
    s.baud    := DEFAULT_BAUD;
    s.frame   := DEFAULT_FRAME;
    s.tx_line := 1;
    return s;
  end function;

  signal q, next_state : state_t := reset_state;
begin

  -- Validate UART timing, FIFO ranges, and the bus address configuration.
  assert ((CLOCK_HZ >= 8) and (CLOCK_HZ <= 900000000)) report "Invalid UART or bus generic" severity failure;
  assert ((DEFAULT_BAUD > 0)
    and (DEFAULT_BAUD <= (CLOCK_HZ / 8)))
    report "Invalid UART or bus generic" severity failure;
  assert ((TX_DEPTH >= 1) and (TX_DEPTH <= 65535)) report "Invalid UART or bus generic" severity failure;
  assert ((RX_DEPTH >= 1) and (RX_DEPTH <= 65535)) report "Invalid UART or bus generic" severity failure;
  assert ((DEFAULT_FRAME >= 0)
    and (DEFAULT_FRAME <= 127)
    and ((DEFAULT_FRAME mod 16) >= 5)
    and ((DEFAULT_FRAME mod 16) <= 9)
    and (((DEFAULT_FRAME / 16) mod 4) /= 3))
    report "Invalid UART or bus generic" severity failure;
  assert (field(BASE_ADDR, 0, 2) = 0) report "Invalid UART or bus generic" severity failure;
  assert (BASE_ADDR <= BASE_MAX) report "Invalid UART or bus generic" severity failure;
  assert ((SOURCE_WIDTH >= 1) and (SOURCE_WIDTH <= 16)) report "Invalid UART or bus generic" severity failure;

  -- Drive bus and UART outputs and compute the next state from the current clock cycle.
  next_logic : process(all)
    variable s           : state_t;
    variable res         : result_t;
    variable mask        : integer;
    variable valid       : boolean;
    variable p_rst       : integer;
    variable p_uart_rx   : integer;
    variable p_uart_tx   : integer;
    variable p_irq       : integer;
    variable p_a_valid   : integer;
    variable p_a_ready   : integer;
    variable p_a_opcode  : integer;
    variable p_a_param   : integer;
    variable p_a_size    : integer;
    variable p_a_source  : integer;
    variable p_a_address : word_t;
    variable p_a_mask    : integer;
    variable p_a_data    : word_t;
    variable p_a_corrupt : integer;
    variable p_d_valid   : integer;
    variable p_d_ready   : integer;
    variable p_d_opcode  : integer;
    variable p_d_param   : integer;
    variable p_d_size    : integer;
    variable p_d_source  : integer;
    variable p_d_sink    : integer;
    variable p_d_denied  : integer;
    variable p_d_data    : word_t;
    variable p_d_corrupt : integer;
  begin
    p_rst       := bit_in(rst);
    p_uart_rx   := bit_in(uart_rx);
    p_uart_tx   := 0;
    p_irq       := 0;
    p_a_valid   := bit_in(a_valid);
    p_a_ready   := 0;
    p_a_opcode  := to_integer(unsigned(a_opcode));
    p_a_param   := to_integer(unsigned(a_param));
    p_a_size    := to_integer(unsigned(a_size));
    p_a_source  := to_integer(unsigned(a_source));
    p_a_address := unsigned(a_address);
    p_a_mask    := to_integer(unsigned(a_mask));
    p_a_data    := unsigned(a_data);
    p_a_corrupt := bit_in(a_corrupt);
    p_d_valid   := 0;
    p_d_ready   := bit_in(d_ready);
    p_d_opcode  := 0;
    p_d_param   := 0;
    p_d_size    := 0;
    p_d_source  := 0;
    p_d_sink    := 0;
    p_d_denied  := 0;
    p_d_data    := word(0);
    p_d_corrupt := 0;
    s           := q;
    res.data    := word(0);
    res.err     := RESP_OKAY;
    p_uart_tx   := 1;
    if (p_rst = 1) then
      s := reset_state;
    else
      -- Drive TX from the stored line value and mask the raw interrupt causes.
      p_uart_tx := s.tx_line;
      if (iand(irq_value(s), s.irq_enable) /= 0) then
        p_irq := 1;
      end if;

      -- Buffer one D-channel response and keep it stable under backpressure.
      if (s.d_pending = 0) then
        p_a_ready := 1;
      end if;
      p_d_valid   := s.d_pending;
      p_d_opcode  := s.d_op;
      p_d_size    := s.d_sz;
      p_d_source  := s.d_src;
      p_d_denied  := s.d_error;
      p_d_data    := s.d_value;
      p_d_corrupt := s.d_bad;
      if ((p_d_valid = 1) and (p_d_ready = 1)) then
        s.d_pending := 0;
      end if;

      -- Check request opcode, size, alignment, byte mask, and integrity before access.
      if ((p_a_valid = 1) and (p_a_ready = 1)) then
        mask   := lanes(p_a_address, p_a_size);
        valid  := ((mask /= 0) and (p_a_param = 0) and (p_a_corrupt = 0));
        s.d_op := TL_ACCESS_ACK;
        if (p_a_opcode = TL_GET) then
          s.d_op := TL_ACCESS_ACK_DATA;
        end if;
        if ((p_a_opcode = TL_GET) or (p_a_opcode = TL_PUT_FULL)) then
          if (p_a_mask /= mask) then
            valid := false;
          end if;
        else
          if (p_a_opcode = TL_PUT_PARTIAL) then
            if (iand(p_a_mask, (15 - mask)) /= 0) then
              valid := false;
            end if;
          else
            valid := false;
          end if;
        end if;
        res.err  := RESP_SLVERR;
        res.data := word(0);
        if valid then
          if (p_a_opcode = TL_GET) then
            access_reg(s, p_a_address, 0, word(0), mask, res);
          else
            access_reg(s, p_a_address, 1, p_a_data, p_a_mask, res);
          end if;
        end if;

        -- Save the response and mark failed GET data as corrupt.
        s.d_pending := 1;
        s.d_sz      := p_a_size;
        s.d_src     := p_a_source;
        s.d_value   := res.data;
        s.d_error   := 0;
        s.d_bad     := 0;
        if (res.err /= RESP_OKAY) then
          s.d_error := 1;
          if (p_a_opcode = TL_GET) then
            s.d_bad := 1;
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
    a_ready    <= bit_out(p_a_ready);
    d_valid    <= bit_out(p_d_valid);
    d_opcode   <= std_logic_vector(to_unsigned(p_d_opcode, 3));
    d_param    <= std_logic_vector(to_unsigned(p_d_param, 2));
    d_size     <= std_logic_vector(to_unsigned(p_d_size, 3));
    d_source   <= std_logic_vector(to_unsigned(p_d_source, SOURCE_WIDTH));
    d_sink     <= bit_out(p_d_sink);
    d_denied   <= bit_out(p_d_denied);
    d_data     <= std_logic_vector(p_d_data);
    d_corrupt  <= bit_out(p_d_corrupt);
  end process;

  -- Commit the next state on the clock edge and apply the interface reset.
  registers : process(clk, rst)
  begin
    if rst = '1' then
      q <= reset_state;
    elsif rising_edge(clk) then
      q <= next_state;
    end if;
  end process;
end architecture;
