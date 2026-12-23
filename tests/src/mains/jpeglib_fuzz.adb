with Ada.Command_Line;
with Ada.Exceptions;
with Ada.Strings.Unbounded;
with Ada.Text_IO;

with Jpeglib.Decoding;
with Jpeglib.Encoding;
with Jpeglib.Errors;
with Jpeglib.Images;
with Jpeglib.JPEG2000;
with Jpeglib.JBIG2;
with Jpeglib.Results;
with Jpeglib.Streams;

with Interfaces;
with Jpeglib_Testing.J2K_Writer;
with Jpeglib_Testing.JBIG2_Cases;
with Jpeglib_Testing.JBIG2_Encoder;
with Jpeglib_Tools;

procedure Jpeglib_Fuzz is
   use type Jpeglib.Byte_Count;
   use type Jpeglib.Errors.Error_Code;

   Failures : Natural := 0;
   Cases_Run : Natural := 0;

   type Prefix_Array is array (Positive range <>) of Natural;

   procedure Fail (Label : String; Message : String) is
   begin
      Failures := Failures + 1;
      Ada.Text_IO.Put_Line (Ada.Text_IO.Standard_Error, "jpeglib_fuzz: " & Label & ": " & Message);
   end Fail;

   procedure Fuzz_Header
     (Label : String;
      Data : Jpeglib.Streams.Byte_Array;
      Should_Succeed : Boolean := False)
   is
      Copy : aliased constant Jpeglib.Streams.Byte_Array := Data;
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : Jpeglib.Decoding.Decoder;
      Outcome : Jpeglib.Results.Result;
   begin
      Cases_Run := Cases_Run + 1;
      Jpeglib.Streams.Open (Source, Copy'Unchecked_Access);
      Jpeglib.Decoding.Initialize (Decoder, Source'Access);
      Outcome := Jpeglib.Decoding.Read_Header (Decoder);

      if Should_Succeed and then not Jpeglib.Results.Succeeded (Outcome) then
         Fail (Label, "header rejected valid input");
      elsif not Should_Succeed and then Jpeglib.Results.Succeeded (Outcome) then
         Fail (Label, "malformed header unexpectedly succeeded");
      elsif not Should_Succeed and then Outcome.First_Error.Code = Jpeglib.Errors.No_Error then
         Fail (Label, "malformed header failed without an error code");
      end if;
   exception
      when Error : others =>
         Fail (Label, "raised " & Ada.Exceptions.Exception_Name (Error));
   end Fuzz_Header;

   procedure Fuzz_Image
     (Label : String;
      Data : Jpeglib.Streams.Byte_Array;
      Should_Succeed : Boolean := False;
      Width : Jpeglib.Image_Width := 16;
      Height : Jpeglib.Image_Height := 16)
   is
      Copy : aliased constant Jpeglib.Streams.Byte_Array := Data;
      Output_Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 16 * 16 * 3 => 0];
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : Jpeglib.Decoding.Decoder;
      Output : Jpeglib.Images.Mutable_Image_View :=
        (Descriptor =>
           (Width => Width,
            Height => Height,
            Format => Jpeglib.Images.RGB_24,
            Stride => Jpeglib.Row_Stride (Natural (Width) * 3),
            Accessible_Bytes => Jpeglib.Byte_Count (Width) * Jpeglib.Byte_Count (Height) * 3),
         Storage => Output_Storage'Unchecked_Access);
      Outcome : Jpeglib.Results.Result;
   begin
      Cases_Run := Cases_Run + 1;
      Jpeglib.Streams.Open (Source, Copy'Unchecked_Access);
      Jpeglib.Decoding.Initialize
        (Decoder,
         Source'Access,
         (Output_Format => Jpeglib.Images.RGB_24, others => <>));
      Outcome := Jpeglib.Decoding.Decode_Image (Decoder, Output);

      if Should_Succeed and then not Jpeglib.Results.Succeeded (Outcome) then
         Fail (Label, "image decode rejected valid input");
      elsif not Should_Succeed and then Jpeglib.Results.Succeeded (Outcome) then
         Fail (Label, "malformed image unexpectedly decoded");
      elsif not Should_Succeed and then Outcome.First_Error.Code = Jpeglib.Errors.No_Error then
         Fail (Label, "malformed image failed without an error code");
      end if;
   exception
      when Error : others =>
         Fail (Label, "raised " & Ada.Exceptions.Exception_Name (Error));
   end Fuzz_Image;

   procedure Generate_Valid_JPEG
     (Label : String;
      Options : Jpeglib.Encoding.Options;
      Storage : aliased in out Jpeglib.Streams.Byte_Array;
      Last : out Natural)
   is
      Input_Storage : aliased Jpeglib.Streams.Byte_Array :=
        [255, 0, 0,
         0, 255, 0,
         0, 0, 255,
         255, 255, 255];
      Destination : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Encoder : Jpeglib.Encoding.Encoder;
      Input : constant Jpeglib.Images.Image_View :=
        (Descriptor =>
           (Width => 2,
            Height => 2,
            Format => Jpeglib.Images.RGB_24,
            Stride => 6,
            Accessible_Bytes => 12),
         Storage => Input_Storage'Unchecked_Access);
      Outcome : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Destination, Storage'Unchecked_Access);
      Jpeglib.Encoding.Initialize (Encoder, Destination'Access, Options);
      Outcome := Jpeglib.Encoding.Encode_Image (Encoder, Input);
      if not Jpeglib.Results.Succeeded (Outcome) then
         Fail (Label, "valid JPEG seed generation failed");
         Last := 0;
      else
         Last := Natural (Jpeglib.Streams.Offset (Destination));
      end if;
   exception
      when Error : others =>
         Fail (Label, "raised " & Ada.Exceptions.Exception_Name (Error));
         Last := 0;
   end Generate_Valid_JPEG;

   procedure Run_Generated_Seed
     (Label : String;
      Options : Jpeglib.Encoding.Options)
   is
      Seed_Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 8192 => 0];
      Seed_Last : Natural := 0;
   begin
      Generate_Valid_JPEG (Label & "-generation", Options, Seed_Storage, Seed_Last);
      if Seed_Last > 0 then
         Fuzz_Header (Label & "-header", Seed_Storage (1 .. Seed_Last), Should_Succeed => True);
         Fuzz_Image
           (Label & "-image",
            Seed_Storage (1 .. Seed_Last),
            Should_Succeed => True,
            Width => 2,
            Height => 2);

         declare
            Prefixes : constant Prefix_Array :=
              [1, 2, 3, 7, 16, 32, Natural'Max (1, Seed_Last / 2), Natural'Max (1, Seed_Last - 2)];
         begin
            for Prefix of Prefixes loop
               if Prefix < Seed_Last then
                  Fuzz_Image
                    (Label & "-prefix-" & Natural'Image (Prefix),
                     Seed_Storage (1 .. Prefix));
               end if;
            end loop;
         end;
      end if;
   end Run_Generated_Seed;

   --  JPEG 2000: decode, expecting success for Should_Succeed and otherwise
   --  any clean failure; never an exception or an internal invariant failure.
   --  With Reduce > 0 the reduced header and a reduced decode.
   procedure Fuzz_JPEG2000
     (Label : String; Data : Jpeglib.Streams.Byte_Array; Should_Succeed : Boolean := False; Reduce : Natural := 0)
   is
      use type Jpeglib.JPEG2000.Sample_Count;
      Opts    : constant Jpeglib.JPEG2000.Options :=
        (Max_Samples => 2 ** 16, Max_Working_Bytes => 2 ** 24, Reduce => Reduce, others => <>);
      Info    : Jpeglib.JPEG2000.Header_Info;
      Outcome : Jpeglib.Results.Result;
   begin
      Cases_Run := Cases_Run + 1;
      if Reduce = 0 then
         Jpeglib.JPEG2000.Read_Header (Data, Opts, Info, Outcome);
      else
         Jpeglib.JPEG2000.Read_Reduced_Header (Data, Opts, Info, Outcome);
      end if;
      if Jpeglib.Results.Succeeded (Outcome) then
         declare
            Output : Jpeglib.JPEG2000.Wide_Sample_Array
              (1 .. Jpeglib.JPEG2000.Sample_Count'Max (1, Jpeglib.JPEG2000.Required_Length (Info)));
         begin
            Jpeglib.JPEG2000.Decode_Wide (Data, Opts, Output, Info, Outcome);
         end;
      end if;
      if Should_Succeed and then not Jpeglib.Results.Succeeded (Outcome) then
         Fail (Label, "valid JPEG 2000 input rejected");
      elsif Outcome.First_Error.Code = Jpeglib.Errors.Internal_Invariant_Failed then
         Fail (Label, "internal invariant failed");
      elsif not Jpeglib.Results.Succeeded (Outcome) and then Outcome.First_Error.Code = Jpeglib.Errors.No_Error then
         Fail (Label, "failed without an error code");
      end if;
   exception
      when Error : others =>
         Fail (Label, "raised " & Ada.Exceptions.Exception_Name (Error));
   end Fuzz_JPEG2000;

   --  Mutates a test-encoder codestream (and its JP2 wrapping) deterministically.
   procedure Run_JPEG2000_Seed (Label : String; P : Jpeglib_Testing.J2K_Writer.Params) is
      package W renames Jpeglib_Testing.J2K_Writer;
      use type Interfaces.Unsigned_32;
      use type Interfaces.Integer_64;
      use type Jpeglib.Byte;
      use type Jpeglib.Streams.Byte_Array;
      Code  : constant Jpeglib.Streams.Byte_Array := W.Encode (P, W.Test_Image (P, 7));
      File  : constant Jpeglib.Streams.Byte_Array := W.JP2 (P, Code, W.Colour_Enumerated (16));
      --  A JPX file (ISO/IEC 15444-2 Annex M): reader requirements, two colr
      --  boxes, a layer header with a colour group and an Opacity box, and
      --  the codestream in two fragments of one Media Data box.
      function Text (S : String) return Jpeglib.Streams.Byte_Array is
        ([for C of S => Jpeglib.Byte (Character'Pos (C))]);
      Prefix : constant Jpeglib.Streams.Byte_Array :=
        W.Signature & W.Box ("ftyp", Text ("jpx ") & W.U32 (0) & Text ("jpx jp2 "))
        & W.Box ("rreq", W.U8 (1) & W.U8 (16#80#) & W.U8 (16#80#) & W.U16 (1) & W.U16 (13) & W.U8 (16#80#)
                 & W.U16 (0))
        & W.Box ("jp2h", W.Image_Header (P) & W.Box ("colr", W.U8 (4) & W.U8 (1) & W.U8 (1) & (1 .. 16 => 7))
                 & W.Colour_Enumerated (16))
        & W.Box ("jplh", W.Box ("cgrp", W.Colour_Enumerated (17)) & W.Box ("opct", W.U8 (0)));
      Half  : constant Natural := Code'Length / 2;
      Base  : constant Interfaces.Integer_64 := Interfaces.Integer_64 (Prefix'Length + 46 + 8);
      JPX   : constant Jpeglib.Streams.Byte_Array :=
        Prefix
        & W.Box ("ftbl", W.Box ("flst", W.U16 (2)
                                & W.U32 (0) & W.U32 (Base) & W.U32 (Interfaces.Integer_64 (Half)) & W.U16 (0)
                                & W.U32 (0) & W.U32 (Base + Interfaces.Integer_64 (Half))
                                & W.U32 (Interfaces.Integer_64 (Code'Length - Half)) & W.U16 (0)))
        & W.Box ("mdat", Code);
      State : Interfaces.Unsigned_32 := 16#9E37_79B9#;
      function Next return Natural is
      begin
         State := State xor Interfaces.Shift_Left (State, 13);
         State := State xor Interfaces.Shift_Right (State, 17);
         State := State xor Interfaces.Shift_Left (State, 5);
         return Natural (State mod 2 ** 30);
      end Next;
   begin
      Fuzz_JPEG2000 (Label & "-valid", Code, Should_Succeed => True);
      Fuzz_JPEG2000 (Label & "-jp2", File, Should_Succeed => True);
      Fuzz_JPEG2000 (Label & "-jpx", JPX, Should_Succeed => True);
      Fuzz_JPEG2000 (Label & "-jpx-reduce", JPX, Should_Succeed => True, Reduce => 1);
      for Reduce in 1 .. P.Levels loop
         Fuzz_JPEG2000 (Label & "-reduce-" & Natural'Image (Reduce), File, Should_Succeed => True, Reduce => Reduce);
      end loop;
      for Prefix in 0 .. Code'Length - 1 loop
         Fuzz_JPEG2000 (Label & "-prefix-" & Natural'Image (Prefix), Code (Code'First .. Code'First + Prefix - 1));
      end loop;
      for Round in 1 .. 400 loop
         declare
            Data : Jpeglib.Streams.Byte_Array :=
              (case Round mod 3 is when 0 => Code, when 1 => File, when others => JPX);
         begin
            for Change in 1 .. 1 + Next mod 3 loop
               declare
                  Where : constant Positive := Data'First + Next mod Data'Length;
               begin
                  Data (Where) := (case Next mod 3 is
                                     when 0 => Jpeglib.Byte (Next mod 256),
                                     when 1 => Data (Where) xor 16#FF#,
                                     when others => 16#FF#);
               end;
            end loop;
            Fuzz_JPEG2000 (Label & "-mutation-" & Natural'Image (Round), Data, Reduce => Round mod 3);
         end;
      end loop;
   end Run_JPEG2000_Seed;

   function JPEG2000_Seed (Variant : Natural) return Jpeglib_Testing.J2K_Writer.Params is
      P : Jpeglib_Testing.J2K_Writer.Params;
   begin
      P.Width := 21;
      P.Height := 17;
      case Variant is
         when 1 =>
            P.Components := 3;
            P.MCT := True;
            P.Style := 63;
            P.Layers := 3;
            P.SOP := True;
            P.EPH := True;
         when 2 =>
            P.Components := 2;
            P.Comp (2).XR := 2;
            P.Comp (2).ROI := True;
            P.Packed := Jpeglib_Testing.J2K_Writer.PPM_Headers;
            P.Tile_W := 8;
            P.Tile_H := 8;
            P.Order := Jpeglib_Testing.J2K_Writer.CPRL;
         when others =>
            P.Packed := Jpeglib_Testing.J2K_Writer.PPT_Headers;
            P.Parts_Per_Tile := 2;
            P.Interleave_Parts := True;
            P.Tile_W := 12;
            P.Tile_H := 10;
            P.Extra_Markers := True;
            P.Changes := 1;
            P.Change_Table (1) := (RS => 0, CS => 0, LYE => 1, RE => 3, CE => 1,
                                   Order => Jpeglib_Testing.J2K_Writer.RPCL);
      end case;
      return P;
   end JPEG2000_Seed;

   One_Byte : constant Jpeglib.Streams.Byte_Array := [1 => 16#FF#];
   Not_JPEG : constant Jpeglib.Streams.Byte_Array := [16#00#, 16#11#, 16#22#, 16#33#];
   SOI_Only : constant Jpeglib.Streams.Byte_Array := [16#FF#, 16#D8#];
   Truncated_APP0 : constant Jpeglib.Streams.Byte_Array :=
     [16#FF#, 16#D8#, 16#FF#, 16#E0#, 16#00#, 16#10#, 16#4A#, 16#46#];
   Bad_DQT_Zero : constant Jpeglib.Streams.Byte_Array :=
     [16#FF#, 16#D8#, 16#FF#, 16#DB#, 16#00#, 16#43#, 16#00#,
      16#00#, 16#00#, 16#00#, 16#00#, 16#00#, 16#00#, 16#00#];
   Bad_Segment_Length_One : constant Jpeglib.Streams.Byte_Array :=
     [16#FF#, 16#D8#, 16#FF#, 16#E1#, 16#00#, 16#01#];
   Truncated_DHT : constant Jpeglib.Streams.Byte_Array :=
     [16#FF#, 16#D8#, 16#FF#, 16#C4#, 16#00#, 16#1F#, 16#00#, 0, 1, 2];
   Invalid_Progressive_SOS : constant Jpeglib.Streams.Byte_Array :=
     [16#FF#, 16#D8#,
      16#FF#, 16#C2#, 0, 11, 8, 0, 8, 0, 8, 1, 1, 16#11#, 0,
      16#FF#, 16#DA#, 0, 8, 1, 1, 0, 1, 0, 0];
   Unsupported_Advanced_SOF : constant Jpeglib.Streams.Byte_Array :=
     [16#FF#, 16#D8#,
      16#FF#, 16#CB#,
      0, 11,
      8, 0, 8, 0, 8, 1,
      1, 16#11#, 0];
   --  JBIG2: every known-answer stream of the test encoder (and its
   --  globals) with deterministic damage: truncations, overwritten bytes
   --  and zeroed or saturated length fields. Every decode must end in a
   --  result, never an exception and never an internal invariant failure.
   procedure Fuzz_JBIG2 is
      use type Jpeglib.Byte;
      Limits : constant Jpeglib.JBIG2.Options :=
        (Max_Page_Pixels => 30_000_000, Max_Region_Pixels => 30_000_000, Max_Symbols => 10_000,
         Max_Symbol_Instances => 10_000, Max_Segments => 1_000, Max_Table_Lines => 1_000, Max_Patterns => 1_000,
         Max_Aggregation_Instances => 1_000, Max_Working_Bytes => 128 * 1024 * 1024,
         Max_Pixel_Operations => 100_000_000, others => <>);
      State : Long_Long_Integer := 16#2545_F491#;

      function Next (Bound : Positive) return Natural is
      begin
         State := (State * 1_103_515_245 + 12_345) mod 2 ** 31;
         return Natural ((State / 65_536) mod Long_Long_Integer (Bound));
      end Next;

      procedure Run (Label : String; Data, Globals : Jpeglib.Streams.Byte_Array) is
         Info   : Jpeglib.JBIG2.Page_Info;
         Result : Jpeglib.Results.Result;
         Height : Natural;
      begin
         Cases_Run := Cases_Run + 1;
         Jpeglib.JBIG2.Read_Page_Info (Data, Globals, Limits, Info, Result);
         if Jpeglib.Results.Succeeded (Result) then
            declare
               Output : Jpeglib.Streams.Byte_Array (1 .. Natural (Jpeglib.JBIG2.Required_Length (Info)));
            begin
               Jpeglib.JBIG2.Decode (Data, Globals, Limits, Info, Output, Height, Result);
            end;
         end if;
         if not Jpeglib.Results.Succeeded (Result)
           and then Result.First_Error.Code in Jpeglib.Errors.No_Error | Jpeglib.Errors.Internal_Invariant_Failed
         then
            Fail (Label, "failed with " & Result.First_Error.Code'Image);
         end if;
      exception
         when E : others =>
            Fail (Label, "raised " & Ada.Exceptions.Exception_Information (E));
      end Run;
   begin
      for Item of Jpeglib_Testing.JBIG2_Cases.All_Cases loop
         declare
            Name    : constant String := Ada.Strings.Unbounded.To_String (Item.Name);
            Data    : constant Jpeglib.Streams.Byte_Array := Jpeglib_Testing.JBIG2_Encoder.To_Array (Item.Data);
            Globals : constant Jpeglib.Streams.Byte_Array := Jpeglib_Testing.JBIG2_Encoder.To_Array (Item.Globals);
         begin
            Run ("jbig2 " & Name, Data, Globals);
            for Round in 1 .. 100 loop
               declare
                  Changed : Jpeglib.Streams.Byte_Array := Data;
                  Cut     : constant Natural := Next (Data'Length + 1);
               begin
                  for Count in 1 .. 1 + Next (4) loop
                     declare
                        K : constant Positive := Changed'First + Next (Changed'Length);
                     begin
                        Changed (K) := (case Next (4) is
                                          when 0 => 0, when 1 => 16#FF#,
                                          when 2 => Changed (K) xor 2 ** Next (8),
                                          when others => Jpeglib.Byte (Next (256)));
                     end;
                  end loop;
                  Run ("jbig2 " & Name & " round" & Round'Image, Changed, Globals);
                  Run ("jbig2 " & Name & " cut" & Cut'Image, Data (Data'First .. Data'First + Cut - 1), Globals);
                  if Globals'Length > 0 then
                     declare
                        Damaged : Jpeglib.Streams.Byte_Array := Globals;
                        K       : constant Positive := Damaged'First + Next (Damaged'Length);
                     begin
                        Damaged (K) := Jpeglib.Byte (Next (256));
                        Run ("jbig2 " & Name & " globals round" & Round'Image, Data, Damaged);
                     end;
                  end if;
               end;
            end loop;
         end;
      end loop;
   end Fuzz_JBIG2;

begin
   Fuzz_Header ("one-byte", One_Byte);
   Fuzz_Header ("not-jpeg", Not_JPEG);
   Fuzz_Header ("soi-only", SOI_Only);
   Fuzz_Header ("truncated-app0", Truncated_APP0);
   Fuzz_Header ("bad-dqt-zero", Bad_DQT_Zero);
   Fuzz_Header ("bad-segment-length-one", Bad_Segment_Length_One);
   Fuzz_Header ("truncated-dht", Truncated_DHT);
   Fuzz_Header ("invalid-progressive-sos", Invalid_Progressive_SOS);
   Fuzz_Header ("unsupported-advanced-sof", Unsupported_Advanced_SOF);
   Fuzz_Image ("not-jpeg-image", Not_JPEG);
   Fuzz_Image ("soi-only-image", SOI_Only);

   Run_Generated_Seed
     ("valid-generated-baseline",
      (Quality => 100, Subsampling => Jpeglib.Encoding.Subsampling_420, others => <>));
   Run_Generated_Seed
     ("valid-generated-restart",
      (Quality => 100, Restart => 1, Subsampling => Jpeglib.Encoding.Subsampling_444, others => <>));
   Run_Generated_Seed
     ("valid-generated-progressive",
      (Quality => 100,
       Progressive => Jpeglib.Encoding.Balanced_Progressive,
       Subsampling => Jpeglib.Encoding.Subsampling_444,
       others => <>));
   Run_Generated_Seed
     ("valid-generated-arithmetic",
      (Quality => 100,
       Mode => Jpeglib.Encoding.Arithmetic_Sequential_DCT,
       Subsampling => Jpeglib.Encoding.Subsampling_444,
       others => <>));
   Run_Generated_Seed
     ("valid-generated-arithmetic-progressive",
      (Quality => 100,
       Mode => Jpeglib.Encoding.Arithmetic_Sequential_DCT,
       Progressive => Jpeglib.Encoding.Balanced_Progressive,
       Subsampling => Jpeglib.Encoding.Subsampling_444,
       others => <>));
   Run_Generated_Seed
     ("valid-generated-lossless",
      (Mode => Jpeglib.Encoding.Lossless_Huffman,
       Lossless_Predictor => 1,
       others => <>));
   Run_Generated_Seed
     ("valid-generated-arithmetic-lossless",
      (Mode => Jpeglib.Encoding.Arithmetic_Lossless,
       Lossless_Predictor => 1,
       others => <>));
   Fuzz_JBIG2;

   for Variant in 1 .. 3 loop
      Run_JPEG2000_Seed ("jpeg2000-seed-" & Natural'Image (Variant), JPEG2000_Seed (Variant));
   end loop;
   Fuzz_JPEG2000 ("jpeg2000-not-jpeg", Not_JPEG);
   Fuzz_JPEG2000 ("jpeg2000-one-byte", One_Byte);

   if Failures = 0 then
      Ada.Text_IO.Put_Line ("jpeglib_fuzz: " & Natural'Image (Cases_Run) & " deterministic cases passed");
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Success);
   else
      Ada.Text_IO.Put_Line
        (Ada.Text_IO.Standard_Error,
         "jpeglib_fuzz: " & Natural'Image (Failures) & " failure(s) across " & Natural'Image (Cases_Run) & " cases");
      Ada.Command_Line.Set_Exit_Status
        (Ada.Command_Line.Exit_Status (Jpeglib_Tools.Code (Jpeglib_Tools.Test_Failure)));
   end if;
end Jpeglib_Fuzz;
