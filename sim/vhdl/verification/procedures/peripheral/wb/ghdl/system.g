set -e
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/pkg/core/vhdl_pkg.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/pkg/core/peripheral_uart_pkg.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/pkg/peripheral/wb/peripheral_wb_pkg.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/wb/peripheral_raminfr_wb.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/wb/peripheral_uart_sync_flops_wb.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/wb/peripheral_uart_rfifo_wb.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/wb/peripheral_uart_tfifo_wb.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/wb/peripheral_uart_receiver_wb.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/wb/peripheral_uart_transmitter_wb.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/wb/peripheral_uart_regs_wb.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/wb/peripheral_uart_bridge_wb.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/wb/peripheral_uart_wb.vhd
ghdl -a --std=08 ../../../../../../../verification/procedures/application/peripheral/wb/peripheral_design.vhd
ghdl -a --std=08 ../../../../../../../verification/procedures/library/peripheral/wb/peripheral_model.vhd
ghdl -a --std=08 ../../../../../../../verification/procedures/library/peripheral/wb/peripheral_testbench.vhd
