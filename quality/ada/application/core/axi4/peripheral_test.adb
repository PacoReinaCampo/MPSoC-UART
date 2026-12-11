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

with Ada.Text_IO;
with Peripheral_Design; use Peripheral_Design;

procedure Peripheral_Test is
   use type Word;

   Base : constant Word := 16#180#;
   Device : Model;
   Reply : Bus_Output;
   Pins : Core_Input;
   Peer : Core_Output;
   Cycles : Natural := 0;

   procedure Require (Condition : Boolean; Message : String) is
   begin
      if not Condition then
         raise Program_Error with Message;
      end if;
   end Require;

   --  A finite cycle budget makes deadlocked handshakes fail the test.
   procedure Step (Signals : Bus_Input) is
   begin
      Cycles := Cycles + 1;
      Require (Cycles <= 4096, "cycle budget exceeded");
      Tick (Device, Signals, Pins, Reply, Peer);
   end Step;

   procedure Reset_Bus is
   begin
      Step ((Aresetn => False, others => <>));
   end Reset_Bus;

   --  Drive a complete transaction through this protocol's public tick API.
   procedure Exchange
     (Offset : Word; Writing : Boolean; Data, Strobe : Word; Result : out Word)
   is
      Address : constant Word := Base + Offset;
      Signals : Bus_Input;
   begin

      if Writing then
         --  Supply W before AW to exercise the independent channel buffers.
         Signals := (Wvalid => True, Wdata => Data, Wstrb => Strobe, others => <>);
         Step (Signals);
         Require (Reply.Wready, "AXI write data accepted");
         Signals := (Awvalid => True, Awaddr => Address, others => <>);
         Step (Signals);
         Require (Reply.Awready, "AXI write address accepted");
         Step ((Bready => True, others => <>));
         Require (Reply.Bvalid and Reply.Bresp = 0, "AXI write response");
         Result := 0;
      else
         Step ((Arvalid => True, Araddr => Address, others => <>));
         Require (Reply.Arready, "AXI read address accepted");
         Step ((Rready => True, others => <>));
         Require (Reply.Rvalid and Reply.Rlast and Reply.Rresp = 0, "AXI read response");
         Result := Reply.Rdata;
      end if;
   end Exchange;

   procedure Write_Word (Offset, Data : Word; Strobe : Word := 15) is
      Ignored : Word;
   begin
      Exchange (Offset, True, Data, Strobe, Ignored);
   end Write_Word;

   procedure Verify_Read (Offset, Expected : Word) is
      Data : Word;
   begin
      Exchange (Offset, False, 0, 15, Data);
      Require (Data = Expected, "unexpected value at offset" & Word'Image (Offset) &
        ": expected" & Word'Image (Expected) & ", observed" & Word'Image (Data));
   end Verify_Read;

begin
   Initialize (Device, (Base_Address => Base, Clock_Hz => 103, Baud_Rate => 10, others => <>));
   Reset_Bus;

   Verify_Read (Reg_Frame, 8);
   Write_Word (Reg_Frame, 16#58#);  --  Eight bits, even parity, two stops.
   Write_Word (Reg_Control, 7);
   Write_Word (Reg_IRQ_Enable, 1);
   Write_Word (Reg_Data, 16#55#);
   Write_Word (Reg_Data, 16#A5#);
   for Cycle in 1 .. 280 loop
      Step ((others => <>));
   end loop;
   Require (Peer.IRQ, "UART receive interrupt");
   Verify_Read (Reg_FIFO_Level, 16#0002_0000#);
   Verify_Read (Reg_Data, 16#8000_0055#);
   Verify_Read (Reg_Data, 16#8000_00A5#);
   Verify_Read (Reg_Data, 0);
   Verify_Read (Reg_Errors, 0);
   Require (Peer.TX and not Peer.IRQ, "UART idle after draining received words");
   Ada.Text_IO.Put_Line ("UART AXI4 tests passed");
end Peripheral_Test;
