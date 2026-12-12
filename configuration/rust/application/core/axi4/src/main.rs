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

use core_library_axi4::code::peripheral_design::*;

fn main() {
    let mut invalid = Config::default();
    invalid.base_addr |= 1;
    assert!(Model::new(invalid).is_err());

    let config = Config::default();
    let mut model = Model::new(config).expect("valid configuration");

    let mut idle = Input::default();
    let mut value: u32;
    assert_eq!(model.cycle(), 0);
    idle.reset = true;
    model.tick(idle);
    idle.reset = false;
    assert_eq!(model.cycle(), 1);
    idle.uart_rx = true;
    value = UART_TX_ENABLE | UART_RX_ENABLE | UART_LOOPBACK;
    assert_eq!(model.write(UART_CONTROL, 4, value), STATUS_OK);
    value = 1;
    assert_eq!(model.write(UARTIRQ_ENABLE, 4, value), STATUS_OK);
    value = 0xa5;
    assert_eq!(model.write(UART_DATA, 4, value), STATUS_OK);
    for _ in 0..5000 {
        model.tick(idle);
    }
    assert!(model.tick(idle).irq);
    assert_eq!(peek_into(&mut model, config.base_addr + UART_DATA, &mut value), STATUS_OK);
    assert_eq!(value, 0x800000a5);
    assert_eq!(read_into(&mut model, UART_DATA, 4, &mut value), STATUS_OK);
    assert_eq!(value, 0x800000a5);
    assert!(!model.tick(idle).irq);
    // Concurrent AW/W and AR handshakes can prepare both responses on one edge.
    let mut concurrent = Input::default();
    concurrent.uart_rx = true;
    concurrent.aw_valid = true;
    concurrent.w_valid = true;
    concurrent.ar_valid = true;
    concurrent.w_last = true;
    concurrent.aw_addr = config.base_addr + UARTIRQ_ENABLE;
    concurrent.ar_addr = config.base_addr + UARTIRQ_ENABLE;
    concurrent.aw_size = 2;
    concurrent.ar_size = 2;
    concurrent.awid = 32;
    concurrent.arid = 33;
    concurrent.w_strb = 15;
    concurrent.w_data = 8;
    let mut channels = model.tick(concurrent);
    assert!(channels.aw_ready && channels.w_ready && channels.ar_ready);
    channels = model.tick(idle);
    assert!(channels.b_valid && channels.r_valid && channels.r_last);
    assert!(channels.b_resp == STATUS_OK && channels.r_resp == STATUS_OK);
    assert!(channels.bid == 32 && channels.rid == 33 && channels.r_data == 8);
    println!("UART / AXI4 passed");
}

fn read_into(model: &mut Model, offset: u32, bytes: u32, value: &mut u32) -> Status {
    let (data, status) = model.read(offset, bytes);
    if status == STATUS_OK {
        *value = data;
    }
    status
}

fn peek_into(model: &mut Model, address: u32, value: &mut u32) -> Status {
    let (data, status) = model.peek(address);
    *value = data;
    status
}
