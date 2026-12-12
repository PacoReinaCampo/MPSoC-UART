// Copyright (c) 2020-2024 by the author(s)                                      //
//                                                                               //
// Permission is hereby granted, free of charge, to any person obtaining a copy  //
// of this software and associated documentation files (the "Software"), to deal //
// in the Software without restriction, including without limitation the rights  //
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     //
// copies of the Software, and to permit persons to whom the Software is         //
// furnished to do so, subject to the following conditions:                      //
//                                                                               //
// The above copyright notice and this permission notice shall be included in    //
// all copies or substantial portions of the Software.                           //
//                                                                               //
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    //
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      //
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   //
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        //
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, //
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN     //
// THE SOFTWARE.                                                                 //
//                                                                               //
// ============================================================================= //
// Author(s):                                                                    //
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>                           //
//                                                                               //
///////////////////////////////////////////////////////////////////////////////////

// Status is the result of an MMIO or blocking bus transaction.
pub type Status = u32;

pub const STATUS_OK: Status = 0;
pub const STATUS_ACCESS_ERROR: Status = 2;
pub const STATUS_DECODE_ERROR: Status = 3;
pub const STATUS_TIMEOUT: Status = 4;

// Config controls the address window, bus timing, and peripheral capacity.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Config {
    pub base_addr: u32,
    pub wait_states: u32,
    pub id_width: u32,
    pub timeout: u32,
    pub word_addressed: bool,
    pub clock_hz: u32,
    pub baud_rate: u32,
    pub data_bits: u32,
    pub parity: u32,
    pub stop_bits: u32,
    pub tx_depth: isize,
    pub rx_depth: isize,
}

pub const UART_DATA: u32 = 0;
pub const UART_STATUS: u32 = 4;
pub const UART_CONTROL: u32 = 8;
pub const UART_BAUD: u32 = 12;
pub const UART_FRAME: u32 = 16;
pub const UARTIRQ_ENABLE: u32 = 20;
pub const UARTIRQ_STATUS: u32 = 24;
pub const UART_FIFO_LEVEL: u32 = 28;
pub const UART_ERRORS: u32 = 32;

pub const UART_TX_ENABLE: u32 = 1;
pub const UART_RX_ENABLE: u32 = 2;
pub const UART_LOOPBACK: u32 = 4;

// Input models tileLink UL A opcodes are 0 (PutFullData), 1 (PutPartialData) and 4 (Get).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub struct Input {
    pub reset: bool,
    pub a_valid: bool,
    pub a_corrupt: bool,
    pub d_ready: bool,
    pub a_address: u32,
    pub a_data: u32,
    pub a_opcode: u32,
    pub a_param: u32,
    pub a_size: u32,
    pub a_source: u32,
    pub a_mask: u32,
    pub uart_rx: bool,
}

// Output contains the observed signals for a bus cycle.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub struct Output {
    pub a_ready: bool,
    pub d_valid: bool,
    pub d_denied: bool,
    pub d_corrupt: bool,
    pub d_data: u32,
    pub d_opcode: u32,
    pub d_param: u32,
    pub d_size: u32,
    pub d_source: u32,
    pub d_sink: u32,
    pub uart_tx: bool,
    pub irq: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
struct BusState {
    valid: bool,
    denied: bool,
    get: bool,
    data: u32,
    size: u32,
    source: u32,
}

type RxPhase = u32;

const RX_IDLE: u32 = 0;
const RX_START: u32 = 1;
const RX_DATA: u32 = 2;
const RX_PARITY: u32 = 3;
const RX_STOP: u32 = 4;
const RX_WAIT_HIGH: u32 = 5;

