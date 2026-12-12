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

package main

import (
	"fmt"
	bus "go/library/core/axi4"
	"os"
	"runtime"
)

func check(ok bool) {
	if !ok {
		_, _, line, _ := runtime.Caller(1)
		fmt.Fprintf(os.Stderr, "UART / AXI4 failed at line %d\n", line)
		os.Exit(1)
	}
}

func main() {
	invalid := bus.DefaultConfig()
	invalid.BaseAddr |= 1
	_, invalidErr := bus.New(invalid)
	check(invalidErr != nil)
	config := bus.DefaultConfig()
	model, err := bus.New(config)
	check(err == nil)
	idle := bus.Input{}
	var value uint32
	check(model.Cycle() == 0)
	idle.Reset = true
	model.Tick(idle)
	idle.Reset = false
	check(model.Cycle() == 1)
	idle.UARTRx = true
	value = bus.UARTTxEnable | bus.UARTRxEnable | bus.UARTLoopback
	check(uint32(model.Write(bus.UARTControl, 4, value)) == bus.StatusOK)
	value = 1
	check(uint32(model.Write(bus.UARTIRQEnable, 4, value)) == bus.StatusOK)
	value = 0xa5
	check(uint32(model.Write(bus.UARTData, 4, value)) == bus.StatusOK)
	for clock := uint32(0); clock < 5000; clock++ {
		model.Tick(idle)
	}
	check(model.Tick(idle).IRQ)
	check(uint32(peekInto(model, config.BaseAddr+bus.UARTData, &value)) == bus.StatusOK)
	check(value == 0x800000a5)
	check(uint32(readInto(model, bus.UARTData, 4, &value)) == bus.StatusOK)
	check(value == 0x800000a5)
	check(!model.Tick(idle).IRQ)
	// Concurrent AW/W and AR handshakes can prepare both responses on one edge.
	concurrent := bus.Input{}
	concurrent.UARTRx = true
	concurrent.AWValid, concurrent.WValid, concurrent.ARValid = true, true, true
	concurrent.WLast = true
	concurrent.AWAddr, concurrent.ARAddr = config.BaseAddr+bus.UARTIRQEnable, config.BaseAddr+bus.UARTIRQEnable
	concurrent.AWSize, concurrent.ARSize = 2, 2
	concurrent.AWID = 32
	concurrent.ARID = 33
	concurrent.WStrb = 15
	concurrent.WData = 8
	channels := model.Tick(concurrent)
	check(channels.AWReady && channels.WReady && channels.ARReady)
	channels = model.Tick(idle)
	check(channels.BValid && channels.RValid && channels.RLast)
	check(channels.BResp == bus.StatusOK && channels.RResp == bus.StatusOK)
	check(channels.BID == 32 && channels.RID == 33 && channels.RData == 8)
	fmt.Println("UART / AXI4 passed")
}

func readInto(model *bus.Model, offset, bytes uint32, value *uint32) bus.Status {
	data, status := model.Read(offset, bytes)
	if status == bus.StatusOK {
		*value = data
	}
	return status
}

func peekInto(model *bus.Model, address uint32, value *uint32) bus.Status {
	data, status := model.Peek(address)
	*value = data
	return status
}
