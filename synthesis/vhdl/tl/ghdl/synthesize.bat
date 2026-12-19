:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
::                                            __ _      _     _                  ::
::                                           / _(_)    | |   | |                 ::
::                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |                 ::
::               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |                 ::
::              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |                 ::
::               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|                 ::
::                  | |                                                          ::
::                  |_|                                                          ::
::                                                                               ::
::                                                                               ::
::              Peripheral for MPSoC                                             ::
::              Multi-Processor System on Chip                                   ::
::                                                                               ::
:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
::                                                                               ::
:: Copyright (c) 2015-2016 by the author(s)                                      ::
::                                                                               ::
:: Permission is hereby granted, free of charge, to any person obtaining a copy  ::
:: of this software and associated documentation files (the "Software"), to deal ::
:: in the Software without restriction, including without limitation the rights  ::
:: to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     ::
:: copies of the Software, and to permit persons to whom the Software is         ::
:: furnished to do so, subject to the following conditions:                      ::
::                                                                               ::
:: The above copyright notice and this permission notice shall be included in    ::
:: all copies or substantial portions of the Software.                           ::
::                                                                               ::
:: THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    ::
:: IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      ::
:: FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   ::
:: AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        ::
:: LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, ::
:: OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN     ::
:: THE SOFTWARE.                                                                 ::
::                                                                               ::
:: ============================================================================= ::
:: Author(s):                                                                    ::
::   Paco Reina Campo <pacoreinacampo@queenfield.tech>                           ::
::                                                                               ::
:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

@echo off
cd /d "%~dp0" || exit /b 1
call ..\..\..\..\settings64_ghdl.bat

ghdl --synth --std=08 -gTL_SRCW=4 ^
  ../../../../rtl/vhdl/code/pkg/core/vhdl_pkg.vhd ^
  ../../../../rtl/vhdl/code/pkg/peripheral/tl/peripheral_tl_pkg.vhd ^
  ../../../../rtl/vhdl/code/peripheral/tl/peripheral_uart_fifo.vhd ^
  ../../../../rtl/vhdl/code/peripheral/tl/peripheral_uart_interrupt.vhd ^
  ../../../../rtl/vhdl/code/peripheral/tl/peripheral_uart_rx.vhd ^
  ../../../../rtl/vhdl/code/peripheral/tl/peripheral_uart_tx.vhd ^
  ../../../../rtl/vhdl/code/peripheral/tl/peripheral_uart_tl.vhd ^
  -e peripheral_uart_tl > system.vhd
if errorlevel 1 exit /b 1

REM GHDL 1.0 emits a scalar for the one-bit TileLink sink vector.
powershell -NoProfile -Command "$text = [IO.File]::ReadAllText('system.vhd'); if ($text.Contains('signal wrap_d_sink_o: std_logic;')) { [IO.File]::WriteAllText('system.vhd', $text.Replace('d_sink_o <= std_ulogic_vector(wrap_d_sink_o);', 'd_sink_o(0) <= wrap_d_sink_o;')) }"
exit /b %errorlevel%
