#!/usr/bin/env python3
"""Cycle-based UART peripheral reference model (Python 3.8+, standard library).

The model represents digital logic, not a physical serial port. One call to
UART.tick() advances one system clock cycle. RX uses one sample per bit at
its nominal center; TX and RX have independent fractional baud timers.
The register map is model-specific, not an NS16550 or AXI bus implementation.
"""

import argparse
import unittest
from collections import deque
from dataclasses import dataclass, replace
from enum import IntEnum, IntFlag
from typing import Deque, Optional, Tuple


# UART register offsets in bytes.
class Register(IntEnum):
    DATA = 0x00
    STATUS = 0x04
    CONTROL = 0x08
    BAUD = 0x0C
    FRAME = 0x10
    IRQ_ENABLE = 0x14
    IRQ_STATUS = 0x18
    FIFO_LEVEL = 0x1C
    ERRORS = 0x20


# CONTROL bits for enabling the serial engines and internal loopback.
class Control(IntFlag):
    TX_ENABLE = 1 << 0
    RX_ENABLE = 1 << 1
    LOOPBACK = 1 << 2


# STATUS flags for FIFO occupancy and serial activity.
class Status(IntFlag):
    RX_READY = 1 << 0
    TX_READY = 1 << 1
    TX_EMPTY = 1 << 2
    TX_BUSY = 1 << 3
    RX_BUSY = 1 << 4
    RX_FULL = 1 << 5
    ERROR = 1 << 6
    TX_IDLE = 1 << 7


# Sticky error flags cleared by writing ones to ERRORS.
class Error(IntFlag):
    PARITY = 1 << 0
    FRAMING = 1 << 1
    RX_OVERRUN = 1 << 2
    TX_OVERFLOW = 1 << 3


# Interrupt causes reported by IRQ_STATUS and masked by IRQ_ENABLE.
class IRQ(IntFlag):
    RX_READY = 1 << 0
    TX_EMPTY = 1 << 1
    TX_IDLE = 1 << 2
    ERROR = 1 << 3


# Receive states from start detection through stop-bit recovery.
class RxState(IntEnum):
    IDLE = 0
    START = 1
    DATA = 2
    PARITY = 3
    STOP = 4
    WAIT_HIGH = 5


PARITY_CODES = {'none': 0, 'even': 1, 'odd': 2}
# DATA layout flags for a valid RX entry and its parity and framing errors.
DATA_VALID = 1 << 31
DATA_PARITY_ERROR = 1 << 9
DATA_FRAMING_ERROR = 1 << 10


@dataclass(frozen=True)
class UARTConfig:
    clock_hz: int = 50_000_000
    baud_rate: int = 115_200
    data_bits: int = 8
    parity: str = 'none'
    stop_bits: int = 1
    tx_fifo_depth: int = 16
    rx_fifo_depth: int = 16

    # Check timing, frame format, and FIFO depth limits.
    def __post_init__(self) -> None:
        for name in ('clock_hz', 'baud_rate', 'data_bits', 'stop_bits',
                     'tx_fifo_depth', 'rx_fifo_depth'):
            if type(getattr(self, name)) is not int:
                raise ValueError('{} must be an integer'.format(name))
        if self.baud_rate <= 0 or self.clock_hz < 8 * self.baud_rate:
            raise ValueError('Require baud_rate > 0 and clock_hz >= 8 * baud_rate')
        if self.data_bits not in range(5, 10):
            raise ValueError('data_bits must be between 5 and 9')
        if self.parity not in PARITY_CODES:
            raise ValueError('parity must be none, even, or odd')
        if self.stop_bits not in (1, 2):
            raise ValueError('stop_bits must be 1 or 2')
        if not (1 <= self.tx_fifo_depth <= 65535 and
                1 <= self.rx_fifo_depth <= 65535):
            raise ValueError('FIFO depths must be between 1 and 65535')
        if self.baud_rate > 0xFFFFFFFF:
            raise ValueError('baud_rate must fit in the 32-bit BAUD register')

    # Select the payload bits that fit the configured data width.
    @property
    def data_mask(self) -> int:
        return (1 << self.data_bits) - 1

    # Count start, data, optional parity, and stop bits.
    @property
    def frame_bits(self) -> int:
        return 1 + self.data_bits + int(self.parity != 'none') + self.stop_bits


