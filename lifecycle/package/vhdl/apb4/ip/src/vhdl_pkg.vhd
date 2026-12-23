--------------------------------------------------------------------------------
--                                            __ _      _     _               --
--                                           / _(_)    | |   | |              --
--                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              --
--               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              --
--              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              --
--               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              --
--                  | |                                                       --
--                  |_|                                                       --
--                                                                            --
--                                                                            --
--              Package                                                       --
--              Hardware Description Language                                 --
--              Bus Interface                                                 --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2017-2018 by the author(s)
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in
-- all copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
-- THE SOFTWARE.
--
--------------------------------------------------------------------------------
-- Author(s):
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use ieee.math_real.all;

-- Shared array types and logic reduction functions.
package vhdl_pkg is

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Nested logic vectors with unconstrained bounds.

  type std_logic_matrix_t is array (natural range <>) of std_logic_vector;

  -- Represent 3-dimensional arrays by nesting arrays with independent bounds.

  type std_logic_3_array_t is array (natural range <>) of std_logic_matrix_t;

  -- Represent 4-dimensional arrays by nesting arrays with independent bounds.

  type std_logic_4_array_t is array (natural range <>) of std_logic_3_array_t;

  -- Represent 5-dimensional arrays by nesting arrays with independent bounds.

  type std_logic_5_array_t is array (natural range <>) of std_logic_4_array_t;

  -- Represent 6-dimensional arrays by nesting arrays with independent bounds.

  type std_logic_6_array_t is array (natural range <>) of std_logic_5_array_t;

  -- Represent 7-dimensional arrays by nesting arrays with independent bounds.

  type std_logic_7_array_t is array (natural range <>) of std_logic_6_array_t;

  -- Represent 8-dimensional arrays by nesting arrays with independent bounds.

  type std_logic_8_array_t is array (natural range <>) of std_logic_7_array_t;

  -- Represent 9-dimensional arrays by nesting arrays with independent bounds.

  type std_logic_9_array_t is array (natural range <>) of std_logic_8_array_t;

  -- Two-dimensional arrays of logic elements.

  type xy_std_logic_t is array (natural range <>, natural range <>) of std_logic;

  -- Two indices select individual logic vectors.

  type xy_std_logic_vector_t is array (natural range <>, natural range <>) of std_logic_vector;

  -- Two indices select individual logic matrices.

  type xy_std_logic_matrix_t is array (natural range <>, natural range <>) of std_logic_matrix_t;

  -- Two indices select individual logic 3-dimensional arrays.

  type xy_std_logic_3_array_t is array (natural range <>, natural range <>) of std_logic_3_array_t;

  -- Two indices select individual logic 4-dimensional arrays.

  type xy_std_logic_4_array_t is array (natural range <>, natural range <>) of std_logic_4_array_t;

  -- Two indices select individual logic 5-dimensional arrays.

  type xy_std_logic_5_array_t is array (natural range <>, natural range <>) of std_logic_5_array_t;

  -- Two indices select individual logic 6-dimensional arrays.

  type xy_std_logic_6_array_t is array (natural range <>, natural range <>) of std_logic_6_array_t;

  -- Two indices select individual logic 7-dimensional arrays.

  type xy_std_logic_7_array_t is array (natural range <>, natural range <>) of std_logic_7_array_t;

  -- Two indices select individual logic 8-dimensional arrays.

  type xy_std_logic_8_array_t is array (natural range <>, natural range <>) of std_logic_8_array_t;

  -- Two indices select individual logic 9-dimensional arrays.

  type xy_std_logic_9_array_t is array (natural range <>, natural range <>) of std_logic_9_array_t;

  -- Three-dimensional arrays of logic elements.

  type xyz_std_logic_t is array (natural range <>, natural range <>, natural range <>) of std_logic;

  -- Three indices select individual logic vectors.

  type xyz_std_logic_vector_t is array (natural range <>, natural range <>, natural range <>) of std_logic_vector;

  -- Three indices select individual logic matrices.

  type xyz_std_logic_matrix_t is array (natural range <>, natural range <>, natural range <>) of std_logic_matrix_t;

  -- Three indices select individual logic 3-dimensional arrays.

  type xyz_std_logic_3_array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_3_array_t;

  -- Three indices select individual logic 4-dimensional arrays.

  type xyz_std_logic_4_array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_4_array_t;

  -- Three indices select individual logic 5-dimensional arrays.

  type xyz_std_logic_5_array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_5_array_t;

  -- Three indices select individual logic 6-dimensional arrays.

  type xyz_std_logic_6_array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_6_array_t;

  -- Three indices select individual logic 7-dimensional arrays.

  type xyz_std_logic_7_array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_7_array_t;

  -- Three indices select individual logic 8-dimensional arrays.

  type xyz_std_logic_8_array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_8_array_t;

  -- Three indices select individual logic 9-dimensional arrays.

  type xyz_std_logic_9_array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_9_array_t;

  -- Convert a Boolean predicate to a logic bit.

  function to_stdlogic (
    -- Boolean predicate to convert.
    input          : boolean
  ) return std_logic;
  -- Reduce the input vector with AND.

  function reduce_and (
    -- Input bits for the reduction.
    reduce_and_in   : std_logic_vector
  ) return std_logic;
  -- Reduce the input vector with NAND.

  function reduce_nand (
    -- Input bits for the reduction.
    reduce_nand_in : std_logic_vector
  ) return std_logic;
  -- Reduce the input vector with NOR.

  function reduce_nor (
    -- Input bits for the reduction.
    reduce_nor_in   : std_logic_vector
  ) return std_logic;
  -- Reduce the input vector with OR.

  function reduce_or (
    -- Input bits for the reduction.
    reduce_or_in     : std_logic_vector
  ) return std_logic;
  -- Reduce the input vector with XOR.

  function reduce_xor (
    -- Input bits for the reduction.
    reduce_xor_in   : std_logic_vector
  ) return std_logic;

