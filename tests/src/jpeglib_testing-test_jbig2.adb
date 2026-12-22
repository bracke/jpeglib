with Ada.Strings.Unbounded;
with AUnit.Assertions;
with Jpeglib;
with Jpeglib.Errors;
with Jpeglib.JBIG2;
with Jpeglib.Results;
with Jpeglib.Streams;
with Jpeglib_Testing.JBIG2_Cases;
with Jpeglib_Testing.JBIG2_Encoder;

package body Jpeglib_Testing.Test_JBIG2 is

   use AUnit.Assertions;
   use type Jpeglib.Streams.Byte_Array;

   package Enc renames Jpeglib_Testing.JBIG2_Encoder;
   package Cases renames Jpeglib_Testing.JBIG2_Cases;
   package JBIG2 renames Jpeglib.JBIG2;

   function Describe (R : Jpeglib.Results.Result) return String is
     (Jpeglib.Errors.Error_Code'Image (R.First_Error.Code) & " "
      & Jpeglib.Errors.Identifiers.To_String (R.First_Error.Identifier) & R.First_Error.Context.Detail'Image);

   --  Decodes a page; Ok tells whether both phases succeeded.
   procedure Decode
     (Data, Globals : Jpeglib.Streams.Byte_Array;
      Opts          : JBIG2.Options;
      Info          : out JBIG2.Page_Info;
      Pixels        : out Enc.Bytes;
      Result        : out Jpeglib.Results.Result;
      Kind          : JBIG2.Organisation := JBIG2.Embedded)
   is
      Height : Natural;
   begin
      Pixels.Clear;
      JBIG2.Read_Page_Info (Data, Globals, Opts, Info, Result, Kind);
      if not Jpeglib.Results.Succeeded (Result) then
         return;
      end if;
      declare
         Output : Jpeglib.Streams.Byte_Array (1 .. Natural (JBIG2.Required_Length (Info))) := [others => 16#5A#];
      begin
         JBIG2.Decode (Data, Globals, Opts, Info, Output, Height, Result, Kind);
         if Jpeglib.Results.Succeeded (Result) then
            Assert (Height = Info.Height, "decoded height");
            for B of Output loop
               Pixels.Append (B);
            end loop;
         end if;
      end;
   end Decode;

   --  Decodes a page and returns "" when it is Expected, else the reason.
   function Check_Page
     (Name          : String;
      Data, Globals : Jpeglib.Streams.Byte_Array;
      Expected      : Enc.Image;
      Kind          : JBIG2.Organisation := JBIG2.Embedded;
      Opts          : JBIG2.Options := (others => <>)) return String
   is
      Info   : JBIG2.Page_Info;
      Pixels : Enc.Bytes;
      Result : Jpeglib.Results.Result;
   begin
      Decode (Data, Globals, Opts, Info, Pixels, Result, Kind);
      if not Jpeglib.Results.Succeeded (Result) then
         return Name & ": " & Describe (Result);
      elsif Info.Width /= Expected.Width or else Info.Height /= Expected.Height then
         return Name & ": page size" & Info.Width'Image & Info.Height'Image;
      elsif Enc.To_Array (Pixels) /= Enc.Packed (Expected) then
         return Name & ": page bitmap differs";
      end if;
      return "";
   end Check_Page;

   procedure Expect_Page
     (Name          : String;
      Data, Globals : Jpeglib.Streams.Byte_Array;
      Expected      : Enc.Image;
      Kind          : JBIG2.Organisation := JBIG2.Embedded;
      Opts          : JBIG2.Options := (others => <>))
   is
      Problem : constant String := Check_Page (Name, Data, Globals, Expected, Kind, Opts);
   begin
      Assert (Problem = "", Problem);
   end Expect_Page;

   --  T.88 Annex H.2, encoder side: the 256 decisions give the coded bytes.
   procedure Test_Encoder_Annex_H2 (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Decisions : constant Jpeglib.Streams.Byte_Array :=
        [16#00#, 16#02#, 16#00#, 16#51#, 16#00#, 16#00#, 16#00#, 16#C0#, 16#03#, 16#52#, 16#87#, 16#2A#, 16#AA#,
         16#AA#, 16#AA#, 16#AA#, 16#82#, 16#C0#, 16#20#, 16#00#, 16#FC#, 16#D7#, 16#9E#, 16#F6#, 16#BF#, 16#7F#,
         16#ED#, 16#90#, 16#4F#, 16#46#, 16#A3#, 16#BF#];
      Coded : constant Jpeglib.Streams.Byte_Array :=
        [16#84#, 16#C7#, 16#3B#, 16#FC#, 16#E1#, 16#A1#, 16#43#, 16#04#, 16#02#, 16#20#, 16#00#, 16#00#, 16#41#,
         16#0D#, 16#BB#, 16#86#, 16#F4#, 16#31#, 16#7F#, 16#FF#, 16#88#, 16#FF#, 16#37#, 16#47#, 16#1A#, 16#DB#,
         16#6A#, 16#DF#, 16#FF#, 16#AC#];
      E       : Enc.MQ_Encoder;
      Context : Enc.Context;
   begin
      Enc.Init (E);
      for B of Decisions loop
         for K in reverse 0 .. 7 loop
            Enc.Encode (E, Context, Natural (B) / 2 ** K mod 2);
         end loop;
      end loop;
      Assert (Enc.To_Array (Enc.Finish (E)) = Coded, "the test MQ encoder reproduces T.88 Annex H.2");
   end Test_Encoder_Annex_H2;

   --  The Table B.1 to B.15 codes as printed equal the B.3 assignment from
   --  their prefix lengths: checks the encoder's transcription and B.3.
   procedure Test_Standard_Tables (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      for N in 1 .. 15 loop
         declare
            Printed  : constant Enc.Table := Enc.Standard (N);
            Assigned : Enc.Table := Printed;
         begin
            Enc.Assign (Assigned);
            for K in Printed.Lines.First_Index .. Printed.Lines.Last_Index loop
               Assert (Printed.Lines (K).Code = Assigned.Lines (K).Code,
                       "Table B." & N'Image & " line" & K'Image & " code");
            end loop;
         end;
      end loop;
   end Test_Standard_Tables;

   procedure Test_Known_Answers (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      use Ada.Strings.Unbounded;
      Problems : Unbounded_String;
      Count    : Natural := 0;
   begin
      for Item of Cases.All_Cases loop
         declare
            Problem : constant String :=
              Check_Page (To_String (Item.Name), Enc.To_Array (Item.Data), Enc.To_Array (Item.Globals),
                          Item.Expected);
         begin
            if Problem /= "" then
               Count := Count + 1;
               Append (Problems, Problem & "; ");
            end if;
         end;
      end loop;
      Assert (Count = 0, Count'Image & " cases fail: " & To_String (Problems));
   end Test_Known_Answers;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("JBIG2 decoder");
   end Name;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Test_Encoder_Annex_H2'Access, "test encoder: MQ coder reproduces T.88 Annex H.2");
      Register_Routine (T, Test_Standard_Tables'Access, "test encoder: Tables B.1-B.15 follow B.3");
      Register_Routine (T, Test_Known_Answers'Access, "known-answer streams from the test encoder");
   end Register_Tests;

end Jpeglib_Testing.Test_JBIG2;
