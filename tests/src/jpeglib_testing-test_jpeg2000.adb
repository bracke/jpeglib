with Ada.Exceptions;
with Ada.Unchecked_Deallocation;
with AUnit.Assertions;
with Interfaces;
with Jpeglib.Errors;
with Jpeglib.JPEG2000;
with Jpeglib.Results;
with Jpeglib.Streams;
with Jpeglib_Testing.Fixtures;
with Jpeglib_Testing.J2K_Cases;
with Jpeglib_Testing.J2K_Writer;
with Project_Tools.Files;

package body Jpeglib_Testing.Test_JPEG2000 is

   use AUnit.Assertions;
   use type Interfaces.Integer_32;
   use type Interfaces.Integer_64;
   use type Interfaces.Unsigned_32;
   use type Jpeglib.Byte;
   use type Jpeglib.Byte_Count;
   use type Jpeglib.Errors.Error_Code;
   use type Jpeglib.Streams.Byte_Array;

   package J renames Jpeglib.JPEG2000;
   package W renames Jpeglib_Testing.J2K_Writer;
   package Cases renames Jpeglib_Testing.J2K_Cases;
   package Errors renames Jpeglib.Errors;

   use type J.Sample_Count;
   use type J.Channel_Count;
   use type J.Dimension;
   use type J.Precision_Bits;
   use type J.Subsampling_Factor;
   use type J.Colour_Method;
   use type J.Channel_Type;
   use type J.Container_Kind;

   subtype Bytes is Jpeglib.Streams.Byte_Array;
   type Wide_Access is access J.Wide_Sample_Array;
   procedure Free is new Ada.Unchecked_Deallocation (J.Wide_Sample_Array, Wide_Access);

   function Code_Of (R : Jpeglib.Results.Result) return Errors.Error_Code is (R.First_Error.Code);

   function Directory return String is
     (Project_Tools.Files.Join (Jpeglib_Testing.Fixtures.Project_Root, "tests/fixtures/jpeg2000"));

   function Load (Name : String) return Bytes is
      Text : constant String := Project_Tools.Files.Read_Raw_File (Project_Tools.Files.Join (Directory, Name));
      Data : Bytes (1 .. Text'Length);
   begin
      for K in Data'Range loop
         Data (K) := Jpeglib.Byte (Character'Pos (Text (Text'First + K - 1)));
      end loop;
      return Data;
   end Load;

   --  Decodes Data whole; Output is null when the decode failed.
   procedure Decode_All
     (Data   : Bytes;
      Opts   : J.Options;
      Info   : out J.Header_Info;
      Output : out Wide_Access;
      Result : out Jpeglib.Results.Result)
   is
   begin
      Output := null;
      J.Read_Header (Data, Opts, Info, Result);
      if not Jpeglib.Results.Succeeded (Result) then
         return;
      end if;
      Output := new J.Wide_Sample_Array (1 .. J.Sample_Count'Max (1, J.Required_Length (Info)));
      J.Decode_Wide (Data, Opts, Output.all, Info, Result);
      if not Jpeglib.Results.Succeeded (Result) then
         Free (Output);
      end if;
   end Decode_All;

   function Describe (R : Jpeglib.Results.Result) return String is
     (Errors.Error_Code'Image (R.First_Error.Code) & " at" & R.First_Error.Context.Source'Image
      & " detail" & R.First_Error.Context.Detail'Image);

   --  Decodes and compares with the samples the test encoder coded.
   procedure Check_Lossless (Label : String; Data : Bytes; P : W.Params; Source : W.Sample_Array) is
      Info   : J.Header_Info;
      Output : Wide_Access;
      Result : Jpeglib.Results.Result;
   begin
      Decode_All (Data, (others => <>), Info, Output, Result);
      Assert (Jpeglib.Results.Succeeded (Result), Label & ": " & Describe (Result));
      Assert (Natural (Info.Channels) = P.Components, Label & ": channel count");
      Assert (J.Required_Length (Info) = J.Sample_Count (Source'Length), Label & ": sample count");
      for C in 1 .. P.Components loop
         declare
            Ch : constant J.Channel_Info := Info.Channel (J.Channel_Index (C));
         begin
            Assert (Natural (Ch.Width) = W.Component_Width (P, C)
                    and then Natural (Ch.Height) = W.Component_Height (P, C), Label & ": grid of channel" & C'Image);
            Assert (Natural (Ch.Precision) = P.Comp (C).Precision and then Ch.Signed = P.Comp (C).Signed,
                    Label & ": precision of channel" & C'Image);
            Assert (Natural (Ch.X_Subsampling) = P.Comp (C).XR and then Natural (Ch.Y_Subsampling) = P.Comp (C).YR,
                    Label & ": sub-sampling of channel" & C'Image);
         end;
      end loop;
      for K in Source'Range loop
         if Output (J.Sample_Index (K)) /= Source (K) then
            declare
               Got : constant Interfaces.Integer_64 := Output (J.Sample_Index (K));
            begin
               Free (Output);
               Assert (False, Label & ": sample" & K'Image & " is" & Got'Image & ", coded" & Source (K)'Image);
            end;
         end if;
      end loop;
      Free (Output);
   end Check_Lossless;

   --  External encoder fixtures --------------------------------------------

   type Oracle_Format is (Interleaved_8, Interleaved_16_LE, Planar_8);

   type Text is access constant String;
   type Bytes_Access is access constant Bytes;

   type External is record
      Name      : Text;
      Oracle    : Text;
      Format    : Oracle_Format;
      Tolerance : Interfaces.Integer_64;
      Channels  : J.Channel_Count;
      Container : J.Container_Kind;
   end record;

   function "+" (S : String) return Text is (new String'(S));

   Externals : constant array (Positive range <>) of External :=
     [(+"pillow-gray-53-lrcp.j2k", +"pillow-gray-53-lrcp.oracle.gray", Interleaved_8, 0, 1, J.Raw_Codestream),
      (+"pillow-rgb-53-rpcl-tiles.j2k", +"pillow-rgb-53-rpcl-tiles.oracle.rgb", Interleaved_8, 0, 3,
       J.Raw_Codestream),
      (+"pillow-rgb-97-pcrl-layers.jp2", +"pillow-rgb-97-pcrl-layers.oracle.rgb", Interleaved_8, 1, 3, J.JP2_File),
      (+"pillow-rgba-53-cprl.jp2", +"pillow-rgba-53-cprl.oracle.rgba", Interleaved_8, 0, 4, J.JP2_File),
      (+"pillow-rgb-53-rlcp-plt.j2k", +"pillow-rgb-53-rlcp-plt.oracle.rgb", Interleaved_8, 0, 3, J.Raw_Codestream),
      (+"ffmpeg-yuv420-53-sop-eph.jp2", +"ffmpeg-yuv420-53-sop-eph.oracle.yuv", Planar_8, 0, 3, J.JP2_File),
      (+"ffmpeg-gray16-97.jp2", +"ffmpeg-gray16-97.oracle.gray16le", Interleaved_16_LE, 1, 1, J.JP2_File),
      (+"ffmpeg-pal8.jp2", +"ffmpeg-pal8.oracle.rgb", Interleaved_8, 0, 3, J.JP2_File),
      (+"ffmpeg-rgb-53-cprl-tiles.jp2", +"ffmpeg-rgb-53-cprl-tiles.oracle.rgb", Interleaved_8, 0, 3, J.JP2_File),
      (+"ffmpeg-yuv410-53-pcrl.jp2", +"ffmpeg-yuv410-53-pcrl.oracle.yuv", Planar_8, 0, 3, J.JP2_File),
      (+"magick-rgb-rlcp.jp2", +"magick-rgb-rlcp.oracle.rgb", Interleaved_8, 0, 3, J.JP2_File)];

   procedure Check_External (Item : External; Info : out J.Header_Info) is
      Data   : constant Bytes := Load (Item.Name.all);
      Oracle : constant Bytes := Load (Item.Oracle.all);
      Output : Wide_Access;
      Result : Jpeglib.Results.Result;
      Worst  : Interfaces.Integer_64 := 0;
   begin
      Decode_All (Data, (others => <>), Info, Output, Result);
      Assert (Jpeglib.Results.Succeeded (Result), Item.Name.all & ": " & Describe (Result));
      Assert (Info.Channels = Item.Channels, Item.Name.all & ": channel count");
      Assert (Info.Container = Item.Container, Item.Name.all & ": container");
      declare
         N  : constant J.Sample_Count := J.Required_Length (Info);
         Expected : Interfaces.Integer_64;
      begin
         case Item.Format is
            when Interleaved_8 | Interleaved_16_LE =>
               Assert (J.Sample_Count (Oracle'Length)
                       = N * (if Item.Format = Interleaved_8 then 1 else 2), Item.Name.all & ": oracle size");
            when Planar_8 =>
               Assert (J.Sample_Count (Oracle'Length) = N, Item.Name.all & ": oracle size");
         end case;
         for C in 1 .. Info.Channels loop
            for K in 0 .. J.Sample_Count (Info.Channel (C).Width) * J.Sample_Count (Info.Channel (C).Height) - 1 loop
               declare
                  Base : constant J.Sample_Count := J.Channel_Offset (Info, C);
                  Index : J.Sample_Count;
               begin
                  case Item.Format is
                     when Interleaved_8 =>
                        Index := K * J.Sample_Count (Info.Channels) + J.Sample_Count (C - 1);
                        Expected := Interfaces.Integer_64 (Oracle (Positive (Index + 1)));
                     when Interleaved_16_LE =>
                        Index := 2 * K;
                        Expected := Interfaces.Integer_64 (Oracle (Positive (Index + 1)))
                          + 256 * Interfaces.Integer_64 (Oracle (Positive (Index + 2)));
                     when Planar_8 =>
                        Expected := Interfaces.Integer_64 (Oracle (Positive (Base + K + 1)));
                  end case;
                  Worst := Interfaces.Integer_64'Max (Worst, abs (Output (Base + K + 1) - Expected));
               end;
            end loop;
         end loop;
      end;
      Free (Output);
      Assert (Worst <= Item.Tolerance,
              Item.Name.all & ": differs from the oracle by" & Worst'Image & " (allowed" & Item.Tolerance'Image & ")");
   end Check_External;

   procedure Test_External_Oracles (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Info : J.Header_Info;
   begin
      for Item of Externals loop
         Check_External (Item, Info);
      end loop;
   end Test_External_Oracles;

   function Find (Name : String) return External is
   begin
      for Item of Externals loop
         if Item.Name.all = Name then
            return Item;
         end if;
      end loop;
      raise Program_Error with Name;
   end Find;

   procedure Test_External_Headers (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Info : J.Header_Info;
   begin
      --  Palette and component mapping (pclr, cmap): one index component, three channels.
      Check_External (Find ("ffmpeg-pal8.jp2"), Info);
      Assert (Info.Has_Palette and then Info.Components = 1 and then Info.Palette_Entries > 0, "pal8: palette");
      Assert ((for all C in 1 .. Info.Channels => Info.Channel (C).From_Palette
                 and then Natural (Info.Channel (C).Palette_Column) = Natural (C)),
              "pal8: channels come from palette columns 1 .. 3");
      Assert (Info.Colour = J.Enumerated and then Info.Colour_Space = J.Colour_Space_SRGB, "pal8: sRGB");
      --  Channel definitions (cdef): the fourth channel is opacity for the whole image.
      Check_External (Find ("pillow-rgba-53-cprl.jp2"), Info);
      Assert (Info.Channel (4).Kind = J.Opacity_Channel
              and then Info.Channel (4).Association = J.Association_Whole_Image, "rgba: opacity channel");
      Assert ((for all C in 1 .. 3 => Info.Channel (J.Channel_Index (C)).Kind = J.Colour_Channel
                 and then Info.Channel (J.Channel_Index (C)).Association = C), "rgba: colour associations");
      --  sYCC 4:2:0 with SOP and EPH markers.
      Check_External (Find ("ffmpeg-yuv420-53-sop-eph.jp2"), Info);
      Assert (Info.Colour_Space = J.Colour_Space_SYCC, "yuv420: sYCC");
      Assert (Info.Channel (2).X_Subsampling = 2 and then Info.Channel (2).Y_Subsampling = 2
              and then Info.Channel (2).Width = 24 and then Info.Channel (2).Height = 16, "yuv420: chroma grid");
      Check_External (Find ("ffmpeg-yuv410-53-pcrl.jp2"), Info);
      Assert (Info.Channel (3).X_Subsampling = 4 and then Info.Channel (3).Y_Subsampling = 4, "yuv410: factors");
      --  16-bit greyscale with the 9/7 wavelet.
      Check_External (Find ("ffmpeg-gray16-97.jp2"), Info);
      Assert (Info.Colour_Space = J.Colour_Space_Greyscale and then Info.Channel (1).Precision = 16,
              "gray16: greyscale 16-bit");
      --  Raw codestreams carry no colour specification; tiles are counted.
      Check_External (Find ("pillow-rgb-53-rpcl-tiles.j2k"), Info);
      Assert (Info.Colour = J.No_Colour_Specification and then Info.Tiles = 4, "raw: no colr, 4 tiles");
      Assert (Info.X_Offset = 5 and then Info.Y_Offset = 3, "raw: image offset");
   end Test_External_Headers;

   --  Test-encoder codestreams --------------------------------------------

   procedure Test_Writer_Fixtures (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      for Id in Cases.Fixture_Case loop
         declare
            P      : constant W.Params := Cases.Params_For (Id);
            Source : constant W.Sample_Array := W.Test_Image (P, Cases.Seed_For (Id));
            Coded  : constant Bytes := W.Encode (P, Source);
            File   : constant Bytes := Load (Cases.File_Name (Id));
         begin
            Assert (Coded = File, Cases.File_Name (Id) & ": the committed fixture is what the test encoder writes");
            Check_Lossless (Cases.File_Name (Id), File, P, Source);
         end;
      end loop;
   end Test_Writer_Fixtures;

   procedure Check_Case (Id : Cases.Case_Id) is
      P      : constant W.Params := Cases.Params_For (Id);
      Source : constant W.Sample_Array := W.Test_Image (P, Cases.Seed_For (Id));
   begin
      Check_Lossless (Cases.Case_Id'Image (Id), W.Encode (P, Source), P, Source);
   end Check_Case;

   procedure Test_Precision_Range (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      P38    : constant W.Params := Cases.Params_For (Cases.Precision_38_Bit);
      Coded  : constant Bytes := W.Encode (P38, W.Test_Image (P38, Cases.Seed_For (Cases.Precision_38_Bit)));
      Info   : J.Header_Info;
      Result : Jpeglib.Results.Result;
      Narrow : J.Sample_Array (1 .. J.Sample_Count (W.Sample_Count (P38)));
   begin
      Check_Case (Cases.Precision_38_Bit);
      Check_Case (Cases.Signed_20_Bit);
      Check_Case (Cases.Precision_1_Bit);
      --  38-bit samples do not fit Integer_32: Decode refuses, Decode_Wide decodes.
      J.Decode (Coded, (others => <>), Narrow, Info, Result);
      Assert (Code_Of (Result) = Errors.Unsupported_Feature, "38-bit into Integer_32: " & Describe (Result));
      --  20-bit signed samples fit Integer_32.
      declare
         P20    : constant W.Params := Cases.Params_For (Cases.Signed_20_Bit);
         Source : constant W.Sample_Array := W.Test_Image (P20, Cases.Seed_For (Cases.Signed_20_Bit));
         Out32  : J.Sample_Array (1 .. J.Sample_Count (Source'Length));
      begin
         J.Decode (W.Encode (P20, Source), (others => <>), Out32, Info, Result);
         Assert (Jpeglib.Results.Succeeded (Result), "20-bit into Integer_32: " & Describe (Result));
         Assert ((for all K in Source'Range => Interfaces.Integer_64 (Out32 (J.Sample_Index (K))) = Source (K)),
                 "20-bit signed samples");
         Assert ((for some K in Source'Range => Source (K) < 0), "the 20-bit image has negative samples");
      end;
   end Test_Precision_Range;

   procedure Test_Code_Block_Styles (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      --  Each style bit alone, all six, and the bypass/termination interplay over layers,
      --  in several code-block shapes.
      for Style in 0 .. 63 loop
         for Shape in 1 .. 2 loop
            declare
               P : W.Params;
            begin
               P.Width := 23;
               P.Height := 19;
               P.Style := Style;
               P.Layers := 1 + Style mod 3;
               P.Block_W := (if Shape = 1 then 2 else 3);
               P.Block_H := (if Shape = 1 then 4 else 2);
               P.Comp (1).Precision := (if Style mod 2 = 0 then 8 else 12);
               Check_Lossless ("style" & Style'Image & " shape" & Shape'Image,
                               W.Encode (P, W.Test_Image (P, Style + 1)), P, W.Test_Image (P, Style + 1));
            end;
         end loop;
      end loop;
   end Test_Code_Block_Styles;

   procedure Test_Progressions (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      for Order in W.Order_Kind loop
         for Variant in 1 .. 4 loop
            declare
               P : W.Params;
            begin
               P.Width := 33;
               P.Height := 21;
               P.Components := 3;
               P.Order := Order;
               P.Layers := Variant;
               P.Levels := Variant - 1;
               P.SOP := Variant mod 2 = 0;
               P.EPH := Variant >= 3;
               if Variant = 4 then
                  P.Tile_W := 12;
                  P.Tile_H := 9;
                  P.Tile_X0 := 2;
                  P.Tile_Y0 := 1;
                  P.X0 := 4;
                  P.Y0 := 3;
                  P.Comp (2).XR := 2;
                  P.Comp (3).YR := 2;
               end if;
               Check_Lossless (W.Order_Kind'Image (Order) & Variant'Image, W.Encode (P, W.Test_Image (P, Variant)), P,
                               W.Test_Image (P, Variant));
            end;
         end loop;
      end loop;
   end Test_Progressions;

   procedure Test_Packed_Headers_And_Parts (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      for Packed in W.Packing loop
         for Parts in 1 .. 3 loop
            for Interleave in Boolean loop
               declare
                  P : W.Params;
               begin
                  P.Width := 29;
                  P.Height := 26;
                  P.Components := 2;
                  P.Layers := 3;
                  P.Tile_W := 16;
                  P.Tile_H := 16;
                  P.Packed := Packed;
                  P.Parts_Per_Tile := Parts;
                  P.Interleave_Parts := Interleave;
                  P.Extra_Markers := Parts = 2;
                  P.SOP := Interleave;
                  P.EPH := Interleave;
                  Check_Lossless (W.Packing'Image (Packed) & Parts'Image & Interleave'Image,
                                  W.Encode (P, W.Test_Image (P, Parts)), P, W.Test_Image (P, Parts));
               end;
            end loop;
         end loop;
      end loop;
   end Test_Packed_Headers_And_Parts;

   procedure Test_Progression_Changes (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      P : W.Params;
   begin
      Check_Case (Cases.Progression_Changes);
      --  Three POC entries covering the packets in pieces, then a tail.
      P.Width := 31;
      P.Height := 27;
      P.Components := 3;
      P.Layers := 3;
      P.Levels := 2;
      P.Changes := 3;
      P.Change_Table (1) := (RS => 1, CS => 1, LYE => 2, RE => 3, CE => 3, Order => W.CPRL);
      P.Change_Table (2) := (RS => 0, CS => 0, LYE => 3, RE => 2, CE => 2, Order => W.RLCP);
      P.Change_Table (3) := (RS => 0, CS => 0, LYE => 3, RE => 3, CE => 3, Order => W.PCRL);
      Check_Lossless ("three changes", W.Encode (P, W.Test_Image (P, 9)), P, W.Test_Image (P, 9));
   end Test_Progression_Changes;

   procedure Test_Region_Of_Interest (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      P : W.Params;
   begin
      Check_Case (Cases.Region_Of_Interest);
      P.Width := 27;
      P.Height := 22;
      P.Components := 3;
      P.Comp (2).ROI := True;
      P.Comp (3).ROI := True;
      P.Comp (3).Precision := 10;
      P.Style := 1 + 32;
      P.Layers := 2;
      Check_Lossless ("ROI on two components", W.Encode (P, W.Test_Image (P, 4)), P, W.Test_Image (P, 4));
   end Test_Region_Of_Interest;

   procedure Test_Geometry (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      Check_Case (Cases.Mixed_Subsampling_Signed);
      Check_Case (Cases.Single_Level_Zero);
      Check_Case (Cases.MCT_Markers_Offsets);
      --  Odd sizes and offsets on every grid parity, 1x1 to small images, up to 5 levels.
      for Size in 1 .. 9 loop
         for Offset in 0 .. 3 loop
            declare
               P : W.Params;
            begin
               P.Width := Size * 3 - 2;
               P.Height := Size + Offset;
               P.X0 := Offset * 3;
               P.Y0 := Offset;
               P.Levels := Natural'Min (5, Size / 2 + Offset);
               P.Components := 1 + Offset mod 3;
               P.MCT := P.Components = 3;
               if Offset = 3 then
                  P.Comp (1).XR := 3;
                  P.Comp (1).YR := 2;
               end if;
               Check_Lossless ("size" & Size'Image & " offset" & Offset'Image,
                               W.Encode (P, W.Test_Image (P, Size)), P, W.Test_Image (P, Size));
            end;
         end loop;
      end loop;
   end Test_Geometry;

   --  JP2 boxes -------------------------------------------------------------

   Gray : constant W.Params := Cases.Params_For (Cases.Plain_Gray);

   function Gray_Source return W.Sample_Array is (W.Test_Image (Gray, 3));
   function Gray_Code return Bytes is (W.Encode (Gray, Gray_Source));

   procedure Expect (Label : String; Data : Bytes; Code : Errors.Error_Code; Opts : J.Options := (others => <>)) is
      Info   : J.Header_Info;
      Output : Wide_Access;
      Result : Jpeglib.Results.Result;
   begin
      Decode_All (Data, Opts, Info, Output, Result);
      Free (Output);
      Assert (Code_Of (Result) = Code,
              Label & ": expected " & Errors.Error_Code'Image (Code) & ", got " & Describe (Result));
   end Expect;

   procedure Test_JP2_Boxes (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Code   : constant Bytes := Gray_Code;
      Info   : J.Header_Info;
      Result : Jpeglib.Results.Result;
      Header : constant Bytes := W.Image_Header (Gray) & W.Colour_Enumerated (17);
   begin
      --  Plain file, then with an extended-length jp2c, then with a zero (to the end) length.
      Check_Lossless ("jp2", W.JP2 (Gray, Code, W.Colour_Enumerated (17)), Gray, Gray_Source);
      Check_Lossless ("XLBox", W.Signature & W.File_Type & W.Box ("jp2h", Header) & W.Long_Box ("jp2c", Code), Gray,
                      Gray_Source);
      Check_Lossless ("length 0", W.Signature & W.File_Type & W.Box ("jp2h", Header) & W.U32 (0) & W.U8 (106)
                      & W.U8 (112) & W.U8 (50) & W.U8 (99) & Code, Gray, Gray_Source);
      --  Unknown boxes, res, a second colr (ignored) and a JPX brand compatible with jp2.
      Check_Lossless ("extra boxes",
                      W.Signature & W.File_Type ("jpx ") & W.Box ("xml ", [1 .. 5 => 32])
                      & W.Box ("jp2h", Header & W.Colour_Enumerated (16)
                               & W.Box ("res ", W.Box ("resc", [1 .. 10 => 1])))
                      & W.Box ("uuid", [1 .. 16 => 0]) & W.Box ("jp2c", Code), Gray, Gray_Source);
      J.Read_Header (W.JP2 (Gray, Code, W.Colour_Enumerated (17) & W.Colour_Enumerated (16)), (others => <>), Info,
                     Result);
      Assert (Info.Container = J.JP2_File and then Info.Colour_Space = J.Colour_Space_Greyscale, "first colr applies");
      --  Errors.
      Expect ("jp2c before jp2h", W.Signature & W.File_Type & W.Box ("jp2c", Code) & W.Box ("jp2h", Header),
              Errors.Marker_Unexpected);
      Expect ("no jp2h", W.Signature & W.File_Type & W.Box ("jp2c", Code), Errors.Marker_Unexpected);
      Expect ("no jp2c", W.Signature & W.File_Type & W.Box ("jp2h", Header), Errors.Source_Unexpected_EOI);
      Expect ("no ihdr", W.Signature & W.File_Type & W.Box ("jp2h", W.Colour_Enumerated (17)) & W.Box ("jp2c", Code),
              Errors.Frame_Invalid_Definition);
      Expect ("mj2 brand", W.Signature & W.Box ("ftyp", [109, 106, 112, 50, 0, 0, 0, 0, 109, 106, 112, 50])
              & W.Box ("jp2h", Header) & W.Box ("jp2c", Code), Errors.Unsupported_Feature);
      Expect ("bad signature", [0, 0, 0, 12, 106, 80, 32, 32, 13, 10, 135, 11] & W.File_Type, Errors.Marker_Expected);
      Expect ("short box", W.Signature & W.File_Type & W.U32 (4) & W.U8 (106) & W.U8 (112) & W.U8 (50) & W.U8 (104),
              Errors.Segment_Invalid_Length);
      Expect ("box past the end", W.Signature & W.File_Type & W.U32 (1_000) & W.Box ("jp2h", Header),
              Errors.Source_Unexpected_EOI);
      Expect ("compression type", W.Signature & W.File_Type
              & W.Box ("jp2h", W.Box ("ihdr", W.U32 (16) & W.U32 (16) & W.U16 (1) & W.U8 (7) & W.U8 (8) & W.U8 (0)
                                      & W.U8 (0)))
              & W.Box ("jp2c", Code), Errors.Unsupported_Feature);
      Expect ("bad cdef", W.JP2 (Gray, Code, W.Box ("cdef", W.U16 (1) & W.U16 (5) & W.U16 (0) & W.U16 (1))),
              Errors.Table_Invalid_Definition);
      Expect ("palette without cmap",
              W.JP2 (Gray, Code, W.Box ("pclr", W.U16 (2) & W.U8 (1) & W.U8 (7) & W.U8 (0) & W.U8 (255))),
              Errors.Table_Invalid_Definition);
      --  Superboxes nest at most Max_Box_Depth deep.
      declare
         function Nest (Depth : Natural) return Bytes is
           (if Depth = 0 then W.Box ("xml ", [1 => 32]) else W.Box ("asoc", Nest (Depth - 1)));
      begin
         Check_Lossless ("asoc depth 7", W.Signature & W.File_Type & Nest (7) & W.Box ("jp2h", Header)
                         & W.Box ("jp2c", Code), Gray, Gray_Source);
         Expect ("asoc depth 8", W.Signature & W.File_Type & Nest (8) & W.Box ("jp2h", Header) & W.Box ("jp2c", Code),
                 Errors.Metadata_Limit_Exceeded);
         Expect ("asoc depth 3, limit 2", W.Signature & W.File_Type & Nest (3) & W.Box ("jp2h", Header)
                 & W.Box ("jp2c", Code), Errors.Metadata_Limit_Exceeded, (Max_Box_Depth => 2, others => <>));
      end;
   end Test_JP2_Boxes;

   procedure Test_ICC_Profile (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Code    : constant Bytes := Gray_Code;
      Profile : constant Bytes := [for K in 1 .. 300 => Jpeglib.Byte (K mod 251)];
      File    : constant Bytes := W.JP2 (Gray, Code, W.Colour_ICC (Profile));
      Any     : constant Bytes := W.JP2 (Gray, Code, W.Colour_ICC (Profile (1 .. 10), Method => 3));
      Info    : J.Header_Info;
      Result  : Jpeglib.Results.Result;
      Buffer  : Bytes (1 .. 400) := [others => 0];
      Length  : Jpeglib.Byte_Count;
   begin
      Check_Lossless ("ICC", File, Gray, Gray_Source);
      J.Read_Header (File, (others => <>), Info, Result);
      Assert (Info.Colour = J.Restricted_ICC and then Info.ICC_Length = 300, "restricted ICC, 300 bytes");
      J.Copy_ICC_Profile (File, (others => <>), Buffer, Length, Result);
      Assert (Jpeglib.Results.Succeeded (Result) and then Length = 300, "ICC copied: " & Describe (Result));
      Assert (Buffer (1 .. 300) = Profile and then Buffer (301) = 0, "ICC bytes");
      J.Copy_ICC_Profile (File, (others => <>), Buffer (1 .. 299), Length, Result);
      Assert (Code_Of (Result) = Errors.Output_Limit_Exceeded and then Length = 0, "short ICC buffer");
      J.Read_Header (Any, (others => <>), Info, Result);
      Assert (Info.Colour = J.Any_ICC and then Info.ICC_Length = 10, "method 3");
      J.Copy_ICC_Profile (W.JP2 (Gray, Code, W.Colour_Enumerated (16)), (others => <>), Buffer, Length, Result);
      Assert (Code_Of (Result) = Errors.Invalid_State, "no ICC profile: " & Describe (Result));
      J.Copy_ICC_Profile (Code, (others => <>), Buffer, Length, Result);
      Assert (Code_Of (Result) = Errors.Invalid_State, "raw codestream: " & Describe (Result));
   end Test_ICC_Profile;

   procedure Test_Palette_And_Definitions (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Code    : constant Bytes := Gray_Code;
      Source  : constant W.Sample_Array := Gray_Source;
      --  256 entries: an 8-bit unsigned column and a 12-bit signed column.
      function Column_1 (E : Natural) return Natural is ((E * 7 + 3) mod 256);
      function Column_2 (E : Natural) return Integer is ((E * 13) mod 4096 - 2048);
      function Rows return Bytes is
         Result : Bytes (1 .. 256 * 3);
      begin
         for E in 0 .. 255 loop
            Result (E * 3 + 1) := Jpeglib.Byte (Column_1 (E));
            Result (E * 3 + 2) := Jpeglib.Byte (((Column_2 (E) + 65_536) / 256) mod 256);
            Result (E * 3 + 3) := Jpeglib.Byte ((Column_2 (E) + 65_536) mod 256);
         end loop;
         return Result;
      end Rows;
      Palette : constant Bytes := W.Box ("pclr", W.U16 (256) & W.U8 (2) & W.U8 (7) & W.U8 (128 + 11) & Rows);
      --  Channels: column 2, the index component directly, column 1.
      Map     : constant Bytes := W.Box ("cmap", W.U16 (0) & W.U8 (1) & W.U8 (1) & W.U16 (0) & W.U8 (0) & W.U8 (0)
                                         & W.U16 (0) & W.U8 (1) & W.U8 (0));
      Defs    : constant Bytes := W.Box ("cdef", W.U16 (3) & W.U16 (0) & W.U16 (0) & W.U16 (1)
                                         & W.U16 (1) & W.U16 (1) & W.U16 (0)
                                         & W.U16 (2) & W.U16 (65_535) & W.U16 (65_535));
      File    : constant Bytes := W.JP2 (Gray, Code, W.Colour_Enumerated (16) & Palette & Map & Defs);
      Info    : J.Header_Info;
      Output  : Wide_Access;
      Result  : Jpeglib.Results.Result;
      N       : constant J.Sample_Count := J.Sample_Count (Source'Length);
   begin
      Decode_All (File, (others => <>), Info, Output, Result);
      Assert (Jpeglib.Results.Succeeded (Result), "palette: " & Describe (Result));
      Assert (Info.Channels = 3 and then Info.Has_Palette and then Info.Palette_Entries = 256, "palette channels");
      Assert (Info.Channel (1).From_Palette and then Info.Channel (1).Precision = 12 and then Info.Channel (1).Signed,
              "channel 1: 12-bit signed palette column");
      Assert (not Info.Channel (2).From_Palette and then Info.Channel (2).Precision = 8, "channel 2: index component");
      Assert (Info.Channel (3).From_Palette and then not Info.Channel (3).Signed, "channel 3: 8-bit column");
      Assert (Info.Channel (1).Kind = J.Colour_Channel and then Info.Channel (2).Kind = J.Opacity_Channel
              and then Info.Channel (3).Kind = J.Unspecified_Channel
              and then Info.Channel (3).Association = J.Association_None, "cdef types");
      Assert (J.Required_Length (Info) = 3 * N and then J.Channel_Offset (Info, 3) = 2 * N, "layout");
      for K in Source'Range loop
         declare
            E : constant Natural := Natural (Source (K));
            I : constant J.Sample_Index := J.Sample_Index (K);
         begin
            Assert (Output (I) = Interfaces.Integer_64 (Column_2 (E)) and then Output (N + I) = Source (K)
                    and then Output (2 * N + I) = Interfaces.Integer_64 (Column_1 (E)), "palette sample" & K'Image);
         end;
      end loop;
      Free (Output);
      Expect ("cmap column out of range",
              W.JP2 (Gray, Code, Palette & W.Box ("cmap", W.U16 (0) & W.U8 (1) & W.U8 (2))),
              Errors.Table_Invalid_Definition);
      Expect ("cmap component out of range",
              W.JP2 (Gray, Code, Palette & W.Box ("cmap", W.U16 (1) & W.U8 (1) & W.U8 (0))),
              Errors.Table_Invalid_Definition);
      Expect ("pclr truncated", W.JP2 (Gray, Code, W.Box ("pclr", W.U16 (256) & W.U8 (1) & W.U8 (7) & [1 .. 10 => 0])
              & W.Box ("cmap", W.U16 (0) & W.U8 (1) & W.U8 (0))), Errors.Segment_Invalid_Length);
   end Test_Palette_And_Definitions;

   --  Malformed input -------------------------------------------------------

   --  Decodes Data, which may be anything: no exception, no internal error.
   procedure Survive (Label : String; Data : Bytes; Opts : J.Options := (others => <>)) is
      Info   : J.Header_Info;
      Output : Wide_Access;
      Result : Jpeglib.Results.Result;
   begin
      Decode_All (Data, Opts, Info, Output, Result);
      Free (Output);
      Assert (Code_Of (Result) /= Errors.Internal_Invariant_Failed, Label & ": internal invariant failed");
   exception
      when E : others =>
         Assert (False, Label & ": raised " & Ada.Exceptions.Exception_Information (E));
   end Survive;

   procedure Test_Truncation (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Inputs : constant array (1 .. 4) of Bytes_Access :=
        [new Bytes'(Load (Cases.File_Name (Cases.MCT_Markers_Offsets))),
         new Bytes'(Load (Cases.File_Name (Cases.PPT_Interleaved_Parts))),
         new Bytes'(Load (Cases.File_Name (Cases.PPM_Tiles))),
         new Bytes'(Load ("ffmpeg-pal8.jp2"))];
   begin
      for Data of Inputs loop
         for Length in 0 .. Data'Length - 1 loop
            Survive ("prefix" & Length'Image, Data (Data'First .. Data'First + Length - 1));
         end loop;
      end loop;
      --  A codestream cut inside its main header (SOC, SIZ, COD, QCD: 71 bytes) fails.
      declare
         Code : constant Bytes := Gray_Code;
      begin
         Assert (Code (72 .. 73) = [16#FF#, 16#90#], "the first SOT follows the 71-byte main header");
         for Length in 0 .. 70 loop
            Expect_Failure : declare
               Info   : J.Header_Info;
               Result : Jpeglib.Results.Result;
            begin
               J.Read_Header (Code (1 .. Length), (others => <>), Info, Result);
               Assert (not Jpeglib.Results.Succeeded (Result), "main header cut at" & Length'Image);
            end Expect_Failure;
         end loop;
      end;
   end Test_Truncation;

   procedure Test_Corruption (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      State : Interfaces.Unsigned_32 := 16#1234_5678#;
      function Next return Natural is
      begin
         State := State xor Interfaces.Shift_Left (State, 13);
         State := State xor Interfaces.Shift_Right (State, 17);
         State := State xor Interfaces.Shift_Left (State, 5);
         return Natural (State mod 2 ** 30);
      end Next;
      Names : constant array (1 .. 6) of Text :=
        [+"pillow-rgb-53-rpcl-tiles.j2k", +"ffmpeg-yuv420-53-sop-eph.jp2", +"ffmpeg-pal8.jp2",
         +Cases.File_Name (Cases.All_Styles_Layers), +Cases.File_Name (Cases.PPM_Tiles),
         +Cases.File_Name (Cases.Region_Of_Interest)];
      Small : constant J.Options := (Max_Samples => 2 ** 16, Max_Working_Bytes => 2 ** 24, others => <>);
   begin
      for Name of Names loop
         declare
            Original : constant Bytes := Load (Name.all);
         begin
            for Round in 1 .. 300 loop
               declare
                  Data : Bytes := Original;
               begin
                  for Change in 1 .. 1 + Next mod 4 loop
                     declare
                        Where : constant Positive := Data'First + Next mod Data'Length;
                     begin
                        case Next mod 4 is
                           when 0 => Data (Where) := Jpeglib.Byte (Next mod 256);
                           when 1 => Data (Where) := Data (Where) xor Jpeglib.Byte (2 ** (Next mod 8));
                           when 2 => Data (Where) := 16#FF#;
                           when others => Data (Where) := 0;
                        end case;
                     end;
                  end loop;
                  Survive (Name.all & " round" & Round'Image, Data, Small);
               end;
            end loop;
         end;
      end loop;
   end Test_Corruption;

   --  Replaces the bytes at Offset (1-based) of Data.
   function Patch (Data : Bytes; Offset : Positive; Value : Bytes) return Bytes is
      Result : Bytes := Data;
   begin
      Result (Offset .. Offset + Value'Length - 1) := Value;
      return Result;
   end Patch;

   procedure Test_Marker_Errors (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Code : constant Bytes := Gray_Code;
      --  SIZ starts at byte 3: FF51, Lsiz, Rsiz (7), Xsiz (9), Ysiz (13), XOsiz (17), YOsiz (21),
      --  XTsiz (25), YTsiz (29), XTOsiz (33), YTOsiz (37), Csiz (41), Ssiz (43), XRsiz (44), YRsiz (45);
      --  COD follows at byte 46: FF52, Lcod, Scod (50), SGcod (51 ..), SPcod: levels at 55.
   begin
      Assert (Code (3 .. 4) = [16#FF#, 16#51#] and then Code (46 .. 47) = [16#FF#, 16#52#], "marker layout");
      Expect ("not a codestream", [1, 2, 3, 4, 5], Errors.Marker_Expected);
      Expect ("empty", [1 .. 0 => 0], Errors.Source_Unexpected_EOI);
      Expect ("Part 2 Rsiz", Patch (Code, 7, [16#80#, 0]), Errors.Unsupported_Feature);
      Expect ("zero width", Patch (Code, 9, [0, 0, 0, 0]), Errors.Frame_Invalid_Definition);
      Expect ("offset past the size", Patch (Code, 17, [0, 0, 1, 0]), Errors.Frame_Invalid_Definition);
      Expect ("huge image", Patch (Patch (Code, 9, [16#FF#, 16#FF#, 16#FF#, 16#FF#]), 13, [16#FF#, 16#FF#, 16#FF#,
              16#FF#]), Errors.Pixel_Count_Exceeded);
      Expect ("zero tile", Patch (Code, 25, [0, 0, 0, 0]), Errors.Frame_Invalid_Definition);
      Expect ("tile origin past the image", Patch (Code, 33, [0, 0, 1, 0]), Errors.Frame_Invalid_Definition);
      Expect ("too many tiles", Patch (Patch (Patch (Code, 9, [0, 1, 0, 0]), 25, [0, 0, 0, 1]), 29, [0, 0, 0, 1]),
              Errors.Pixel_Count_Exceeded);
      Expect ("zero components", Patch (Code, 41, [0, 0]), Errors.Frame_Invalid_Definition);
      Expect ("SIZ length mismatch", Patch (Code, 5, [0, 42]), Errors.Segment_Invalid_Length);
      Expect ("precision 39", Patch (Code, 43, [38]), Errors.Frame_Invalid_Definition);
      Expect ("zero sub-sampling", Patch (Code, 44, [0]), Errors.Frame_Invalid_Definition);
      Expect ("33 levels", Patch (Code, 55, [33]), Errors.Scan_Invalid_Definition);
      Expect ("unknown progression", Patch (Code, 51, [5]), Errors.Scan_Invalid_Definition);
      Expect ("zero layers", Patch (Code, 52, [0, 0]), Errors.Scan_Invalid_Definition);
      Expect ("code-block too large", Patch (Code, 56, [9, 9]), Errors.Scan_Invalid_Definition);
      Expect ("no EOC, no tiles", Code (1 .. 46 + 14) & [16#FF#, 16#D9#], Errors.Source_Unexpected_EOI);
   end Test_Marker_Errors;

   --  Limits, caller storage and cancellation ------------------------------

   procedure Test_Limits (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      P : constant W.Params := Cases.Params_For (Cases.PPT_Interleaved_Parts);   --  2 components, 2 layers, 6 tiles
      Code : constant Bytes := W.Encode (P, W.Test_Image (P, 1));
      Samples : constant J.Sample_Count := J.Sample_Count (W.Sample_Count (P));
   begin
      Expect ("components", Code, Errors.Pixel_Count_Exceeded, (Max_Components => 1, others => <>));
      Expect ("samples", Code, Errors.Pixel_Count_Exceeded, (Max_Samples => Samples - 1, others => <>));
      Expect ("tiles", Code, Errors.Pixel_Count_Exceeded, (Max_Tiles => 5, others => <>));
      Expect ("layers", Code, Errors.Pixel_Count_Exceeded, (Max_Layers => 1, others => <>));
      Expect ("code-blocks", Code, Errors.Pixel_Count_Exceeded, (Max_Code_Blocks => 3, others => <>));
      Expect ("precincts", Code, Errors.Pixel_Count_Exceeded, (Max_Precincts => 2, others => <>));
      Expect ("packets", Code, Errors.Pixel_Count_Exceeded, (Max_Packets => 5, others => <>));
      Expect ("working memory", Code, Errors.Output_Limit_Exceeded, (Max_Working_Bytes => 1_000, others => <>));
      Expect ("exactly at the limits", Code, Errors.No_Error,
              (Max_Components => 2, Max_Samples => Samples, Max_Tiles => 6, Max_Layers => 2, others => <>));
   end Test_Limits;

   procedure Test_Caller_Storage (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      P      : constant W.Params := Cases.Params_For (Cases.Mixed_Subsampling_Signed);
      Source : constant W.Sample_Array := W.Test_Image (P, 1);
      Code   : constant Bytes := W.Encode (P, Source);
      N      : constant J.Sample_Count := J.Sample_Count (Source'Length);
      Info   : J.Header_Info;
      Result : Jpeglib.Results.Result;
      Short  : J.Sample_Array (1 .. N - 1) := [others => 7];
      Offset : J.Sample_Array (11 .. N + 10);
   begin
      J.Read_Header (Code, (others => <>), Info, Result);
      Assert (J.Required_Length (Info) = N, "required length");
      Assert (J.Channel_Offset (Info, 1) = 0
              and then J.Channel_Offset (Info, 2) = J.Sample_Count (Info.Channel (1).Width * Info.Channel (1).Height),
              "channel offsets");
      J.Decode (Code, (others => <>), Short, Info, Result);
      Assert (Code_Of (Result) = Errors.Output_Limit_Exceeded, "short output: " & Describe (Result));
      Assert ((for all V of Short => V = 7), "nothing written into short output");
      J.Decode (Code, (others => <>), Offset, Info, Result);
      Assert (Jpeglib.Results.Succeeded (Result), "output not starting at 1: " & Describe (Result));
      Assert ((for all K in Source'Range => Interfaces.Integer_64 (Offset (J.Sample_Index (K) + 10)) = Source (K)),
              "samples in an offset output array");
   end Test_Caller_Storage;

   Calls   : Natural := 0;
   Stop_At : Natural := 0;

   function Count_Calls return Boolean is
   begin
      Calls := Calls + 1;
      return Stop_At = 0 or else Calls < Stop_At;
   end Count_Calls;

   procedure Test_Cancellation (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      P      : W.Params := Cases.Params_For (Cases.PPM_Tiles);
      Opts   : constant J.Options := (Continue => Count_Calls'Access, others => <>);
      Total  : Natural;
   begin
      P.Width := 300;   --  more than 4,096 bytes of codestream
      P.Height := 40;
      declare
         Code   : constant Bytes := W.Encode (P, W.Test_Image (P, 2));
         Info   : J.Header_Info;
         Output : Wide_Access;
         Result : Jpeglib.Results.Result;
      begin
         Assert (Code'Length > 8_192, "the codestream spans several polling intervals");
         Calls := 0;
         Stop_At := 0;
         Decode_All (Code, Opts, Info, Output, Result);
         Free (Output);
         Assert (Jpeglib.Results.Succeeded (Result), "uncancelled decode: " & Describe (Result));
         Total := Calls;
         --  At least once per output row of each component and per 4,096 input bytes.
         Assert (Total >= 2 * P.Height + Code'Length / 4_096, "Continue called" & Total'Image & " times");
         for Stop in 1 .. Total loop
            Calls := 0;
            Stop_At := Stop;
            Decode_All (Code, Opts, Info, Output, Result);
            Free (Output);
            Assert (Code_Of (Result) = Errors.Operation_Cancelled,
                    "cancel at call" & Stop'Image & ": " & Describe (Result));
            Assert (Calls = Stop, "no call after cancellation at" & Stop'Image);
         end loop;
      end;
      Stop_At := 0;
   end Test_Cancellation;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("JPEG 2000 Part 1 decoder");
   end Name;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Test_External_Oracles'Access, "OpenJPEG, ffmpeg and ImageMagick fixtures match oracles");
      Register_Routine (T, Test_External_Headers'Access, "palette, cdef, sYCC, sub-sampling, raw codestream headers");
      Register_Routine (T, Test_Writer_Fixtures'Access, "test-encoder fixtures are reproducible and decode losslessly");
      Register_Routine (T, Test_Precision_Range'Access, "precision 1 to 38 bits, signed, Integer_32 refusal");
      Register_Routine (T, Test_Code_Block_Styles'Access, "all 64 code-block style combinations");
      Register_Routine (T, Test_Progressions'Access, "five progression orders, layers, levels, SOP/EPH, tiles");
      Register_Routine (T, Test_Packed_Headers_And_Parts'Access, "PPM, PPT, tile-parts, TLM/PLT/CRG/COM");
      Register_Routine (T, Test_Progression_Changes'Access, "POC progression order changes");
      Register_Routine (T, Test_Region_Of_Interest'Access, "RGN max-shift region of interest");
      Register_Routine (T, Test_Geometry'Access, "odd sizes, offsets, sub-sampling and RCT");
      Register_Routine (T, Test_JP2_Boxes'Access, "JP2 boxes: XLBox, length 0, brands, depth, errors");
      Register_Routine (T, Test_ICC_Profile'Access, "colr ICC profiles and Copy_ICC_Profile");
      Register_Routine (T, Test_Palette_And_Definitions'Access, "pclr, cmap and cdef applied to the output");
      Register_Routine (T, Test_Truncation'Access, "every truncation fails cleanly");
      Register_Routine (T, Test_Corruption'Access, "corrupted bytes fail cleanly");
      Register_Routine (T, Test_Marker_Errors'Access, "invalid marker segment values");
      Register_Routine (T, Test_Limits'Access, "each Options limit");
      Register_Routine (T, Test_Caller_Storage'Access, "Required_Length, Channel_Offset, short output");
      Register_Routine (T, Test_Cancellation'Access, "cancellation at every Continue call");
   end Register_Tests;

end Jpeglib_Testing.Test_JPEG2000;