@dataclass(frozen=True)
class ReceivedWord:
    data: int
    parity_error: bool = False
    framing_error: bool = False

    # Pack the valid flag and per-word error flags with the RX payload.
    def register_value(self) -> int:
        return (DATA_VALID | self.data |
                (DATA_PARITY_ERROR if self.parity_error else 0) |
                (DATA_FRAMING_ERROR if self.framing_error else 0))


# Compute the parity bit from the payload and the selected even or odd mode.
def parity_bit(data: int, parity: str) -> int:
    """Return the bit that makes the total number of ones even or odd."""
    if parity not in ('even', 'odd'):
        raise ValueError('A parity bit requires even or odd parity')
    return (bin(data).count('1') & 1) ^ int(parity == 'odd')


class UART:
    """UART with TX/RX FSMs, bounded FIFOs, status and interrupt registers.

    Register map (32-bit, byte offsets):
      0x00 DATA       R: pop RX word, bit 31 valid, bits 10/9 frame/parity
                          errors, bits 8:0 data; zero when empty.
                      W: enqueue TX word in bits 8:0 (masked to data width).
      0x04 STATUS     R: Status flags (TX_EMPTY excludes the shift register).
      0x08 CONTROL    R/W: Control flags. Disabling a direction aborts its
                          current frame; queued FIFO entries are retained.
      0x0C BAUD       R/W: baud rate in bits per second.
      0x10 FRAME      R/W: bits 3:0 data width, bits 5:4 parity code
                          (0 none, 1 even, 2 odd), bit 6 two stop bits.
      0x14 IRQ_ENABLE R/W: interrupt enable mask.
      0x18 IRQ_STATUS R: raw level-sensitive interrupt conditions.
      0x1C FIFO_LEVEL R: TX count bits 15:0, RX count bits 31:16.
      0x20 ERRORS     R/W1C: sticky Error flags; writing one clears a flag.

    BAUD and FRAME can be changed only while both FSMs and FIFOs are idle.
    Register accesses are instantaneous and do not advance the clock.
    """

    # Validate the starting configuration and initialize UART state.
    def __init__(self, config: Optional[UARTConfig] = None) -> None:
        self.config = config if config is not None else UARTConfig()
        self._tx_fifo: Deque[int] = deque()
        self._rx_fifo: Deque[ReceivedWord] = deque()
        self.reset()

    # Reset runtime state and registers while preserving the current frame format.
    def reset(self) -> None:
        """Reset runtime state and registers, preserving the current format."""
        self.cycle = 0
        self.control = Control.TX_ENABLE | Control.RX_ENABLE
        self.irq_enable = IRQ(0)
        self.errors = Error(0)
        self._tx_fifo.clear()
        self._rx_fifo.clear()
        self.tx = 1
        self.rx = 1
        self._abort_tx()
        self._abort_rx()

    # Cancel the active TX frame and return the output line high.
    def _abort_tx(self) -> None:
        self.tx = 1
        self._tx_frame: Tuple[int, ...] = ()
        self._tx_index = 0
        self._tx_phase = 0

    # Discard the partial RX frame and reset the receive state.
    def _abort_rx(self) -> None:
        self.rx_state = RxState.IDLE
        self._rx_phase = 0
        self._rx_data = 0
        self._rx_index = 0
        self._rx_stops = 0
        self._rx_parity_error = False
        self._rx_framing_error = False

    @property
    def tx_busy(self) -> bool:
        return bool(self._tx_frame)

    @property
    def rx_busy(self) -> bool:
        return self.rx_state not in (RxState.IDLE, RxState.WAIT_HIGH)

    @property
    def tx_idle(self) -> bool:
        return not self.tx_busy and not self._tx_fifo

    @property
    def tx_level(self) -> int:
        return len(self._tx_fifo)

    @property
    def rx_level(self) -> int:
        return len(self._rx_fifo)

    # Build STATUS from FIFO occupancy, serial activity, and sticky errors.
    @property
    def status(self) -> Status:
        value = Status(0)
        if self._rx_fifo:
            value |= Status.RX_READY
        if self.tx_level < self.config.tx_fifo_depth:
            value |= Status.TX_READY
        if not self._tx_fifo:
            value |= Status.TX_EMPTY
        if self.tx_busy:
            value |= Status.TX_BUSY
        if self.rx_busy:
            value |= Status.RX_BUSY
        if self.rx_level == self.config.rx_fifo_depth:
            value |= Status.RX_FULL
        if self.errors:
            value |= Status.ERROR
        if self.tx_idle:
            value |= Status.TX_IDLE
        return value

    # Report raw interrupt causes before applying IRQ_ENABLE.
    @property
    def irq_status(self) -> IRQ:
        value = IRQ(0)
        if self._rx_fifo:
            value |= IRQ.RX_READY
        if not self._tx_fifo:
            value |= IRQ.TX_EMPTY
        if self.tx_idle:
            value |= IRQ.TX_IDLE
        if self.errors:
            value |= IRQ.ERROR
        return value

    # Assert the interrupt output when any enabled cause is active.
    @property
    def irq(self) -> bool:
        return bool(self.irq_status & self.irq_enable)

    # Queue a character and latch TX overflow if the FIFO is full.
    def write_data(self, data: int) -> bool:
        """Queue a word; return False and latch overflow if the FIFO is full."""
        if not isinstance(data, int) or not 0 <= data <= self.config.data_mask:
            raise ValueError('TX data does not fit the configured word width')
        if self.tx_level == self.config.tx_fifo_depth:
            self.errors |= Error.TX_OVERFLOW
            return False
        self._tx_fifo.append(data)
        return True

    # Pop the oldest available RX word with its parity and framing flags.
    def read_data(self) -> Optional[ReceivedWord]:
        """Pop the oldest RX word, or return None when no word is available."""
        return self._rx_fifo.popleft() if self._rx_fifo else None

    # Apply a new baud rate or frame format while both engines and FIFOs are idle.
    def configure(self, **changes: int) -> None:
        """Change baud or frame format while idle; FIFO depths are fixed."""
        if set(changes) - {'baud_rate', 'data_bits', 'parity', 'stop_bits'}:
            raise ValueError('Only baud rate and frame format are configurable')
        if not self.tx_idle or self.rx_state != RxState.IDLE or self._rx_fifo:
            raise RuntimeError('Configuration requires idle FSMs and empty FIFOs')
        self.config = replace(self.config, **changes)
        self._abort_tx()
        self._abort_rx()

    # Read a register and consume one RX entry when DATA is read.
    def read_reg(self, address: int) -> int:
        reg = Register(address)
        if reg == Register.DATA:
            word = self.read_data()
            return word.register_value() if word is not None else 0
        if reg == Register.FRAME:
            return (self.config.data_bits | (PARITY_CODES[self.config.parity] << 4)
                    | ((self.config.stop_bits - 1) << 6))
        return int({
            Register.STATUS: self.status,
            Register.CONTROL: self.control,
            Register.BAUD: self.config.baud_rate,
            Register.IRQ_ENABLE: self.irq_enable,
            Register.IRQ_STATUS: self.irq_status,
            Register.FIFO_LEVEL: self.tx_level | (self.rx_level << 16),
            Register.ERRORS: self.errors,
        }[reg])

    # Apply DATA and CONTROL side effects, configuration checks, and write-one-to-clear errors.
    def write_reg(self, address: int, value: int) -> None:
        reg = Register(address)
        if not isinstance(value, int) or not 0 <= value <= 0xFFFFFFFF:
            raise ValueError('Register write requires an unsigned 32-bit value')
        if reg == Register.DATA:
            self.write_data(value & self.config.data_mask)
        elif reg == Register.CONTROL:
            if value & ~0x7:
                raise ValueError('Reserved CONTROL bits must be zero')
            self.control = Control(value)
            if not self.control & Control.TX_ENABLE:
                self._abort_tx()
            if not self.control & Control.RX_ENABLE:
                self._abort_rx()
        elif reg == Register.BAUD:
            self.configure(baud_rate=value)
        elif reg == Register.FRAME:
            code = (value >> 4) & 3
            if value & ~0x7F or code == 3:
                raise ValueError('Invalid FRAME register value')
            self.configure(data_bits=value & 0xF,
                           parity=('none', 'even', 'odd')[code],
                           stop_bits=1 + ((value >> 6) & 1))
        elif reg == Register.IRQ_ENABLE:
            self.irq_enable = IRQ(value & 0xF)
        elif reg == Register.ERRORS:
            self.errors = Error(int(self.errors) & ~(value & 0xF))
        else:
            raise PermissionError('Register {} is read-only'.format(reg.name))

    # Build a frame with a low start bit, LSB-first data, optional parity, and high stop bits.
    def _start_tx(self) -> None:
        word = self._tx_fifo.popleft()
        bits = [0]
        bits.extend((word >> bit) & 1 for bit in range(self.config.data_bits))
        if self.config.parity != 'none':
            bits.append(parity_bit(word, self.config.parity))
        bits.extend([1] * self.config.stop_bits)
        self._tx_frame = tuple(bits)
        self._tx_index = 0
        self.tx = self._tx_frame[0]

    # Advance the transmitter at baud boundaries and retain fractional phase across queued frames.
    def _tick_tx(self) -> None:
        if not self.control & Control.TX_ENABLE:
            return
        if not self.tx_busy:
            if self._tx_fifo:
                self._tx_phase = 0
                self._start_tx()
            return
        # Keep the fractional remainder to avoid cumulative integer-divider drift.
        self._tx_phase += self.config.baud_rate
        if self._tx_phase < self.config.clock_hz:
            return
        self._tx_phase -= self.config.clock_hz
        self._tx_index += 1
        if self._tx_index < len(self._tx_frame):
            self.tx = self._tx_frame[self._tx_index]
        elif self._tx_fifo:
            # Start the next frame immediately after the last stop bit.
            self._start_tx()
        else:
            self._abort_tx()

    # Store the received word with error flags or latch an overrun if the FIFO is full.
    def _finish_rx(self, line: int) -> None:
        word = ReceivedWord(self._rx_data, self._rx_parity_error,
                            self._rx_framing_error)
        if word.parity_error:
            self.errors |= Error.PARITY
        if word.framing_error:
            self.errors |= Error.FRAMING
        if self.rx_level == self.config.rx_fifo_depth:
            # Preserve older unread words; discard the newly received word.
            self.errors |= Error.RX_OVERRUN
        else:
            self._rx_fifo.append(word)
        self._abort_rx()
        if line == 0:
            # Avoid interpreting a continuously low line as repeated frames.
            self.rx_state = RxState.WAIT_HIGH

    # Confirm the start after half a bit, then sample data, parity, and stop bits one bit apart.
    def _tick_rx(self, line: int) -> None:
        if not self.control & Control.RX_ENABLE:
            return
        if self.rx_state == RxState.WAIT_HIGH:
            if line:
                self.rx_state = RxState.IDLE
            return
        if self.rx_state == RxState.IDLE:
            if line == 0:
                self._abort_rx()
                self.rx_state = RxState.START
            return
        # Twice the baud rate allows half-bit timing without floating point.
        self._rx_phase += 2 * self.config.baud_rate
        threshold = self.config.clock_hz * (1 if self.rx_state == RxState.START else 2)
        if self._rx_phase < threshold:
            return
        self._rx_phase -= threshold
        if self.rx_state == RxState.START:
            if line:
                self._abort_rx()  # Reject a false start pulse.
            else:
                self.rx_state = RxState.DATA
        elif self.rx_state == RxState.DATA:
            self._rx_data |= line << self._rx_index
            self._rx_index += 1
            if self._rx_index == self.config.data_bits:
                self.rx_state = (RxState.STOP if self.config.parity == 'none'
                                 else RxState.PARITY)
        elif self.rx_state == RxState.PARITY:
            self._rx_parity_error = line != parity_bit(self._rx_data, self.config.parity)
            self.rx_state = RxState.STOP
        elif self.rx_state == RxState.STOP:
            self._rx_framing_error |= line == 0
            self._rx_stops += 1
            if self._rx_stops == self.config.stop_bits:
                self._finish_rx(line)

    # Sample the previous TX value in loopback, then advance RX and TX by one clock.
    def tick(self, rx: int = 1) -> int:
        """Advance one clock edge and return TX after that edge.

        RX samples the input supplied before the edge. Internal loopback
        samples the previous TX value, so both paths use causal timing.
        """
        if rx not in (0, 1):
            raise ValueError('RX must be a digital zero or one')
        self.rx = int(self.tx if self.control & Control.LOOPBACK else rx)
        self._tick_rx(self.rx)
        self._tick_tx()
        self.cycle += 1
        return self.tx


