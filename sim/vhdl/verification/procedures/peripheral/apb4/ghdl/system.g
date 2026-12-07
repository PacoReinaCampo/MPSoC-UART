set -e
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/pkg/core/vhdl_pkg.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/pkg/peripheral/apb4/peripheral_apb4_pkg.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/apb4/peripheral_uart_fifo.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/apb4/peripheral_uart_interrupt.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/apb4/peripheral_uart_rx.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/apb4/peripheral_uart_tx.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/apb4/peripheral_uart_apb4.vhd
ghdl -a --std=08 ../../../../../../../verification/procedures/application/peripheral/apb4/peripheral_design.vhd
ghdl -a --std=08 ../../../../../../../verification/procedures/library/peripheral/apb4/peripheral_model.vhd
ghdl -a --std=08 ../../../../../../../verification/procedures/library/peripheral/apb4/peripheral_testbench.vhd