#[derive(Debug, Default)]
struct CoreState {
    rx_fifo: Vec<u32>,
    tx_fifo: Vec<u16>,
    tx_head: isize,
    tx_count: isize,
    rx_head: isize,
    rx_count: isize,
    baud: u32,
    control: u32,
    irq_enable: u32,
    errors: u32,
    data_bits: u32,
    parity: u32,
    stop_bits: u32,
    tx: bool,
    rx_bad_parity: bool,
    rx_bad_stop: bool,
    tx_frame: u32,
    tx_bits: u32,
    tx_index: u32,
    rx_data: u32,
    rx_index: u32,
    rx_stops: u32,
    tx_time: u64,
    rx_time: u64,
    rx_state: RxPhase,
}

// Model holds the peripheral and bus state.
#[derive(Debug)]
pub struct Model {
    config: Config,
    core: CoreState,
    ports: Vec<BusState>,
    cycle: u64,
    window: u64,
}

// Expand four byte enables to the corresponding little-endian data lanes.
fn byte_mask(strobe: u32) -> u32 {
    let mut mask: u32 = 0;
    for lane in 0..4 {
        if strobe & 1 << lane != 0 {
            mask |= 0xff << 8 * lane;
        }
    }
    mask
}

// Convert a naturally aligned size code into a nonzero byte-lane mask.
fn lanes(address: u64, size: u32) -> u32 {
    if size > 2 || address > 0xffffffff {
        return 0;
    }
    let bytes: u32 = 1 << size;
    if address & (bytes - 1) as u64 != 0 {
        return 0;
    }
    (1 << bytes) - 1 << (address & 3)
}

const PARITY_ERROR: u32 = 1;
const FRAMING_ERROR: u32 = 2;
const RX_OVERRUN: u32 = 4;
const TX_OVERFLOW: u32 = 8;

// Abort partial frames while keeping queued words available.
fn abort_tx(c: &mut CoreState) {
    c.tx = true;
    c.tx_bits = 0;
    c.tx_index = 0;
    c.tx_time = 0;
}

fn abort_rx(c: &mut CoreState) {
    c.rx_state = RX_IDLE;
    c.rx_data = 0;
    c.rx_index = 0;
    c.rx_stops = 0;
    c.rx_time = 0;
    c.rx_bad_parity = false;
    c.rx_bad_stop = false;
}

fn core_reset(m: &mut Model) {
    let c = &mut m.core;
    c.tx_head = 0;
    c.tx_count = 0;
    c.rx_head = 0;
    c.rx_count = 0;
    c.control = UART_TX_ENABLE | UART_RX_ENABLE;
    c.irq_enable = 0;
    c.errors = 0;
    c.baud = m.config.baud_rate;
    c.data_bits = m.config.data_bits;
    c.parity = m.config.parity;
    c.stop_bits = m.config.stop_bits;
    abort_tx(c);
    abort_rx(c);
}

fn tx_idle(c: &CoreState) -> bool {
    c.tx_bits == 0 && c.tx_count == 0
}

fn irq_status(c: &CoreState) -> u32 {
    (bit(c.rx_count != 0) as isize | (bit(c.tx_count == 0) as isize) << 1 | (bit(tx_idle(c)) as isize) << 2 | (bit(c.errors != 0) as isize) << 3) as u32
}

// Pack FIFO state and serial activity into the status register.
fn uart_status(m: &Model) -> u32 {
    let c = &m.core;
    let rx_busy = c.rx_state != RX_IDLE && c.rx_state != RX_WAIT_HIGH;
    (bit(c.rx_count != 0) as isize | (bit(c.tx_count < m.config.tx_depth) as isize) << 1 | (bit(c.tx_count == 0) as isize) << 2 | (bit(c.tx_bits != 0) as isize) << 3 | (bit(rx_busy) as isize) << 4 | (bit(c.rx_count == m.config.rx_depth) as isize) << 5 | (bit(c.errors != 0) as isize) << 6 | (bit(tx_idle(c)) as isize) << 7) as u32
}

