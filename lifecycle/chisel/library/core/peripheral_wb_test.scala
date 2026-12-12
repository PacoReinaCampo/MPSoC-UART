package lifecycle.uart.wb

import chisel3._
import chiseltest._
import org.scalatest.flatspec.AnyFlatSpec

// Bus transactions advance the DUT only at the protocol's handshake edges.
final class BusTransactions(dut: PeripheralDesign, port: Int = 0) {
  private val bus = dut.io.bus(port)
  private val base = BigInt(0)

  def initialize(): Unit = {
    bus.cyc_i.poke(false.B)
    bus.stb_i.poke(false.B)
    bus.we_i.poke(false.B)
    bus.adr_i.poke(0.U)
    bus.dat_i.poke(0.U)
    bus.sel_i.poke(0.U)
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
    bus.cyc_i.poke(true.B)
    bus.stb_i.poke(true.B)
    bus.we_i.poke(writing.B)
    bus.adr_i.poke(address.U)
    bus.dat_i.poke(value.U)
    bus.sel_i.poke(lanes.U)
    await(bus.ack_o)
    bus.err_o.expect(false.B)
    val result = bus.dat_o.peek().litValue
    dut.clock.step()
    bus.cyc_i.poke(false.B)
    bus.stb_i.poke(false.B)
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
  "The UART WB peripheral" should "complete its reference transactions" in {
    test(PeripheralChecks.design())(PeripheralChecks.run)
  }
}
