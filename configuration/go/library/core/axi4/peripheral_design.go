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

// Package peripheral_design models the UART peripheral on AXI4.
package peripheral_design

import "fmt"

// Status is the result of an MMIO or blocking bus transaction.
type Status uint32

const (
	StatusOK          = 0
	StatusAccessError = 2
	StatusDecodeError = 3
	StatusTimeout     = 4
)

// Config controls the address window, bus timing, and peripheral capacity.
type Config struct {
	BaseAddr      uint32
	WaitStates    uint32
	IDWidth       uint32
	Timeout       uint32
	WordAddressed bool
	ClockHz       uint32
	BaudRate      uint32
	DataBits      uint32
	Parity        uint32
	StopBits      uint32
	TxDepth       int
	RxDepth       int
}

// DATA reads pop RX. ERRORS is write-one-to-clear.

const (
	UARTData      = 0
	UARTStatus    = 4
	UARTControl   = 8
	UARTBaud      = 12
	UARTFrame     = 16
	UARTIRQEnable = 20
	UARTIRQStatus = 24
	UARTFifoLevel = 28
	UARTErrors    = 32
)

const (
	UARTTxEnable = 1
	UARTRxEnable = 2
	UARTLoopback = 4
)

// Input models aXI4 accepts independent AW, W and AR handshakes and retains stalled responses.
type Input struct {
	Reset   bool
	AWValid bool
	AWLock  bool
	WValid  bool
	WLast   bool
	BReady  bool
	ARValid bool
	ARLock  bool
	RReady  bool
	AWAddr  uint32
	ARAddr  uint32
	WData   uint32
	AWID    uint32
	AWLen   uint32
	AWSize  uint32
	AWBurst uint32
	WStrb   uint32
	ARID    uint32
	ARLen   uint32
	ARSize  uint32
	ARBurst uint32
	UARTRx  bool
}

// Output contains the observed signals for a bus cycle.
type Output struct {
	AWReady bool
	WReady  bool
	BValid  bool
	ARReady bool
	RValid  bool
	RLast   bool
	RData   uint32
	BID     uint32
	BResp   uint32
	RID     uint32
	RResp   uint32
	UARTTx  bool
	IRQ     bool
}

type axiBurst struct {
	active  bool
	valid   bool
	address uint32
	count   uint32
	index   uint32
	size    uint32
	kind    uint32
	id      uint32
	error   Status
}

type busState struct {
	aw     axiBurst
	ar     axiBurst
	wbuf   bool
	last   bool
	bvalid bool
	rvalid bool
	rlast  bool
	strobe uint32
	bid    uint32
	rid    uint32
	bresp  Status
	rresp  Status
	wdata  uint32
	rdata  uint32
}

type rxPhase int

const (
	rxIdle     = 0
	rxStart    = 1
	rxData     = 2
	rxParity   = 3
	rxStop     = 4
	rxWaitHigh = 5
)

type coreState struct {
	rxFifo      []uint32
	txFifo      []uint16
	txHead      int
	txCount     int
	rxHead      int
	rxCount     int
	baud        uint32
	control     uint32
	irqEnable   uint32
	errors      uint32
	dataBits    uint32
	parity      uint32
	stopBits    uint32
	tx          bool
	rxBadParity bool
	rxBadStop   bool
	txFrame     uint32
	txBits      uint32
	txIndex     uint32
	rxData      uint32
	rxIndex     uint32
	rxStops     uint32
	txTime      uint64
	rxTime      uint64
	rxState     rxPhase
}

// Model holds the peripheral and bus state.
type Model struct {
	config Config
	core   coreState
	ports  []busState
	cycle  uint64
	window uint64
}

// Expand four byte enables to the corresponding little-endian data lanes.
func byteMask(strobe uint32) uint32 {
	var mask uint32
	for lane := uint32(0); lane < 4; lane++ {
		if strobe&(1<<lane) != 0 {
			mask |= 0xff << (8 * lane)
		}
	}
	return mask
}

