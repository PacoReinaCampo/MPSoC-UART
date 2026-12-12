package lifecycle.uart.tl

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
  val a_valid = Input(Bool())
  val a_opcode = Input(UInt(3.W))
  val a_param = Input(UInt(3.W))
  val a_size = Input(UInt(3.W))
  val a_source = Input(UInt(idWidth.W))
  val a_address = Input(UInt(32.W))
  val a_mask = Input(UInt(4.W))
  val a_data = Input(UInt(32.W))
  val a_corrupt = Input(Bool())
  val d_ready = Input(Bool())
  val a_ready = Output(Bool())
  val d_valid = Output(Bool())
  val d_opcode = Output(UInt(3.W))
  val d_param = Output(UInt(2.W))
  val d_size = Output(UInt(3.W))
  val d_source = Output(UInt(idWidth.W))
  val d_sink = Output(UInt(1.W))
  val d_denied = Output(Bool())
  val d_data = Output(UInt(32.W))
  val d_corrupt = Output(Bool())
}

// A single protocol endpoint. Chisel reset clears pending bus transactions.
class BusAdapter(idWidth: Int = 4) extends Module {
  require(idWidth >= 1 && idWidth <= 16)
  val io = IO(new Bundle {
    val bus = new BusPort(idWidth)
    val register = new RegisterAccess
  })
  // Validate an A beat and hold the D payload unchanged until D is accepted.
  val pending = RegInit(false.B)
  val savedOpcode = RegInit(0.U(3.W))
  val savedSize = RegInit(0.U(3.W))
  val savedSource = RegInit(0.U(idWidth.W))
  val savedData = RegInit(0.U(32.W))
  val denied = RegInit(false.B)
  val read = io.bus.a_opcode === 4.U
  val full = io.bus.a_opcode === 0.U
  val partial = io.bus.a_opcode === 1.U
  val lanes = ByteLanes.select(io.bus.a_address, io.bus.a_size)
  val valid = ByteLanes.aligned(io.bus.a_address, io.bus.a_size) && !io.bus.a_corrupt &&
    io.bus.a_param === 0.U && ((read || full) && io.bus.a_mask === lanes ||
      partial && (io.bus.a_mask & ~lanes) === 0.U)
  val accept = io.bus.a_valid && io.bus.a_ready

  io.register.active := accept && valid
  io.register.commit := io.register.active && io.register.response === 0.U
  io.register.write := !read
  io.register.address := io.bus.a_address
  io.register.data := io.bus.a_data
  io.register.lanes := io.bus.a_mask
  io.bus.a_ready := !pending && !reset.asBool
  io.bus.d_valid := pending && !reset.asBool
  io.bus.d_opcode := Mux(pending, savedOpcode, 0.U)
  io.bus.d_size := Mux(pending, savedSize, 0.U)
  io.bus.d_source := Mux(pending, savedSource, 0.U)
  io.bus.d_data := Mux(pending, savedData, 0.U)
  io.bus.d_denied := pending && denied
  io.bus.d_corrupt := pending && denied && savedOpcode === 1.U
  io.bus.d_param := 0.U
  io.bus.d_sink := 0.U

  when(io.bus.d_ready && io.bus.d_valid) { pending := false.B }
  when(accept) {
    val failed = !valid || io.register.response =/= 0.U
    pending := true.B
    savedOpcode := read.asUInt
    savedSize := io.bus.a_size
    savedSource := io.bus.a_source
    savedData := Mux(read && !failed, io.register.readData, 0.U)
    denied := failed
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