fn core_read(m: &mut Model, offset: u32, strobe: u32, commit: bool, value: &mut u32) -> Status {
    let c = &mut m.core;
    match offset {
        UART_DATA => {
            if c.rx_count != 0 {
                *value = c.rx_fifo[c.rx_head as usize];
                if commit && strobe != 0 {
                    c.rx_head = (c.rx_head + 1) % m.config.rx_depth;
                    c.rx_count -= 1;
                }
            } else {
                *value = 0;
            }
        }
        UART_STATUS => {
            *value = uart_status(m);
        }
        UART_CONTROL => {
            *value = c.control;
        }
        UART_BAUD => {
            *value = c.baud;
        }
        UART_FRAME => {
            *value = c.data_bits | c.parity << 4 | c.stop_bits - 1 << 6;
        }
        UARTIRQ_ENABLE => {
            *value = c.irq_enable;
        }
        UARTIRQ_STATUS => {
            *value = irq_status(c);
        }
        UART_FIFO_LEVEL => {
            *value = c.tx_count as u32 | (c.rx_count as u32) << 16;
        }
        UART_ERRORS => {
            *value = c.errors;
        }
        _ => {}
    }
    STATUS_OK
}

// Apply byte enables, maintain FIFO side effects, and protect active frame timing.
fn core_write(m: &mut Model, offset: u32, strobe: u32, data: u32) -> Status {
    if strobe == 0 {
        return STATUS_OK;
    }
    let mask = byte_mask(strobe);
    if offset == UART_DATA {
        let c = &mut m.core;
        let enabled = strobe & 1 != 0 || c.data_bits > 8 && strobe & 2 != 0;
        if enabled {
            if c.tx_count == m.config.tx_depth {
                c.errors |= TX_OVERFLOW;
            } else {
                c.tx_fifo[((c.tx_head + c.tx_count) % m.config.tx_depth) as usize] = (data & mask & (1 << c.data_bits) - 1) as u16;
                c.tx_count += 1;
            }
        }
        return STATUS_OK;
    }
    let mut old: u32 = 0;
    core_read(m, offset, 15, false, &mut old);
    let c = &mut m.core;
    let value = old & !mask | data & mask;
    match offset {
        UART_CONTROL => {
            if value & !0x7 != 0 {
                return STATUS_ACCESS_ERROR;
            }
            c.control = value;
            if value & UART_TX_ENABLE == 0 {
                abort_tx(c);
            }
            if value & UART_RX_ENABLE == 0 {
                abort_rx(c);
            }
        }
        UART_BAUD | UART_FRAME => {
            if !tx_idle(c) || c.rx_state != RX_IDLE || c.rx_count != 0 {
                return STATUS_ACCESS_ERROR;
            }
            if offset == UART_BAUD {
                if value == 0 || (m.config.clock_hz as u64) < 8 * value as u64 {
                    return STATUS_ACCESS_ERROR;
                }
                c.baud = value;
            } else {
                let width = value & 15;
                let parity = value >> 4 & 3;
                if value & !0x7f != 0 || width < 5 || width > 9 || parity > 2 {
                    return STATUS_ACCESS_ERROR;
                }
                c.data_bits = width;
                c.parity = parity;
                c.stop_bits = 1 + (value >> 6 & 1);
            }
            abort_tx(c);
            abort_rx(c);
        }
        UARTIRQ_ENABLE => {
            c.irq_enable = value & 15;
        }
        UART_ERRORS => {
            c.errors &= !(data & mask & 15);
        }
        _ => {
            return STATUS_ACCESS_ERROR;
        }
    }
    STATUS_OK
}

fn parity_bit(mut data: u32, parity: u32) -> u32 {
    let mut result = bit(parity == 2);
    while data != 0 {
        result ^= data & 1;
        data >>= 1;
    }
    result
}

// Pack the low start bit, LSB-first payload, optional parity and high stop bits.
fn start_tx(m: &mut Model) {
    let c = &mut m.core;
    let word = c.tx_fifo[c.tx_head as usize] as u32;
    c.tx_head = (c.tx_head + 1) % m.config.tx_depth;
    c.tx_count -= 1;
    c.tx_frame = word << 1;
    c.tx_bits = 1 + c.data_bits;
    if c.parity != 0 {
        c.tx_frame |= parity_bit(word, c.parity) << c.tx_bits;
        c.tx_bits += 1;
    }
    c.tx_frame |= (1 << c.stop_bits) - 1 << c.tx_bits;
    c.tx_bits += c.stop_bits;
    c.tx_index = 0;
    c.tx = false;
}