// Convert a naturally aligned size code into a nonzero byte-lane mask.
func lanes(address uint64, size uint32) uint32 {
	if size > 2 || address > 0xffffffff {
		return 0
	}
	var bytes uint32 = 1 << size
	if address&uint64(bytes-1) != 0 {
		return 0
	}
	return (1<<bytes - 1) << (address & 3)
}

const (
	parityError  = 1
	framingError = 2
	rxOverrun    = 4
	txOverflow   = 8
)

// Validate the frame format and allocate fixed-capacity FIFOs.
func coreInit(m *Model) bool {
	c := m.config
	if c.BaudRate == 0 || uint64(c.ClockHz) < 8*uint64(c.BaudRate) ||
		c.DataBits < 5 || c.DataBits > 9 || c.Parity > 2 ||
		c.StopBits < 1 || c.StopBits > 2 || c.TxDepth < 1 || c.TxDepth > 65535 ||
		c.RxDepth < 1 || c.RxDepth > 65535 {
		return false
	}
	m.window = 36
	m.core.txFifo = make([]uint16, c.TxDepth)
	m.core.rxFifo = make([]uint32, c.RxDepth)
	return true
}

// Abort partial frames while keeping queued words available.
func abortTx(c *coreState) {
	c.tx = true
	c.txBits, c.txIndex = 0, 0
	c.txTime = 0
}

func abortRx(c *coreState) {
	c.rxState = rxIdle
	c.rxData, c.rxIndex, c.rxStops = 0, 0, 0
	c.rxTime = 0
	c.rxBadParity, c.rxBadStop = false, false
}

func coreReset(m *Model) {
	c := &m.core
	c.txHead, c.txCount, c.rxHead, c.rxCount = 0, 0, 0, 0
	c.control = UARTTxEnable | UARTRxEnable
	c.irqEnable, c.errors = 0, 0
	c.baud = m.config.BaudRate
	c.dataBits = m.config.DataBits
	c.parity = m.config.Parity
	c.stopBits = m.config.StopBits
	abortTx(c)
	abortRx(c)
}

func txIdle(c *coreState) bool {
	return c.txBits == 0 && c.txCount == 0
}

func irqStatus(c *coreState) uint32 {
	return uint32(int(bit(c.rxCount != 0)) | int(bit(c.txCount == 0))<<1 | int(bit(txIdle(c)))<<2 | int(bit(c.errors != 0))<<3)
}

// Pack FIFO state and serial activity into the status register.
func uartStatus(m *Model) uint32 {
	c := &m.core
	rxBusy := c.rxState != rxIdle && c.rxState != rxWaitHigh
	return uint32(int(bit(c.rxCount != 0)) | int(bit(c.txCount < m.config.TxDepth))<<1 | int(bit(c.txCount == 0))<<2 | int(bit(c.txBits != 0))<<3 | int(bit(rxBusy))<<4 | int(bit(c.rxCount == m.config.RxDepth))<<5 | int(bit(c.errors != 0))<<6 | int(bit(txIdle(c)))<<7)
}

func coreRead(m *Model, offset uint32, strobe uint32, commit bool, value *uint32) Status {
	c := &m.core
	switch offset {
	case UARTData:
		if c.rxCount != 0 {
			*value = c.rxFifo[c.rxHead]
			if commit && strobe != 0 {
				c.rxHead = (c.rxHead + 1) % m.config.RxDepth
				c.rxCount--
			}
		} else {
			*value = 0
		}
	case UARTStatus:
		*value = uartStatus(m)
	case UARTControl:
		*value = c.control
	case UARTBaud:
		*value = c.baud
	case UARTFrame:
		*value = c.dataBits | c.parity<<4 | (c.stopBits-1)<<6
	case UARTIRQEnable:
		*value = c.irqEnable
	case UARTIRQStatus:
		*value = irqStatus(c)
	case UARTFifoLevel:
		*value = uint32(c.txCount) | uint32(c.rxCount)<<16
	case UARTErrors:
		*value = c.errors
	}
	return StatusOK
}

