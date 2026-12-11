-- Copyright (c) 2020-2024 by the author(s)                                      --
--                                                                               --
-- Permission is hereby granted, free of charge, to any person obtaining a copy  --
-- of this software and associated documentation files (the "Software"), to deal --
-- in the Software without restriction, including without limitation the rights  --
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     --
-- copies of the Software, and to permit persons to whom the Software is         --
-- furnished to do so, subject to the following conditions:                      --
--                                                                               --
-- The above copyright notice and this permission notice shall be included in    --
-- all copies or substantial portions of the Software.                           --
--                                                                               --
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    --
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      --
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   --
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        --
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, --
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN     --
-- THE SOFTWARE.                                                                 --
--                                                                               --
-- ============================================================================= --
-- Author(s):                                                                    --
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>                           --
--                                                                               --

with Interfaces;
with Ada.Containers.Vectors;

package Peripheral_Design is
   subtype Word is Interfaces.Unsigned_32;
   use type Word;

   type Parity_Mode is (No_Parity, Even_Parity, Odd_Parity);
   Reg_Data : constant Word := 0;
   Reg_Status : constant Word := 4;
   Reg_Control : constant Word := 8;
   Reg_Baud : constant Word := 12;
   Reg_Frame : constant Word := 16;
   Reg_IRQ_Enable : constant Word := 20;
   Reg_IRQ_Status : constant Word := 24;
   Reg_FIFO_Level : constant Word := 28;
   Reg_Errors : constant Word := 32;

   Decode_Error : exception;
   Access_Error : exception;

   type Configuration is record
      Base_Address : Word := 0;
      Id_Width : Positive range 1 .. 16 := 4;

      Clock_Hz : Positive := 50_000_000;
      Baud_Rate : Word := 115_200;
      Data_Bits : Positive range 5 .. 9 := 8;
      Parity : Parity_Mode := No_Parity;
      Stop_Bits : Positive range 1 .. 2 := 1;
      TX_Depth, RX_Depth : Positive range 1 .. 65_535 := 16;
   end record;

   type Bus_Input is record
      Aresetn : Boolean := True;
      Awvalid, Awlock, Wvalid, Bready, Arvalid, Arlock, Rready : Boolean := False;
      Wlast : Boolean := True;
      Awaddr, Araddr, Wdata : Word := 0;
      Wstrb : Word := 15;
      Awlen, Arlen, Awid, Arid : Natural := 0;
      Awsize, Arsize : Natural := 2;
      Awburst, Arburst : Natural := 1;
   end record;

   type Bus_Output is record
      Awready, Wready, Arready, Bvalid, Rvalid, Rlast : Boolean := False;
      Bid, Rid, Bresp, Rresp : Natural := 0;
      Rdata : Word := 0;
   end record;

   type Core_Input is record
      RX : Boolean := True;
   end record;

   type Core_Output is record
      TX : Boolean := True;
      IRQ : Boolean := False;
   end record;

   type Model is private;

   --  Configure a fresh device and validate the address window.
   procedure Initialize (Device : in out Model; Config : Configuration := (others => <>));

   --  Return sampled bus and peripheral outputs, then advance one clock edge.
   procedure Tick
     (Device  : in out Model;
      Signals : Bus_Input;
      Inputs  : Core_Input;
      Reply   : out Bus_Output;
      Outputs : out Core_Output);

private
   package Word_Queues is new Ada.Containers.Vectors (Positive, Word);
   type Receive_Phase is (Idle, Start_Bit, Data_Bits, Parity_Bit, Stop_Bits, Wait_High);
   type Burst_State is record
      Active, Valid : Boolean := False;
      Start : Word := 0;
      Count : Positive := 1;
      Index, Size, Kind, Id, Response : Natural := 0;
   end record;

   type Port_State is record
      AW, AR : Burst_State;
      W_Full, Wlast : Boolean := False;
      Wdata, Wstrb : Word := 0;
      Response : Bus_Output;
   end record;

   type Core_State is record
      TX_FIFO, RX_FIFO : Word_Queues.Vector;
      Baud : Word := 115_200;
      Data_Width : Positive range 5 .. 9 := 8;
      Stop_Count : Positive range 1 .. 2 := 1;
      Parity : Parity_Mode := No_Parity;
      Control : Word := 3;
      Errors, IRQ_Enable : Word := 0;
      TX : Boolean := True;
      TX_Frame, RX_Data : Word := 0;
      TX_Width, TX_Index, RX_Index, RX_Stops : Natural := 0;
      TX_Phase, RX_Phase : Interfaces.Unsigned_64 := 0;
      RX_State : Receive_Phase := Idle;
      RX_Parity_Error, RX_Frame_Error : Boolean := False;
   end record;

   type Model is record
      Config : Configuration;
      Window : Interfaces.Unsigned_64 := 0;
      Port : Port_State;
      Core : Core_State;
   end record;
end Peripheral_Design;
