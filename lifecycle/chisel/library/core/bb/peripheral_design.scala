package lifecycle.uart.bb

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

class BusPort() extends Bundle {
  val per_en = Input(Bool())
  val per_addr = Input(UInt(14.W))
  val per_din = Input(UInt(16.W))
  val per_we = Input(UInt(2.W))
  val per_dout = Output(UInt(16.W))
}

// A single protocol endpoint. Chisel reset clears pending bus transactions.
class BusAdapter(baseAddress: BigInt) extends Module {
  val io = IO(new Bundle {
    val bus = new BusPort()
    val register = new RegisterAccess
  })
  // BackBone addresses 16-bit words. Preserve the upper half of a split read.
  val address = Cat(io.bus.per_addr, 0.U(1.W))
  val upper = io.bus.per_addr(0)
  val writing = io.bus.per_we.orR
  val saved = RegInit(false.B)
  val savedAddress = Reg(UInt(13.W))
  val savedHigh = Reg(UInt(16.W))
  val hit = saved && upper && io.bus.per_addr(13, 1) === savedAddress

  io.register.active := io.bus.per_en && !reset.asBool && (writing || !hit)
  io.register.commit := io.register.active && io.register.response === 0.U
  io.register.address := address
  io.register.write := writing
  io.register.data := Mux(upper, Cat(io.bus.per_din, 0.U(16.W)), io.bus.per_din)
  io.register.lanes := Mux(writing, Mux(upper, Cat(io.bus.per_we, 0.U(2.W)), io.bus.per_we), 15.U)
  io.bus.per_dout := 0.U
  when(io.bus.per_en && !writing && !reset.asBool) {
    when(hit) {
      io.bus.per_dout := savedHigh
    }.elsewhen(io.register.response === 0.U) {
      io.bus.per_dout := Mux(upper, io.register.readData(31, 16), io.register.readData(15, 0))
    }
  }
  when(io.bus.per_en && !reset.asBool) {
    saved := !writing && !upper && io.register.response === 0.U
    when(!writing && !upper) {
      savedAddress := io.bus.per_addr(13, 1)
      savedHigh := io.register.readData(31, 16)
    }
  }

  // A DATA read consumes an entry on the low half only. Keep its high half for later reads.
  val latchedData = RegInit(VecInit(Seq.fill(1)(0.U(16.W))))
  when(io.bus.per_en && !writing && !reset.asBool) {
    when((address - baseAddress.U) === 2.U) {
      io.register.active := false.B
      io.bus.per_dout := latchedData(0)
    }.elsewhen((address - baseAddress.U) === 0.U && io.register.response === 0.U) {
      latchedData(0) := io.register.readData(31, 16)
    }
  }
}

// Bus reset clears protocol and peripheral state. RAM contents survive bus reset.
class PeripheralDesign(baseAddress: BigInt = 384, clockHz: Int = 50000000, initialBaud: Int = 115200, txDepth: Int = 16, rxDepth: Int = 16) extends Module {
  require(baseAddress >= 0 && baseAddress % 4 == 0 && baseAddress < BigInt("32768"))
  val io = IO(new Bundle {
    val busReset = Input(Bool())
    val bus = Vec(1, new BusPort())
    val rx = Input(Bool())
    val tx = Output(Bool())
    val irq = Output(Bool())
  })

  val activeReset = reset.asBool || io.busReset
  val adapters = Seq.fill(1)(withReset(activeReset) { Module(new BusAdapter(baseAddress)) })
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
        require(baseAddress + window <= BigInt("32768"))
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
