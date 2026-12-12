package lifecycle.uart.apb4

import chisel3._
import chiseltest._
import org.scalatest.flatspec.AnyFlatSpec

// Bus transactions advance the DUT only at the protocol's handshake edges.
final class BusTransactions(dut: PeripheralDesign, port: Int = 0) {
  private val bus = dut.io.bus(port)
  private val base = BigInt(0)

  def initialize(): Unit = {
    bus.psel.poke(false.B)
    bus.penable.poke(false.B)
    bus.paddr.poke(0.U)
    bus.pwrite.poke(false.B)
    bus.pwdata.poke(0.U)
    bus.pstrb.poke(0.U)
    bus.pprot.poke(0.U)
  }

  def read(offset: Int): BigInt = transfer(base + offset, 0, false, 0)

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
    bus.psel.poke(true.B)
    bus.penable.poke(false.B)
    bus.paddr.poke(address.U)
    bus.pwrite.poke(writing.B)
    bus.pwdata.poke(value.U)
    bus.pstrb.poke(lanes.U)
    dut.clock.step()
    bus.penable.poke(true.B)
    await(bus.pready)
    bus.pslverr.expect(false.B)
    val result = bus.prdata.peek().litValue
    dut.clock.step()
    bus.psel.poke(false.B)
    bus.penable.poke(false.B)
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
  "The UART APB4 peripheral" should "complete its reference transactions" in {
    test(PeripheralChecks.design())(PeripheralChecks.run)
  }
}
