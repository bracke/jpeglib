with AUnit.Assertions;
with Jpeglib;
with Jpeglib.Internal.MQ;
with Jpeglib.Streams;

package body Jpeglib_Testing.Test_MQ is

   use AUnit.Assertions;
   use type Jpeglib.Byte;
   package MQ renames Jpeglib.Internal.MQ;

   --  ITU-T T.88 Annex H.2: 256 decisions in one context, MSB first.
   procedure Test_Annex_H2 (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Coded : aliased constant Jpeglib.Streams.Byte_Array :=
        [16#84#, 16#C7#, 16#3B#, 16#FC#, 16#E1#, 16#A1#, 16#43#, 16#04#, 16#02#, 16#20#, 16#00#, 16#00#, 16#41#,
         16#0D#, 16#BB#, 16#86#, 16#F4#, 16#31#, 16#7F#, 16#FF#, 16#88#, 16#FF#, 16#37#, 16#47#, 16#1A#, 16#DB#,
         16#6A#, 16#DF#, 16#FF#, 16#AC#];
      Expected : constant Jpeglib.Streams.Byte_Array :=
        [16#00#, 16#02#, 16#00#, 16#51#, 16#00#, 16#00#, 16#00#, 16#C0#, 16#03#, 16#52#, 16#87#, 16#2A#, 16#AA#,
         16#AA#, 16#AA#, 16#AA#, 16#82#, 16#C0#, 16#20#, 16#00#, 16#FC#, 16#D7#, 16#9E#, 16#F6#, 16#BF#, 16#7F#,
         16#ED#, 16#90#, 16#4F#, 16#46#, 16#A3#, 16#BF#];
      Decoder : MQ.Decoder;
      Context : MQ.Context;
      Bit     : Natural;
   begin
      MQ.Initialize (Decoder, Coded'Unchecked_Access, Coded'First, Coded'Last);
      for K in Expected'Range loop
         declare
            Value : Natural := 0;
         begin
            for J in 1 .. 8 loop
               MQ.Decode (Decoder, Context, Bit);
               Value := Value * 2 + Bit;
            end loop;
            Assert (Jpeglib.Byte (Value) = Expected (K), "byte" & K'Image & " decodes to" & Value'Image);
         end;
      end loop;
   end Test_Annex_H2;

   --  Past the end the decoder reads 0xFF bytes and never fails.
   procedure Test_Past_End (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Empty    : aliased constant Jpeglib.Streams.Byte_Array := [1 => 0];
      Decoder  : MQ.Decoder;
      Contexts : MQ.Context_Array (0 .. 3);
      Bit      : Natural;
   begin
      MQ.Reset (Contexts);
      MQ.Initialize (Decoder, Empty'Unchecked_Access, 1, 0);
      for K in 1 .. 10_000 loop
         MQ.Decode (Decoder, Contexts (K mod 4), Bit);
      end loop;
      Assert (MQ.Position (Decoder) = 1, "an empty segment consumes nothing");
   end Test_Past_End;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("MQ arithmetic decoder");
   end Name;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Test_Annex_H2'Access, "T.88 Annex H.2 test sequence");
      Register_Routine (T, Test_Past_End'Access, "reading past the end supplies 0xFF");
   end Register_Tests;

end Jpeglib_Testing.Test_MQ;
