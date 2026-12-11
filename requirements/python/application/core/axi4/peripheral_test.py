#!/usr/bin/env python3
"""AXI4 UART bus adapter and self-tests."""

import unittest
from peripheral_design import UARTBus, BusAccessError, Register, bus_loopback_check

OKAY, SLVERR, DECERR = 0, 2, 3
FIXED, INCR, WRAP = 0, 1, 2


class UARTAXI4(UARTBus):
    # Initialize the UART and the AXI4 interface state.
    def __init__(self, uart=None, base_addr=0):
        super().__init__(uart, base_addr)
        self._clear()

    # Discard outstanding AXI4 channel state on reset.
    def _clear(self):
        self.aw = self.ar = self.w = self.b = self.r = None

    # Validate the burst and compute beat addresses without crossing a 4 KiB boundary.
    def _burst(self, address, length, size, burst, ident, lock):
        count = length + 1
        valid = (0 <= length <= 255 and size in (0, 1, 2) and address >= 0
                 and not address % (1 << size) and burst in (FIXED, INCR, WRAP)
                 and not lock and (burst != FIXED or count <= 16)
                 and (burst != WRAP or count in (2, 4, 8, 16)))
        addresses = []
        if valid:
            step = 1 << size
            boundary = address // (count * step) * (count * step)
            for i in range(count):
                a = address if burst == FIXED else address + i * step
                if burst == WRAP:
                    a = boundary + (a - boundary) % (count * step)
                addresses.append(a)
            valid = all(a // 4096 == address // 4096 and
                        (a + step - 1) // 4096 == address // 4096 for a in addresses)
        return dict(addresses=addresses if valid else [], count=max(1, min(count, 256)), index=0,
                    size=size, ident=ident, resp=OKAY if valid else SLVERR)

    # Translate an address decode or register access failure to an AXI4 response.
    @staticmethod
    def _error(exc):
        return DECERR if exc.decode else SLVERR

    # Buffer independent address and data handshakes and hold B and R responses under backpressure.
    def tick(
        self,
        *,
        awvalid=False,
        awaddr=0,
        awlen=0,
        awsize=2,
        awburst=INCR,
        awid=0,
        awlock=0,
        wvalid=False,
        wdata=0,
        wstrb=15,
        wlast=True,
        bready=False,
        arvalid=False,
        araddr=0,
        arlen=0,
        arsize=2,
        arburst=INCR,
        arid=0,
        arlock=0,
        rready=False,
        aresetn=True,
        rx=1
    ):
        if not aresetn:
            self._clear()
            self.reset_core()
        out = dict(awready=bool(aresetn and self.aw is None and self.b is None),
                   wready=bool(aresetn and self.w is None and self.b is None),
                   arready=bool(aresetn and self.ar is None and self.r is None),
                   bvalid=self.b is not None, bid=self.b[0] if self.b else 0,
                   bresp=self.b[1] if self.b else OKAY,
                   rvalid=self.r is not None, rid=self.r[0] if self.r else 0,
                   rdata=self.r[1] if self.r else 0, rresp=self.r[2] if self.r else OKAY,
                   rlast=self.r[3] if self.r else False, tx=self.tx, irq=self.irq)
        if not aresetn:
            return out
        if out['bvalid'] and bready:
            self.b = None
        if out['rvalid'] and rready:
            if self.r[3]:
                self.ar = None
            self.r = None
        if awvalid and out['awready']:
            self.aw = self._burst(awaddr, awlen, awsize, awburst, awid, awlock)
        if wvalid and out['wready']:
            self.w = (wdata, wstrb, bool(wlast))
        if arvalid and out['arready']:
            self.ar = self._burst(araddr, arlen, arsize, arburst, arid, arlock)
        # An elastic W buffer permits data to arrive before its address.
        if self.aw is not None and self.w is not None:
            t = self.aw
            data, strobe, last = self.w
            expected = t['index'] == t['count'] - 1
            if last != expected:
                t['resp'] = max(t['resp'], SLVERR)
            elif t['addresses']:
                a = t['addresses'][t['index']]
                try:
                    if strobe & ~self.lanes(a, t['size']):
                        raise BusAccessError('Strobe outside transfer lanes')
                    self.write_word(a, data, strobe)
                except BusAccessError as exc:
                    t['resp'] = max(t['resp'], self._error(exc))
            self.w = None
            t['index'] += 1
            # Early WLAST is a malformed master transaction; terminate defensively.
            if expected or last:
                self.b = (t['ident'], t['resp'])
                self.aw = None
        if self.ar is not None and self.r is None:
            t = self.ar
            data, resp = 0, t['resp']
            if t['addresses']:
                a = t['addresses'][t['index']]
                try:
                    data = self.read_word(a, self.lanes(a, t['size']))
                except BusAccessError as exc:
                    resp = self._error(exc)
            t['index'] += 1
            self.r = (t['ident'], data, resp, t['index'] == t['count'])
        self.uart.tick(rx)
        return out


# Exercise independent channels, response stalls, bursts, access errors, and reset.
class AXI4Tests(unittest.TestCase):
    def setUp(self):
        self.bus = UARTAXI4()

    # Write a UART register through the bus adapter.
    def write(self, addr, data, **kw):
        self.bus.tick(awvalid=True, awaddr=addr, wvalid=True, wdata=data, **kw)
        return self.bus.tick(bready=True)['bresp']

    # Read a UART register through the bus adapter.
    def read(self, addr):
        self.bus.tick(arvalid=True, araddr=addr)
        out = self.bus.tick(rready=True)
        self.assertEqual(out['rresp'], OKAY)
        return out['rdata']

    # Verify bus writes, serial loopback, RX FIFO reads, and interrupt clearing.
    def test_loopback(self):
        def checked_write(addr, data):
            self.assertEqual(self.write(addr, data), OKAY)
        bus_loopback_check(self.bus, checked_write, self.read, self.bus.tick)

    # Accept W before AW and preserve response payloads and IDs while stalled.
    def test_independent_channels_and_stall(self):
        self.bus.tick(wvalid=True, wdata=7)
        self.bus.tick(awvalid=True, awaddr=8, awid=9)
        a = self.bus.tick()
        self.assertTrue(a['bvalid'])
        self.assertEqual(a, self.bus.tick())
        self.assertEqual(self.bus.tick(bready=True)['bid'], 9)
        self.bus.tick(arvalid=True, araddr=8, arid=4)
        a = self.bus.tick()
        self.assertEqual(a['rdata'], 7)
        self.assertEqual(a, self.bus.tick())
        self.assertEqual(self.bus.tick(rready=True)['rid'], 4)

    # Check FIXED, INCR, and WRAP beat addresses and the 4 KiB boundary rule.
    def test_bursts(self):
        self.bus.tick(awvalid=True, awaddr=0, awlen=2, awburst=FIXED)
        for i in range(3):
            self.bus.tick(wvalid=True, wdata=i, wlast=i == 2)
        self.assertEqual(self.bus.tick(bready=True)['bresp'], OKAY)
        self.bus.tick(arvalid=True, araddr=4, arlen=2)
        for i in range(3):
            o = self.bus.tick(rready=True)
            self.assertTrue(o['rvalid'])
            self.assertEqual(o['rlast'], i == 2)
            self.assertEqual(o['rresp'], OKAY)
        self.assertEqual(self.bus._burst(12, 3, 2, WRAP, 0, 0)['addresses'], [12, 0, 4, 8])
        self.assertEqual(self.bus._burst(4092, 1, 2, INCR, 0, 0)['resp'], SLVERR)

    # Check decode errors, read-only registers, byte lanes, and reset.
    def test_errors_and_lanes(self):
        self.assertEqual(self.write(0x100, 1), DECERR)
        self.assertEqual(self.write(4, 1), SLVERR)
        self.assertEqual(self.write(8, 7, awsize=0, wstrb=1), OKAY)
        self.assertEqual(self.read(8), 7)
        self.assertEqual(self.write(8, 0, awsize=0, wstrb=2), SLVERR)
        self.bus.tick(aresetn=False)
        self.assertEqual(self.read(8), 3)


if __name__ == '__main__':
    unittest.main()
