package lifecycle.uart.tl

import chisel3._
import chiseltest._
import org.scalatest.flatspec.AnyFlatSpec

// Bus transactions advance the DUT only at the protocol's handshake edges.
final class BusTransactions(dut: PeripheralDesign, port: Int = 0) {
  private val bus = dut.io.bus(port)
  private val base = BigInt(0)

  def initialize(): Unit = {
    bus.a_valid.poke(false.B)
    bus.a_opcode.poke(0.U)
    bus.a_param.poke(0.U)
    bus.a_size.poke(0.U)
    bus.a_source.poke(0.U)
    bus.a_address.poke(0.U)
    bus.a_mask.poke(0.U)
    bus.a_data.poke(0.U)
    bus.a_corrupt.poke(false.B)
    bus.d_ready.poke(false.B)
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
    bus.a_valid.poke(true.B)
    bus.a_opcode.poke((if (!writing) 4 else if (lanes == 15) 0 else 1).U)
    bus.a_address.poke(address.U)
    bus.a_size.poke(2.U)
    bus.a_mask.poke(lanes.U)
    bus.a_data.poke(value.U)
    bus.a_source.poke(1.U)
    await(bus.a_ready)
    dut.clock.step()
    bus.a_valid.poke(false.B)
    await(bus.d_valid)
    bus.d_denied.expect(false.B)
    bus.d_source.expect(1.U)
    bus.d_opcode.expect((if (writing) 0 else 1).U)
    val result = bus.d_data.peek().litValue
    bus.d_ready.poke(true.B)
    dut.clock.step()
    bus.d_ready.poke(false.B)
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
  "The UART TL peripheral" should "complete its reference transactions" in {
    test(PeripheralChecks.design())(PeripheralChecks.run)
  }
}
