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

#include "../../../library/core/axi4/peripheral_design.h"

#include <stdio.h>
#include <stdlib.h>

#define CHECK(expression)                                                                          \
    do {                                                                                           \
        if (!(expression)) {                                                                       \
            fprintf(stderr, "%s:%d: %s\n", "UART / AXI4", __LINE__, #expression);                  \
            peripheral_destroy(model);                                                             \
            return EXIT_FAILURE;                                                                   \
        }                                                                                          \
    } while (0)

int main(void)
{
    peripheral_config config = peripheral_defaults();
    peripheral_design *model = peripheral_create(&config);
    peripheral_input idle = {0};
    uint32_t value;
    CHECK(model != NULL);
    CHECK(peripheral_cycle(model) == 0);
    idle.reset = true;
    peripheral_tick(model, idle);
    idle.reset = false;
    CHECK(peripheral_cycle(model) == 1);

    idle.uart_rx = true;
    value = UART_TX_ENABLE | UART_RX_ENABLE | UART_LOOPBACK;
    CHECK(peripheral_transfer(model, true, UART_CONTROL, 4, &value) == PERIPHERAL_OK);
    value = 1;
    CHECK(peripheral_transfer(model, true, UART_IRQ_ENABLE, 4, &value) == PERIPHERAL_OK);
    value = 0xa5;
    CHECK(peripheral_transfer(model, true, UART_DATA, 4, &value) == PERIPHERAL_OK);
    for (unsigned clock = 0; clock < 5000; ++clock)
        peripheral_tick(model, idle);
    CHECK(peripheral_tick(model, idle).irq);
    CHECK(peripheral_peek(model, config.base_addr + UART_DATA, &value) == PERIPHERAL_OK);
    CHECK(value == UINT32_C(0x800000a5));
    CHECK(peripheral_transfer(model, false, UART_DATA, 4, &value) == PERIPHERAL_OK);
    CHECK(value == UINT32_C(0x800000a5));
    CHECK(!peripheral_tick(model, idle).irq);

    /* Concurrent AW/W and AR handshakes can prepare both responses on one edge. */
    peripheral_input concurrent = {0};
    concurrent.uart_rx = true;
    concurrent.awvalid = concurrent.wvalid = concurrent.arvalid = true;
    concurrent.wlast = true;
    concurrent.awaddr = concurrent.araddr = config.base_addr + UART_IRQ_ENABLE;
    concurrent.awsize = concurrent.arsize = 2;
    concurrent.awid = 32;
    concurrent.arid = 33;
    concurrent.wstrb = 15;
    concurrent.wdata = 8;
    peripheral_output channels = peripheral_tick(model, concurrent);
    CHECK(channels.awready && channels.wready && channels.arready);
    channels = peripheral_tick(model, idle);
    CHECK(channels.bvalid && channels.rvalid && channels.rlast);
    CHECK(channels.bresp == PERIPHERAL_OK && channels.rresp == PERIPHERAL_OK);
    CHECK(channels.bid == 32 && channels.rid == 33 && channels.rdata == 8);

    peripheral_destroy(model);
    puts("UART / AXI4 passed");
    return EXIT_SUCCESS;
}
