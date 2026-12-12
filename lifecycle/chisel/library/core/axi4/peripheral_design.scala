package lifecycle.uart.axi4

import chisel3._
import chisel3.util._

// Normalize each bus beat into a byte-masked access to the peripheral.
class RegisterAccess extends Bundle {
  val active = Output(Bool())
  val commit = Output(Bool())
  val write = Output(Bool())
  val address = Output(UInt(32.W))
  val data = Output(UInt(32.W))
  val lanes = Output(UInt(4.W))
  val readData = Input(UInt(32.W))
  val response = Input(UInt(2.W))
}

object ByteLanes {
  def mask(lanes: UInt): UInt = Cat((3 to 0 by -1).map(lane => Fill(8, lanes(lane))))

  def aligned(address: UInt, size: UInt): Bool =
    size === 0.U || (size === 1.U && !address(0)) ||
      (size === 2.U && address(1, 0) === 0.U)

  def select(address: UInt, size: UInt): UInt = {
    val lanes = MuxLookup(size, 0.U(4.W))(Seq(0.U -> 1.U, 1.U -> 3.U, 2.U -> 15.U))
    (lanes << address(1, 0))(3, 0)
  }
}

class BusPort(val idWidth: Int = 4) extends Bundle {
  val awvalid = Input(Bool())
  val awaddr = Input(UInt(32.W))
  val awlen = Input(UInt(8.W))
  val awsize = Input(UInt(3.W))
  val awburst = Input(UInt(2.W))
  val awid = Input(UInt(idWidth.W))
  val awlock = Input(Bool())
  val wvalid = Input(Bool())
  val wdata = Input(UInt(32.W))
  val wstrb = Input(UInt(4.W))
  val wlast = Input(Bool())
  val bready = Input(Bool())
  val arvalid = Input(Bool())
  val araddr = Input(UInt(32.W))
  val arlen = Input(UInt(8.W))
  val arsize = Input(UInt(3.W))
  val arburst = Input(UInt(2.W))
  val arid = Input(UInt(idWidth.W))
  val arlock = Input(Bool())
  val rready = Input(Bool())
  val awready = Output(Bool())
  val wready = Output(Bool())
  val bvalid = Output(Bool())
  val bresp = Output(UInt(2.W))
  val bid = Output(UInt(idWidth.W))
  val arready = Output(Bool())
  val rvalid = Output(Bool())
  val rdata = Output(UInt(32.W))
  val rresp = Output(UInt(2.W))
  val rid = Output(UInt(idWidth.W))
  val rlast = Output(Bool())
}

// A single protocol endpoint. Chisel reset clears pending bus transactions.
class BusAdapter(idWidth: Int = 4) extends Module {
  require(idWidth >= 1 && idWidth <= 16)
  val io = IO(new Bundle {
    val bus = new BusPort(idWidth)
    val register = new RegisterAccess
  })
  // Store one descriptor per direction and an independent W beat.
  class Descriptor extends Bundle {
    val address = UInt(32.W)
    val remaining = UInt(8.W)
    val size = UInt(3.W)
    val burst = UInt(2.W)
    val id = UInt(idWidth.W)
    val wrapMask = UInt(32.W)
    val invalid = Bool()
  }

  def initialize(desc: Descriptor, address: UInt, length: UInt, size: UInt,
      burst: UInt, id: UInt, locked: Bool): Unit = {
    val count = length +& 1.U
    val span = (count << size)
    val wrapLength = length === 1.U || length === 3.U || length === 7.U || length === 15.U
    val extent = Mux(burst === 0.U, 1.U << size, span)
    val end = address +& extent - 1.U

    desc.address := address
    desc.remaining := length
    desc.size := size
    desc.burst := burst
    desc.id := id
    desc.wrapMask := span - 1.U
    desc.invalid := !ByteLanes.aligned(address, size) || locked || burst === 3.U ||
      (burst === 0.U && length > 15.U) || (burst === 2.U && !wrapLength) ||
      (burst =/= 2.U && end(end.getWidth - 1, 12) =/= address(31, 12))
  }

  def advance(desc: Descriptor): Unit = {
    val incremented = desc.address + (1.U << desc.size)
    val wrapped = (desc.address & ~desc.wrapMask) | (incremented & desc.wrapMask)
    desc.address := MuxLookup(desc.burst, incremented)(Seq(0.U -> desc.address, 2.U -> wrapped))
    desc.remaining := desc.remaining - 1.U
  }

