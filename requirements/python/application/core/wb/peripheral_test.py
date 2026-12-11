#!/usr/bin/env python3
"""Wishbone UART bus adapter and self-tests."""

import unittest
from peripheral_design import UARTBus, BusAccessError, bus_loopback_check


class UARTWishBone(UARTBus):
    # Initialize the UART and the Wishbone interface state.
    def __init__(self, uart=None, base_addr=0, wait_states=0, word_addressed=False):
        super().__init__(uart, base_addr)
        if not isinstance(wait_states, int) or wait_states < 0:
            raise ValueError('Invalid wait state count')
        self.wait_states = wait_states
        self.word_addressed = word_addressed
        self.pending = None

    # Track the Classic cycle through wait states and terminate with ACK or ERR.
    def tick(
        self,
        *,
        cyc_i=False,
        stb_i=False,
        we_i=False,
        adr_i=0,
        dat_i=0,
        sel_i=15,
        rst_i=False,
        rx=1
    ):
        if rst_i:
            self.pending = None
            self.reset_core()
        out = dict(ack_o=False, err_o=False, dat_o=0, tx=self.tx, irq=self.irq)
        if rst_i:
            return out
        request = cyc_i and stb_i
        if not request:
            self.pending = None
        elif self.pending is None:
            self.pending = (adr_i, we_i, dat_i, sel_i, self.wait_states)
        else:
            a, w, d, s, wait = self.pending
            if wait:
                self.pending = (a, w, d, s, wait - 1)
            else:
                try:
                    if (a, w, d, s) != (adr_i, we_i, dat_i, sel_i):
                        raise BusAccessError('WishBone request changed before termination')
                    a = a * 4 if self.word_addressed else a
                    self.lanes(a, 2)
                    if not 0 <= s <= 15:
                        raise BusAccessError('Invalid SEL')
                    if w:
                        self.write_word(a, d, s)
                    elif s:
                        out['dat_o'] = self.read_word(a, s)
                    else:
                        self.decode(a)
                    out['ack_o'] = True
                except BusAccessError:
                    out['err_o'] = True
                self.pending = None
        self.uart.tick(rx)
        return out


# Exercise byte selects, word addressing, error termination, and reset.
class WishBoneTests(unittest.TestCase):
    def setUp(self):
        self.bus = UARTWishBone(wait_states=1)

    # Hold CYC and STB with stable request signals until ACK or ERR.
    def transfer(self, addr, data=None, sel=15):
        kw = dict(cyc_i=True, stb_i=True, adr_i=addr, we_i=data is not None,
                  dat_i=data or 0, sel_i=sel)
        for _ in range(2):
            self.assertFalse(self.bus.tick(**kw)['ack_o'])
        return self.bus.tick(**kw)

    # Write a UART register through the bus adapter.
    def write(self, addr, data):
        self.assertTrue(self.transfer(addr, data)['ack_o'])

    # Read a UART register through the bus adapter.
    def read(self, addr):
        o = self.transfer(addr)
        self.assertTrue(o['ack_o'])
        return o['dat_o']

    # Verify bus writes, serial loopback, RX FIFO reads, and interrupt clearing.
    def test_loopback(self):
        bus_loopback_check(self.bus, self.write, self.read, self.bus.tick)

    # Check byte selects, error termination, cancellation, and reset.
    def test_select_errors_cancel_reset(self):
        self.assertTrue(self.transfer(8, 7, 1)['ack_o'])
        self.assertEqual(self.read(8), 7)
        for a in (4, 9, 0x100):
            o = self.transfer(a, 1)
            self.assertEqual((o['ack_o'], o['err_o']), (False, True))
        self.bus.tick(cyc_i=True, stb_i=True, adr_i=8, we_i=True, dat_i=0)
        self.bus.tick()
        self.assertEqual(self.read(8), 7)
        self.bus.tick(rst_i=True)
        self.assertEqual(self.read(8), 3)

    # Convert a Wishbone word address to the corresponding UART byte offset.
    def test_word_addressing(self):
        b = UARTWishBone(word_addressed=True)
        kw = dict(cyc_i=True, stb_i=True, adr_i=2)
        b.tick(**kw)
        self.assertEqual(b.tick(**kw)['dat_o'], 3)


if __name__ == '__main__':
    unittest.main()