class BusAccessError(Exception):
    """A register transaction failed at the address or access layer."""

    def __init__(self, message, decode=False):
        super().__init__(message)
        self.decode = decode


class UARTBus:
    """Common little-endian MMIO adapter; one tick represents one rising edge.

    Bus models return outputs sampled BEFORE the edge, then update state and
    advance the UART once. Idle cycles also advance serial timing.
    """

    def __init__(self, uart=None, base_addr=0):
        if not isinstance(base_addr, int) or base_addr < 0 or base_addr % 4:
            raise ValueError('Base address must be nonnegative and word aligned')
        self.uart = uart if uart is not None else UART()
        self.base_addr = base_addr
        self._reset_config = self.uart.config

    @property
    def tx(self):
        return self.uart.tx

    @property
    def irq(self):
        return self.uart.irq

    # Restore the initial configuration on a bus reset, then clear runtime state.
    def reset_core(self):
        self.uart.config = self._reset_config
        self.uart.reset()

    # Translate the bus byte address to an aligned register offset within the UART window.
    def decode(self, address):
        try:
            return Register((address - self.base_addr) & ~3)
        except ValueError as exc:
            raise BusAccessError('Unmapped register address', decode=True) from exc

    # Select the byte lanes for a naturally aligned byte, halfword, or word transfer.
    @staticmethod
    def lanes(address, size):
        """Return byte lanes for a naturally aligned 1/2/4-byte transfer."""
        if size not in (0, 1, 2) or address < 0 or address % (1 << size):
            raise BusAccessError('Unsupported transfer size or alignment')
        return ((1 << (1 << size)) - 1) << (address & 3)

    # Expand each enabled lane into eight mask bits.
    @staticmethod
    def byte_mask(strobe):
        return sum(0xFF << (8 * lane) for lane in range(4) if strobe & (1 << lane))

    # Observe a register value without consuming an RX entry.
    def peek_word(self, address, lanes=15):
        """Observe read data without triggering the DATA FIFO pop."""
        reg = self.decode(address)
        if reg == Register.DATA:
            fifo = self.uart._rx_fifo
            value = fifo[0].register_value() if fifo else 0
        else:
            value = self.uart.read_reg(reg)
        return value & self.byte_mask(lanes)

    # Read the decoded register and return the selected byte lanes.
    def read_word(self, address, lanes=15):
        reg = self.decode(address)
        return self.uart.read_reg(reg) & self.byte_mask(lanes)

    # Update only enabled bytes, using direct masked writes for DATA and ERRORS.
    def write_word(self, address, data, strobe=15):
        reg = self.decode(address)
        if not 0 <= strobe <= 15 or not 0 <= data <= 0xFFFFFFFF:
            raise BusAccessError('Invalid write data or byte enable')
        if not strobe:
            return
        mask = self.byte_mask(strobe)
        if reg == Register.DATA:
            # Only enabled data lanes may enqueue a word. Never read DATA to merge.
            if strobe & (1 if self.uart.config.data_bits <= 8 else 3):
                self.uart.write_reg(reg, data & mask)
            return
        if reg == Register.ERRORS:
            value = data & mask  # W1C registers must not use read-modify-write.
        elif reg in (Register.STATUS, Register.IRQ_STATUS, Register.FIFO_LEVEL):
            raise BusAccessError('Read-only register')
        else:
            value = (self.uart.read_reg(reg) & ~mask) | (data & mask)
        try:
            self.uart.write_reg(reg, value)
        except (ValueError, PermissionError, RuntimeError) as exc:
            raise BusAccessError(str(exc)) from exc


