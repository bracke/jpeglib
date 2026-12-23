with AUnit.Assertions;
with Jpeglib.Decoding;
with Jpeglib.Encoding;
with Jpeglib.Errors;
with Jpeglib.Images;
with Jpeglib.Internal.Colors;
with Jpeglib.Internal.JBIG2_Arith;
with Jpeglib.Internal.JBIG2_Support;
with Jpeglib.JBIG2;
with Jpeglib.Limits;
with Jpeglib.Results;
with Jpeglib.Streams;

package body Jpeglib_Testing.Test_Limits_Fixes is
   use AUnit.Assertions;
   use type Jpeglib.Byte;
   use type Jpeglib.Image_Width;
   use type Jpeglib.Image_Height;
   use type Jpeglib.Streams.Byte_Array;
   use type Jpeglib.Errors.Error_Code;

   package JD renames Jpeglib.Decoding;
   package JE renames Jpeglib.Encoding;

   Width  : constant := 64;
   Height : constant := 48;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("enforced limits and corrected outputs");
   end Name;

   type Encoded (Last : Natural) is record
      Data : aliased Jpeglib.Streams.Byte_Array (1 .. Last);
   end record;

   Exif_Payload : aliased constant Jpeglib.Streams.Byte_Array := [16#45#, 16#78#, 16#69#, 16#66#, 0, 0, 1, 2];

   --  A Width x Height picture: pure red when Red, else a gradient; RGB_24 unless Components is 1.
   function Encode
     (Progressive : JE.Progressive_Script := JE.No_Progressive;
      Components  : Positive := 3;
      Red         : Boolean := False;
      With_Exif   : Boolean := False) return Encoded
   is
      Input   : aliased Jpeglib.Streams.Byte_Array := [1 .. Width * Height * Components => 0];
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 65_536 => 0];
      Target  : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Coder   : JE.Encoder;
      Outcome : Jpeglib.Results.Result;
   begin
      for K in Input'Range loop
         Input (K) :=
           (if Red then (if (K - 1) mod Components = 0 then 255 else 0)
            else Jpeglib.Byte ((K * 7) mod 256));
      end loop;
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      JE.Initialize (Coder, Target'Access, (Quality => 95, Progressive => Progressive, others => <>));
      if With_Exif then
         Outcome := JE.Add_Metadata_Segment (Coder, 16#E1#, Exif_Payload'Access);
         Assert (Jpeglib.Results.Succeeded (Outcome), "add metadata");
      end if;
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
         return (Last => Last, Data => Storage (1 .. Last));
      end;
   end Encode;

   --  Decodes Item into a view of Format under Bounds and Opts; Pixels gets the output.
   procedure Decode
     (Item    : Encoded;
      Format  : Jpeglib.Images.Pixel_Format;
      Opts    : JD.Options;
      Bounds  : Jpeglib.Limits.Limit_Set;
      Header  : out Jpeglib.Results.Result;
      Image   : out Jpeglib.Results.Result;
      Pixels  : out Jpeglib.Streams.Byte_Array)
   is
      Data    : aliased constant Jpeglib.Streams.Byte_Array := Item.Data;
      Source  : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      Bytes   : constant Natural := Natural (Jpeglib.Images.Bytes_Per_Pixel (Format));
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. Width * Height * Bytes => 0];
      View    : Jpeglib.Images.Mutable_Image_View :=
        (Descriptor => (Width => Width, Height => Height, Format => Format,
                        Stride => Jpeglib.Row_Stride (Width * Bytes),
                        Accessible_Bytes => Jpeglib.Byte_Count (Width * Height * Bytes)),
         Storage => Storage'Unchecked_Access);
   begin
      Jpeglib.Streams.Open (Source, Data'Unchecked_Access);
      JD.Initialize (Decoder, Source'Access, Opts, Bounds);
      Header := JD.Read_Header (Decoder);
      if Jpeglib.Results.Succeeded (Header) then
         Image := JD.Decode_Image (Decoder, View);
      else
         Image := Header;
      end if;
      Pixels := Storage (Pixels'Range);
   end Decode;

   function Code (Item : Jpeglib.Results.Result) return Jpeglib.Errors.Error_Code is
     (if Jpeglib.Results.Succeeded (Item) then Jpeglib.Errors.No_Error else Item.First_Error.Code);

   --  The SOS markers of a stream.
   function Scan_Count (Item : Encoded) return Natural is
      Count : Natural := 0;
   begin
      for K in Item.Data'First .. Item.Data'Last - 1 loop
         if Item.Data (K) = 16#FF# and then Item.Data (K + 1) = 16#DA# then
            Count := Count + 1;
         end if;
      end loop;
      return Count;
   end Scan_Count;

   procedure Width_And_Height_Limits (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Item    : constant Encoded := Encode;
      Pixels  : Jpeglib.Streams.Byte_Array (1 .. Width * Height * 3);
      Header  : Jpeglib.Results.Result;
      Image   : Jpeglib.Results.Result;
      Bounds  : Jpeglib.Limits.Limit_Set := Jpeglib.Limits.Default_Limits;
   begin
      Bounds.Max_Width := Width;
      Bounds.Max_Height := Height;
      Decode (Item, Jpeglib.Images.RGB_24, (others => <>), Bounds, Header, Image, Pixels);
      Assert (Jpeglib.Results.Succeeded (Image), "exactly at the width and height limits");
      Bounds.Max_Width := Width - 1;
      Decode (Item, Jpeglib.Images.RGB_24, (others => <>), Bounds, Header, Image, Pixels);
      Assert (Code (Header) = Jpeglib.Errors.Pixel_Count_Exceeded,
              "one column over Max_Width: " & Code (Header)'Image);
      Bounds.Max_Width := Width;
      Bounds.Max_Height := Height - 1;
      Decode (Item, Jpeglib.Images.RGB_24, (others => <>), Bounds, Header, Image, Pixels);
      Assert (Code (Header) = Jpeglib.Errors.Pixel_Count_Exceeded,
              "one row over Max_Height: " & Code (Header)'Image);
   end Width_And_Height_Limits;

   procedure Scan_Limit (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Item    : constant Encoded := Encode (Progressive => JE.Balanced_Progressive);
      Scans   : constant Natural := Scan_Count (Item);
      Pixels  : Jpeglib.Streams.Byte_Array (1 .. Width * Height * 3);
      Header  : Jpeglib.Results.Result;
      Image   : Jpeglib.Results.Result;
      Bounds  : Jpeglib.Limits.Limit_Set := Jpeglib.Limits.Default_Limits;
   begin
      Assert (Scans > 2, "a progressive stream has several scans:" & Scans'Image);
      Bounds.Max_Scans := Jpeglib.Scan_Number (Scans);
      Decode (Item, Jpeglib.Images.RGB_24, (others => <>), Bounds, Header, Image, Pixels);
      Assert (Jpeglib.Results.Succeeded (Image), "exactly at Max_Scans: " & Code (Image)'Image);
      Bounds.Max_Scans := Jpeglib.Scan_Number (Scans - 1);
      Decode (Item, Jpeglib.Images.RGB_24, (others => <>), Bounds, Header, Image, Pixels);
      Assert (Jpeglib.Results.Succeeded (Header), "the first scan is within the limit");
      Assert (Code (Image) = Jpeglib.Errors.Metadata_Limit_Exceeded,
              "one scan over Max_Scans: " & Code (Image)'Image);
      Bounds.Max_Scans := 0;
      Decode (Item, Jpeglib.Images.RGB_24, (others => <>), Bounds, Header, Image, Pixels);
      Assert (Code (Header) = Jpeglib.Errors.Metadata_Limit_Exceeded, "no scan allowed: " & Code (Header)'Image);
   end Scan_Limit;

   procedure Output_Format_Must_Match (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Item    : constant Encoded := Encode;
      Pixels  : Jpeglib.Streams.Byte_Array (1 .. Width * Height);
      Header  : Jpeglib.Results.Result;
      Image   : Jpeglib.Results.Result;
   begin
      Decode (Item, Jpeglib.Images.Gray_8, (others => <>), Jpeglib.Limits.Default_Limits, Header, Image, Pixels);
      Assert (Code (Image) = Jpeglib.Errors.Invalid_State,
              "a Gray_8 view with Output_Format RGB_24: " & Code (Image)'Image);
      Decode (Item, Jpeglib.Images.Gray_8, (Output_Format => Jpeglib.Images.Gray_8, others => <>),
              Jpeglib.Limits.Default_Limits, Header, Image, Pixels);
      Assert (Jpeglib.Results.Succeeded (Image), "matching formats decode");
   end Output_Format_Must_Match;

   procedure Grey_Output_Is_Luminance (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Item    : constant Encoded := Encode (Red => True);
      Grey    : Jpeglib.Streams.Byte_Array (1 .. Width * Height);
      Header  : Jpeglib.Results.Result;
      Image   : Jpeglib.Results.Result;
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 2 => 0];
      View    : Jpeglib.Images.Mutable_Image_View :=
        ((Width => 1, Height => 1, Format => Jpeglib.Images.Gray_Alpha_16, Stride => 2, Accessible_Bytes => 2),
         Storage'Unchecked_Access);
      Plain   : aliased Jpeglib.Streams.Byte_Array := [1 => 0];
      Plain_View : Jpeglib.Images.Mutable_Image_View :=
        ((Width => 1, Height => 1, Format => Jpeglib.Images.Gray_8, Stride => 1, Accessible_Bytes => 1),
         Plain'Unchecked_Access);
   begin
      --  A red picture decoded to grey is its luminance (about 76), not its red channel (255).
      Decode (Item, Jpeglib.Images.Gray_8, (Output_Format => Jpeglib.Images.Gray_8, others => <>),
              Jpeglib.Limits.Default_Limits, Header, Image, Grey);
      Assert (Jpeglib.Results.Succeeded (Image), "decode a colour image to grey");
      for K in Grey'Range loop
         Assert (Grey (K) in 70 .. 82, "red decoded to grey is its luminance:" & Grey (K)'Image);
      end loop;
      --  The writers: RGB gives T.871 luma, YCbCr gives its own Y, grey stays exact.
      Jpeglib.Internal.Colors.Write_RGB (View, 0, 0, 200, 100, 50, Alpha => 9);
      Assert (Storage (1) = 124 and then Storage (2) = 9, "RGB to grey:" & Storage (1)'Image);
      Jpeglib.Internal.Colors.Write_YCbCr (View, 0, 0, 90, 200, 40, Alpha => 9);
      Assert (Storage (1) = 90, "YCbCr to grey is Y:" & Storage (1)'Image);
      Jpeglib.Internal.Colors.Write_RGB (Plain_View, 0, 0, 200, 100, 50);
      Assert (Plain (1) = 124, "RGB to Gray_8:" & Plain (1)'Image);
      Jpeglib.Internal.Colors.Write_CMYK (Plain_View, 0, 0, 55, 155, 205, 0);
      Assert (Plain (1) = 124, "CMYK to Gray_8 is the luminance of its RGB:" & Plain (1)'Image);
      Jpeglib.Internal.Colors.Write_YCbCr (Plain_View, 0, 0, 90, 200, 40);
      Assert (Plain (1) = 90, "YCbCr to Gray_8 is Y:" & Plain (1)'Image);
      Jpeglib.Internal.Colors.Write_RGB (View, 0, 0, 37, 37, 37, Alpha => 9);
      Assert (Storage (1) = 37, "grey RGB stays exact:" & Storage (1)'Image);
   end Grey_Output_Is_Luminance;

   procedure Metadata_Follows_JFIF (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Item : constant Encoded := Encode (With_Exif => True);
      APP0_Length : Natural;
   begin
      Assert (Item.Data (1) = 16#FF# and then Item.Data (2) = 16#D8#, "SOI first");
      Assert (Item.Data (3) = 16#FF# and then Item.Data (4) = 16#E0#
              and then Item.Data (7 .. 11) = [16#4A#, 16#46#, 16#49#, 16#46#, 0],
              "the JFIF APP0 directly follows SOI");
      APP0_Length := Natural (Item.Data (5)) * 256 + Natural (Item.Data (6));
      Assert (Item.Data (5 + APP0_Length) = 16#FF# and then Item.Data (6 + APP0_Length) = 16#E1#,
              "the caller's APP1 follows the JFIF APP0");
      Assert (Item.Data (9 + APP0_Length .. 8 + APP0_Length + Exif_Payload'Length) = Exif_Payload,
              "the APP1 payload is written unchanged");
   end Metadata_Follows_JFIF;

   procedure Raw_Sample_Out_Of_Range (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Storage : constant Jpeglib.Streams.Byte_Array_Access := new Jpeglib.Streams.Byte_Array'[16#0F#, 16#FF#,
                                                                                              16#FF#, 16#FF#];
      View    : constant JD.Raw_Component_View :=
        (Width => 2, Height => 1, Stride => 4, Accessible_Bytes => 4, Storage => Storage);
      Result  : JD.Raw_Sample_Result;
   begin
      Assert (JD.Raw_Sample_At (View, 0, 0, 12) = 4_095, "4095 is read");
      Assert (JD.Raw_Sample_At (View, 0, 1, 12) = 0, "a stored 65535 reads as zero instead of raising");
      Result := JD.Try_Raw_Sample_At (View, 0, 1, 12);
      Assert (Code (Result.Outcome) = Jpeglib.Errors.Invalid_State and then Result.Sample = 0,
              "Try_Raw_Sample_At reports a stored 65535: " & Code (Result.Outcome)'Image);
      Result := JD.Try_Raw_Sample_At (View, 0, 0, 12);
      Assert (Jpeglib.Results.Succeeded (Result.Outcome) and then Result.Sample = 4_095, "Try reads 4095");
   end Raw_Sample_Out_Of_Range;

   procedure JBIG2_Saved_Contexts_Return_Memory (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      package Support renames Jpeglib.Internal.JBIG2_Support;
      package Arith renames Jpeglib.Internal.JBIG2_Arith;
      Data  : constant Jpeglib.Streams.Const_Byte_Array_Access :=
        new Jpeglib.Streams.Byte_Array'[1 .. 16 => 0];
      Opts  : Jpeglib.JBIG2.Options;
      S     : Support.Session;
      C     : Arith.Coder;
      Saved : Arith.Saved_Contexts;
      Room  : constant := (Arith.Generic_Contexts + Arith.Refinement_Contexts) * 8;
   begin
      --  Room for exactly one copy: a second Save fits only if Free returned the first.
      Opts.Max_Working_Bytes := Room;
      Support.Start (S, Opts);
      Arith.Start (S, C, Data, Data'First, Data'Last);
      for Round in 1 .. 3 loop
         Arith.Save (S, C, Saved);
         Arith.Free (S, Saved);
      end loop;
      begin
         Arith.Save (S, C, Saved);
         Arith.Save (S, C, Saved);
         Assert (False, "two copies at once exceed Max_Working_Bytes");
      exception
         when Support.Decode_Failure =>
            Assert (Support.Error_Of (S).Code = Jpeglib.Errors.Output_Limit_Exceeded, "the limit is reported");
      end;
      Arith.Free (S, Saved);
   exception
      when Support.Decode_Failure =>
         Assert (False, "saved contexts were not returned: " & Support.Error_Of (S).Code'Image);
   end JBIG2_Saved_Contexts_Return_Memory;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Width_And_Height_Limits'Access, "limits.decode_width_height");
      Register_Routine (T, Scan_Limit'Access, "limits.decode_scans");
      Register_Routine (T, Output_Format_Must_Match'Access, "limits.decode_output_format");
      Register_Routine (T, Grey_Output_Is_Luminance'Access, "colors.grey_output_luminance");
      Register_Routine (T, Metadata_Follows_JFIF'Access, "encoder.metadata_after_jfif");
      Register_Routine (T, Raw_Sample_Out_Of_Range'Access, "decoder.raw_sample_out_of_range");
      Register_Routine (T, JBIG2_Saved_Contexts_Return_Memory'Access, "jbig2.saved_contexts_memory");
   end Register_Tests;
end Jpeglib_Testing.Test_Limits_Fixes;