// Apply byte enables, maintain FIFO side effects, and protect active frame timing.
func coreWrite(m *Model, offset uint32, strobe uint32, data uint32) Status {
	if strobe == 0 {
		return StatusOK
	}
	c := &m.core
	mask := byteMask(strobe)
	if offset == UARTData {
		enabled := strobe&1 != 0 || (c.dataBits > 8 && strobe&2 != 0)
		if enabled {
			if c.txCount == m.config.TxDepth {
				c.errors |= txOverflow
			} else {
				c.txFifo[(c.txHead+c.txCount)%m.config.TxDepth] = uint16(data & mask & (1<<c.dataBits - 1))
				c.txCount++
			}
		}
		return StatusOK
	}
	var old uint32
	coreRead(m, offset, 15, false, &old)
	value := old&^mask | data&mask
	switch offset {
	case UARTControl:
		if value&^uint32(0x7) != 0 {
			return StatusAccessError
		}
		c.control = value
		if value&UARTTxEnable == 0 {
			abortTx(c)
		}
		if value&UARTRxEnable == 0 {
			abortRx(c)
		}
	case UARTBaud, UARTFrame:
		if !txIdle(c) || c.rxState != rxIdle || c.rxCount != 0 {
			return StatusAccessError
		}
		if offset == UARTBaud {
			if value == 0 || uint64(m.config.ClockHz) < 8*uint64(value) {
				return StatusAccessError
			}
			c.baud = value
		} else {
			width := value & 15
			parity := value >> 4 & 3
			if value&^uint32(0x7f) != 0 || width < 5 || width > 9 || parity > 2 {
				return StatusAccessError
			}
			c.dataBits = width
			c.parity = parity
			c.stopBits = 1 + value>>6&1
		}
		abortTx(c)
		abortRx(c)
	case UARTIRQEnable:
		c.irqEnable = value & 15
	case UARTErrors:
		c.errors &= ^(data & mask & 15)
	default:
		return StatusAccessError
	}
	return StatusOK
}

func parityBit(data uint32, parity uint32) uint32 {
	result := bit(parity == 2)
	for data != 0 {
		result ^= data & 1
		data >>= 1
	}
	return result
}

// Pack the low start bit, LSB-first payload, optional parity and high stop bits.
func startTx(m *Model) {
	c := &m.core
	word := uint32(c.txFifo[c.txHead])
	c.txHead = (c.txHead + 1) % m.config.TxDepth
	c.txCount--
	c.txFrame = word << 1
	c.txBits = 1 + c.dataBits
	if c.parity != 0 {
		c.txFrame |= parityBit(word, c.parity) << c.txBits
		c.txBits++
	}
	c.txFrame |= (1<<c.stopBits - 1) << c.txBits
	c.txBits += c.stopBits
	c.txIndex = 0
	c.tx = false
}

// Preserve fractional baud phase across consecutive frames.
func tickTx(m *Model) {
	c := &m.core
	if c.control&UARTTxEnable == 0 {
		return
	}
	if c.txBits == 0 {
		if c.txCount != 0 {
			c.txTime = 0
			startTx(m)
		}
		return
	}
	c.txTime += uint64(c.baud)
	if c.txTime < uint64(m.config.ClockHz) {
		return
	}
	c.txTime -= uint64(m.config.ClockHz)
	c.txIndex++
	if c.txIndex < c.txBits {
		c.tx = c.txFrame>>c.txIndex&1 != 0
	} else if c.txCount != 0 {
		startTx(m)
	} else {
		abortTx(c)
	}
}

