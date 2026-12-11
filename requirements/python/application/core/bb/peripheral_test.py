#!/usr/bin/env python3
"""BackBone UART bus adapter and self-tests."""

import unittest
from peripheral_design import UARTBus, BusAccessError, Register, bus_loopback_check


class UARTBackBone(UARTBus):
    # Initialize the UART and the BackBone interface state.
    def __init__(self, uart=None, base_addr=0x180):
        super().__init__(uart, base_addr)
        if base_addr + int(Register.ERRORS) + 3 >= 0x8000:
            raise ValueError('BackBone register window exceeds 15-bit byte address')
        self.data_high = 0
        self.last_error = None

    # Decode the word address to a register and select its low or high half.
    def _address(self, per_addr):
        if not 0 <= per_addr < (1 << 14):
            raise BusAccessError('Invalid 14-bit word address', decode=True)
        address = per_addr << 1
        return address, self.decode(address), (address - self.base_addr) & 2

    # Preview the oldest RX word without consuming it.
    def _peek_data(self):
        # Inspect the FIFO head without consuming it during combinational reads.
        return self.peek_word(self.base_addr + Register.DATA)

    # Preview the selected read halfword without consuming an RX FIFO entry.
    def evaluate(self, *, per_en=False, per_addr=0, per_we=0, puc_rst=False):
        """Evaluate combinational PER_DOUT without changing model state."""
        if puc_rst or not per_en or per_we:
            return 0
        try:
            address, reg, high = self._address(per_addr)
        except BusAccessError:
            return 0
        if reg == Register.DATA:
            return self.data_high if high else self._peek_data() & 0xFFFF
        return (self.uart.read_reg(reg) >> (8 * high)) & 0xFFFF

    # Service the selected halfword and consume one RX entry on a low-half DATA read.
    def tick(
        self,
        *,
        per_en=False,
        per_addr=0,
        per_din=0,
        per_we=0,
        puc_rst=False,
        rx=1
    ):
        if puc_rst:
            self.reset_core()
            self.data_high = 0
            self.last_error = None
        out = dict(per_dout=self.evaluate(per_en=per_en, per_addr=per_addr,
                                         per_we=per_we, puc_rst=puc_rst),
                   tx=self.tx, irq=self.irq)
        if puc_rst:
            return out
        self.last_error = None
        if per_en:
            try:
                address, reg, high = self._address(per_addr)
                if not 0 <= per_we <= 3 or not 0 <= per_din <= 0xFFFF:
                    raise BusAccessError('Invalid BackBone data or byte enable')
                if per_we:
                    self.write_word(address, per_din << (8 * high), per_we << high)
                elif reg == Register.DATA and not high:
                    self.data_high = self.uart.read_reg(reg) >> 16
            except BusAccessError as exc:
                # Unmapped accesses belong to another peripheral, not this one.
                if not exc.decode:
                    self.last_error = str(exc)
        self.uart.tick(rx)
        return out


# Exercise word-address decoding, DATA read side effects, and reset.
class BackBoneTests(unittest.TestCase):
    def setUp(self):
        self.bus = UARTBackBone()

    # Convert a byte register offset to a BackBone word address.
    def address(self, offset):
        return (self.bus.base_addr + offset) >> 1

    # Write a UART register through the bus adapter.
    def write(self, addr, data):
        self.bus.tick(per_en=True, per_addr=self.address(addr),
                      per_din=data & 0xFFFF, per_we=3)
        self.assertIsNone(self.bus.last_error)
        self.bus.tick(per_en=True, per_addr=self.address(addr + 2),
                      per_din=data >> 16, per_we=3)
        self.assertIsNone(self.bus.last_error)

    # Read a UART register through the bus adapter.
    def read(self, addr):
        low = self.bus.tick(per_en=True, per_addr=self.address(addr))['per_dout']
        high = self.bus.tick(per_en=True, per_addr=self.address(addr + 2))['per_dout']
        return low | high << 16

    # Verify bus writes, serial loopback, RX FIFO reads, and interrupt clearing.
    def test_loopback(self):
        bus_loopback_check(self.bus, self.write, self.read, self.bus.tick)

    # Check the address window, halfword byte strobes, and reset.
    def test_decode_strobes_reset(self):
        b = self.bus
        b.tick(per_en=True, per_addr=self.address(8), per_din=7, per_we=1)
        self.assertEqual(self.read(8), 7)
        self.assertEqual(b.evaluate(per_en=True, per_addr=self.address(8), per_we=1), 0)
        self.assertEqual(b.evaluate(per_en=True, per_addr=0), 0)
        self.assertEqual(b.evaluate(per_addr=self.address(8)), 0)
        b.tick(per_en=True, per_addr=self.address(4), per_din=1, per_we=3)
        self.assertIsNotNone(b.last_error)
        b.tick(puc_rst=True)
        self.assertEqual(self.read(8), 3)

    # Check that a low-half DATA read pops once and the high half retains its flags.
    def test_read_side_effect(self):
        from peripheral_design import ReceivedWord
        b = self.bus
        b.uart._rx_fifo.extend((ReceivedWord(0x12), ReceivedWord(0x34)))
        for _ in range(3):
            self.assertEqual(b.evaluate(per_en=True, per_addr=self.address(0)), 0x12)
        self.assertEqual(b.uart.rx_level, 2)
        self.assertEqual(b.tick(per_en=True, per_addr=self.address(0))['per_dout'], 0x12)
        for _ in range(3):
            self.assertEqual(b.tick(per_en=True, per_addr=self.address(2))['per_dout'], 0x8000)
        self.assertEqual(b.uart.rx_level, 1)
        self.assertEqual(self.read(0), 0x80000034)


if __name__ == '__main__':
    unittest.main()