end package vhdl_pkg;

-- Implement the shared logic functions.

package body vhdl_pkg is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Convert a Boolean predicate to a logic bit.

  function to_stdlogic (
    -- Boolean predicate to convert.
    input : boolean
  ) return std_logic is
  begin

    if input then
      return('1');
    else
      return('0');
    end if;

  end function to_stdlogic;

  -- Reduce the input vector with AND.

  function reduce_and (
    -- Vector reduced to a single logic value.
    reduce_and_in : std_logic_vector
  ) return std_logic is

    -- Accumulator initialized to the identity element.
    variable reduce_and_out : std_logic := '1';

  begin

    for i in reduce_and_in'range loop

      reduce_and_out := reduce_and_out and reduce_and_in(i);

    end loop;

    return reduce_and_out;

  end function reduce_and;

  -- Reduce the input vector with NAND.

  function reduce_nand (
    -- Vector reduced to a single logic value.
    reduce_nand_in : std_logic_vector
  ) return std_logic is
  begin

    return not reduce_and(reduce_nand_in);

  end function reduce_nand;

  -- Reduce the input vector with NOR.

  function reduce_nor (
    -- Vector reduced to a single logic value.
    reduce_nor_in : std_logic_vector
  ) return std_logic is
  begin

    return not reduce_or(reduce_nor_in);

  end function reduce_nor;

  -- Reduce the input vector with OR.

  function reduce_or (
    -- Vector reduced to a single logic value.
    reduce_or_in : std_logic_vector
  ) return std_logic is

    -- Accumulator initialized to the identity element.
    variable reduce_or_out : std_logic := '0';

  begin

    for i in reduce_or_in'range loop

      reduce_or_out := reduce_or_out or reduce_or_in(i);

    end loop;

    return reduce_or_out;

  end function reduce_or;

  -- Reduce the input vector with XOR.

  function reduce_xor (
    -- Vector reduced to a single logic value.
    reduce_xor_in : std_logic_vector
  ) return std_logic is

    -- Accumulator initialized to the identity element.
    variable reduce_xor_out : std_logic := '0';

  begin

    for i in reduce_xor_in'range loop

      reduce_xor_out := reduce_xor_out xor reduce_xor_in(i);

    end loop;

    return reduce_xor_out;

  end function reduce_xor;

end package body vhdl_pkg;