func finishRx(m *Model, line bool) {
	c := &m.core
	if c.rxBadParity {
		c.errors |= parityError
	}
	if c.rxBadStop {
		c.errors |= framingError
	}
	if c.rxCount == m.config.RxDepth {
		c.errors |= rxOverrun
	} else {
		entry := 0x80000000 | c.rxData | uint32(int(bit(c.rxBadParity))<<9) | uint32(int(bit(c.rxBadStop))<<10)
		c.rxFifo[(c.rxHead+c.rxCount)%m.config.RxDepth] = entry
		c.rxCount++
	}
	abortRx(c)
	if !line {
		c.rxState = rxWaitHigh
	}
}

// Validate the start bit at half a bit time, then sample subsequent bit centers.
func tickRx(m *Model, line bool) {
	c := &m.core
	if c.control&UARTRxEnable == 0 {
		return
	}
	if c.rxState == rxWaitHigh {
		if line {
			c.rxState = rxIdle
		}
		return
	}
	if c.rxState == rxIdle {
		if !line {
			abortRx(c)
			c.rxState = rxStart
		}
		return
	}
	c.rxTime += 2 * uint64(c.baud)
	threshold := uint64(m.config.ClockHz)
	if c.rxState != rxStart {
		threshold *= 2
	}
	if c.rxTime < threshold {
		return
	}
	c.rxTime -= threshold
	switch c.rxState {
	case rxStart:
		if line {
			abortRx(c)
		} else {
			c.rxState = rxData
		}
	case rxData:
		c.rxData |= bit(line) << c.rxIndex
		c.rxIndex++
		if c.rxIndex == c.dataBits {
			if c.parity != 0 {
				c.rxState = rxParity
			} else {
				c.rxState = rxStop
			}
		}
	case rxParity:
		c.rxBadParity = line != (parityBit(c.rxData, c.parity) != 0)
		c.rxState = rxStop
	case rxStop:
		c.rxBadStop = c.rxBadStop || !line
		c.rxStops++
		if c.rxStops == c.stopBits {
			finishRx(m, line)
		}
	}
}

func coreBefore(m *Model, i *Input, o *Output) {
	o.UARTTx = m.core.tx
	o.IRQ = irqStatus(&m.core)&m.core.irqEnable != 0
}

// Loopback samples TX from before the serial state advances.
func coreAfter(m *Model, i *Input, o *Output) {
	line := i.UARTRx
	if m.core.control&UARTLoopback != 0 {
		line = m.core.tx
	}
	tickRx(m, line)
	tickTx(m)
}

// Compute each address from the burst descriptor instead of buffering every beat.
func beatAddress(b *axiBurst, index uint32) uint64 {
	var stride uint64 = 0x1 << b.size
	next := uint64(b.address) + uint64(index)*stride
	if b.kind == 0 {
		return uint64(b.address)
	}
	if b.kind == 2 {
		span := uint64(b.count) * stride
		base := uint64(b.address) / span * span
		return base + (next-base)%span
	}
	return next
}

func startBurst(b *axiBurst, address uint32, length uint32, size uint32, kind uint32, id uint32, lock bool, width uint32) {
	b.active = true
	b.valid = false
	b.address = address
	if length < 256 {
		b.count = length + 1
	} else {
		b.count = 256
	}
	b.index = 0
	b.size = size
	b.kind = kind
	b.id = id
	b.error = StatusAccessError
	if lanes(uint64(address), size) == 0 || length > 255 || kind > 2 || lock || width < 32 && id >= 0x1<<width || kind == 0 && b.count > 16 || kind == 2 && b.count != 2 && b.count != 4 && b.count != 8 && b.count != 16 {
		return
	}
	for beat := uint32(0); beat < b.count; beat++ {
		a := beatAddress(b, beat)
		if a/4096 != uint64(address/4096) || (a+1<<size-1)/4096 != uint64(address/4096) {
			return
		}
	}
	b.error = StatusOK
	b.valid = true
}

