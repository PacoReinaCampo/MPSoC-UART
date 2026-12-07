set -e
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/pkg/core/vhdl_pkg.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/pkg/peripheral/tl/peripheral_tl_pkg.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/tl/peripheral_uart_fifo.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/tl/peripheral_uart_interrupt.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/tl/peripheral_uart_rx.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/tl/peripheral_uart_tx.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/tl/peripheral_uart_tl.vhd
ghdl -a --std=08 ../../../../../../../verification/procedures/application/peripheral/tl/peripheral_design.vhd
ghdl -a --std=08 ../../../../../../../verification/procedures/library/peripheral/tl/peripheral_model.vhd
ghdl -a --std=08 ../../../../../../../verification/procedures/library/peripheral/tl/peripheral_testbench.vhd
