###################################################################################
##                                            __ _      _     _                  ##
##                                           / _(_)    | |   | |                 ##
##                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |                 ##
##               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |                 ##
##              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |                 ##
##               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|                 ##
##                  | |                                                          ##
##                  |_|                                                          ##
##                                                                               ##
##                                                                               ##
##              MPSoC-UART CPU                                                   ##
##              Synthesis Test Makefile                                          ##
##                                                                               ##
###################################################################################

###################################################################################
##                                                                               ##
## Copyright (c) 2018-2019 by the author(s)                                      ##
##                                                                               ##
## Permission is hereby granted, free of charge, to any person obtaining a copy  ##
## of this software and associated documentation files (the "Software"), to deal ##
## in the Software without restriction, including without limitation the rights  ##
## to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     ##
## copies of the Software, and to permit persons to whom the Software is         ##
## furnished to do so, subject to the following conditions:                      ##
##                                                                               ##
## The above copyright notice and this permission notice shall be included in    ##
## all copies or substantial portions of the Software.                           ##
##                                                                               ##
## THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    ##
## IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      ##
## FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   ##
## AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        ##
## LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, ##
## OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN     ##
## THE SOFTWARE.                                                                 ##
##                                                                               ##
## ============================================================================= ##
## Author(s):                                                                    ##
##   Francisco Javier Reina Campo <pacoreinacampo@queenfield.tech>               ##
##                                                                               ##
###################################################################################

GHDL ?= ghdl

SOURCES = ../../../../rtl/vhdl/code/pkg/core/vhdl_pkg.vhd \
          ../../../../rtl/vhdl/code/pkg/peripheral/tl/peripheral_tl_pkg.vhd \
          ../../../../rtl/vhdl/code/peripheral/tl/peripheral_uart_fifo.vhd \
          ../../../../rtl/vhdl/code/peripheral/tl/peripheral_uart_interrupt.vhd \
          ../../../../rtl/vhdl/code/peripheral/tl/peripheral_uart_rx.vhd \
          ../../../../rtl/vhdl/code/peripheral/tl/peripheral_uart_tx.vhd \
          ../../../../rtl/vhdl/code/peripheral/tl/peripheral_uart_tl.vhd

.PHONY: all synthesize clean

all: synthesize

synthesize:
	$(GHDL) --synth --std=08 -gTL_SRCW=4 $(SOURCES) -e peripheral_uart_tl > system.vhd
	# GHDL 1.0 emits a scalar for the one-bit TileLink sink vector.
	if grep -q 'signal wrap_d_sink_o: std_logic;' system.vhd; then \
	  sed 's/d_sink_o <= std_ulogic_vector(wrap_d_sink_o);/d_sink_o(0) <= wrap_d_sink_o;/' system.vhd > system.tmp && \
	  mv system.tmp system.vhd; \
	fi

clean:
	rm -f system.vhd system.tmp
