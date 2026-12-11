#!/usr/bin/env python3
"""TileLink UL UART bus adapter and self-tests."""

import unittest
from peripheral_design import UARTBus, BusAccessError, bus_loopback_check

PUT_FULL_DATA, PUT_PARTIAL_DATA, GET = 0, 1, 4
ACCESS_ACK, ACCESS_ACK_DATA = 0, 1


class UARTTileLink(UARTBus):
    # Initialize the UART and the TileLink UL interface state.
    def __init__(self, uart=None, base_addr=0):
        super().__init__(uart, base_addr)
        self.response = None

    # Validate an A-channel request and keep the D-channel response stable until accepted.
    def tick(
        self,
        *,
        a_valid=False,
        a_opcode=GET,
        a_param=0,
        a_size=2,
        a_source=0,
        a_address=0,
        a_mask=15,
        a_data=0,
        a_corrupt=False,
        d_ready=False,
        reset=False,
        rx=1
    ):
        if reset:
            self.response = None
            self.reset_core()
        out = dict(a_ready=not reset and self.response is None,
                   d_valid=self.response is not None, d_opcode=ACCESS_ACK,
                   d_param=0, d_size=0, d_source=0, d_sink=0, d_denied=False,
                   d_data=0, d_corrupt=False, tx=self.tx, irq=self.irq)
        if self.response is not None:
            out.update(self.response)
        if reset:
            return out
        if out['d_valid'] and d_ready:
            self.response = None
        if a_valid and out['a_ready']:
            data, denied = 0, False
            is_get = a_opcode == GET
            try:
                lanes = self.lanes(a_address, a_size)
                if a_param or a_corrupt or not 0 <= a_mask <= 15:
                    raise BusAccessError('Invalid or corrupt A channel request')
                if a_opcode in (GET, PUT_FULL_DATA) and a_mask != lanes:
                    raise BusAccessError('Invalid full-transfer mask')
                if a_opcode == PUT_PARTIAL_DATA and a_mask & ~lanes:
                    raise BusAccessError('Partial mask outside transfer lanes')
                if is_get:
                    data = self.read_word(a_address, lanes)
                elif a_opcode in (PUT_FULL_DATA, PUT_PARTIAL_DATA):
                    self.write_word(a_address, a_data, a_mask)
                else:
                    raise BusAccessError('Unsupported TL-UL opcode')
            except BusAccessError:
                denied = True
            self.response = dict(d_opcode=ACCESS_ACK_DATA if is_get else ACCESS_ACK,
                                 d_size=a_size, d_source=a_source, d_denied=denied,
                                 d_data=data, d_corrupt=denied and is_get)
        self.uart.tick(rx)
        return out


# Exercise request masks, denied accesses, source IDs, and response backpressure.
class TileLinkTests(unittest.TestCase):
    def setUp(self):
        self.bus = UARTTileLink()

    # Send a request on A and collect its response on D.
    def transfer(self, addr, data=None, opcode=None, **kw):
        if opcode is None:
            opcode = GET if data is None else PUT_FULL_DATA
        self.assertTrue(self.bus.tick(a_valid=True, a_address=addr, a_data=data or 0,
                                      a_opcode=opcode, **kw)['a_ready'])
        o = self.bus.tick(d_ready=True)
        self.assertTrue(o['d_valid'])
        return o

    # Write a UART register through the bus adapter.
    def write(self, addr, data):
        self.assertFalse(self.transfer(addr, data)['d_denied'])

    # Read a UART register through the bus adapter.
    def read(self, addr):
        o = self.transfer(addr)
        self.assertFalse(o['d_denied'])
        self.assertEqual(o['d_opcode'], ACCESS_ACK_DATA)
        return o['d_data']

    # Verify bus writes, serial loopback, RX FIFO reads, and interrupt clearing.
    def test_loopback(self):
        bus_loopback_check(self.bus, self.write, self.read, self.bus.tick)

    # Hold the D response under backpressure and return the request source ID.
    def test_backpressure_and_source(self):
        self.bus.tick(a_valid=True, a_address=8, a_source=11)
        a = self.bus.tick()
        self.assertFalse(a['a_ready'])
        self.assertEqual(a['d_source'], 11)
        self.assertEqual(a, self.bus.tick(a_valid=True, a_address=0))
        self.assertEqual(a, self.bus.tick(d_ready=True))
        self.assertTrue(self.bus.tick()['a_ready'])

    # Check legal partial writes and denied requests, then reset the adapter.
    def test_masks_denial_reset(self):
        self.assertFalse(self.transfer(8, 7, PUT_PARTIAL_DATA, a_mask=1)['d_denied'])
        self.assertEqual(self.read(8), 7)
        self.assertFalse(self.transfer(8, 3, a_size=0, a_mask=1)['d_denied'])
        for a in (9, 0x100):
            o = self.transfer(a)
            self.assertTrue(o['d_denied'] and o['d_corrupt'])
        self.assertTrue(self.transfer(4, 1)['d_denied'])
        self.assertTrue(self.transfer(8, 7, a_corrupt=True)['d_denied'])
        self.assertEqual(self.read(8), 3)
        self.bus.tick(reset=True)
        self.assertEqual(self.read(8), 3)


if __name__ == '__main__':
    unittest.main()
