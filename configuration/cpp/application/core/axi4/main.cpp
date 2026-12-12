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

#include "../../../library/core/axi4/peripheral_design.hpp"

#include <cstdio>
#include <cstdlib>
#include <stdexcept>

using namespace mpsoc::uart::axi4;

#define CHECK(expression)                                                                          \
    do {                                                                                           \
        if (!(expression)) {                                                                       \
            std::fprintf(stderr, "%s:%d: %s\n", "UART / AXI4", __LINE__, #expression);             \
            return EXIT_FAILURE;                                                                   \
        }                                                                                          \
    } while (0)

int main()
{
    bool rejected = false;
    try {
        auto invalid_config = PeripheralDesign::defaults();
        invalid_config.base_addr |= 1;
        PeripheralDesign invalid(invalid_config);
    } catch (const std::invalid_argument &) {
        rejected = true;
    }
    CHECK(rejected);

    const Config config = PeripheralDesign::defaults();
    PeripheralDesign model(config);
    Input idle{};
    std::uint32_t value;

    CHECK(model.cycle() == 0);
    idle.reset = true;
    model.tick(idle);
    idle.reset = false;
    CHECK(model.cycle() == 1);

    idle.uart_rx = true;
    value = UART_TX_ENABLE | UART_RX_ENABLE | UART_LOOPBACK;
    CHECK(model.transfer(true, UART_CONTROL, 4, value) == PERIPHERAL_OK);
    value = 1;
    CHECK(model.transfer(true, UART_IRQ_ENABLE, 4, value) == PERIPHERAL_OK);
    value = 0xa5;
    CHECK(model.transfer(true, UART_DATA, 4, value) == PERIPHERAL_OK);
    for (unsigned clock = 0; clock < 5000; ++clock)
        model.tick(idle);
    CHECK(model.tick(idle).irq);
    CHECK(model.peek(config.base_addr + UART_DATA, value) == PERIPHERAL_OK);
    CHECK(value == UINT32_C(0x800000a5));
    CHECK(model.transfer(false, UART_DATA, 4, value) == PERIPHERAL_OK);
    CHECK(value == UINT32_C(0x800000a5));
    CHECK(!model.tick(idle).irq);

    /* Concurrent AW/W and AR handshakes can prepare both responses on one edge. */
    Input concurrent{};
    concurrent.uart_rx = true;
    concurrent.awvalid = concurrent.wvalid = concurrent.arvalid = true;
    concurrent.wlast = true;
    concurrent.awaddr = concurrent.araddr = config.base_addr + UART_IRQ_ENABLE;
    concurrent.awsize = concurrent.arsize = 2;
    concurrent.awid = 32;
    concurrent.arid = 33;
    concurrent.wstrb = 15;
    concurrent.wdata = 8;
    Output channels = model.tick(concurrent);
    CHECK(channels.awready && channels.wready && channels.arready);
    channels = model.tick(idle);
    CHECK(channels.bvalid && channels.rvalid && channels.rlast);
    CHECK(channels.bresp == PERIPHERAL_OK && channels.rresp == PERIPHERAL_OK);
    CHECK(channels.bid == 32 && channels.rid == 33 && channels.rdata == 8);

    std::puts("UART / AXI4 passed");
    return EXIT_SUCCESS;
}
