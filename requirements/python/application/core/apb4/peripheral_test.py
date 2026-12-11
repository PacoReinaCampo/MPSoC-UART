#!/usr/bin/env python3
"""APB4 UART bus adapter and self-tests."""

import unittest
from peripheral_design import UARTBus, BusAccessError, Register, bus_loopback_check


class UARTAPB4(UARTBus):
    # Initialize the UART and the APB4 interface state.
    def __init__(self, uart=None, base_addr=0, wait_states=0):
        super().__init__(uart, base_addr)
        if not isinstance(wait_states, int) or wait_states < 0:
            raise ValueError('Invalid wait state count')
        self.wait_states = wait_states
        self.pending = None

    # Latch SETUP controls and complete the register access in ACCESS after any configured wait states.
    def tick(
        self,
        *,
        psel=False,
        penable=False,
        paddr=0,
        pwrite=False,
        pwdata=0,
        pstrb=0,
        pprot=0,
        presetn=True,
        rx=1
    ):
        if not presetn:
            self.pending = None
            self.reset_core()
        out = dict(pready=False, prdata=0, pslverr=False, tx=self.tx, irq=self.irq)
        if not presetn:
            return out
        if not psel:
            self.pending = None
        elif not penable:
            self.pending = (paddr, pwrite, pwdata, pstrb, pprot, self.wait_states)
        elif self.pending is not None:
            a, w, d, s, prot, wait = self.pending
            if wait:
                self.pending = (a, w, d, s, prot, wait - 1)
            else:
                out['pready'] = True
                try:
                    if (a, w, d, s, prot) != (paddr, pwrite, pwdata, pstrb, pprot):
                        raise BusAccessError('APB controls changed during access')
                    self.lanes(a, 2)
                    if w:
                        self.write_word(a, d, s)
                    else:
                        if s:
                            raise BusAccessError('PSTRB must be zero on reads')
                        out['prdata'] = self.read_word(a)
                except BusAccessError:
                    out['pslverr'] = True
                self.pending = None
        self.uart.tick(rx)
        return out


# Exercise byte strobes, wait states, access errors, and reset.
class APB4Tests(unittest.TestCase):
    def setUp(self):
        self.bus = UARTAPB4(wait_states=2)

    # Drive SETUP, then hold the ACCESS controls until PREADY is asserted.
    def transfer(self, addr, data=None, strobe=15):
        kw = dict(psel=True, paddr=addr, pwrite=data is not None,
                  pwdata=data or 0, pstrb=strobe if data is not None else 0)
        self.bus.tick(**kw)
        for _ in range(2):
            self.assertFalse(self.bus.tick(penable=True, **kw)['pready'])
        o = self.bus.tick(penable=True, **kw)
        self.assertTrue(o['pready'])
        return o

    # Write a UART register through the bus adapter.
    def write(self, addr, data):
        self.assertFalse(self.transfer(addr, data)['pslverr'])

    # Read a UART register through the bus adapter.
    def read(self, addr):
        o = self.transfer(addr)
        self.assertFalse(o['pslverr'])
        return o['prdata']

    # Verify bus writes, serial loopback, RX FIFO reads, and interrupt clearing.
    def test_loopback(self):
        bus_loopback_check(self.bus, self.write, self.read, self.bus.tick)

    # Check byte strobe handling, transfer errors, and reset recovery.
    def test_strobes_errors_reset(self):
        self.assertFalse(self.transfer(8, 7, 1)['pslverr'])
        self.assertEqual(self.read(8), 7)
        self.assertFalse(self.transfer(8, 0, 0)['pslverr'])
        self.assertEqual(self.read(8), 7)
        for a in (4, 0x100, 9):
            self.assertTrue(self.transfer(a, 1)['pslverr'])
        self.bus.tick(presetn=False)
        self.assertEqual(self.read(8), 3)

    # Verify that the SETUP phase alone leaves registers untouched.
    def test_setup_no_side_effect(self):
        self.bus.tick(psel=True, paddr=8, pwrite=True, pwdata=7, pstrb=15)
        self.assertEqual(self.bus.uart.read_reg(8), 3)
        self.bus.tick()
        self.assertEqual(self.bus.uart.read_reg(8), 3)


if __name__ == '__main__':
    unittest.main()
