package lifecycle.uart.bb

import chisel3._
import chiseltest._
import org.scalatest.flatspec.AnyFlatSpec

// Bus transactions advance the DUT only at the protocol's handshake edges.
final class BusTransactions(dut: PeripheralDesign, port: Int = 0) {
  private val bus = dut.io.bus(port)
  private val base = BigInt(384)

  def initialize(): Unit = {
    bus.per_en.poke(false.B)
    bus.per_addr.poke(0.U)
    bus.per_din.poke(0.U)
    bus.per_we.poke(0.U)
  }

  def read(offset: Int): BigInt = transfer(base + offset, 0, false, 15)

  def write(offset: Int, value: BigInt, lanes: Int = 15): Unit = {
    transfer(base + offset, value, true, lanes)
    ()
  }

  private def await(signal: Bool): Unit = {
    var elapsed = 0
    while (!signal.peek().litToBoolean && elapsed < 64) {
      dut.clock.step()
      elapsed += 1
    }
    signal.expect(true.B)
  }

  private def transfer(address: BigInt, value: BigInt, writing: Boolean, lanes: Int): BigInt = {
    var result = BigInt(0)
    for (half <- 0 until 2) {
      val strobe = (lanes >> (half * 2)) & 3
      if (!writing || strobe != 0) {
        bus.per_en.poke(true.B)
        bus.per_addr.poke(((address >> 1) + half).U)
        bus.per_we.poke((if (writing) strobe else 0).U)
        bus.per_din.poke(((value >> (half * 16)) & 65535).U)
        result |= bus.per_dout.peek().litValue << (half * 16)
        dut.clock.step()
      }
    }
    bus.per_en.poke(false.B)
    result
  }

}

object PeripheralChecks {
  def design(): PeripheralDesign = new PeripheralDesign(clockHz = 80, initialBaud = 10)

  def run(dut: PeripheralDesign): Unit = {
    val host = new BusTransactions(dut)
    (0 until 1).foreach(port => new BusTransactions(dut, port).initialize())
    dut.io.rx.poke(true.B)
    dut.io.busReset.poke(true.B)
    dut.clock.step(2)
    dut.io.busReset.poke(false.B)

    host.write(8, 7)
    host.write(20, 1)
    host.write(0, 0x55, 1)
    host.write(0, 0xa5, 1)
    dut.clock.step(200)
    dut.io.irq.expect(true.B)
    assert(host.read(28) >> 16 == 2)
    assert(host.read(0) == BigInt("80000055", 16))
    assert(host.read(0) == BigInt("800000a5", 16))
    dut.io.irq.expect(false.B)
  }
}

class PeripheralTest extends AnyFlatSpec with ChiselScalatestTester {
  "The UART BB peripheral" should "complete its reference transactions" in {
    test(PeripheralChecks.design())(PeripheralChecks.run)
  }
}