# Verify bus writes, serial loopback, RX FIFO reads, and interrupt clearing.
def bus_loopback_check(bus, write, read, idle):
    """End-to-end test shared by all bus adapters, using bus accesses only."""
    write(Register.CONTROL, 7)
    write(Register.IRQ_ENABLE, 1)
    for value in (0x55, 0xA5, 0x00, 0xFF):
        write(Register.DATA, value)
    for _ in range(4 * (bus.uart.config.frame_bits + 1) *
                   (bus.uart.config.clock_hz // bus.uart.config.baud_rate + 1)):
        idle()
    assert bus.irq
    assert read(Register.FIFO_LEVEL) >> 16 == 4
    assert [read(Register.DATA) for _ in range(4)] == [
        DATA_VALID | value for value in (0x55, 0xA5, 0, 0xFF)]
    assert not bus.irq
    assert read(Register.DATA) == 0
    assert read(Register.ERRORS) == 0


# Exchange the previous TX levels between two UARTs before advancing their shared clock.
def tick_pair(a: UART, b: UART) -> Tuple[int, int]:
    """Connect two UARTs in full duplex for one shared system clock cycle."""
    if a.config.clock_hz != b.config.clock_hz:
        raise ValueError('tick_pair requires a common system clock frequency')
    a_tx, b_tx = a.tx, b.tx
    a.tick(b_tx)
    b.tick(a_tx)
    return a.tx, b.tx


# Allow enough system clocks for the requested serial frames to finish.
def transfer_cycles(config: UARTConfig, frames: int = 1) -> int:
    """Return a conservative clock-cycle budget for contiguous frames."""
    bits = config.frame_bits * frames + 2
    return (bits * config.clock_hz + config.baud_rate - 1) // config.baud_rate + 2


class UARTTests(unittest.TestCase):
    # Use ten system clocks per bit for the integer-timing test cases.
    def make_uart(self, **kwargs) -> UART:
        return UART(UARTConfig(clock_hz=1_000_000, baud_rate=100_000, **kwargs))

    # Compare the transmitted start, data, and stop bits cycle by cycle.
    def test_tx_waveform(self) -> None:
        uart = self.make_uart()
        uart.write_data(0xA5)
        expected = [0, 1, 0, 1, 0, 0, 1, 0, 1, 1]
        actual = [uart.tick() for _ in range(100)]
        self.assertEqual(actual, [bit for bit in expected for _ in range(10)])
        self.assertTrue(uart.tx_busy)
        self.assertEqual(uart.tick(), 1)
        self.assertTrue(uart.tx_idle)

    # Round-trip payloads across all 30 supported frame formats.
    def test_all_frame_formats(self) -> None:
        for width in range(5, 10):
            for parity in PARITY_CODES:
                for stop in (1, 2):
                    with self.subTest(width=width, parity=parity, stop=stop):
                        uart = self.make_uart(data_bits=width, parity=parity, stop_bits=stop)
                        uart.write_reg(Register.CONTROL, 7)
                        words = [0, uart.config.data_mask, 0x155 & uart.config.data_mask]
                        for word in words:
                            self.assertTrue(uart.write_data(word))
                        for _ in range(transfer_cycles(uart.config, len(words))):
                            uart.tick()
                        self.assertEqual([uart.read_data() for _ in words],
                                         [ReceivedWord(word) for word in words])
                        self.assertIsNone(uart.read_data())
                        self.assertEqual(uart.errors, 0)

    # Exchange simultaneous frames at a non-integer clock-to-baud ratio.
    def test_full_duplex_fractional_timing(self) -> None:
        cfg = UARTConfig(clock_hz=1_000_000, baud_rate=115_200)
        a, b = UART(cfg), UART(cfg)
        a_words, b_words = list(range(16)), list(range(240, 256))
        for x, y in zip(a_words, b_words):
            a.write_data(x)
            b.write_data(y)
        for _ in range(transfer_cycles(cfg, 16)):
            tick_pair(a, b)
        self.assertEqual([a.read_data() for _ in b_words], [ReceivedWord(x) for x in b_words])
        self.assertEqual([b.read_data() for _ in a_words], [ReceivedWord(x) for x in a_words])
        self.assertEqual(a.errors | b.errors, 0)

    # Check the elapsed clocks for consecutive frames at a fractional baud ratio.
    def test_fractional_tx_duration(self) -> None:
        cfg = UARTConfig(clock_hz=1_000_000, baud_rate=115_200)
        uart = UART(cfg)
        for _ in range(16):
            uart.write_data(0x55)
        uart.tick()
        elapsed = 0
        while not uart.tx_idle:
            uart.tick()
            elapsed += 1
        total = 16 * cfg.frame_bits * cfg.clock_hz
        self.assertEqual(elapsed, (total + cfg.baud_rate - 1) // cfg.baud_rate)

    # Use mismatched parity modes to verify the received flag and sticky error.
    def test_parity_error(self) -> None:
        a, b = self.make_uart(parity='even'), self.make_uart(parity='odd')
        a.write_data(0x55)
        for _ in range(transfer_cycles(a.config)):
            tick_pair(a, b)
        self.assertEqual(b.read_data(), ReceivedWord(0x55, parity_error=True))
        self.assertEqual(b.errors, Error.PARITY)

    # Hold the stop bit low and verify recovery after the line returns high.
    def test_framing_error_and_recovery(self) -> None:
        uart = self.make_uart()
        # Hold the line low through the stop bit and verify break-like handling.
        for _ in range(300):
            uart.tick(0)
        self.assertEqual(uart.read_data(), ReceivedWord(0, framing_error=True))
        self.assertIsNone(uart.read_data())
        self.assertEqual(uart.errors, Error.FRAMING)
        self.assertEqual(uart.rx_state, RxState.WAIT_HIGH)
        uart.tick(1)
        uart.write_reg(Register.ERRORS, int(Error.FRAMING))
        tx = self.make_uart()
        tx.write_data(0xA6)
        for _ in range(transfer_cycles(tx.config)):
            tick_pair(tx, uart)
        self.assertEqual(uart.read_data(), ReceivedWord(0xA6))
        self.assertEqual(uart.errors, 0)

    # Reject a low pulse that has ended by the center of the start bit.
    def test_false_start(self) -> None:
        uart = self.make_uart()
        uart.tick(0)
        for _ in range(120):
            uart.tick(1)
        self.assertEqual(uart.rx_state, RxState.IDLE)
        self.assertEqual(uart.rx_level, 0)
        self.assertEqual(uart.errors, 0)

    # Check full FIFO behavior, then clear only one of the latched errors.
    def test_fifo_overflows(self) -> None:
        uart = self.make_uart(tx_fifo_depth=2, rx_fifo_depth=1)
        uart.write_reg(Register.CONTROL, 7)
        self.assertTrue(uart.write_data(1))
        self.assertTrue(uart.write_data(2))
        self.assertFalse(uart.write_data(3))
        for _ in range(transfer_cycles(uart.config, 2)):
            uart.tick()
        self.assertEqual(uart.errors, Error.TX_OVERFLOW | Error.RX_OVERRUN)
        self.assertEqual(uart.read_data(), ReceivedWord(1))
        self.assertIsNone(uart.read_data())
        uart.write_reg(Register.ERRORS, int(Error.TX_OVERFLOW))
        self.assertEqual(uart.errors, Error.RX_OVERRUN)

    # Exercise framing registers, FIFO levels, interrupt masks, and reset.
    def test_registers_and_irq(self) -> None:
        uart = self.make_uart()
        self.assertEqual(uart.read_reg(Register.FRAME), 8)
        uart.write_reg(Register.FRAME, 7 | (1 << 4) | (1 << 6))
        self.assertEqual((uart.config.data_bits, uart.config.parity, uart.config.stop_bits),
                         (7, 'even', 2))
        uart.write_reg(Register.BAUD, 50_000)
        self.assertEqual(uart.read_reg(Register.BAUD), 50_000)
        uart.write_reg(Register.CONTROL, 7)
        uart.write_reg(Register.IRQ_ENABLE, int(IRQ.RX_READY | IRQ.ERROR))
        self.assertFalse(uart.irq)
        uart.write_reg(Register.DATA, 0xD5)
        self.assertEqual(uart.read_reg(Register.FIFO_LEVEL), 1)
        with self.assertRaises(RuntimeError):
            uart.write_reg(Register.BAUD, 100_000)
        for _ in range(transfer_cycles(uart.config)):
            uart.tick()
        self.assertTrue(uart.irq)
        self.assertTrue(uart.read_reg(Register.STATUS) & Status.RX_READY)
        self.assertEqual(uart.read_reg(Register.FIFO_LEVEL), 1 << 16)
        self.assertEqual(uart.read_reg(Register.DATA), DATA_VALID | 0x55)
        self.assertEqual(uart.read_reg(Register.DATA), 0)
        self.assertFalse(uart.irq)
        with self.assertRaises(PermissionError):
            uart.write_reg(Register.STATUS, 0)
        uart.write_reg(Register.IRQ_ENABLE, int(IRQ.TX_IDLE))
        self.assertTrue(uart.irq)
        uart.reset()
        self.assertFalse(uart.irq)
        self.assertEqual(uart.config.data_bits, 7)

    # Toggle the serial engines during a transfer and check queued data and reset.
    def test_disable_and_reset(self) -> None:
        uart = self.make_uart()
        uart.write_data(0x11)
        uart.write_data(0x22)
        uart.tick()
        self.assertTrue(uart.tx_busy)
        uart.write_reg(Register.CONTROL, 0)
        self.assertFalse(uart.tx_busy)
        self.assertEqual(uart.tx, 1)
        self.assertEqual(uart.tx_level, 1)
        for _ in range(20):
            uart.tick(0)
        self.assertEqual(uart.rx_state, RxState.IDLE)
        uart.write_reg(Register.CONTROL, 7)
        for _ in range(transfer_cycles(uart.config)):
            uart.tick()
        self.assertEqual(uart.read_data(), ReceivedWord(0x22))
        uart.reset()
        self.assertEqual((uart.cycle, uart.tx_level, uart.rx_level, uart.tx), (0, 0, 0, 1))

    # Reject settings outside the supported UART configuration ranges.
    def test_invalid_configuration(self) -> None:
        for kwargs in ({'baud_rate': 0}, {'clock_hz': 100}, {'data_bits': 4},
                       {'parity': 'mark'}, {'stop_bits': 3}, {'rx_fifo_depth': 0}):
            with self.subTest(kwargs=kwargs), self.assertRaises(ValueError):
                UARTConfig(**kwargs)

    # Verify the RX flags in DATA and write-one-to-clear behavior in ERRORS.
    def test_error_register_encoding(self) -> None:
        word = ReceivedWord(0x1FF, True, True)
        self.assertEqual(word.register_value(), DATA_VALID | 0x7FF)
        uart = self.make_uart(rx_fifo_depth=1, tx_fifo_depth=1)
        uart.write_reg(Register.IRQ_ENABLE, int(IRQ.ERROR))
        uart.write_data(1)
        self.assertFalse(uart.write_data(2))
        self.assertTrue(uart.irq)
        uart.write_reg(Register.ERRORS, int(Error.TX_OVERFLOW))
        self.assertFalse(uart.irq)


# Run a UTF-8 loopback demonstration and record serial line transitions.
def demo(config: UARTConfig, message: str, trace: bool = False) -> int:
    """Run internal loopback and optionally print pin transitions as CSV."""
    payload = message.encode('utf-8')
    if any(byte > config.data_mask for byte in payload):
        raise ValueError('Message contains bytes outside the configured data width')
    uart = UART(config)
    uart.write_reg(Register.CONTROL, int(Control.TX_ENABLE | Control.RX_ENABLE | Control.LOOPBACK))
    uart.write_reg(Register.IRQ_ENABLE, int(IRQ.RX_READY | IRQ.ERROR))
    pending = deque(payload)
    received = bytearray()
    error_words = 0
    previous = (uart.tx, uart.rx)
    if trace:
        print('cycle,tx,rx,rx_state')
    for _ in range(transfer_cycles(config, len(payload))):
        while pending and uart.status & Status.TX_READY:
            uart.write_data(pending.popleft())
        uart.tick()
        pins = (uart.tx, uart.rx)
        if trace and pins != previous:
            print('{},{},{},{}'.format(uart.cycle, uart.tx, uart.rx, uart.rx_state.name))
        previous = pins
        if uart.irq_status & IRQ.RX_READY:
            word = uart.read_data()
            received.append(word.data)
            error_words += int(word.parity_error or word.framing_error)
        if not pending and uart.tx_idle and len(received) == len(payload):
            break
    ok = bytes(received) == payload and not uart.errors and not error_words and uart.tx_idle
    import sys
    out = sys.stderr if trace else sys.stdout
    print('UART: {} Hz, {} baud, {}{}{}'.format(config.clock_hz, config.baud_rate,
          config.data_bits, config.parity[0].upper(), config.stop_bits), file=out)
    print('TX: {!r}\nRX: {!r}'.format(payload, bytes(received)), file=out)
    print('Cycles: {} | Errors: 0x{:02X} | {}'.format(uart.cycle, int(uart.errors),
          'PASS' if ok else 'FAIL'), file=out)
    return 0 if ok else 1


# Parse command-line options and select the self-test or loopback demo.
def main() -> int:
    parser = argparse.ArgumentParser(description='Cycle-based UART peripheral model')
    parser.add_argument('--self-test', action='store_true', help='Run embedded unit tests')
    parser.add_argument('--clock-hz', type=int, default=50_000_000)
    parser.add_argument('--baud', type=int, default=115_200)
    parser.add_argument('--data-bits', type=int, choices=range(5, 10), default=8)
    parser.add_argument('--parity', choices=tuple(PARITY_CODES), default='none')
    parser.add_argument('--stop-bits', type=int, choices=(1, 2), default=1)
    parser.add_argument('--tx-fifo-depth', type=int, default=16)
    parser.add_argument('--rx-fifo-depth', type=int, default=16)
    parser.add_argument('--message', default='UART test')
    parser.add_argument(
        '--trace', action='store_true', help='Print TX/RX transitions in CSV format'
    )
    args = parser.parse_args()
    if args.self_test:
        suite = unittest.defaultTestLoader.loadTestsFromTestCase(UARTTests)
        return 0 if unittest.TextTestRunner(verbosity=2).run(suite).wasSuccessful() else 1
    try:
        config = UARTConfig(args.clock_hz, args.baud, args.data_bits, args.parity,
                            args.stop_bits, args.tx_fifo_depth, args.rx_fifo_depth)
        return demo(config, args.message, args.trace)
    except ValueError as exc:
        parser.error(str(exc))
    return 2


if __name__ == '__main__':
    raise SystemExit(main())