// Preserve fractional baud phase across consecutive frames.
fn tick_tx(m: &mut Model) {
    let c = &mut m.core;
    if c.control & UART_TX_ENABLE == 0 {
        return;
    }
    if c.tx_bits == 0 {
        if c.tx_count != 0 {
            c.tx_time = 0;
            start_tx(m);
        }
        return;
    }
    c.tx_time += c.baud as u64;
    if c.tx_time < m.config.clock_hz as u64 {
        return;
    }
    c.tx_time -= m.config.clock_hz as u64;
    c.tx_index += 1;
    if c.tx_index < c.tx_bits {
        c.tx = c.tx_frame >> c.tx_index & 1 != 0;
    } else if c.tx_count != 0 {
        start_tx(m);
    } else {
        abort_tx(c);
    }
}

fn finish_rx(m: &mut Model, line: bool) {
    let c = &mut m.core;
    if c.rx_bad_parity {
        c.errors |= PARITY_ERROR;
    }
    if c.rx_bad_stop {
        c.errors |= FRAMING_ERROR;
    }
    if c.rx_count == m.config.rx_depth {
        c.errors |= RX_OVERRUN;
    } else {
        let entry = 0x80000000 | c.rx_data | ((bit(c.rx_bad_parity) as isize) << 9) as u32 | ((bit(c.rx_bad_stop) as isize) << 10) as u32;
        c.rx_fifo[((c.rx_head + c.rx_count) % m.config.rx_depth) as usize] = entry;
        c.rx_count += 1;
    }
    abort_rx(c);
    if !line {
        c.rx_state = RX_WAIT_HIGH;
    }
}

// Validate the start bit at half a bit time, then sample subsequent bit centers.
fn tick_rx(m: &mut Model, line: bool) {
    let c = &mut m.core;
    if c.control & UART_RX_ENABLE == 0 {
        return;
    }
    if c.rx_state == RX_WAIT_HIGH {
        if line {
            c.rx_state = RX_IDLE;
        }
        return;
    }
    if c.rx_state == RX_IDLE {
        if !line {
            abort_rx(c);
            c.rx_state = RX_START;
        }
        return;
    }
    c.rx_time += 2 * c.baud as u64;
    let mut threshold = m.config.clock_hz as u64;
    if c.rx_state != RX_START {
        threshold *= 2;
    }
    if c.rx_time < threshold {
        return;
    }
    c.rx_time -= threshold;
    match c.rx_state {
        RX_START => {
            if line {
                abort_rx(c);
            } else {
                c.rx_state = RX_DATA;
            }
        }
        RX_DATA => {
            c.rx_data |= bit(line) << c.rx_index;
            c.rx_index += 1;
            if c.rx_index == c.data_bits {
                if c.parity != 0 {
                    c.rx_state = RX_PARITY;
                } else {
                    c.rx_state = RX_STOP;
                }
            }
        }
        RX_PARITY => {
            c.rx_bad_parity = line != (parity_bit(c.rx_data, c.parity) != 0);
            c.rx_state = RX_STOP;
        }
        RX_STOP => {
            c.rx_bad_stop = c.rx_bad_stop || !line;
            c.rx_stops += 1;
            if c.rx_stops == c.stop_bits {
                finish_rx(m, line);
            }
        }
        _ => {}
    }
}

fn core_before(m: &mut Model, _i: &Input, o: &mut Output) {
    o.uart_tx = m.core.tx;
    o.irq = irq_status(&m.core) & m.core.irq_enable != 0;
}

