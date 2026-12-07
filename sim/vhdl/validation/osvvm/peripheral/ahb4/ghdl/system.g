set -e
ghdl -a --std=08 --work=osvvm ../../../../../../../validation/osvvm/src/OsvvmScriptSettingsPkg.vhd
ghdl -a --std=08 --work=osvvm ../../../../../../../validation/osvvm/src/OsvvmScriptSettingsPkg_default.vhd
ghdl -a --std=08 --work=osvvm ../../../../../../../validation/osvvm/src/TextUtilPkg.vhd
ghdl -a --std=08 --work=osvvm ../../../../../../../validation/osvvm/src/ResolutionPkg.vhd
ghdl -a --std=08 --work=osvvm ../../../../../../../validation/osvvm/src/NamePkg.vhd
ghdl -a --std=08 --work=osvvm ../../../../../../../validation/osvvm/src/OsvvmGlobalPkg.vhd
ghdl -a --std=08 --work=osvvm ../../../../../../../validation/osvvm/src/VendorCovApiPkg.vhd
ghdl -a --std=08 --work=osvvm ../../../../../../../validation/osvvm/src/TranscriptPkg.vhd
ghdl -a --std=08 --work=osvvm ../../../../../../../validation/osvvm/src/AlertLogPkg.vhd
ghdl -a --std=08 --work=osvvm ../../../../../../../validation/osvvm/src/NameStorePkg.vhd
ghdl -a --std=08 --work=osvvm ../../../../../../../validation/osvvm/src/MessageListPkg.vhd
ghdl -a --std=08 --work=osvvm ../../../../../../../validation/osvvm/src/SortListPkg_int.vhd
ghdl -a --std=08 --work=osvvm ../../../../../../../validation/osvvm/src/RandomBasePkg.vhd
ghdl -a --std=08 --work=osvvm ../../../../../../../validation/osvvm/src/RandomPkg.vhd
ghdl -a --std=08 --work=osvvm ../../../../../../../validation/osvvm/src/RandomProcedurePkg.vhd
ghdl -a --std=08 --work=osvvm ../../../../../../../validation/osvvm/src/CoveragePkg.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/pkg/core/vhdl_pkg.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/pkg/peripheral/ahb4/peripheral_ahb4_pkg.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/ahb4/peripheral_uart_fifo.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/ahb4/peripheral_uart_interrupt.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/ahb4/peripheral_uart_rx.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/ahb4/peripheral_uart_tx.vhd
ghdl -a --std=08 ../../../../../../../rtl/vhdl/code/peripheral/ahb4/peripheral_uart_ahb4.vhd
ghdl -a --std=08 ../../../../../../../validation/osvvm/application/peripheral/ahb4/peripheral_design.vhd
ghdl -a --std=08 ../../../../../../../validation/osvvm/library/peripheral/ahb4/peripheral_model.vhd
ghdl -a --std=08 ../../../../../../../validation/osvvm/library/peripheral/ahb4/peripheral_testbench.vhd
