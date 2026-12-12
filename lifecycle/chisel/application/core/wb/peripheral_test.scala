package lifecycle.uart.wb

import chiseltest.RawTester

// Run the same end-to-end bus checks from a standalone entry point.
object PeripheralApplication extends App {
  RawTester.test(PeripheralChecks.design())(PeripheralChecks.run)
}
