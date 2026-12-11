#!/usr/bin/env python3
"""AHB4 UART bus adapter and self-tests."""

import unittest
from peripheral_design import UARTBus, BusAccessError, Register, bus_loopback_check

IDLE, BUSY, NONSEQ, SEQ = 0, 1, 2, 3
OKAY, ERROR = 0, 1


class UARTAHB4(UARTBus):
    # Initialize the UART and the AHB4 interface state.
    def __init__(self, uart=None, base_addr=0, wait_states=0):
        super().__init__(uart, base_addr)
        if not isinstance(wait_states, int) or wait_states < 0:
            raise ValueError('Invalid wait state count')
        self.wait_states = wait_states
        self.pending = None
        self.error_phase = False

    # Advance the pipelined address and data phases, including wait states and the two-cycle ERROR response.
    def tick(
        self,
        *,
        hsel=False,
        haddr=0,
        htrans=IDLE,
        hwrite=False,
        hsize=2,
        hburst=0,
        hprot=0,
        hmastlock=False,
        hwdata=0,
        hready=None,
        hresetn=True,
        rx=1
    ):
        if not hresetn:
            self.pending = None
            self.error_phase = False
            self.reset_core()
        out = dict(hreadyout=True, hresp=OKAY, hrdata=0, tx=self.tx, irq=self.irq)
        if not hresetn:
            return out
        p = self.pending
        if p is not None:
            if self.error_phase:
                out['hresp'] = ERROR
            elif p['wait']:
                out['hreadyout'] = False
                p['wait'] -= 1
            else:
                # Peek readiness before committing any FIFO or register effect.
                try:
                    lanes = self.lanes(p['addr'], p['size'])
                    self.decode(p['addr'])
                    if p['write']:
                        # AHB has no byte strobes; HSIZE/HADDR select lanes.
                        # Commit only when the global data phase can finish.
                        if hready is not False:
                            self.write_word(p['addr'], hwdata, lanes)
                    else:
                        out['hrdata'] = self.peek_word(p['addr'], lanes)
                        if hready is not False:
                            self.read_word(p['addr'], lanes)
                except BusAccessError:
                    out.update(hreadyout=False, hresp=ERROR)
                    self.error_phase = True
        complete = out['hreadyout'] and hready is not False
        if complete:
            self.pending = None
            self.error_phase = False
            if hsel and htrans in (NONSEQ, SEQ):
                self.pending = dict(addr=haddr, size=hsize, write=hwrite,
                                    wait=self.wait_states)
        self.uart.tick(rx)
        return out


# Exercise narrow accesses, wait states, error responses, and reset.
class AHB4Tests(unittest.TestCase):
    def setUp(self):
        self.bus = UARTAHB4(wait_states=2)

    # Issue an address phase and drive the data phase until HREADYOUT completes the transfer.
    def transfer(self, addr, data=None, size=2):
        self.bus.tick(hsel=True, htrans=NONSEQ, haddr=addr,
                      hwrite=data is not None, hsize=size)
        while True:
            o = self.bus.tick(hwdata=data or 0)
            if o['hreadyout']:
                return o

    # Write a UART register through the bus adapter.
    def write(self, addr, data):
        self.assertEqual(self.transfer(addr, data)['hresp'], OKAY)

    # Read a UART register through the bus adapter.
    def read(self, addr):
        o = self.transfer(addr)
        self.assertEqual(o['hresp'], OKAY)
        return o['hrdata']

    # Verify bus writes, serial loopback, RX FIFO reads, and interrupt clearing.
    def test_loopback(self):
        bus_loopback_check(self.bus, self.write, self.read, self.bus.tick)

    # Overlap address and data phases for consecutive requests.
    def test_pipeline(self):
        b = UARTAHB4()
        b.tick(hsel=True, htrans=NONSEQ, haddr=8, hwrite=True)
        b.tick(hsel=True, htrans=SEQ, haddr=8, hwdata=7)
        self.assertEqual(b.tick()['hrdata'], 7)
        b.tick(hsel=True, htrans=BUSY, haddr=0, hwrite=True)
        b.tick(hwdata=99)
        self.assertTrue(b.uart.tx_idle)

    # Hold a transfer through wait states and check the two-cycle error response.
    def test_wait_and_error(self):
        self.bus.tick(hsel=True, htrans=NONSEQ, haddr=4, hwrite=True)
        for _ in range(2):
            self.assertFalse(self.bus.tick(hwdata=1)['hreadyout'])
        o = self.bus.tick(hwdata=1)
        self.assertEqual((o['hreadyout'], o['hresp']), (False, ERROR))
        o = self.bus.tick()
        self.assertEqual((o['hreadyout'], o['hresp']), (True, ERROR))
        self.assertEqual(self.transfer(8, 7, 0)['hresp'], OKAY)
        self.assertEqual(self.read(8), 7)
        self.bus.tick(hresetn=False)
        self.assertEqual(self.read(8), 3)


if __name__ == '__main__':
    unittest.main()
