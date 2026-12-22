with AUnit.Assertions;
with Jpeglib.Coefficients;
with Jpeglib.Decoding;
with Jpeglib.Encoding;
with Jpeglib.Errors;
with Jpeglib.Images;
with Jpeglib.Results;
with Jpeglib.Streams;

package body Jpeglib_Testing.Test_Continue is
   use AUnit.Assertions;
   use type Jpeglib.Byte_Count;
   use type Jpeglib.Errors.Error_Code;
   use type Jpeglib.Decoding.Decoder_State;
   use type Jpeglib.Streams.Byte_Array;

   package JD renames Jpeglib.Decoding;
   package JE renames Jpeglib.Encoding;

   Width  : constant := 128;
   Height : constant := 96;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("decoder cooperative cancellation");
   end Name;

   --  The Continue function: counts calls, answers False at call Stop_At.
   Calls   : Natural := 0;
   Stop_At : Natural := 0;   --  0: never

   function Counting return Boolean is
   begin
      Calls := Calls + 1;
      return Calls /= Stop_At;
   end Counting;

   type Encoded (Last : Natural) is record
      Data : aliased Jpeglib.Streams.Byte_Array (1 .. Last);
   end record;

   --  A noisy picture, so the entropy-coded data spans several poll intervals.
   function Encode (Mode : JE.Encoding_Mode; Progressive : JE.Progressive_Script; Components : Positive)
                    return Encoded
   is
      Input   : aliased Jpeglib.Streams.Byte_Array := [1 .. Width * Height * Components => 0];
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 262_144 => 0];
      Target  : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Coder   : JE.Encoder;
      Outcome : Jpeglib.Results.Result;
      Seed    : Natural := 12_345;
   begin
      for K in Input'Range loop
         Seed := (Seed * 1_103 + 4_721) mod 65_521;
         Input (K) := Jpeglib.Byte ((Seed + K) mod 256);
      end loop;
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      JE.Initialize (Coder, Target'Access, (Quality => 95, Mode => Mode, Progressive => Progressive, others => <>));
      Outcome := JE.Encode_Image
        (Coder, (Descriptor => (Width => Width, Height => Height,
                                Format => (if Components = 1 then Jpeglib.Images.Gray_8 else Jpeglib.Images.RGB_24),
                                Stride => Jpeglib.Row_Stride (Width * Components),
                                Accessible_Bytes => Jpeglib.Byte_Count (Input'Length)),
                 Storage => Input'Unchecked_Access));
      Assert (Jpeglib.Results.Succeeded (Outcome),
              "encode: " & Jpeglib.Errors.Error_Code'Image (Outcome.First_Error.Code));
      declare
         Last : constant Natural := Natural (Jpeglib.Streams.Offset (Target));
      begin
         Assert (Last > 2 * 4_096, "the stream spans several poll intervals:" & Last'Image);
         return (Last => Last, Data => Storage (1 .. Last));
      end;
   end Encode;

   procedure Decode
     (Item     : Encoded;
      Continue : JD.Continue_Function;
      Pixels   : out Jpeglib.Streams.Byte_Array;
      Outcome  : out Jpeglib.Results.Result;
      State    : out JD.Decoder_State)
   is
      Data    : aliased constant Jpeglib.Streams.Byte_Array := Item.Data;
      Source  : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. Width * Height * 3 => 0];
      View    : Jpeglib.Images.Mutable_Image_View :=
        (Descriptor => (Width => Width, Height => Height, Format => Jpeglib.Images.RGB_24,
                        Stride => Jpeglib.Row_Stride (Width * 3), Accessible_Bytes => Width * Height * 3),
         Storage => Storage'Unchecked_Access);
   begin
      Jpeglib.Streams.Open (Source, Data'Unchecked_Access);
      JD.Initialize (Decoder, Source'Access, (Continue => Continue, others => <>));
      Outcome := JD.Decode_Image (Decoder, View);
      State := JD.State (Decoder);
      Pixels := Storage;
      if State = JD.Cancelled then
         Assert (JD.Last_Error (Decoder).Code = Jpeglib.Errors.Operation_Cancelled, "last error");
         Outcome := JD.Decode_Image (Decoder, View);
         Assert (not Jpeglib.Results.Succeeded (Outcome)
                 and then Outcome.First_Error.Code = Jpeglib.Errors.Operation_Cancelled,
                 "a cancelled decoder stays cancelled");
         Outcome := Jpeglib.Results.Failure (JD.Last_Error (Decoder));
      end if;
   end Decode;

   procedure Every_Stop (Mode : JE.Encoding_Mode; Progressive : JE.Progressive_Script; Components : Positive;
                         Label : String)
   is
      Item     : constant Encoded := Encode (Mode, Progressive, Components);
      Plain    : Jpeglib.Streams.Byte_Array (1 .. Width * Height * 3);
      Polled   : Jpeglib.Streams.Byte_Array (1 .. Width * Height * 3);
      Outcome  : Jpeglib.Results.Result;
      State    : JD.Decoder_State;
      Total    : Natural;
   begin
      Decode (Item, null, Plain, Outcome, State);
      Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": plain decode");
      Calls := 0;
      Stop_At := 0;
      Decode (Item, Counting'Access, Polled, Outcome, State);
      Total := Calls;
      Assert (Jpeglib.Results.Succeeded (Outcome) and then State = JD.Completed, Label & ": polled decode");
      Assert (Polled = Plain, Label & ": polling leaves the output unchanged");
      Assert (Total >= Height / 8 + Item.Last / 4_096,
              Label & ": polled per row and per input interval:" & Total'Image);
      for Stop in 1 .. Total loop
         Calls := 0;
         Stop_At := Stop;
         Decode (Item, Counting'Access, Polled, Outcome, State);
         Assert (State = JD.Cancelled and then not Jpeglib.Results.Succeeded (Outcome)
                 and then Outcome.First_Error.Code = Jpeglib.Errors.Operation_Cancelled,
                 Label & ": stopped at poll" & Stop'Image & " " & State'Image & " "
                 & Jpeglib.Errors.Error_Code'Image (Outcome.First_Error.Code) & " of" & Total'Image);
         Assert (Calls = Stop, Label & ": never polled again after False, stop" & Stop'Image & Calls'Image);
      end loop;
   end Every_Stop;

   procedure Decode_Image_Stops (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      Every_Stop (JE.Sequential_DCT, JE.No_Progressive, 3, "baseline RGB");
      Every_Stop (JE.Sequential_DCT, JE.Balanced_Progressive, 3, "progressive RGB");
      Every_Stop (JE.Arithmetic_Sequential_DCT, JE.No_Progressive, 1, "arithmetic gray");
      Every_Stop (JE.Lossless_Huffman, JE.No_Progressive, 1, "lossless gray");
   end Decode_Image_Stops;

   procedure Coefficients_Stop (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Item    : constant Encoded := Encode (JE.Sequential_DCT, JE.No_Progressive, 1);
      Data    : aliased constant Jpeglib.Streams.Byte_Array := Item.Data;
      Blocks  : Jpeglib.Coefficients.DCT_Block_Array (1 .. (Width / 8) * (Height / 8));
      Count   : Jpeglib.Block_Count;
      Outcome : Jpeglib.Results.Result;
   begin
      for Stop in Natural range 0 .. 2 loop
         declare
            Source  : aliased Jpeglib.Streams.Memory_Source;
            Decoder : JD.Decoder;
         begin
            Calls := 0;
            Stop_At := Stop;
            Jpeglib.Streams.Open (Source, Data'Unchecked_Access);
            JD.Initialize (Decoder, Source'Access, (Continue => Counting'Access, others => <>));
            Outcome := JD.Decode_Coefficients (Decoder, Blocks, Count);
            if Stop = 0 then
               Assert (Jpeglib.Results.Succeeded (Outcome) and then Calls >= Item.Last / 4_096,
                       "coefficients decode polls its input");
            else
               Assert (not Jpeglib.Results.Succeeded (Outcome) and then JD.State (Decoder) = JD.Cancelled
                       and then Outcome.First_Error.Code = Jpeglib.Errors.Operation_Cancelled,
                       "coefficients decode stopped at poll" & Stop'Image);
            end if;
         end;
      end loop;
   end Coefficients_Stop;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Decode_Image_Stops'Access, "decoder.continue.image_every_poll");
      Register_Routine (T, Coefficients_Stop'Access, "decoder.continue.coefficients");
   end Register_Tests;
end Jpeglib_Testing.Test_Continue;