  val aw = Reg(new Descriptor)
  val ar = Reg(new Descriptor)
  val hasAw = RegInit(false.B)
  val hasAr = RegInit(false.B)
  val hasW = RegInit(false.B)
  val wData = Reg(UInt(32.W))
  val wMask = Reg(UInt(4.W))
  val wLast = Reg(Bool())
  val hasB = RegInit(false.B)
  val bCode = RegInit(0.U(2.W))
  val hasR = RegInit(false.B)
  val rCode = Reg(UInt(2.W))
  val rData = Reg(UInt(32.W))
  val rLast = Reg(Bool())
  val enabled = !reset.asBool

  io.bus.awready := enabled && !hasAw && !hasB
  io.bus.arready := enabled && !hasAr && !hasR
  io.bus.wready := enabled && !hasW && !hasB
  io.bus.bvalid := enabled && hasB
  io.bus.bid := Mux(hasB, aw.id, 0.U)
  io.bus.bresp := Mux(hasB, bCode, 0.U)
  io.bus.rvalid := enabled && hasR
  io.bus.rid := Mux(hasR, ar.id, 0.U)
  io.bus.rresp := Mux(hasR, rCode, 0.U)
  io.bus.rdata := Mux(hasR, rData, 0.U)
  io.bus.rlast := hasR && rLast

  when(io.bus.awvalid && io.bus.awready) {
    initialize(aw, io.bus.awaddr, io.bus.awlen, io.bus.awsize, io.bus.awburst, io.bus.awid, io.bus.awlock)
    hasAw := true.B
    bCode := 0.U
  }
  when(io.bus.arvalid && io.bus.arready) {
    initialize(ar, io.bus.araddr, io.bus.arlen, io.bus.arsize, io.bus.arburst, io.bus.arid, io.bus.arlock)
    hasAr := true.B
  }
  when(io.bus.wvalid && io.bus.wready) {
    hasW := true.B
    wData := io.bus.wdata
    wMask := io.bus.wstrb
    wLast := io.bus.wlast
  }
  when(io.bus.bvalid && io.bus.bready) { hasB := false.B }
  when(io.bus.rvalid && io.bus.rready) {
    hasR := false.B
    when(rLast) { hasAr := false.B }
  }

  // Share the peripheral port. A write beat wins when both directions are ready.
  val writeBeat = enabled && hasAw && hasW
  val readBeat = enabled && hasAr && !hasR && !writeBeat
  val address = Mux(writeBeat, aw.address, ar.address)
  val size = Mux(writeBeat, aw.size, ar.size)
  val lanes = ByteLanes.select(address, size)
  val badWrite = aw.invalid || (wMask & ~lanes) =/= 0.U || wLast =/= (aw.remaining === 0.U)
  val malformed = Mux(writeBeat, badWrite, ar.invalid)

  io.register.active := (writeBeat || readBeat) && !malformed
  io.register.commit := io.register.active && io.register.response === 0.U
  io.register.address := address
  io.register.write := writeBeat
  io.register.data := wData
  io.register.lanes := Mux(writeBeat, wMask, lanes)
  val code = Mux(malformed, 2.U, io.register.response)

  when(writeBeat) {
    hasW := false.B
    bCode := Mux(code > bCode, code, bCode)
    when(aw.remaining === 0.U || wLast) {
      hasAw := false.B
      hasB := true.B
    }.otherwise {
      advance(aw)
    }
  }
  when(readBeat) {
    hasR := true.B
    rCode := code
    rData := Mux(code === 0.U, io.register.readData, 0.U)
    rLast := ar.remaining === 0.U
    when(ar.remaining =/= 0.U) { advance(ar) }
  }
}

// Bus reset clears protocol and peripheral state. RAM contents survive bus reset.
class PeripheralDesign(baseAddress: BigInt = 0, clockHz: Int = 50000000, initialBaud: Int = 115200, txDepth: Int = 16, rxDepth: Int = 16, idWidth: Int = 4) extends Module {
  require(baseAddress >= 0 && baseAddress % 4 == 0 && baseAddress < BigInt("4294967296"))
  val io = IO(new Bundle {
    val busReset = Input(Bool())
    val bus = Vec(1, new BusPort(idWidth))
    val rx = Input(Bool())
    val tx = Output(Bool())
    val irq = Output(Bool())
  })

