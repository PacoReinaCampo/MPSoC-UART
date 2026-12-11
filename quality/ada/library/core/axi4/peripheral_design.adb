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

with Interfaces; use Interfaces;

package body Peripheral_Design is
   subtype Wide is Unsigned_64;

   --  Translate a byte address to its aligned register or RAM word offset.
   function Decode (Device : Model; Address : Word) return Word is
      Offset : Word;
   begin
      if Address < Device.Config.Base_Address or else
        Wide (Address - Device.Config.Base_Address) >= Device.Window
      then
         raise Decode_Error;
      end if;
      Offset := (Address - Device.Config.Base_Address) and not 3;

      return Offset;
   end Decode;

   --  Compute the lane enables for naturally aligned byte, halfword, or word access.
   function Transfer_Lanes (Address : Word; Size : Natural) return Word is
   begin
      if Size > 2 or else Address mod (2 ** Size) /= 0 then
         raise Access_Error;
      end if;
      return Shift_Left (2 ** (2 ** Size) - 1, Natural (Address and 3));
   end Transfer_Lanes;

   function Byte_Mask (Lanes : Word) return Word is
      Mask : Word := 0;
   begin
      if Lanes > 15 then
         raise Access_Error;
      end if;
      for Lane in 0 .. 3 loop
         if (Lanes and Shift_Left (1, Lane)) /= 0 then
            Mask := Mask or Shift_Left (255, 8 * Lane);
         end if;
      end loop;
      return Mask;
   end Byte_Mask;

   function Merge (Old_Value, Data, Mask : Word) return Word is
     ((Old_Value and not Mask) or (Data and Mask));

   function Bit (Enabled : Boolean; Position : Natural := 0) return Word is
     (Shift_Left (Word (Boolean'Pos (Enabled)), Position));

   function Width_Mask (Width : Positive) return Word is
     (not Shift_Left (Word'Last, Width));

   function TX_Idle (Core : Core_State) return Boolean is
     (Core.TX_Width = 0 and Core.TX_FIFO.Is_Empty);

   function IRQ_Status (Core : Core_State) return Word is
     (Bit (not Core.RX_FIFO.Is_Empty) or Bit (Core.TX_FIFO.Is_Empty, 1) or
      Bit (TX_Idle (Core), 2) or Bit (Core.Errors /= 0, 3));

   function Serial_Parity (Data : Word; Width : Positive; Parity : Parity_Mode) return Boolean is
      Odd : Boolean := Parity = Odd_Parity;
   begin
      for Index in 0 .. Width - 1 loop
         Odd := Odd xor ((Data and Shift_Left (1, Index)) /= 0);
      end loop;
      return Odd;
   end Serial_Parity;

   --  Abort only the active frame. Disabling a direction preserves its FIFO.
   procedure Abort_TX (Core : in out Core_State) is
   begin
      Core.TX := True;
      Core.TX_Width := 0;
      Core.TX_Index := 0;
      Core.TX_Phase := 0;
   end Abort_TX;

   procedure Abort_RX (Core : in out Core_State) is
   begin
      Core.RX_State := Idle;
      Core.RX_Phase := 0;
      Core.RX_Data := 0;
      Core.RX_Index := 0;
      Core.RX_Stops := 0;
      Core.RX_Parity_Error := False;
      Core.RX_Frame_Error := False;
   end Abort_RX;

   --  Pack the start bit, LSB-first data, optional parity, and stop bits.
   procedure Start_TX (Core : in out Core_State) is
      Data : constant Word := Core.TX_FIFO.First_Element;
      Stop_Start : Natural := 1 + Core.Data_Width;
   begin
      Core.TX_FIFO.Delete_First;
      Core.TX_Frame := Shift_Left (Data and Width_Mask (Core.Data_Width), 1);
      if Core.Parity /= No_Parity then
         Core.TX_Frame := Core.TX_Frame or Bit
           (Serial_Parity (Data, Core.Data_Width, Core.Parity), Stop_Start);
         Stop_Start := Stop_Start + 1;
      end if;
      Core.TX_Frame := Core.TX_Frame or Shift_Left (Width_Mask (Core.Stop_Count), Stop_Start);
      Core.TX_Index := 0;
      Core.TX_Width := Stop_Start + Core.Stop_Count;
      Core.TX := False;
   end Start_TX;

   procedure Tick_TX (Core : in out Core_State; Clock : Wide) is
   begin
      if (Core.Control and 1) = 0 then
         return;
      elsif Core.TX_Width = 0 then
         if not Core.TX_FIFO.Is_Empty then
            Core.TX_Phase := 0;
            Start_TX (Core);
         end if;
         return;
      end if;

      --  Preserve the fractional remainder between consecutive queued frames.
      Core.TX_Phase := Core.TX_Phase + Wide (Core.Baud);
      if Core.TX_Phase >= Clock then
         Core.TX_Phase := Core.TX_Phase - Clock;
         Core.TX_Index := Core.TX_Index + 1;
         if Core.TX_Index < Core.TX_Width then
            Core.TX := (Core.TX_Frame and Shift_Left (1, Core.TX_Index)) /= 0;
         elsif not Core.TX_FIFO.Is_Empty then
            Start_TX (Core);
         else
            Abort_TX (Core);
         end if;
      end if;
   end Tick_TX;

   procedure Finish_RX (Core : in out Core_State; Line : Boolean; Capacity : Positive) is
   begin
      Core.Errors := Core.Errors or Bit (Core.RX_Parity_Error) or Bit (Core.RX_Frame_Error, 1);
      if Natural (Core.RX_FIFO.Length) = Capacity then
         Core.Errors := Core.Errors or 4;
      else
         Core.RX_FIFO.Append
           (New_Item => Core.RX_Data or Bit (Core.RX_Parity_Error, 9) or
                          Bit (Core.RX_Frame_Error, 10) or 16#8000_0000#);
      end if;
      Abort_RX (Core);
      if not Line then
         Core.RX_State := Wait_High;
      end if;
   end Finish_RX;

   procedure Tick_RX
     (Core : in out Core_State; Line : Boolean; Clock : Wide; Capacity : Positive)
   is
      Threshold : Wide;
   begin
      if (Core.Control and 2) = 0 then
         return;
      elsif Core.RX_State = Wait_High then
         if Line then
            Core.RX_State := Idle;
         end if;
         return;
      elsif Core.RX_State = Idle then
         if not Line then
            Abort_RX (Core);
            Core.RX_State := Start_Bit;
         end if;
         return;
      end if;

      --  Double the phase to sample the start bit at its midpoint.
      Core.RX_Phase := Core.RX_Phase + 2 * Wide (Core.Baud);
      Threshold := (if Core.RX_State = Start_Bit then Clock else 2 * Clock);
      if Core.RX_Phase < Threshold then
         return;
      end if;
      Core.RX_Phase := Core.RX_Phase - Threshold;

      case Core.RX_State is
         when Start_Bit =>
            if Line then
               Abort_RX (Core);
            else
               Core.RX_State := Data_Bits;
            end if;
         when Data_Bits =>
            Core.RX_Data := Core.RX_Data or Bit (Line, Core.RX_Index);
            Core.RX_Index := Core.RX_Index + 1;
            if Core.RX_Index = Core.Data_Width then
               Core.RX_State := (if Core.Parity = No_Parity then Stop_Bits else Parity_Bit);
            end if;
         when Parity_Bit =>
            Core.RX_Parity_Error := Line /= Serial_Parity
              (Core.RX_Data, Core.Data_Width, Core.Parity);
            Core.RX_State := Stop_Bits;
         when Stop_Bits =>
            Core.RX_Frame_Error := Core.RX_Frame_Error or not Line;
            Core.RX_Stops := Core.RX_Stops + 1;
            if Core.RX_Stops = Core.Stop_Count then
               Finish_RX (Core, Line, Capacity);
            end if;
         when Idle | Wait_High =>
            null;
      end case;
   end Tick_RX;
   --  Use wider arithmetic to detect overflow before truncating an address.
   function Beat_Address (Burst : Burst_State; Index : Natural) return Wide is
      Step : constant Wide := 2 ** Burst.Size;
      Span : constant Wide := Wide (Burst.Count) * Step;
      First : constant Wide := Wide (Burst.Start);
      Boundary : constant Wide := First / Span * Span;
   begin
      case Burst.Kind is
         when 0 =>
            return First;
         when 2 =>
            return Boundary + (First - Boundary + Wide (Index) * Step) mod Span;
         when others =>
            return First + Wide (Index) * Step;
      end case;
   end Beat_Address;

   --  Reject invalid sizes, burst encodings, and 4 KiB crossings.
   function Start_Burst
     (Address : Word; Length, Size, Kind, Id, Id_Width : Natural;
      Locked : Boolean) return Burst_State
   is
      Result : Burst_State :=
        (Active => True, Start => Address, Count => Natural'Min (Length, 255) + 1,
         Size => Size, Kind => Kind, Id => Id, Response => 2, others => <>);
      Last : Wide;
   begin
      if Length > 255 or else Size > 2 or else Kind > 2 or else Locked
        or else Id >= 2 ** Id_Width
        or else Address mod (2 ** Size) /= 0
        or else (Kind = 0 and Result.Count > 16)
        or else (Kind = 2 and Result.Count not in 2 | 4 | 8 | 16)
      then
         return Result;
      end if;

      for Index in 0 .. Result.Count - 1 loop
         Last := Beat_Address (Result, Index) + (2 ** Size) - 1;
         if Last / 4096 /= Wide (Address) / 4096 then
            return Result;
         end if;
      end loop;
      Result.Valid := True;
      Result.Response := 0;
      return Result;
   end Start_Burst;

   procedure Reset_Core (Device : in out Model) is
   begin

      Device.Core := (Baud => Device.Config.Baud_Rate,
                      Data_Width => Device.Config.Data_Bits,
                      Stop_Count => Device.Config.Stop_Bits,
                      Parity => Device.Config.Parity, others => <>);
   end Reset_Core;

   procedure Initialize (Device : in out Model; Config : Configuration := (others => <>))
   is
      Window : constant Wide := 36;
   begin
      if Config.Base_Address mod 4 /= 0 or Wide (Config.Base_Address) + Window > 2 ** 32 then
         raise Constraint_Error with "invalid peripheral address window";
      end if;

      if Config.Baud_Rate = 0 or 8 * Wide (Config.Baud_Rate) > Wide (Config.Clock_Hz) then
         raise Constraint_Error with "UART requires at least eight clocks per bit";
      end if;
      Device := (Config => Config, Window => Window, others => <>);
      Device.Port := (others => <>);
      Reset_Core (Device);
   end Initialize;

   function Read_Register
     (Device : in out Model; Offset, Lanes : Word; Commit : Boolean) return Word
   is
      pragma Unreferenced (Lanes);

      Core : Core_State renames Device.Core;
      Value : Word;
   begin
      case Offset is
         when Reg_Data =>
            if Core.RX_FIFO.Is_Empty then
               return 0;
            end if;
            Value := Core.RX_FIFO.First_Element;
            if Commit then
               Core.RX_FIFO.Delete_First;
            end if;
            return Value;
         when Reg_Status =>
            return Bit (not Core.RX_FIFO.Is_Empty) or
              Bit (Natural (Core.TX_FIFO.Length) < Device.Config.TX_Depth, 1) or
              Bit (Core.TX_FIFO.Is_Empty, 2) or Bit (Core.TX_Width /= 0, 3) or
              Bit (Core.RX_State not in Idle | Wait_High, 4) or
              Bit (Natural (Core.RX_FIFO.Length) = Device.Config.RX_Depth, 5) or
              Bit (Core.Errors /= 0, 6) or Bit (TX_Idle (Core), 7);
         when Reg_Control    => return Core.Control;
         when Reg_Baud       => return Core.Baud;
         when Reg_Frame      => return Word (Core.Data_Width) or
           Shift_Left (Word (Parity_Mode'Pos (Core.Parity)), 4) or Bit (Core.Stop_Count = 2, 6);
         when Reg_IRQ_Enable => return Core.IRQ_Enable;
         when Reg_IRQ_Status => return IRQ_Status (Core);
         when Reg_FIFO_Level => return Word (Core.TX_FIFO.Length) or
           Shift_Left (Word (Core.RX_FIFO.Length), 16);
         when Reg_Errors     => return Core.Errors;
         when others        => raise Decode_Error;
      end case;
   end Read_Register;

   procedure Write_Register (Device : in out Model; Offset, Data, Mask : Word) is

      Core : Core_State renames Device.Core;
      Value, Width, Parity : Word;
   begin
      --  DATA and ERRORS act on the written bytes without reading the RX FIFO.
      if Offset = Reg_Data then
         if (Mask and Width_Mask (Core.Data_Width)) /= 0 then
            if Natural (Core.TX_FIFO.Length) = Device.Config.TX_Depth then
               Core.Errors := Core.Errors or 8;
            else
               Core.TX_FIFO.Append (New_Item => Data and Mask and Width_Mask (Core.Data_Width));
            end if;
         end if;
         return;
      elsif Offset = Reg_Errors then
         Core.Errors := Core.Errors and not (Data and Mask and 15);
         return;
      end if;

      Value := Read_Register (Device, Offset, 15, False);
      Value := Merge (Value, Data, Mask);
      if Offset in Reg_Baud | Reg_Frame and
        (not TX_Idle (Core) or Core.RX_State /= Idle or not Core.RX_FIFO.Is_Empty)
      then
         raise Access_Error;
      end if;

      case Offset is
         when Reg_Control =>
            if Value > 7 then
               raise Access_Error;
            end if;
            Core.Control := Value;
            if (Value and 1) = 0 then
               Abort_TX (Core);
            end if;
            if (Value and 2) = 0 then
               Abort_RX (Core);
            end if;
         when Reg_Baud =>
            if Value = 0 or 8 * Wide (Value) > Wide (Device.Config.Clock_Hz) then
               raise Access_Error;
            end if;
            Core.Baud := Value;
            Abort_TX (Core);
            Abort_RX (Core);
         when Reg_Frame =>
            Width := Value and 15;
            Parity := Shift_Right (Value, 4) and 3;
            if Value > 127 or Width not in 5 .. 9 or Parity = 3 then
               raise Access_Error;
            end if;
            Core.Data_Width := Positive (Width);
            Core.Parity := Parity_Mode'Val (Parity);
            Core.Stop_Count := (if (Value and 64) = 0 then 1 else 2);
            Abort_TX (Core);
            Abort_RX (Core);
         when Reg_IRQ_Enable =>
            Core.IRQ_Enable := Value and 15;
         when others =>
            raise Access_Error;
      end case;
   end Write_Register;

   function Access_Read
     (Device : in out Model; Address, Lanes : Word) return Word
   is
      Offset : constant Word := Decode (Device, Address);
   begin
      if Lanes = 0 then
         return 0;
      end if;
      return Read_Register (Device, Offset, Lanes, True) and Byte_Mask (Lanes);
   end Access_Read;

   procedure Access_Write
     (Device : in out Model; Port_State : in out Peripheral_Design.Port_State;
      Address, Data, Lanes : Word)
   is
      pragma Unreferenced (Port_State);
      Offset : constant Word := Decode (Device, Address);
      Mask : constant Word := Byte_Mask (Lanes);
   begin
      if Mask /= 0 then
         Write_Register (Device, Offset, Data, Mask);
      end if;
   end Access_Write;

   procedure Tick_Bus
     (Device : in out Model; Port_State : in out Peripheral_Design.Port_State;
      Signals : Bus_Input; Reply : out Bus_Output)
   is
      Address, Lanes : Word;
      Expected_Last : Boolean;
   begin
      --  Ready is sampled before any buffers are consumed or filled.
      Reply := Port_State.Response;
      if not Reply.Bvalid then
         Reply.Bid := 0;
         Reply.Bresp := 0;
      end if;
      if not Reply.Rvalid then
         Reply.Rid := 0;
         Reply.Rresp := 0;
         Reply.Rdata := 0;
         Reply.Rlast := False;
      end if;
      Reply.Awready := not (Port_State.AW.Active or Reply.Bvalid);
      Reply.Wready := not (Port_State.W_Full or Reply.Bvalid);
      Reply.Arready := not (Port_State.AR.Active or Reply.Rvalid);

      if Reply.Bvalid and Signals.Bready then
         Port_State.Response.Bvalid := False;
      end if;
      if Reply.Rvalid and Signals.Rready then
         Port_State.Response.Rvalid := False;
         if Reply.Rlast then
            Port_State.AR.Active := False;
         end if;
      end if;

      if Reply.Awready and Signals.Awvalid then
         Port_State.AW := Start_Burst
           (Signals.Awaddr, Signals.Awlen, Signals.Awsize, Signals.Awburst,
            Signals.Awid, Device.Config.Id_Width, Signals.Awlock);
      end if;
      if Reply.Wready and Signals.Wvalid then
         Port_State.W_Full := True;
         Port_State.Wdata := Signals.Wdata;
         Port_State.Wstrb := Signals.Wstrb;
         Port_State.Wlast := Signals.Wlast;
      end if;
      if Reply.Arready and Signals.Arvalid then
         Port_State.AR := Start_Burst
           (Signals.Araddr, Signals.Arlen, Signals.Arsize, Signals.Arburst,
            Signals.Arid, Device.Config.Id_Width, Signals.Arlock);
      end if;

      --  A W beat can arrive before AW. Retire it only once its address is known.
      if Port_State.AW.Active and Port_State.W_Full then
         Expected_Last := Port_State.AW.Index + 1 = Port_State.AW.Count;
         if Port_State.Wlast /= Expected_Last then
            Port_State.AW.Response := Natural'Max (2, Port_State.AW.Response);
         elsif Port_State.AW.Valid then
            begin
               Address := Word (Beat_Address (Port_State.AW, Port_State.AW.Index));
               Lanes := Transfer_Lanes (Address, Port_State.AW.Size);
               if (Port_State.Wstrb and not Lanes) /= 0 then
                  raise Access_Error;
               end if;
               Access_Write (Device, Port_State, Address,
                             Port_State.Wdata, Port_State.Wstrb);
            exception
               when Decode_Error =>
                  Port_State.AW.Response := 3;
               when Access_Error =>
                  Port_State.AW.Response := Natural'Max (2, Port_State.AW.Response);
            end;
         end if;
         Port_State.W_Full := False;
         Port_State.AW.Index := Port_State.AW.Index + 1;
         if Expected_Last or Port_State.Wlast then
            Port_State.Response.Bvalid := True;
            Port_State.Response.Bid := Port_State.AW.Id;
            Port_State.Response.Bresp := Port_State.AW.Response;
            Port_State.AW.Active := False;
         end if;
      elsif Port_State.AR.Active and not Port_State.Response.Rvalid then
         Port_State.Response.Rdata := 0;
         Port_State.Response.Rresp := Port_State.AR.Response;
         if Port_State.AR.Valid then
            begin
               Address := Word (Beat_Address (Port_State.AR, Port_State.AR.Index));
               Lanes := Transfer_Lanes (Address, Port_State.AR.Size);
               Port_State.Response.Rdata := Access_Read (Device, Address, Lanes);
            exception
               when Decode_Error =>
                  Port_State.Response.Rresp := 3;
               when Access_Error =>
                  Port_State.Response.Rresp := 2;
            end;
         end if;
         Port_State.AR.Index := Port_State.AR.Index + 1;
         Port_State.Response.Rlast := Port_State.AR.Index = Port_State.AR.Count;
         Port_State.Response.Rvalid := True;
         Port_State.Response.Rid := Port_State.AR.Id;
      end if;
   end Tick_Bus;

   procedure Advance_Core (Device : in out Model; Inputs : Core_Input; Outputs : Core_Output) is

   begin
      --  Internal loopback sees the pre-edge TX value, just like an external wire.
      Tick_RX (Device.Core, (if (Device.Core.Control and 4) /= 0 then Outputs.TX else Inputs.RX),
               Wide (Device.Config.Clock_Hz), Device.Config.RX_Depth);
      Tick_TX (Device.Core, Wide (Device.Config.Clock_Hz));
   end Advance_Core;
   procedure Tick
     (Device  : in out Model;
      Signals : Bus_Input;
      Inputs  : Core_Input;
      Reply   : out Bus_Output;
      Outputs : out Core_Output)
   is
      Port_Copy : Port_State := Device.Port;
   begin
      Outputs := (others => <>);
      if not Signals.Aresetn then
         Device.Port := (others => <>);
         Reset_Core (Device);
         Reply := (others => <>);

         return;
      end if;

      Outputs.TX := Device.Core.TX;
      Outputs.IRQ := (IRQ_Status (Device.Core) and Device.Core.IRQ_Enable) /= 0;
      Tick_Bus (Device, Port_Copy, Signals, Reply);
      Device.Port := Port_Copy;
      Advance_Core (Device, Inputs, Outputs);
   end Tick;

end Peripheral_Design;