// A one-beat elastic W buffer allows write data to arrive before its address.
func busTick(m *Model, s *busState, i *Input, o *Output) {
	if i.Reset {
		return
	}
	o.AWReady = !s.aw.active && !s.bvalid
	o.WReady = !s.wbuf && !s.bvalid
	o.ARReady = !s.ar.active && !s.rvalid
	o.BValid = s.bvalid
	o.RValid = s.rvalid
	if s.bvalid {
		o.BID = s.bid
		o.BResp = uint32(s.bresp)
		if i.BReady {
			s.bvalid = false
		}
	}
	if s.rvalid {
		o.RID = s.rid
		o.RData = s.rdata
		o.RResp = uint32(s.rresp)
		o.RLast = s.rlast
		if i.RReady {
			if s.rlast {
				s.ar.active = false
			}
			s.rvalid = false
		}
	}
	if i.AWValid && o.AWReady {
		startBurst(&s.aw, i.AWAddr, i.AWLen, i.AWSize, i.AWBurst, i.AWID, i.AWLock, m.config.IDWidth)
	}
	if i.ARValid && o.ARReady {
		startBurst(&s.ar, i.ARAddr, i.ARLen, i.ARSize, i.ARBurst, i.ARID, i.ARLock, m.config.IDWidth)
	}
	if i.WValid && o.WReady {
		s.wbuf = true
		s.wdata = i.WData
		s.strobe = i.WStrb
		s.last = i.WLast
	}
	if s.aw.active && s.wbuf {
		b := &s.aw
		final := b.index+1 == b.count
		var status Status = StatusOK
		// Keep processing valid beats after a prior per-beat error.
		if final != s.last {
			status = StatusAccessError
		} else if b.valid {
			address := uint32(beatAddress(b, b.index))
			laneMask := lanes(uint64(address), b.size)
			if s.strobe&^laneMask != 0 {
				status = StatusAccessError
			} else {
				status = Status(uint32(writeWord(m, address, s.strobe, s.wdata)))
			}
		}
		if uint32(status) > uint32(b.error) {
			b.error = status
		}
		b.index++
		s.wbuf = false
		if final || s.last {
			b.active = false
			s.bvalid = true
			s.bid = b.id
			s.bresp = b.error
		}
	}
	if s.ar.active && !s.rvalid {
		b := &s.ar
		s.rdata = 0
		s.rresp = b.error
		if b.error == StatusOK {
			address := uint32(beatAddress(b, b.index))
			s.rresp = readWord(m, address, lanes(uint64(address), b.size), true, &s.rdata)
		}
		s.rvalid = true
		b.index++
		s.rlast = b.index == b.count
		s.rid = b.id
	}
}

// DefaultConfig returns the reference configuration for this model.
func DefaultConfig() Config {
	var options Config
	options.BaseAddr = 0
	options.IDWidth = 32
	options.Timeout = 32
	options.ClockHz = 50000000
	options.BaudRate = 115200
	options.DataBits = 8
	options.Parity = 0
	options.StopBits = 1
	options.TxDepth = 16
	options.RxDepth = 16
	return options
}

// Keep unmapped addresses distinct from access errors for protocols with both codes.
func inWindow(m *Model, address uint32) bool {
	return address >= m.config.BaseAddr && uint64(address-m.config.BaseAddr) < m.window
}

func readWord(m *Model, address uint32, strobe uint32, commit bool, value *uint32) Status {
	*value = 0
	if !inWindow(m, address) {
		return StatusDecodeError
	}
	if strobe > 15 {
		return StatusAccessError
	}
	offset := (address - m.config.BaseAddr) &^ uint32(0x3)
	status := coreRead(m, offset, strobe, commit, value)
	*value &= byteMask(strobe)
	return status
}

func writeWord(m *Model, address uint32, strobe uint32, data uint32) Status {
	if !inWindow(m, address) {
		return StatusDecodeError
	}
	if strobe > 15 {
		return StatusAccessError
	}
	offset := (address - m.config.BaseAddr) &^ uint32(0x3)
	return coreWrite(m, offset, strobe, data)
}