  val activeReset = reset.asBool || io.busReset
  val adapters = Seq.fill(1)(withReset(activeReset) { Module(new BusAdapter(idWidth)) })
  for (port <- 0 until 1) {
    adapters(port).io.bus <> io.bus(port)
  }

  withReset(activeReset) {
    require(initialBaud > 0 && 8L * initialBaud <= clockHz)
    require(txDepth >= 1 && txDepth <= 65535 && rxDepth >= 1 && rxDepth <= 65535)
    val control = RegInit(3.U(3.W))
    val baud = RegInit(initialBaud.U(32.W))
    val format = RegInit(8.U(7.W))
    val irqEnable = RegInit(0.U(4.W))
    val errors = RegInit(0.U(4.W))
    val clearErrors = WireDefault(0.U(4.W))
    val txOverflow = WireDefault(false.B)
    val depth = format(3, 0)
    val parity = format(5, 4)
    val stops = Mux(format(6), 2.U, 1.U)
    val dataMask = ((1.U << depth) - 1.U)(8, 0)

    val txQueue = Module(new Queue(UInt(9.W), txDepth))
    val rxQueue = Module(new Queue(UInt(11.W), rxDepth))
    txQueue.io.enq.valid := false.B
    txQueue.io.enq.bits := 0.U
    rxQueue.io.deq.ready := false.B

    // The transmitter uses a phase accumulator to retain fractional baud timing.
    val txFrame = Reg(UInt(13.W))
    val txBusy = RegInit(false.B)
    val txIndex = RegInit(0.U(4.W))
    val txPhase = RegInit(0.U(32.W))
    val txLimit = 1.U + depth + parity.orR + stops
    val txSum = txPhase +& baud
    val txShift = txSum >= clockHz.U
    val endFrame = txShift && txIndex + 1.U === txLimit
    val txIdle = !txBusy && !txQueue.io.deq.valid
    txQueue.io.deq.ready := control(0) && (!txBusy || endFrame)
    io.tx := !control(0) || !txBusy || txFrame(txIndex)

    when(!control(0)) {
      txBusy := false.B
      txPhase := 0.U
    }.otherwise {
      when(txBusy) {
        txPhase := Mux(txShift, txSum - clockHz.U, txSum)
        when(txShift) { txIndex := txIndex + 1.U }
        when(endFrame) { txBusy := false.B }
      }
      when(txQueue.io.deq.fire) {
        val data = txQueue.io.deq.bits & dataMask
        val serialParity = data.xorR ^ (parity === 2.U)
        val tail = Mux(parity.orR, Cat(3.U(2.W), serialParity), 3.U(3.W))
        txFrame := ((tail << (depth + 1.U)) | (data << 1))(12, 0)
        when(!txBusy) { txPhase := 0.U }
        txBusy := true.B
        txIndex := 0.U
      }
    }

    // Sample the middle of the start bit, then sample subsequent bits one baud apart.
    val rxIdle :: rxStart :: rxData :: rxParity :: rxStop :: rxWaitHigh :: Nil = Enum(6)
    val rxState = RegInit(rxIdle)
    val rxPhase = RegInit(0.U(33.W))
    val rxWord = RegInit(0.U(9.W))
    val rxIndex = RegInit(0.U(4.W))
    val rxStops = RegInit(0.U(2.W))
    val parityError = RegInit(false.B)
    val framingError = RegInit(false.B)
    val line = Mux(control(2), io.tx, io.rx)
    val rxBusy = rxState =/= rxIdle && rxState =/= rxWaitHigh
    val rxSum = rxPhase +& (baud << 1)
    val threshold = Mux(rxState === rxStart, clockHz.U, (BigInt(clockHz) * 2).U)
    val finished = control(1) && rxState === rxStop && rxSum >= threshold && rxStops + 1.U === stops
    val badFrame = framingError || !line
    rxQueue.io.enq.valid := finished
    rxQueue.io.enq.bits := Cat(badFrame, parityError, rxWord)

    when(!control(1)) {
      rxState := rxIdle
    }.elsewhen(rxState === rxWaitHigh) {
      when(line) { rxState := rxIdle }
    }.elsewhen(rxState === rxIdle) {
      when(!line) {
        rxState := rxStart
        rxPhase := 0.U
        rxWord := 0.U
        rxIndex := 0.U
        rxStops := 0.U
        parityError := false.B
        framingError := false.B
      }
    }.otherwise {
      rxPhase := Mux(rxSum >= threshold, rxSum - threshold, rxSum)
      when(rxSum >= threshold) {
        switch(rxState) {
          is(rxStart) { rxState := Mux(line, rxIdle, rxData) }
          is(rxData) {
            rxWord := rxWord | (line.asUInt << rxIndex)(8, 0)
            rxIndex := rxIndex + 1.U
            when(rxIndex + 1.U === depth) { rxState := Mux(parity.orR, rxParity, rxStop) }
          }
          is(rxParity) {
            parityError := line =/= (rxWord.xorR ^ (parity === 2.U))
            rxState := rxStop
          }
          is(rxStop) {
            framingError := badFrame
            rxStops := rxStops + 1.U
            when(finished) { rxState := Mux(line, rxIdle, rxWaitHigh) }
          }
        }
      }
    }

    val rxReady = rxQueue.io.deq.valid
    val txEmpty = !txQueue.io.deq.valid
    val conditions = Cat(errors.orR, txIdle, txEmpty, rxReady)
    val status = Cat(txIdle, errors.orR, !rxQueue.io.enq.ready, rxBusy,
      txBusy, txEmpty, txQueue.io.enq.ready, rxReady)
    val levels = Cat(rxQueue.io.count.pad(16), txQueue.io.count.pad(16))
    errors := (errors & ~clearErrors) | Cat(txOverflow, finished && !rxQueue.io.enq.ready,
      finished && badFrame, finished && parityError)
    io.irq := (irqEnable & conditions).orR

    for (port <- (0 until 1).reverse) {
      val access = adapters(port).io.register
      val address = access.address
      val offset = (address - baseAddress.U(32.W)) & "hfffffffc".U
      val mask = ByteLanes.mask(access.lanes)
      val maskedData = access.data & mask
      val write = access.commit && access.write && mask.orR
      def merge(value: UInt): UInt = (value.pad(32) & ~mask) | maskedData
      def outside(window: BigInt): Bool = {
        require(baseAddress + window <= BigInt("4294967296"))
        address < baseAddress.U || offset >= window.U
      }

      val current = MuxLookup(offset, 0.U(32.W))(Seq(
        0.U -> Mux(rxReady, Cat(true.B, 0.U(20.W), rxQueue.io.deq.bits), 0.U),
        4.U -> status, 8.U -> control, 12.U -> baud, 16.U -> format,
        20.U -> irqEnable, 24.U -> conditions, 28.U -> levels, 32.U -> errors
      ))
      val next = merge(current)
      val configurable = txIdle && rxState === rxIdle && !rxReady
      val invalid = MuxLookup(offset, true.B)(Seq(
        0.U -> false.B, 8.U -> (next > 7.U),
        12.U -> (!configurable || next === 0.U || next > (clockHz / 8).U),
        16.U -> (!configurable || next > 127.U || next(5, 4) === 3.U ||
          next(3, 0) < 5.U || next(3, 0) > 9.U),
        20.U -> false.B, 32.U -> false.B
      ))
      access.response := Mux(outside(36), 3.U,
        Mux(access.write && mask.orR && invalid, 2.U, 0.U))
      access.readData := current & mask
      rxQueue.io.deq.ready := access.commit && !access.write && offset === 0.U && mask.orR

      when(write) {
        switch(offset) {
          is(0.U) {
            val dataLanes = access.lanes(0) || (depth === 9.U && access.lanes(1))
            txQueue.io.enq.valid := dataLanes
            txQueue.io.enq.bits := maskedData(8, 0) & dataMask
            txOverflow := dataLanes && !txQueue.io.enq.ready
          }
          is(8.U) { control := next(2, 0) }
          is(12.U) { baud := next }
          is(16.U) { format := next(6, 0) }
          is(20.U) { irqEnable := next(3, 0) }
          is(32.U) { clearErrors := maskedData(3, 0) }
        }
      }
    }
  }
}
