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

# Package the AXI4 slave and its RTL sources.
set script_dir [file dirname [file normalize [info script]]]
set ip_dir [file normalize $script_dir/../ip]
set rtl_dir [file normalize $script_dir/../../../../../rtl]

set sources [list \
  $rtl_dir/vhdl/code/pkg/core/vhdl_pkg.vhd \
  $rtl_dir/vhdl/code/pkg/peripheral/axi4/peripheral_axi4_pkg.vhd \
  $rtl_dir/vhdl/code/peripheral/axi4/peripheral_uart_fifo.vhd \
  $rtl_dir/vhdl/code/peripheral/axi4/peripheral_uart_interrupt.vhd \
  $rtl_dir/vhdl/code/peripheral/axi4/peripheral_uart_rx.vhd \
  $rtl_dir/vhdl/code/peripheral/axi4/peripheral_uart_tx.vhd \
  $rtl_dir/vhdl/code/peripheral/axi4/peripheral_uart_axi4.vhd]

set top peripheral_uart_axi4_vhdl

create_project -in_memory -part xc7z020clg484-1
set_property target_language VHDL [current_project]

foreach source_file $sources {
  file copy -force $source_file $ip_dir/src
  add_files -norecurse $ip_dir/src/[file tail $source_file]
}
add_files -norecurse $ip_dir/src/peripheral_uart_axi4_vhdl.vhd
set_property file_type {VHDL 2008} [get_files *.vhd]
set_property file_type VHDL [get_files peripheral_uart_axi4_vhdl.vhd]
set_property top $top [current_fileset]
update_compile_order -fileset sources_1

ipx::package_project -root_dir $ip_dir -vendor queenfield.tech -library peripheral -taxonomy /UserIP -force_update_compile_order -force
set core [ipx::current_core]
set_property name $top $core
set_property display_name {MPSoC UART AXI4 (VHDL)} $core
set_property description {AXI4 UART with 32-bit word-aligned registers and interrupt output} $core

# Only full-width accesses are supported by the UART register interface.
set bus [ipx::get_bus_interfaces s_axi -of_objects $core]
set_property value AXI4 [ipx::add_bus_parameter PROTOCOL $bus]
set_property value 0 [ipx::add_bus_parameter SUPPORTS_NARROW_BURST $bus]

# Expose the active-high UART interrupt to IP Integrator.
set irq [ipx::add_bus_interface event_o $core]
set_property bus_type_vlnv xilinx.com:signal:interrupt:1.0 $irq
set_property abstraction_type_vlnv xilinx.com:signal:interrupt_rtl:1.0 $irq
set_property interface_mode master $irq
set_property physical_name event_o [ipx::add_port_map INTERRUPT $irq]
set_property value LEVEL_HIGH [ipx::add_bus_parameter SENSITIVITY $irq]

ipx::create_xgui_files $core
ipx::update_checksums $core
ipx::check_integrity $core
ipx::save_core $core
close_project