// Loopback samples TX from before the serial state advances.
fn core_after(m: &mut Model, i: &Input, _o: &Output) {
    let mut line = i.uart_rx;
    if m.core.control & UART_LOOPBACK != 0 {
        line = m.core.tx;
    }
    tick_rx(m, line);
    tick_tx(m);
}

// Keep the D response stable until the initiator accepts it.
fn bus_tick(m: &mut Model, s: &mut BusState, i: &Input, o: &mut Output) {
    if i.reset {
        return;
    }
    o.a_ready = !s.valid;
    if s.valid {
        o.d_valid = true;
        if s.get {
            o.d_opcode = 1;
        } else {
            o.d_opcode = 0;
        }
        o.d_size = s.size;
        o.d_source = s.source;
        o.d_denied = s.denied;
        o.d_corrupt = s.denied && s.get;
        o.d_data = s.data;
        if i.d_ready {
            s.valid = false;
        }
    }
    if i.a_valid && o.a_ready {
        let lane_mask = lanes(i.a_address as u64, i.a_size);
        let get = i.a_opcode == 4;
        let full = i.a_opcode == 0;
        let partial = i.a_opcode == 1;
        let mut status: Status = STATUS_ACCESS_ERROR;
        s.data = 0;
        if lane_mask != 0
            && i.a_param == 0
            && !i.a_corrupt
            && i.a_mask <= 15
            && (m.config.id_width == 32 || i.a_source < 0x1 << m.config.id_width)
            && ((get || full) && i.a_mask == lane_mask || partial && i.a_mask & !lane_mask == 0)
        {
            if get {
                status = read_word(m, i.a_address, lane_mask, true, &mut s.data);
            } else {
                status = write_word(m, i.a_address, i.a_mask, i.a_data);
            }
        }
        s.valid = true;
        s.denied = status != STATUS_OK;
        s.get = get;
        s.size = i.a_size;
        s.source = i.a_source;
    }
}

// Keep unmapped addresses distinct from access errors for protocols with both codes.
fn in_window(m: &Model, address: u32) -> bool {
    address >= m.config.base_addr && ((address - m.config.base_addr) as u64) < m.window
}

fn read_word(m: &mut Model, address: u32, strobe: u32, commit: bool, value: &mut u32) -> Status {
    *value = 0;
    if !in_window(m, address) {
        return STATUS_DECODE_ERROR;
    }
    if strobe > 15 {
        return STATUS_ACCESS_ERROR;
    }
    let offset = address - m.config.base_addr & !0x3;
    let status = core_read(m, offset, strobe, commit, value);
    *value &= byte_mask(strobe);
    status
}

fn write_word(m: &mut Model, address: u32, strobe: u32, data: u32) -> Status {
    if !in_window(m, address) {
        return STATUS_DECODE_ERROR;
    }
    if strobe > 15 {
        return STATUS_ACCESS_ERROR;
    }
    let offset = address - m.config.base_addr & !0x3;
    core_write(m, offset, strobe, data)
}

fn drive_transfer(
    m: &mut Model,
    write: bool,
    address: u32,
    size: u32,
    mask: u32,
    value: &mut u32,
) -> Status {
    let mut i: Input = Input::default();
    i.uart_rx = true;
    i.a_valid = true;
    i.a_address = address;
    if write {
        i.a_opcode = 0;
    } else {
        i.a_opcode = 4;
    }
    i.a_size = size;
    i.a_mask = mask;
    i.a_data = *value;
    i.d_ready = true;
    let mut accepted = false;
    for _ in 0..m.config.timeout {
        let o = m.tick(i);
        if accepted && o.d_valid {
            if !write {
                *value = o.d_data;
            }
            if o.d_denied {
                return STATUS_ACCESS_ERROR;
            }
            return STATUS_OK;
        }
        if o.a_ready {
            accepted = true;
            i.a_valid = false;
        }
    }
    STATUS_TIMEOUT
}

const ADDRESS_LIMIT: u64 = 4294967296;

// bit encodes a hardware flag in a register or signal word.
fn bit(value: bool) -> u32 {
    if value {
        return 1;
    }
    0
}