// Cycle returns the number of completed model clocks.
func (m *Model) Cycle() uint64 {
	return m.cycle
}

// Tick samples the outputs for the current bus cycle and then advances one clock.
func (m *Model) Tick(i Input) Output {
	reset := i.Reset
	s := &m.ports[0]
	if reset {
		for k := range m.ports {
			m.ports[k] = busState{}
		}
		coreReset(m)
	}
	var o Output
	coreBefore(m, &i, &o)
	busTick(m, s, &i, &o)
	if !reset {
		coreAfter(m, &i, &o)
	}
	m.cycle++
	return o
}

func (m *Model) transfer(write bool, offset uint32, bytes uint32, value *uint32) Status {
	if m == nil || value == nil || bytes != 1 && bytes != 2 && bytes != 4 {
		return StatusAccessError
	}
	address := uint64(m.config.BaseAddr) + uint64(offset)
	var size uint32
	if bytes == 4 {
		size = 2
	} else {
		size = bytes - 1
	}
	mask := lanes(address, size)
	if mask == 0 || write && bytes < 4 && *value > 1<<(8*bytes)-1 {
		return StatusAccessError
	}
	shift := uint32(8 * (address & 3))
	var data uint32
	if write {
		data = *value << shift
	} else {
		data = 0
	}
	status := driveTransfer(m, write, uint32(address), size, mask, &data)
	if status == StatusOK && !write {
		*value = data & byteMask(mask) >> shift
	}
	return status
}

func driveTransfer(m *Model, write bool, address uint32, size uint32, mask uint32, value *uint32) Status {
	var i Input
	i.UARTRx = true
	i.AWValid, i.WValid = write, write
	i.ARValid = !write
	i.AWAddr, i.ARAddr = address, address
	i.AWSize, i.ARSize = size, size
	i.AWBurst, i.ARBurst = 1, 1
	i.WLast = true
	i.WStrb = mask
	i.WData = *value
	i.BReady, i.RReady = true, true
	accepted := false
	for cycle := uint32(0); cycle < m.config.Timeout; cycle++ {
		o := m.Tick(i)
		if accepted && write && o.BValid {
			return Status(o.BResp)
		}
		if accepted && !write && o.RValid {
			*value = o.RData
			return Status(o.RResp)
		}
		i.AWValid = i.AWValid && !o.AWReady
		i.WValid = i.WValid && !o.WReady
		i.ARValid = i.ARValid && !o.ARReady
		accepted = !i.AWValid && !i.WValid && !i.ARValid
	}
	return StatusTimeout
}

const addressLimit = 1 << 32

// New validates the configuration and creates an independent model.
func New(c Config) (*Model, error) {
	m := &Model{config: c}
	if c.BaseAddr%4 != 0 || c.IDWidth < 1 || c.IDWidth > 32 || c.Timeout == 0 ||
		!coreInit(m) || uint64(c.BaseAddr)+m.window > addressLimit {
		return nil, fmt.Errorf("invalid UART/AXI4 configuration")
	}
	m.ports = make([]busState, 1)
	coreReset(m)
	return m, nil
}

// Read performs a blocking bus transfer at a byte offset from the base address.
// Drive the bus with Tick for cycle-level control. Read assumes an idle bus.
func (m *Model) Read(offset uint32, bytes uint32) (uint32, Status) {
	var value uint32
	status := m.transfer(false, offset, bytes, &value)
	return value, status
}

// Write performs a blocking bus transfer with right-justified data.
func (m *Model) Write(offset uint32, bytes uint32, value uint32) Status {
	return m.transfer(true, offset, bytes, &value)
}

// Peek inspects a full MMIO word without side effects or advancing the clock.
func (m *Model) Peek(address uint32) (uint32, Status) {
	var value uint32
	status := readWord(m, address, 15, false, &value)
	return value, status
}

// bit encodes a hardware flag in a register or signal word.
func bit(value bool) uint32 {
	if value {
		return 1
	}
	return 0
}
