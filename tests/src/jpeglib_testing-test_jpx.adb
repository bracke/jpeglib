with Ada.Containers.Vectors;
with Ada.Exceptions;
with Ada.Unchecked_Deallocation;
with AUnit.Assertions;
with Interfaces;
with Jpeglib.Errors;
with Jpeglib.JPEG2000;
with Jpeglib.Results;
with Jpeglib.Streams;
with Jpeglib_Testing.Fixtures;
with Jpeglib_Testing.J2K_Writer;
with Project_Tools.Files;

package body Jpeglib_Testing.Test_JPX is

   use AUnit.Assertions;
   use type Interfaces.Integer_64;
   use type Interfaces.Unsigned_32;
   use type Jpeglib.Byte;
   use type Jpeglib.Errors.Error_Code;
   use type Jpeglib.Streams.Byte_Array;

   package J renames Jpeglib.JPEG2000;
   package W renames Jpeglib_Testing.J2K_Writer;
   package Errors renames Jpeglib.Errors;

   use type J.Sample_Count;
   use type J.Channel_Count;
   use type J.Dimension;
   use type J.Colour_Method;
   use type J.Channel_Type;
   use type J.Opacity_Kind;
   use type J.Precision_Bits;
   use type J.Container_Kind;
   use type J.Colour_Parameter_Array;
   use type J.Wide_Sample_Array;
   use type Jpeglib.Byte_Count;

   subtype Bytes is Jpeglib.Streams.Byte_Array;
   subtype Int64 is Interfaces.Integer_64;
   type Wide_Access is access J.Wide_Sample_Array;
   procedure Free is new Ada.Unchecked_Deallocation (J.Wide_Sample_Array, Wide_Access);

   package Byte_Vectors is new Ada.Containers.Vectors (Positive, Jpeglib.Byte);

   function To_Bytes (V : Byte_Vectors.Vector) return Bytes is
      Result : Bytes (1 .. Natural (V.Length));
   begin
      for K in Result'Range loop
         Result (K) := V.Element (K);
      end loop;
      return Result;
   end To_Bytes;

   procedure Append (V : in out Byte_Vectors.Vector; B : Bytes) is
   begin
      for X of B loop
         V.Append (X);
      end loop;
   end Append;

   function Describe (R : Jpeglib.Results.Result) return String is
     (Errors.Error_Code'Image (R.First_Error.Code) & " at" & R.First_Error.Context.Source'Image
      & " detail" & R.First_Error.Context.Detail'Image);

   function Load (Name : String) return Bytes is
      Text : constant String := Project_Tools.Files.Read_Raw_File
        (Project_Tools.Files.Join (Jpeglib_Testing.Fixtures.Project_Root, "tests/fixtures/jpeg2000/" & Name));
      Data : Bytes (1 .. Text'Length);
   begin
      for K in Data'Range loop
         Data (K) := Jpeglib.Byte (Character'Pos (Text (Text'First + K - 1)));
      end loop;
      return Data;
   end Load;

   function Str (S : String) return Bytes is
      Result : Bytes (1 .. S'Length);
   begin
      for K in S'Range loop
         Result (K - S'First + 1) := Jpeglib.Byte (Character'Pos (S (K)));
      end loop;
      return Result;
   end Str;

   function Box (Kind : String; Content : Bytes) return Bytes is (W.Box (Kind, Content));
   function U8 (V : Int64) return Bytes renames W.U8;
   function U16 (V : Int64) return Bytes renames W.U16;
   function U32 (V : Int64) return Bytes renames W.U32;

   --  Signature, then a File Type box with Brand and the compatibility
   --  list Compat (four characters each).
   function Head (Brand : String := "jpx "; Compat : String := "jpx jp2 ") return Bytes is
     (W.Signature & Box ("ftyp", Str (Brand) & U32 (0) & Str (Compat)));

   --  A Reader Requirements box: ML 1, one standard feature (5, an
   --  unrestricted Part 1 codestream), no vendor feature.
   function Requirements return Bytes is
     (Box ("rreq", U8 (1) & U8 (16#80#) & U8 (16#80#) & U16 (1) & U16 (5) & U8 (16#80#) & U16 (0)));

   function Colour (Method, Prec, Approx : Int64; Payload : Bytes) return Bytes is
     (Box ("colr", U8 (Method) & U8 (Prec mod 256) & U8 (Approx) & Payload));
   function Enumerated (Space : Int64; Prec : Int64 := 0; Approx : Int64 := 1) return Bytes is
     (Colour (1, Prec, Approx, U32 (Space)));

   --  Locating boxes ----------------------------------------------------------

   --  The whole first box of type Kind (header included) among the boxes
   --  of Data (First .. Last); empty when there is none.
   function Whole (Data : Bytes; Kind : String; First : Positive := 1; Last : Natural := Natural'Last) return Bytes is
      P    : Positive := First;
      Stop : constant Natural := Natural'Min (Last, Data'Last);
   begin
      while P + 7 <= Stop loop
         declare
            L : Natural := Natural (Data (P)) * 2 ** 24 + Natural (Data (P + 1)) * 2 ** 16
              + Natural (Data (P + 2)) * 2 ** 8 + Natural (Data (P + 3));
            T : String (1 .. 4);
         begin
            for K in 1 .. 4 loop
               T (K) := Character'Val (Natural (Data (P + 3 + K)));
            end loop;
            if L = 0 then
               L := Stop - P + 1;
            end if;
            if T = Kind then
               return Data (P .. P + L - 1);
            end if;
            P := P + L;
         end;
      end loop;
      return [];
   end Whole;

   --  The contents of a whole box.
   function Contents (Whole_Box : Bytes) return Bytes is
     (Whole_Box (Whole_Box'First + 8 .. Whole_Box'Last));

   --  A sub-box of a fixture's jp2h box.
   function Header_Box (File : Bytes; Kind : String) return Bytes is
      H : constant Bytes := Contents (Whole (File, "jp2h", 13));
   begin
      return Whole (H, Kind, H'First);
   end Header_Box;

   function Codestream_Of (File : Bytes) return Bytes is
     (if File (File'First) = 16#FF# then File else Contents (Whole (File, "jp2c", 13)));

   --  An ihdr box for a raw codestream from its header.
   function Image_Header_For (Code : Bytes) return Bytes is
      Info   : J.Header_Info;
      Result : Jpeglib.Results.Result;
   begin
      J.Read_Header (Code, (others => <>), Info, Result);
      Assert (Jpeglib.Results.Succeeded (Result), "ihdr source: " & Describe (Result));
      return Box ("ihdr", U32 (Int64 (Info.Height)) & U32 (Int64 (Info.Width)) & U16 (Int64 (Info.Components))
                  & U8 (Int64 (Info.Channel (1).Precision) - 1 + (if Info.Channel (1).Signed then 128 else 0))
                  & U8 (7) & U8 (0) & U8 (0));
   end Image_Header_For;

   --  Fragment tables (M.4, M.11.3) --------------------------------------------

   type Layout is (Forward, Backward, Shared);

   --  Before, then a Fragment Table box listing Code in Pieces fragments,
   --  then the fragments in Media Data boxes (one each, in order or in
   --  reverse order, or all in one box with three junk bytes before each),
   --  then After.
   function Fragmented
     (Before : Bytes; Code : Bytes; Pieces : Positive; Mode : Layout; After : Bytes := [];
      Resource : Int64 := 0; Extra_Offset : Int64 := 0) return Bytes
   is
      N         : constant Natural := Code'Length;
      Table_Len : constant Natural := 8 + 8 + 2 + 14 * Pieces;
      Base      : constant Natural := Before'Length + Table_Len;
      function Piece_First (K : Natural) return Natural is (Code'First + N * K / Pieces);
      function Piece_Length (K : Natural) return Natural is (Piece_First (K + 1) - Piece_First (K));
      Offsets : array (0 .. Pieces - 1) of Natural;
      Media   : Byte_Vectors.Vector;
      List    : Byte_Vectors.Vector;
      Position : Natural := Base;
   begin
      case Mode is
         when Forward | Backward =>
            for I in 0 .. Pieces - 1 loop
               declare
                  K : constant Natural := (if Mode = Forward then I else Pieces - 1 - I);
               begin
                  Offsets (K) := Position + 8;
                  Append (Media, Box ("mdat", Code (Piece_First (K) .. Piece_First (K) + Piece_Length (K) - 1)));
                  Position := Position + 8 + Piece_Length (K);
               end;
            end loop;
         when Shared =>
            declare
               Inner : Byte_Vectors.Vector;
            begin
               Position := Position + 8;
               for K in 0 .. Pieces - 1 loop
                  Append (Inner, [16#FF#, 16#4F#, 16#00#]);   --  junk that looks like a codestream start
                  Offsets (K) := Position + 3;
                  Append (Inner, Code (Piece_First (K) .. Piece_First (K) + Piece_Length (K) - 1));
                  Position := Position + 3 + Piece_Length (K);
               end loop;
               Append (Media, Box ("mdat", To_Bytes (Inner)));
            end;
      end case;
      Append (List, U16 (Int64 (Pieces)));
      for K in 0 .. Pieces - 1 loop
         Append (List, U32 (Extra_Offset) & U32 (Int64 (Offsets (K))) & U32 (Int64 (Piece_Length (K)))
                 & U16 (if K = Pieces - 1 then Resource else 0));
      end loop;
      return Before & Box ("ftbl", Box ("flst", To_Bytes (List))) & To_Bytes (Media) & After;
   end Fragmented;

   --  Decoding -----------------------------------------------------------------

   procedure Decode_All
     (Data   : Bytes;
      Opts   : J.Options;
      Info   : out J.Header_Info;
      Output : out Wide_Access;
      Result : out Jpeglib.Results.Result)
   is
      Decoded : J.Header_Info;
   begin
      Output := null;
      J.Read_Reduced_Header (Data, Opts, Info, Result);
      if not Jpeglib.Results.Succeeded (Result) then
         return;
      end if;
      Output := new J.Wide_Sample_Array (1 .. J.Sample_Count'Max (1, J.Required_Length (Info)));
      J.Decode_Wide (Data, Opts, Output.all, Decoded, Result);
      if not Jpeglib.Results.Succeeded (Result) then
         Free (Output);
      end if;
   end Decode_All;

   function Header_Of (Data : Bytes) return J.Header_Info is
      Info   : J.Header_Info;
      Result : Jpeglib.Results.Result;
   begin
      J.Read_Header (Data, (others => <>), Info, Result);
      Assert (Jpeglib.Results.Succeeded (Result), "header: " & Describe (Result));
      return Info;
   end Header_Of;

   procedure Expect (Label : String; Data : Bytes; Code : Errors.Error_Code; Opts : J.Options := (others => <>)) is
      Info   : J.Header_Info;
      Output : Wide_Access;
      Result : Jpeglib.Results.Result;
   begin
      Decode_All (Data, Opts, Info, Output, Result);
      Free (Output);
      Assert (Result.First_Error.Code = Code,
              Label & ": expected " & Errors.Error_Code'Image (Code) & ", got " & Describe (Result));
   end Expect;

   --  Data decodes to the same channels and samples as Original (an
   --  oracle-checked fixture).
   procedure Same (Label : String; Original, Data : Bytes; Opts : J.Options := (others => <>)) is
      Info_A, Info_B : J.Header_Info;
      Out_A, Out_B   : Wide_Access;
      Result         : Jpeglib.Results.Result;
   begin
      Decode_All (Original, Opts, Info_A, Out_A, Result);
      Assert (Jpeglib.Results.Succeeded (Result), Label & ": original: " & Describe (Result));
      Decode_All (Data, Opts, Info_B, Out_B, Result);
      if not Jpeglib.Results.Succeeded (Result) then
         Free (Out_A);
         Assert (False, Label & ": " & Describe (Result));
      end if;
      Assert (Info_A.Channels = Info_B.Channels and then Info_A.Width = Info_B.Width
              and then Info_A.Height = Info_B.Height
              and then (for all C in 1 .. Info_A.Channels => Info_A.Channel (C).Width = Info_B.Channel (C).Width
                          and then Info_A.Channel (C).Precision = Info_B.Channel (C).Precision
                          and then Info_A.Channel (C).From_Palette = Info_B.Channel (C).From_Palette),
              Label & ": channels");
      Assert (Out_A.all = Out_B.all, Label & ": samples differ");
      Free (Out_A);
      Free (Out_B);
   end Same;

   --  Fixtures used: a JP2 file of each kind and a raw codestream.
   function RGB return Bytes is (Load ("magick-rgb-rlcp.jp2"));
   function RGBA return Bytes is (Load ("pillow-rgba-53-cprl.jp2"));
   function Palette return Bytes is (Load ("ffmpeg-pal8.jp2"));
   function Tiles return Bytes is (Load ("pillow-rgb-53-rpcl-tiles.j2k"));
   function Signed_16 return Bytes is (Load ("writer-signed-16-bit.j2k"));

   --  A JPX file: Head, Requirements, a jp2h box of Header, then Rest.
   function JPX (Header : Bytes; Rest : Bytes; Brand : String := "jpx "; Compat : String := "jpx jp2 ")
      return Bytes is (Head (Brand, Compat) & Requirements & Box ("jp2h", Header) & Rest);

   --  Tests --------------------------------------------------------------------

   procedure Test_Brands (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F      : constant Bytes := RGB;
      Code   : constant Bytes := Codestream_Of (F);
      Header : constant Bytes := Header_Box (F, "ihdr") & Header_Box (F, "colr");
      Info   : J.Header_Info;
   begin
      Same ("jpx brand", F, JPX (Header, Box ("jp2c", Code)));
      Info := Header_Of (JPX (Header, Box ("jp2c", Code)));
      Assert (Info.JPX and then not Info.Fragmented and then Info.Container = J.JP2_File, "jpx: JPX rules");
      Same ("jpx only", F, JPX (Header, Box ("jp2c", Code), Compat => "jpx "));
      Info := Header_Of (JPX (Header, Box ("jp2c", Code), Brand => "abcd", Compat => "jpxb"));
      Assert (Info.JPX, "jpxb compatible: JPX rules");
      Info := Header_Of (JPX (Header, Box ("jp2c", Code), Brand => "jp2 ", Compat => "jpx jp2 "));
      Assert (not Info.JPX, "brand jp2: JP2 rules");
      Info := Header_Of (Head ("jp2 ", "jp2 ") & Box ("jp2h", Header) & Box ("jp2c", Code));
      Assert (not Info.JPX and then Info.Colour_Precedence = 0, "jp2: JP2 rules");
      Expect ("mjp2", JPX (Header, Box ("jp2c", Code), Brand => "mjp2", Compat => "mjp2"),
              Errors.Unsupported_Feature);
      --  No reader requirements: not required.
      Same ("no rreq", F, Head & Box ("jp2h", Header) & Box ("jp2c", Code));
      --  M.8: the jp2h box may follow the codestream in JPX, not in JP2.
      Same ("jp2h after jp2c", F, Head & Requirements & Box ("jp2c", Code) & Box ("jp2h", Header));
      Expect ("jp2: jp2h after jp2c", Head ("jp2 ", "jp2 ") & Box ("jp2c", Code) & Box ("jp2h", Header),
              Errors.Marker_Unexpected);
      --  Unknown top-level boxes are skipped (M.12).
      Same ("unknown boxes", F, JPX (Header, Box ("xyzw", [1, 2, 3]) & Box ("free", []) & Box ("jp2c", Code)));
      --  Codestream 0 in a Multiple Codestream box is not read.
      Expect ("j2cx first", JPX (Header, Box ("j2cx", Box ("jp2c", Code))), Errors.Unsupported_Feature);
      Same ("j2cx after", F, JPX (Header, Box ("jp2c", Code) & Box ("j2cx", Box ("jp2c", Code))));
   end Test_Brands;

   procedure Test_Requirements (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F      : constant Bytes := RGB;
      Code   : constant Bytes := Codestream_Of (F);
      Header : constant Bytes := Box ("jp2h", Header_Box (F, "ihdr") & Header_Box (F, "colr"));
      Rest   : constant Bytes := Header & Box ("jp2c", Code);
   begin
      --  ML 2 with two standard and one vendor feature.
      Same ("rreq ML 2", F,
            Head & Box ("rreq", U8 (2) & U16 (16#C000#) & U16 (16#8000#) & U16 (2) & U16 (5) & U16 (16#8000#)
                        & U16 (13) & U16 (16#4000#) & U16 (1) & [1 .. 16 => 16#AB#] & U16 (16#4000#)) & Rest);
      Expect ("rreq ML 3", Head & Box ("rreq", U8 (3) & [1 .. 6 => 0] & U16 (0) & U16 (0)) & Rest,
              Errors.Table_Invalid_Definition);
      Expect ("rreq NSF too large", Head & Box ("rreq", U8 (1) & U8 (0) & U8 (0) & U16 (2) & U16 (5) & U8 (0)
                                                 & U16 (0)) & Rest, Errors.Source_Unexpected_EOI);
      Expect ("rreq trailing bytes", Head & Box ("rreq", U8 (1) & U8 (0) & U8 (0) & U16 (0) & U16 (0) & U8 (0))
              & Rest, Errors.Segment_Invalid_Length);
      Expect ("two rreq", Head & Requirements & Requirements & Rest, Errors.Table_Invalid_Definition);
      --  In a JP2 file an rreq box is an unknown box.
      Same ("jp2 rreq", F, Head ("jp2 ", "jp2 ") & Box ("rreq", U8 (3)) & Rest);
   end Test_Requirements;

   procedure Test_Colour_Selection (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F       : constant Bytes := RGB;
      Code    : constant Bytes := Codestream_Of (F);
      Ihdr    : constant Bytes := Header_Box (F, "ihdr");
      Profile : constant Bytes := [1 .. 40 => 16#3C#];
      Vendor  : constant Bytes := Colour (4, 9, 1, [1 .. 16 => 16#11#]);
      Param   : constant Bytes := Colour (5, 9, 1, U16 (1) & U16 (13) & U16 (0) & U8 (16#80#));
      Info    : J.Header_Info;
      type Spaces is array (Positive range <>) of Natural;

      function File (Colours : Bytes; Brand : String := "jpx ") return Bytes is
        (JPX (Ihdr & Colours, Box ("jp2c", Code), Brand => Brand));
   begin
      --  Vendor and parameterized methods are skipped; of the rest the
      --  highest precedence wins.
      Info := Header_Of (File (Vendor & Enumerated (17, Prec => 0, Approx => 2) & Param
                               & Colour (3, 1, 3, Profile) & Enumerated (16, Prec => -5)));
      Assert (Info.Colour = J.Any_ICC and then Info.ICC_Length = 40 and then Info.Colour_Precedence = 1
              and then Info.Colour_Approximation = 3, "highest precedence: Any ICC");
      declare
         Copy   : Bytes (1 .. 64);
         Length : Jpeglib.Byte_Count;
         Result : Jpeglib.Results.Result;
      begin
         J.Copy_ICC_Profile (File (Vendor & Enumerated (17) & Colour (3, 1, 3, Profile)), (others => <>), Copy,
                             Length, Result);
         Assert (Jpeglib.Results.Succeeded (Result) and then Length = 40 and then Copy (1 .. 40) = Profile,
                 "Copy_ICC_Profile copies the chosen profile");
      end;
      --  Equal precedence: the lower approximation, then the first.
      Info := Header_Of (File (Enumerated (17, Prec => 2, Approx => 3) & Colour (2, 2, 2, Profile)
                               & Enumerated (16, Prec => 2, Approx => 2)));
      Assert (Info.Colour = J.Restricted_ICC and then Info.Colour_Approximation = 2, "approximation breaks ties");
      Info := Header_Of (File (Enumerated (17, Prec => -1, Approx => 1) & Enumerated (16, Prec => -1, Approx => 1)));
      Assert (Info.Colour = J.Enumerated and then Info.Colour_Space = 17, "the first of equals");
      Info := Header_Of (File (Enumerated (17, Prec => 0, Approx => 0) & Enumerated (16, Prec => 0, Approx => 4)));
      Assert (Info.Colour_Space = 16, "APPROX 0 ranks after 4");
      Info := Header_Of (File (Colour (2, -2, 1, Profile) & Enumerated (12, Prec => -1, Approx => 4)));
      Assert (Info.Colour = J.Enumerated and then Info.Colour_Space = J.Colour_Space_CMYK
              and then Info.Colour_Precedence = -1, "signed precedence");
      --  Nothing usable: Other_Method, as for an unknown JP2 method.
      Info := Header_Of (File (Vendor & Param & Colour (9, 0, 1, [1, 2, 3])));
      Assert (Info.Colour = J.Other_Method and then Info.Colour_Space = 0, "no usable method");
      --  JP2 rules: the first box applies, whatever follows.
      Info := Header_Of (File (Vendor & Enumerated (16, Prec => 5), Brand => "jp2 "));
      Assert (Info.Colour = J.Other_Method, "jp2: the first colr box");
      --  A malformed enumerated box fails even when not chosen.
      Expect ("short enumerated", File (Enumerated (16, Prec => 5) & Colour (1, 0, 1, [0, 0])),
              Errors.Segment_Invalid_Length);
      Expect ("short colr", File (Box ("colr", [1, 0])), Errors.Segment_Invalid_Length);
      --  Extended enumerated spaces are reported raw.
      for Space of Spaces'(J.Colour_Space_Bilevel, J.Colour_Space_YCbCr_1, J.Colour_Space_YCbCr_2,
                           J.Colour_Space_YCbCr_3,
                    J.Colour_Space_PhotoYCC, J.Colour_Space_CMY, J.Colour_Space_YCCK, J.Colour_Space_Bilevel_2,
                    J.Colour_Space_ESRGB, J.Colour_Space_ROMM_RGB, J.Colour_Space_YPbPr_1125_60,
                    J.Colour_Space_YPbPr_1250_50, J.Colour_Space_ESYCC, J.Colour_Space_SCRGB,
                    J.Colour_Space_SCRGB_Grey, 1_000)
      loop
         Info := Header_Of (File (Enumerated (Int64 (Space))));
         Assert (Info.Colour = J.Enumerated and then Info.Colour_Space = Interfaces.Unsigned_32 (Space)
                 and then Info.Colour_Parameter_Count = 0, "EnumCS" & Space'Image);
      end loop;
      Same ("colour boxes leave the samples alone", F, File (Vendor & Enumerated (14, Prec => 3)));
   end Test_Colour_Selection;

   procedure Test_Colour_Parameters (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F    : constant Bytes := RGB;
      Code : constant Bytes := Codestream_Of (F);
      Ihdr : constant Bytes := Header_Box (F, "ihdr");
      Lab  : constant Bytes := U32 (100) & U32 (0) & U32 (170) & U32 (128) & U32 (200) & U32 (96)
        & U32 (16#0044_3530#);
      Jab  : constant Bytes := U32 (100) & U32 (0) & U32 (255) & U32 (128) & U32 (255) & U32 (128);
      Info : J.Header_Info;

      function File (Colours : Bytes; Brand : String := "jpx ") return Bytes is
        (JPX (Ihdr & Colours, Box ("jp2c", Code), Brand => Brand));
   begin
      Info := Header_Of (File (Colour (1, 0, 1, U32 (14) & Lab)));
      Assert (Info.Colour_Space = J.Colour_Space_CIELab and then Info.Colour_Parameter_Count = 7
              and then Info.Colour_Parameters = [100, 0, 170, 128, 200, 96, 16#0044_3530#], "CIELab EP");
      Info := Header_Of (File (Colour (1, 0, 1, U32 (19) & Jab)));
      Assert (Info.Colour_Space = J.Colour_Space_CIEJab and then Info.Colour_Parameter_Count = 6
              and then Info.Colour_Parameters (1 .. 6) = [100, 0, 255, 128, 255, 128]
              and then Info.Colour_Parameters (7) = 0, "CIEJab EP");
      Info := Header_Of (File (Enumerated (14)));
      Assert (Info.Colour_Space = 14 and then Info.Colour_Parameter_Count = 0, "CIELab defaults");
      --  M.3.2: all parameters or none.
      Expect ("CIELab partial EP", File (Colour (1, 0, 1, U32 (14) & U32 (100) & U32 (0))),
              Errors.Segment_Invalid_Length);
      Expect ("CIEJab with IL", File (Colour (1, 0, 1, U32 (19) & Jab & U32 (16#0044_3530#))),
              Errors.Segment_Invalid_Length);
      --  The EP of the chosen box only.
      Info := Header_Of (File (Colour (1, 0, 1, U32 (14) & Lab) & Enumerated (16, Prec => 1)));
      Assert (Info.Colour_Space = 16 and then Info.Colour_Parameter_Count = 0, "EP of the chosen box");
      --  JP2 files have no EP.
      Info := Header_Of (File (Colour (1, 0, 0, U32 (14) & Lab), Brand => "jp2 "));
      Assert (Info.Colour_Space = 14 and then Info.Colour_Parameter_Count = 0, "jp2: no EP");
   end Test_Colour_Parameters;

   procedure Test_Header_Boxes (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      P     : constant Bytes := Palette;
      PCode : constant Bytes := Codestream_Of (P);
      PIhdr : constant Bytes := Header_Box (P, "ihdr");
      Pclr  : constant Bytes := Header_Box (P, "pclr");
      Cmap  : constant Bytes := Header_Box (P, "cmap");
      A     : constant Bytes := RGBA;
      ACode : constant Bytes := Codestream_Of (A);
      AIhdr : constant Bytes := Header_Box (A, "ihdr");
      Cdef  : constant Bytes := Header_Box (A, "cdef");
      Empty_List : constant Bytes := Box ("flst", U16 (0));
      Info  : J.Header_Info;
   begin
      Assert (Pclr'Length > 0 and then Cmap'Length > 0 and then Cdef'Length > 0, "fixture boxes");
      --  M.11.6: pclr and cmap of codestream 0 in its jpch box.
      Same ("pclr in jpch", P, JPX (PIhdr & Enumerated (16), Box ("jpch", Pclr & Cmap) & Box ("jp2c", PCode)));
      --  M.11.5: no jp2h box; ihdr in the jpch box, colour in the jplh's cgrp.
      Same ("no jp2h", P, Head & Requirements & Box ("jpch", PIhdr & Pclr & Cmap)
            & Box ("jplh", Box ("cgrp", Enumerated (16))) & Box ("jp2c", PCode));
      Info := Header_Of (Head & Box ("jpch", PIhdr & Pclr & Cmap) & Box ("jplh", Box ("cgrp", Enumerated (16)))
                         & Box ("jp2c", PCode));
      Assert (Info.Has_Palette and then Info.Colour_Space = 16, "no jp2h: header");
      Expect ("no ihdr", Head & Box ("jpch", Pclr & Cmap) & Box ("jp2c", PCode), Errors.Frame_Invalid_Definition);
      --  Only the first jpch box is codestream 0's.
      Same ("second jpch", P, JPX (PIhdr & Enumerated (16), Box ("jpch", Pclr & Cmap) & Box ("jp2c", PCode)
                                   & Box ("jpch", Box ("pclr", [0, 1, 1, 7, 0])) & Box ("jp2c", PCode)));
      --  M.5.2.1: the jpch cmap overrides the jp2h one (here: the palette
      --  is defined in jp2h, the mapping in jpch).
      Same ("cmap override", P, JPX (PIhdr & Pclr & Box ("cmap", U16 (0) & U8 (0) & U8 (0)),
                                     Box ("jpch", Cmap) & Box ("jp2c", PCode)));
      --  jplh: a cgrp replaces the jp2h colr boxes.
      Info := Header_Of (JPX (AIhdr & Enumerated (12) & Cdef, Box ("jplh", Box ("cgrp", Enumerated (16)))
                         & Box ("jp2c", ACode)));
      Assert (Info.Colour_Space = 16 and then Info.Channel (4).Kind = J.Opacity_Channel, "cgrp override");
      --  A colr box directly in jplh is not part of Annex M and is skipped.
      Info := Header_Of (JPX (AIhdr & Enumerated (12) & Cdef, Box ("jplh", Enumerated (16)) & Box ("jp2c", ACode)));
      Assert (Info.Colour_Space = 12, "colr outside cgrp skipped");
      --  jplh cdef overrides the jp2h cdef.
      Info := Header_Of (JPX (AIhdr & Enumerated (16) & Cdef,
                              Box ("jplh", Box ("cdef", U16 (1) & U16 (0) & U16 (2) & U16 (0)))
                              & Box ("jp2c", ACode)));
      Assert (Info.Channel (1).Kind = J.Premultiplied_Opacity_Channel
              and then Info.Channel (4).Kind = J.Unspecified_Channel, "cdef override");
      Expect ("two cgrp", JPX (AIhdr & Enumerated (16), Box ("jplh", Box ("cgrp", Enumerated (16))
                                                       & Box ("cgrp", Enumerated (17))) & Box ("jp2c", ACode)),
              Errors.Table_Invalid_Definition);
      --  JP2 files: jpch and jplh are not read.
      Info := Header_Of (JPX (AIhdr & Enumerated (12), Box ("jplh", Box ("cgrp", Enumerated (16)))
                         & Box ("jp2c", ACode), Brand => "jp2 "));
      Assert (Info.Colour_Space = 12, "jp2: jplh not read");
      --  M.11.7.7: a registration of codestream 0 alone is accepted.
      Same ("creg 0", A, JPX (AIhdr & Enumerated (16) & Cdef,
                              Box ("jplh", Box ("creg", U16 (1) & U16 (1) & U16 (0) & U8 (1) & U8 (1) & U8 (0)
                                                & U8 (0))) & Box ("jp2c", ACode)));
      Expect ("creg 1", JPX (AIhdr & Enumerated (16),
                             Box ("jplh", Box ("creg", U16 (1) & U16 (1) & U16 (1) & U8 (1) & U8 (1) & U8 (0) & U8 (0)))
                             & Box ("jp2c", ACode)), Errors.Unsupported_Feature);
      Expect ("creg 0 and 1", JPX (AIhdr & Enumerated (16),
                                   Box ("jplh", Box ("creg", U16 (1) & U16 (1) & U16 (0) & U8 (1) & U8 (1) & U8 (0)
                                                     & U8 (0) & U16 (1) & U8 (1) & U8 (1) & U8 (0) & U8 (0)))
                                   & Box ("jp2c", ACode)), Errors.Unsupported_Feature);
      Expect ("creg length", JPX (AIhdr & Enumerated (16), Box ("jplh", Box ("creg", U16 (1) & U16 (1) & U16 (0)))
                                  & Box ("jp2c", ACode)), Errors.Segment_Invalid_Length);
      --  M.11.4: a cross-reference to a header box is not followed; one to
      --  metadata is skipped.
      Expect ("cref pclr", JPX (PIhdr & Enumerated (16), Box ("jpch", Box ("cref", Str ("pclr") & Empty_List))
                                & Box ("jp2c", PCode)), Errors.Unsupported_Feature);
      Expect ("cref cgrp", JPX (AIhdr & Enumerated (16), Box ("jplh", Box ("cref", Str ("cgrp") & Empty_List))
                                & Box ("jp2c", ACode)), Errors.Unsupported_Feature);
      Same ("cref xml", A, JPX (AIhdr & Enumerated (16) & Cdef,
                                Box ("jplh", Box ("cref", Str ("xml ") & Empty_List)) & Box ("jp2c", ACode)));
      --  M.11.21: header boxes only inside a Compositing Layer Extensions
      --  box are not read.
      Expect ("jclx only", JPX (AIhdr & Enumerated (16), Box ("jp2c", ACode) & Box ("jclx", Box ("jplh", []))),
              Errors.Unsupported_Feature);
      --  M.11.7.8: integer pixel formats only.
      Same ("pxfm integer", A, JPX (AIhdr & Enumerated (16) & Cdef,
                                    Box ("jplh", Box ("pxfm", U16 (1) & U16 (0) & U16 (0))) & Box ("jp2c", ACode)));
      Expect ("pxfm fixed point", JPX (AIhdr & Enumerated (16),
                                       Box ("jplh", Box ("pxfm", U16 (1) & U16 (0) & U16 (16#3004#)))
                                       & Box ("jp2c", ACode)), Errors.Unsupported_Feature);
      Expect ("pxfm float in jp2h", JPX (AIhdr & Enumerated (16) & Box ("pxfm", U16 (1) & U16 (0) & U16 (16#4005#)),
                                         Box ("jp2c", ACode)), Errors.Unsupported_Feature);
      Same ("pxfm in jplh overrides jp2h", A,
            JPX (AIhdr & Enumerated (16) & Cdef & Box ("pxfm", U16 (1) & U16 (0) & U16 (16#4005#)),
                 Box ("jplh", Box ("pxfm", U16 (1) & U16 (0) & U16 (0))) & Box ("jp2c", ACode)));
      Expect ("pxfm length", JPX (AIhdr & Enumerated (16), Box ("jplh", Box ("pxfm", U16 (2) & U16 (0) & U16 (0)))
                                  & Box ("jp2c", ACode)), Errors.Segment_Invalid_Length);
      Same ("jp2 pxfm skipped", A,
            JPX (AIhdr & Enumerated (16) & Cdef & Box ("pxfm", U16 (1) & U16 (0) & U16 (16#4005#)),
                 Box ("jp2c", ACode), Brand => "jp2 "));
   end Test_Header_Boxes;

   procedure Test_Opacity (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      A     : constant Bytes := RGBA;
      ACode : constant Bytes := Codestream_Of (A);
      AIhdr : constant Bytes := Header_Box (A, "ihdr");
      Cdef  : constant Bytes := Header_Box (A, "cdef");
      C     : constant Bytes := RGB;
      CCode : constant Bytes := Codestream_Of (C);
      CIhdr : constant Bytes := Header_Box (C, "ihdr");
      S16   : constant Bytes := Signed_16;
      Info  : J.Header_Info;
   begin
      for Kind in 0 .. 1 loop
         Info := Header_Of (JPX (AIhdr & Enumerated (16) & Box ("cdef", U16 (1) & U16 (0) & U16 (1) & U16 (0)),
                                 Box ("jplh", Box ("opct", U8 (Int64 (Kind)))) & Box ("jp2c", ACode)));
         Assert (Info.Opacity = (if Kind = 0 then J.Last_Channel_Opacity else J.Last_Channel_Premultiplied),
                 "Otyp" & Kind'Image);
         Assert (Info.Channel (4).Kind = (if Kind = 0 then J.Opacity_Channel else J.Premultiplied_Opacity_Channel)
                 and then Info.Channel (4).Association = J.Association_Whole_Image,
                 "Otyp" & Kind'Image & ": the last channel is opacity");
         Assert ((for all K in 1 .. 3 => Info.Channel (J.Channel_Index (K)).Kind = J.Colour_Channel
                    and then Info.Channel (J.Channel_Index (K)).Association = K),
                 "Otyp" & Kind'Image & ": colour channels, the jp2h cdef ignored");
      end loop;
      Same ("opct samples", A, JPX (AIhdr & Enumerated (16) & Cdef, Box ("jplh", Box ("opct", U8 (0)))
                                    & Box ("jp2c", ACode)));
      --  Chroma key: three 8-bit channels.
      Info := Header_Of (JPX (CIhdr & Enumerated (16), Box ("jplh", Box ("opct", U8 (2) & U8 (3) & [134, 92, 47]))
                              & Box ("jp2c", CCode)));
      Assert (Info.Opacity = J.Chroma_Key and then Info.Channel (1).Chroma_Key = 134
              and then Info.Channel (2).Chroma_Key = 92 and then Info.Channel (3).Chroma_Key = 47, "chroma key");
      --  A signed 16-bit channel: the value in two bytes, sign-padded.
      Info := Header_Of (JPX (Image_Header_For (S16) & Enumerated (17),
                              Box ("jplh", Box ("opct", U8 (2) & U8 (1) & [16#FF#, 16#85#])) & Box ("jp2c", S16)));
      Assert (Info.Channel (1).Chroma_Key = -123, "signed chroma key");
      Expect ("NCH mismatch", JPX (CIhdr & Enumerated (16), Box ("jplh", Box ("opct", U8 (2) & U8 (2) & [1, 2]))
                                   & Box ("jp2c", CCode)), Errors.Table_Invalid_Definition);
      Expect ("CV short", JPX (CIhdr & Enumerated (16), Box ("jplh", Box ("opct", U8 (2) & U8 (3) & [1, 2]))
                               & Box ("jp2c", CCode)), Errors.Segment_Invalid_Length);
      Expect ("CV long", JPX (CIhdr & Enumerated (16), Box ("jplh", Box ("opct", U8 (2) & U8 (3) & [1, 2, 3, 4]))
                              & Box ("jp2c", CCode)), Errors.Segment_Invalid_Length);
      Expect ("NCH 0", JPX (CIhdr & Enumerated (16), Box ("jplh", Box ("opct", U8 (2) & U8 (0)))
                            & Box ("jp2c", CCode)), Errors.Table_Invalid_Definition);
      Expect ("Otyp 3", JPX (CIhdr & Enumerated (16), Box ("jplh", Box ("opct", U8 (3))) & Box ("jp2c", CCode)),
              Errors.Table_Invalid_Definition);
      Expect ("Otyp 0 with data", JPX (CIhdr & Enumerated (16), Box ("jplh", Box ("opct", U8 (0) & U8 (3)))
                                       & Box ("jp2c", CCode)), Errors.Segment_Invalid_Length);
      Expect ("empty opct", JPX (CIhdr & Enumerated (16), Box ("jplh", Box ("opct", [])) & Box ("jp2c", CCode)),
              Errors.Source_Unexpected_EOI);
      Expect ("opct and cdef", JPX (AIhdr & Enumerated (16), Box ("jplh", Box ("opct", U8 (0)) & Cdef)
                                    & Box ("jp2c", ACode)), Errors.Table_Invalid_Definition);
      Expect ("two opct", JPX (AIhdr & Enumerated (16), Box ("jplh", Box ("opct", U8 (0)) & Box ("opct", U8 (1)))
                               & Box ("jp2c", ACode)), Errors.Table_Invalid_Definition);
      --  M.11.7.6: Opacity boxes are found only in jplh; elsewhere skipped.
      Info := Header_Of (JPX (AIhdr & Enumerated (16) & Box ("opct", U8 (1)), Box ("jp2c", ACode)));
      Assert (Info.Opacity = J.No_Opacity_Box, "opct in jp2h skipped");
   end Test_Opacity;

   procedure Test_Fragments (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Info : J.Header_Info;
   begin
      --  Each fixture, its codestream in 1, 2, 3 and 7 fragments, in order,
      --  stored in reverse order, and in one Media Data box.
      declare
         type Counts is array (1 .. 4) of Positive;
         procedure Check (Original : Bytes; Header : Bytes) is
            Code : constant Bytes := Codestream_Of (Original);
         begin
            for Pieces of Counts'(1, 2, 3, 7) loop
               for Mode in Layout loop
                  declare
                     Data : constant Bytes :=
                       Fragmented (Head & Requirements & Box ("jp2h", Header), Code, Pieces, Mode, Box ("free", [9]));
                  begin
                     Same ("fragments" & Pieces'Image & " " & Mode'Image, Original, Data);
                     Info := Header_Of (Data);
                     Assert (Info.JPX and then Info.Fragmented, "fragmented: reported");
                  end;
               end loop;
            end loop;
            --  The fragment table before the jp2h box.
            Same ("ftbl first", Original,
                  Fragmented (Head, Code, 2, Forward, Box ("jp2h", Header)));
            --  Reduced decode of a fragmented codestream.
            Same ("fragments reduced", Original, Fragmented (Head & Box ("jp2h", Header), Code, 3, Backward),
                  (Reduce => 1, others => <>));
         end Check;
         R : constant Bytes := RGB;
         P : constant Bytes := Palette;
         Y : constant Bytes := Load ("ffmpeg-yuv420-53-sop-eph.jp2");
         K : constant Bytes := Tiles;
      begin
         Check (R, Header_Box (R, "ihdr") & Header_Box (R, "colr"));
         Check (P, Header_Box (P, "ihdr") & Header_Box (P, "colr") & Header_Box (P, "pclr") & Header_Box (P, "cmap"));
         Check (Y, Header_Box (Y, "ihdr") & Header_Box (Y, "colr"));
         Check (K, Image_Header_For (K) & Enumerated (16));
      end;
      declare
         R      : constant Bytes := RGB;
         Code   : constant Bytes := Codestream_Of (R);
         Before : constant Bytes := Head & Box ("jp2h", Header_Box (R, "ihdr") & Header_Box (R, "colr"));
         Good   : constant Bytes := Fragmented (Before, Code, 3, Forward);
         --  Where the flst box's tuples start.
         Tuples : constant Positive := Before'Length + 8 + 8 + 2 + 1;
      begin
         --  A fragment in another resource (Data Reference box, URL): never
         --  followed.
         Expect ("external fragment",
                 Fragmented (Before & Box ("dtbl", U16 (1) & Box ("url ", U8 (0) & U8 (0) & U8 (0) & U8 (0)
                                                                   & Str ("file:///etc/passwd") & U8 (0))),
                             Code, 3, Forward, Resource => 1), Errors.Unsupported_Feature);
         declare
            Bad : Bytes := Good;
         begin
            --  Offset past the end of the file.
            Bad (Tuples + 4 .. Tuples + 7) := U32 (Int64 (Good'Length));
            Expect ("fragment past the end", Bad, Errors.Segment_Boundary_Exceeded);
            Bad := Good;
            --  Length past the end of the file.
            Bad (Tuples + 8 .. Tuples + 11) := U32 (Int64 (Good'Length));
            Expect ("fragment length past the end", Bad, Errors.Segment_Boundary_Exceeded);
         end;
         Expect ("64-bit offset", Fragmented (Before, Code, 2, Forward, Extra_Offset => 1),
                 Errors.Segment_Boundary_Exceeded);
         --  A fragment list that does not match its NF.
         declare
            Bad : Bytes := Good;
         begin
            Bad (Tuples - 2 .. Tuples - 1) := U16 (4);
            Expect ("NF too large", Bad, Errors.Segment_Invalid_Length);
         end;
         Expect ("ftbl without flst", Before & Box ("ftbl", Box ("free", U16 (0))), Errors.Marker_Expected);
         Expect ("ftbl with two boxes", Before & Box ("ftbl", Box ("flst", U16 (0)) & Box ("free", [])),
                 Errors.Segment_Invalid_Length);
         Expect ("empty ftbl", Before & Box ("ftbl", []), Errors.Source_Unexpected_EOI);
         Expect ("no fragments", Before & Box ("ftbl", Box ("flst", U16 (0))), Errors.Source_Unexpected_EOI);
         --  The assembled codestream counts against the working memory.
         Expect ("working memory", Good, Errors.Output_Limit_Exceeded,
                 (Max_Working_Bytes => Jpeglib.Byte_Count (Code'Length - 1), others => <>));
         --  JP2 rules: a fragment table is an unknown box.
         Expect ("jp2: ftbl", Fragmented (Head ("jp2 ", "jp2 ") & Box ("jp2h", Header_Box (R, "ihdr")), Code, 2,
                                          Forward), Errors.Source_Unexpected_EOI);
         --  Only the first codestream is read: a later fragment table with
         --  bad fragments is not.
         Same ("later ftbl", R, Before & Box ("jp2c", Code)
               & Box ("ftbl", Box ("flst", U16 (1) & U32 (0) & U32 (16#7FFF_FFFF#) & U32 (9) & U16 (3))));
         --  Every truncation and the cancellation of a fragmented file fail
         --  cleanly.
         for Cut in Before'Length .. Good'Length - 1 loop
            declare
               Out_Info : J.Header_Info;
               Output   : Wide_Access;
               Result   : Jpeglib.Results.Result;
            begin
               Decode_All (Good (Good'First .. Cut), (others => <>), Out_Info, Output, Result);
               Free (Output);
               Assert (not Jpeglib.Results.Succeeded (Result)
                       and then Result.First_Error.Code /= Errors.Internal_Invariant_Failed,
                       "truncated at" & Cut'Image & ": " & Describe (Result));
            exception
               when E : others =>
                  Assert (False, "truncated at" & Cut'Image & ": raised " & Ada.Exceptions.Exception_Name (E));
            end;
         end loop;
      end;
   end Test_Fragments;

   Calls   : Natural := 0;
   Stop_At : Natural := 0;
   function Count_Calls return Boolean is
   begin
      Calls := Calls + 1;
      return Stop_At = 0 or else Calls < Stop_At;
   end Count_Calls;

   procedure Test_Limits (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      A     : constant Bytes := RGBA;
      ACode : constant Bytes := Codestream_Of (A);
      AIhdr : constant Bytes := Header_Box (A, "ihdr");
      Deep  : constant Bytes := JPX (AIhdr & Enumerated (16), Box ("jplh", Box ("cgrp", Enumerated (17)))
                                     & Box ("jp2c", ACode));
      Data  : constant Bytes := Fragmented (Head & Box ("jp2h", AIhdr & Enumerated (16)), ACode, 5, Shared);
   begin
      --  jplh (depth 2) holds cgrp (depth 3).
      Expect ("box depth", Deep, Errors.Metadata_Limit_Exceeded, (Max_Box_Depth => 2, others => <>));
      Assert (Header_Of (Deep).Colour_Space = 17, "depth 3 allowed by default");
      --  Cancellation at every Continue call of a fragmented decode.
      Calls := 0;
      Stop_At := 0;
      Expect ("count", Data, Errors.No_Error, (Continue => Count_Calls'Access, others => <>));
      declare
         Total : constant Natural := Calls;
      begin
         Assert (Total > 2, "Continue is called");
         for Stop in 1 .. Natural'Min (Total, 60) loop
            Calls := 0;
            Stop_At := Stop;
            Expect ("cancel at" & Stop'Image, Data, Errors.Operation_Cancelled,
                    (Continue => Count_Calls'Access, others => <>));
         end loop;
      end;
      Stop_At := 0;
   end Test_Limits;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("JPX file format");
   end Name;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Test_Brands'Access, "jpx brands, box order, unknown and multiple-codestream boxes");
      Register_Routine (T, Test_Requirements'Access, "reader requirements box parsed, not required");
      Register_Routine (T, Test_Colour_Selection'Access, "several colr boxes chosen by PREC and APPROX");
      Register_Routine (T, Test_Colour_Parameters'Access, "CIELab and CIEJab EP parameters");
      Register_Routine (T, Test_Header_Boxes'Access, "jpch and jplh override jp2h; creg, cref, jclx, pxfm");
      Register_Routine (T, Test_Opacity'Access, "Opacity box: last-channel opacity and chroma keys");
      Register_Routine (T, Test_Fragments'Access, "fragment tables in the file; external fragments refused");
      Register_Routine (T, Test_Limits'Access, "box depth and cancellation");
   end Register_Tests;

end Jpeglib_Testing.Test_JPX;