impl Default for Config {
    fn default() -> Self {
        Self {
            base_addr: 0,
            wait_states: 0,
            id_width: 32,
            timeout: 32,
            word_addressed: false,
            clock_hz: 50000000,
            baud_rate: 115200,
            data_bits: 8,
            parity: 0,
            stop_bits: 1,
            tx_depth: 16,
            rx_depth: 16,
        }
    }
}

impl Model {
    /// Validates the configuration and initializes an independent cycle model.
    pub fn new(c: Config) -> Result<Self, &'static str> {
        if c.base_addr % 4 != 0 || !(1..=32).contains(&c.id_width) || c.timeout == 0 {
            return Err("invalid bus configuration");
        }
        if c.baud_rate == 0 || u64::from(c.clock_hz) < 8 * u64::from(c.baud_rate)
            || !(5..=9).contains(&c.data_bits) || c.parity > 2 || !(1..=2).contains(&c.stop_bits)
            || !(1..=65535).contains(&c.tx_depth) || !(1..=65535).contains(&c.rx_depth)
        {
            return Err("invalid serial format, timing or FIFO depth");
        }
        let window = 36;
        if u64::from(c.base_addr) + window > ADDRESS_LIMIT {
            return Err("peripheral window exceeds the bus address space");
        }
        let mut model = Self {
            config: c,
            core: CoreState {
                tx_fifo: vec![0; c.tx_depth as usize],
                rx_fifo: vec![0; c.rx_depth as usize],
                ..CoreState::default()
            },
            ports: vec![BusState::default(); 1],
            cycle: 0,
            window,
        };
        core_reset(&mut model);
        Ok(model)
    }

    /// Samples the outputs for one bus cycle, then advances model state.
    pub fn tick(&mut self, input: Input) -> Output {
        if input.reset {
            self.ports.fill(BusState::default());
            core_reset(self);
        }
        let mut state = self.ports[0];
        let mut out = Output::default();
        core_before(self, &input, &mut out);
        bus_tick(self, &mut state, &input, &mut out);
        self.ports[0] = state;
        if !input.reset {
            core_after(self, &input, &out);
        }
        self.cycle = self.cycle.wrapping_add(1);
        out
    }

    /// Returns the number of elapsed model clocks.
    pub fn cycle(&self) -> u64 {
        self.cycle
    }

    /// Reads a right-justified value through the bus at the supplied byte offset.
    pub fn read(&mut self, offset: u32, bytes: u32) -> (u32, Status) {
        let mut value = 0;
        let status = self.transfer(false, offset, bytes, &mut value);
        (value, status)
    }

    /// Writes a right-justified value through the bus at the supplied byte offset.
    pub fn write(&mut self, offset: u32, bytes: u32, mut value: u32) -> Status {
        self.transfer(true, offset, bytes, &mut value)
    }

    /// Inspects a word by absolute byte address without consuming data or advancing the clock.
    pub fn peek(&mut self, address: u32) -> (u32, Status) {
        let mut value = 0;
        let status = read_word(self, address, 15, false, &mut value);
        (value, status)
    }

    fn transfer(&mut self, write: bool, offset: u32, bytes: u32, value: &mut u32) -> Status {
        let size = match bytes {
            1 => 0,
            2 => 1,
            4 => 2,
            _ => return STATUS_ACCESS_ERROR,
        };
        let address = u64::from(self.config.base_addr) + u64::from(offset);
        let mask = lanes(address, size);
        if mask == 0 || (write && bytes < 4 && *value >= (1 << (8 * bytes))) {
            return STATUS_ACCESS_ERROR;
        }
        let shift = 8 * (address & 3);
        let mut data = if write { *value << shift } else { 0 };
        let status = drive_transfer(self, write, address as u32, size, mask, &mut data);
        if status == STATUS_OK && !write {
            *value = (data & byte_mask(mask)) >> shift;
        }
        status
    }
}
