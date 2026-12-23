with Ada.Strings.Unbounded;
with AUnit.Assertions;
with Jpeglib;
with Jpeglib.Errors;
with Jpeglib.JBIG2;
with Jpeglib.Results;
with Jpeglib.Streams;
with Jpeglib_Testing.Fixtures;
with Jpeglib_Testing.JBIG2_Cases;
with Jpeglib_Testing.JBIG2_Encoder;
with Project_Tools.Files;

package body Jpeglib_Testing.Test_JBIG2 is

   use AUnit.Assertions;
   use type Jpeglib.Streams.Byte_Array;
   use type Jpeglib.Errors.Error_Code;
   use type Jpeglib.Byte;
   use type Jpeglib.Byte_Count;
   use type Jpeglib.Pixel_Count;

   package Enc renames Jpeglib_Testing.JBIG2_Encoder;
   package Cases renames Jpeglib_Testing.JBIG2_Cases;
   package JBIG2 renames Jpeglib.JBIG2;
   use type Enc.Byte_Vectors.Vector;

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


   --  A case whose expected page is one colour cannot tell a decoder that draws nothing from one that works;
   --  only "generic.arith.blank", which tests an all-white region, may be one colour.
   procedure Test_Cases_Not_Blank (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      use Ada.Strings.Unbounded;
      Problems : Unbounded_String;
   begin
      for Item of Cases.All_Cases loop
         declare
            Has : array (Enc.Bit) of Boolean := [others => False];
         begin
            for P of Item.Expected.Pixels loop
               Has (P) := True;
            end loop;
            if not (Has (0) and Has (1)) and then To_String (Item.Name) /= "generic.arith.blank" then
               Append (Problems, To_String (Item.Name) & "; ");
            end if;
         end;
      end loop;
      Assert (Length (Problems) = 0, "expected page has one colour: " & To_String (Problems));
   end Test_Cases_Not_Blank;

   function Code_Of (R : Jpeglib.Results.Result) return Jpeglib.Errors.Error_Code is (R.First_Error.Code);

   function Identifier_Of (R : Jpeglib.Results.Result) return String is
     (Jpeglib.Errors.Identifiers.To_String (R.First_Error.Identifier));

   --  Decodes and returns the result (of Read_Page_Info when it fails).
   function Outcome
     (Data, Globals : Jpeglib.Streams.Byte_Array;
      Opts          : JBIG2.Options := (others => <>);
      Kind          : JBIG2.Organisation := JBIG2.Embedded) return Jpeglib.Results.Result
   is
      Info   : JBIG2.Page_Info;
      Pixels : Enc.Bytes;
      Result : Jpeglib.Results.Result;
   begin
      Decode (Data, Globals, Opts, Info, Pixels, Result, Kind);
      return Result;
   end Outcome;

   procedure Expect_Failure
     (Name          : String;
      Data, Globals : Jpeglib.Streams.Byte_Array;
      Code          : Jpeglib.Errors.Error_Code;
      Identifier    : String := "";
      Opts          : JBIG2.Options := (others => <>);
      Kind          : JBIG2.Organisation := JBIG2.Embedded)
   is
      Result : constant Jpeglib.Results.Result := Outcome (Data, Globals, Opts, Kind);
   begin
      Assert (not Jpeglib.Results.Succeeded (Result), Name & ": decodes");
      Assert (Code_Of (Result) = Code, Name & ": " & Describe (Result));
      Assert (Identifier = "" or else Identifier_Of (Result) = "jbig2." & Identifier, Name & ": " & Describe (Result));
   end Expect_Failure;

   function Find_Case (Name : String) return Cases.Case_Item is
   begin
      for Item of Cases.All_Cases loop
         if Ada.Strings.Unbounded.To_String (Item.Name) = Name then
            return Item;
         end if;
      end loop;
      raise Program_Error with "no case " & Name;
   end Find_Case;

   No_Bytes : constant Jpeglib.Streams.Byte_Array (1 .. 0) := [others => 0];
   Empty    : constant Enc.Bytes := Enc.Byte_Vectors.Empty_Vector;

   --  Organisations: sequential and random-access files with two pages and
   --  an end of file segment; page selection; globals.
   procedure Test_Organisations (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      use Enc;
      First   : constant Image := Pattern (20, 12, 70);
      Second  : constant Image := Pattern (17, 9, 71);
      Region_1 : constant Bytes := Generic_Region_Data (First, 0, 0, TPGDON => True);
      Region_2 : constant Bytes := Generic_Region_Data (Second, 0, 0, MMR => True);
      Info_1   : constant Bytes := Page_Info_Data (20, 12);
      Info_2   : constant Bytes := Page_Info_Data (17, 9);
      Sequential : constant Bytes :=
        File_Header (True, 2)
        & Segment (0, 48, 1, Info_1) & Segment (1, 38, 1, Region_1) & Segment (2, 49, 1, Empty)
        & Segment (3, 48, 2, Info_2) & Segment (4, 38, 2, Region_2) & Segment (5, 49, 2, Empty)
        & Segment (6, 51, 0, Empty);
      Random : constant Bytes :=
        File_Header (False, 0)
        & Segment_Header (0, 48, 1, Long_Long_Integer (Info_1.Length))
        & Segment_Header (1, 38, 1, Long_Long_Integer (Region_1.Length))
        & Segment_Header (2, 49, 1, 0)
        & Segment_Header (3, 48, 2, Long_Long_Integer (Info_2.Length), Long_Page => True)
        & Segment_Header (4, 38, 2, Long_Long_Integer (Region_2.Length), Long_Page => True)
        & Segment_Header (5, 49, 2, 0, Long_Page => True)
        & Segment_Header (6, 51, 0, 0)
        & Info_1 & Region_1 & Info_2 & Region_2;
      Opts : JBIG2.Options;
   begin
      Expect_Page ("sequential page 1", To_Array (Sequential), No_Bytes, First, JBIG2.File, Opts);
      Opts.Page := 2;
      Expect_Page ("sequential page 2", To_Array (Sequential), No_Bytes, Second, JBIG2.File, Opts);
      Expect_Page ("random access page 2", To_Array (Random), No_Bytes, Second, JBIG2.File, Opts);
      Opts.Page := 1;
      Expect_Page ("random access page 1", To_Array (Random), No_Bytes, First, JBIG2.File, Opts);
      Opts.Page := 3;
      Expect_Failure ("missing page", To_Array (Sequential), No_Bytes, Jpeglib.Errors.Frame_Invalid_Definition,
                      "page.not_found", Opts, JBIG2.File);
      Expect_Failure ("embedded stream read as a file", To_Array (Cases.All_Cases.First_Element.Data), No_Bytes,
                      Jpeglib.Errors.Marker_Expected, "file.id_string", Kind => JBIG2.File);
      Expect_Failure ("file read as embedded", To_Array (Sequential), No_Bytes,
                      Jpeglib.Errors.Source_Unexpected_EOI);
      --  The embedded stream decodes the page of its page information
      --  segment, whatever its number.
      Expect_Page ("embedded page 2",
                   To_Array (Segment (3, 48, 2, Info_2) & Segment (4, 38, 2, Region_2)), No_Bytes, Second);
      --  A page without regions is its default pixel value.
      Expect_Page ("empty page", To_Array (Cases.Page_Stream (9, 4, Empty, Default_Pixel => 1)), No_Bytes,
                   Blank (9, 4, 1));
   end Test_Organisations;

   procedure Test_API (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Item   : constant Cases.Case_Item := Find_Case ("generic.arith.template 1");
      Data   : constant Jpeglib.Streams.Byte_Array := Enc.To_Array (Item.Data);
      Opts   : JBIG2.Options;
      Info   : JBIG2.Page_Info;
      Result : Jpeglib.Results.Result;
      Height : Natural;
   begin
      JBIG2.Read_Page_Info (Data, No_Bytes, Opts, Info, Result);
      Assert (Jpeglib.Results.Succeeded (Result), Describe (Result));
      Assert (Info.Width = 44 and then Info.Height = 27 and then Info.Height_Defined and then not Info.Striped,
              "page information");
      Assert (JBIG2.Row_Stride (Info) = 6 and then JBIG2.Required_Length (Info) = 6 * 27, "stride and length");
      declare
         Short : Jpeglib.Streams.Byte_Array (1 .. 6 * 27 - 1) := [others => 16#33#];
      begin
         JBIG2.Decode (Data, No_Bytes, Opts, Info, Short, Height, Result);
         Assert (Code_Of (Result) = Jpeglib.Errors.Output_Limit_Exceeded and then Height = 0, "short output");
         Assert (Short = [Short'Range => 16#33#], "short output is not written");
      end;
      declare
         Output : Jpeglib.Streams.Byte_Array (1 .. 6 * 27 + 5) := [others => 16#33#];
         Wrong  : JBIG2.Page_Info := Info;
      begin
         Wrong.Default_Pixel := 1;
         JBIG2.Decode (Data, No_Bytes, Opts, Wrong, Output, Height, Result);
         Assert (Code_Of (Result) = Jpeglib.Errors.Invalid_State, "page information of another page");
         JBIG2.Decode (Data, No_Bytes, Opts, Info, Output, Height, Result);
         Assert (Jpeglib.Results.Succeeded (Result) and then Height = 27, Describe (Result));
         Assert (Output (6 * 27 + 1 .. Output'Last) = [1 .. 5 => 16#33#], "bytes past the page are not written");
         Assert (Output (1 .. 6 * 27) = Enc.Packed (Item.Expected), "page");
      end;
      Opts.Max_Page_Pixels := 44 * 27 - 1;
      JBIG2.Read_Page_Info (Data, No_Bytes, Opts, Info, Result);
      Assert (Code_Of (Result) = Jpeglib.Errors.Pixel_Count_Exceeded, "page limit in Read_Page_Info");
   end Test_API;

   --  Striped page: the height comes from the last end of stripe segment.
   procedure Test_Striped (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Item   : constant Cases.Case_Item := Find_Case ("page.striped_unknown_height");
      Opts   : JBIG2.Options;
      Info   : JBIG2.Page_Info;
      Result : Jpeglib.Results.Result;
      Rows   : Enc.Bytes;
   begin
      JBIG2.Read_Page_Info (Enc.To_Array (Item.Data), No_Bytes, Opts, Info, Result);
      Assert (Jpeglib.Results.Succeeded (Result), Describe (Result));
      Assert (not Info.Height_Defined and then Info.Striped and then Info.Height = 25
              and then Info.Max_Stripe_Size = 16, "striped page information");
      Expect_Failure ("unknown height without end of stripe",
                      Enc.To_Array (Cases.Page_Stream (10, 10, Empty, Height_Field => 16#FFFF_FFFF#, Striped => True)),
                      No_Bytes, Jpeglib.Errors.Frame_Invalid_Definition, "page.unknown_height_without_stripes");
      Expect_Failure ("unknown height, not striped",
                      Enc.To_Array (Cases.Page_Stream (10, 10, Empty, Height_Field => 16#FFFF_FFFF#)),
                      No_Bytes, Jpeglib.Errors.Frame_Invalid_Definition, "page.unknown_height_not_striped");
      Enc.Put_U32 (Rows, 5);
      Expect_Failure ("stripes out of order",
                      Enc.To_Array (Cases.Page_Stream (10, 10,
                                                       Enc.Segment (11, 50, 1, Rows) & Enc.Segment (12, 50, 1, Rows),
                                                       Height_Field => 16#FFFF_FFFF#, Striped => True)),
                      No_Bytes, Jpeglib.Errors.Frame_Invalid_Definition, "page.stripe_order");
   end Test_Striped;

   --  A copy of B with byte Index (1-based) set to Value.
   function Patched (B : Enc.Bytes; Index : Positive; Value : Jpeglib.Byte) return Enc.Bytes is
      Result : Enc.Bytes := B;
   begin
      Result.Replace_Element (Index, Value);
      return Result;
   end Patched;

   function Page (Segments : Enc.Bytes) return Jpeglib.Streams.Byte_Array is
     (Enc.To_Array (Cases.Page_Stream (16, 8, Segments)));

   function U32 (Value : Long_Long_Integer) return Enc.Bytes is
      Result : Enc.Bytes;
   begin
      Enc.Put_U32 (Result, Value);
      return Result;
   end U32;

   type Arith_Access is access Enc.Arith;

   --  Malformed and unsupported input, one defect at a time.
   procedure Test_Malformed (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      use Enc;
      use Jpeglib.Errors;
      Small   : constant Image := Pattern (12, 6, 80);
      Generic_Data : constant Bytes := Generic_Region_Data (Small, 1, 1);
      Region  : constant Bytes := Segment (11, 38, 1, Generic_Data);
   begin
      Expect_Page ("baseline", Page (Region), No_Bytes,
                   Sub_Image (Small, -1, -1, 16, 8));
      Expect_Failure ("empty data", No_Bytes, No_Bytes, Frame_Invalid_Definition, "page.no_page_information");
      Expect_Failure ("truncated segment header", Enc.To_Array (Cases.Page_Stream (16, 8, Empty)) (1 .. 7), No_Bytes,
                      Source_Unexpected_EOI);
      Expect_Failure ("data length past the end",
                      Page (Segment_Header (11, 38, 1, Long_Long_Integer (Generic_Data.Length) + 1) & Generic_Data),
                      No_Bytes, Source_Unexpected_EOI);
      Expect_Failure ("region before page information",
                      To_Array (Region & Cases.Page_Stream (16, 8, Empty)), No_Bytes, Frame_Invalid_Definition,
                      "page.region_before_page_information");
      Expect_Failure ("duplicate segment number", Page (Region & Region), No_Bytes, Segment_Invalid_Length,
                      "segment.duplicate_number");
      Expect_Failure ("forward reference", Page (Segment (11, 38, 1, Generic_Data, [1 => 12])), No_Bytes,
                      Segment_Invalid_Length, "segment.forward_reference");
      Expect_Failure ("missing referred segment",
                      Page (Segment (12, 42, 1, Refinement_Region_Data (Small, Small, 0, 0, 0), [1 => 5])), No_Bytes,
                      Table_Invalid_Definition, "segment.missing_reference");
      Expect_Failure ("refinement of a non-intermediate region",
                      Page (Region & Segment (12, 42, 1, Refinement_Region_Data (Small, Small, 1, 1, 0), [1 => 11])),
                      No_Bytes, Table_Invalid_Definition, "refinement.reference");
      Expect_Failure ("colour extension region flag", Page (Segment (11, 38, 1, Patched (Generic_Data, 17, 8))),
                      No_Bytes, Unsupported_Feature, "region.colour_extension");
      Expect_Failure ("combination operator 5", Page (Segment (11, 38, 1, Patched (Generic_Data, 17, 5))),
                      No_Bytes, Frame_Invalid_Definition, "region.combination_operator");
      Expect_Failure ("extended template with TPGDON", Page (Segment (11, 38, 1, Patched (Generic_Data, 18, 24))),
                      No_Bytes, Unsupported_Feature, "generic.extended_template_tpgdon");
      Expect_Failure ("AT pixel at the current pixel",
                      Page (Segment (11, 38, 1, Generic_Region_Data (Small, 1, 1, Pixels => [(0, 0), (-3, -1),
                                                                                             (2, -2), (-2, -2)]))),
                      No_Bytes, Frame_Invalid_Definition, "generic.at_pixel");
      Expect_Failure ("AT pixel below",
                      Page (Segment (11, 38, 1, Generic_Region_Data (Small, 1, 1, Template => 3,
                                                                     Pixels => [(1, 1), others => (0, 0)]))),
                      No_Bytes, Frame_Invalid_Definition, "generic.at_pixel");
      Expect_Failure ("region wider than the dimension limit",
                      Page (Segment (11, 38, 1, Patched (Patched (Generic_Data, 1, 16#FF#), 2, 16#FF#))), No_Bytes,
                      Pixel_Count_Exceeded);
      Expect_Failure ("necessary extension", Page (Segment (11, 62, 1, U32 (16#8000_0001#))), No_Bytes,
                      Unsupported_Feature, "extension.necessary");
      Expect_Page ("ignored extension and profiles",
                   Page (Segment (8, 62, 1, U32 (16#0000_0002#)) & Segment (9, 52, 1, U32 (0)) & Region),
                   No_Bytes, Sub_Image (Small, -1, -1, 16, 8));
      Expect_Failure ("colour palette", Page (Segment (11, 54, 1, U32 (0))), No_Bytes, Unsupported_Feature,
                      "segment.colour_palette");
      Expect_Failure ("unknown segment type", Page (Segment (11, 33, 1, U32 (0))), No_Bytes, Unsupported_Feature,
                      "segment.type");
      Expect_Failure ("page width 0", To_Array (Segment (10, 48, 1, Page_Info_Data (0, 5))), No_Bytes,
                      Frame_Invalid_Definition, "page.width");
      declare
         Coded : Bytes := Generic_Region_Data (Small, 0, 0, Unknown_Length => True);
      begin
         --  Without its end sequence and row count, the last segment.
         Coded.Delete_Last (6);
         Expect_Failure ("unknown length without the end sequence",
                         To_Array (Segment (10, 48, 1, Page_Info_Data (16, 8))
                                   & Segment (11, 38, 1, Coded, Unknown_Length => True)),
                         No_Bytes, Segment_Invalid_Length, "segment.unknown_length_unterminated");
      end;
      Expect_Failure ("unknown length in a random-access file",
                      To_Array (File_Header (False, 1) & Segment_Header (10, 48, 1, 19)
                                & Segment_Header (11, 38, 1, 16#FFFF_FFFF#) & Page_Info_Data (16, 8)
                                & Generic_Region_Data (Small, 0, 0, Unknown_Length => True)),
                      No_Bytes, Segment_Invalid_Length, "segment.unknown_length_random_access", Kind => JBIG2.File);
      Expect_Failure ("row count larger than the region",
                      Page (Segment (11, 38, 1, Patched (Generic_Region_Data (Small, 0, 0, Unknown_Length => True),
                                                         Natural (Generic_Region_Data (Small, 0, 0,
                                                                  Unknown_Length => True).Length), 7),
                                     Unknown_Length => True)),
                      No_Bytes, Frame_Invalid_Definition, "generic.row_count");
      --  Huffman tables.
      Expect_Failure ("over-subscribed user table",
                      Page (Segment (11, 53, 1,
                                     Table_Segment_Data (User_Table (0, [1, 1, 1], [0, 0, 0], 2, 2), 2, 2))),
                      No_Bytes, Huffman_Invalid_Definition, "huffman.not_prefix_code");
      Expect_Failure ("reserved table flag",
                      Page (Segment (11, 53, 1,
                                     Patched (Table_Segment_Data (User_Table (0, [1, 2], [0, 0], 3, 3), 2, 2), 1,
                                              16#80#))),
                      No_Bytes, Huffman_Invalid_Definition, "table.reserved_flag");
      --  MMR: runs and vertical modes past the end of the row.
      declare
         W     : Bit_Writer;
         Data  : Bytes := Region_Info (8, 1, 0, 0);
      begin
         Put_U8 (Data, 1);
         Put_Bits (W, 2#001#, 3);
         Put_Bits (W, 2#00111#, 5);        --  white run 10
         Put_Bits (W, 2#0000110111#, 10);  --  black run 0
         Data.Append (W.Output);
         Expect_Failure ("MMR run past the row", Page (Segment (11, 38, 1, Data)), No_Bytes,
                         Entropy_Invalid_Category);
      end;
      declare
         W     : Bit_Writer;
         Data  : Bytes := Region_Info (8, 1, 0, 0);
      begin
         Put_U8 (Data, 1);
         Put_Bits (W, 2#0000011#, 7);      --  VR3 with b1 at the end of the row
         Data.Append (W.Output);
         Expect_Failure ("MMR vertical mode past the row", Page (Segment (11, 38, 1, Data)), No_Bytes,
                         Entropy_Invalid_Category, "mmr.vertical_past_row");
      end;
      --  Symbols and text.
      declare
         A      : constant Arith_Access := new Arith;
         Glyphs : Image_Vectors.Vector;
         News   : New_Symbol_Vectors.Vector;
         Flags  : Bit_Vectors.Vector;
         Inst   : Instance_Vectors.Vector;
         Dict   : Bytes;
         O      : Text_Options;
      begin
         for K in 0 .. 7 loop
            Glyphs.Append (Pattern (3, 4, 90 + K, 50));
         end loop;
         for K in 0 .. 5 loop
            News.Append (New_Symbol'(Bitmap => Glyphs (K), others => <>));
            Flags.Append (1);
         end loop;
         Dict := Symbol_Dictionary_Data (A.all, (others => <>), Image_Vectors.Empty_Vector, News, Flags);
         Inst.Append (Instance'(ID => 7, S => 1, T => 1, others => <>));
         Expect_Failure ("symbol ID out of range",
                         Page (Segment (1, 0, 1, Dict) & Segment (11, 6, 1, Text_Region_Data (16, 8, 0, 0, 0, O, Glyphs,
                                                                                               Inst), [1 => 1])),
                         No_Bytes, Entropy_Invalid_Category, "text.symbol_id");
         Expect_Failure ("exported count larger than the flags",
                         Page (Segment (1, 0, 1, Patched (Dict, 13, 7))), No_Bytes, Segment_Invalid_Length,
                         "symbols.exported_count");
         Expect_Failure ("text region referring to a missing dictionary",
                         Page (Segment (11, 6, 1, Text_Region_Data (16, 8, 0, 0, 0, O, Glyphs, Inst), [1 => 1])),
                         No_Bytes, Table_Invalid_Definition, "segment.missing_reference");
         Expect_Failure ("halftone referring to a symbol dictionary",
                         Page (Segment (1, 0, 1, Dict)
                               & Segment (11, 22, 1, Halftone_Region_Data (16, 8, 0, 0, 0, (Grid_Width => 2,
                                          Grid_Height => 2, Step_X => 1024, others => <>), 2, 4, 4, [0, 1, 1, 0]),
                                          [1 => 1])),
                         No_Bytes, Table_Invalid_Definition, "halftone.reference_type");
      end;
   end Test_Malformed;

   Robust_Limits : constant JBIG2.Options :=
     (Max_Page_Pixels => 1_000_000, Max_Region_Pixels => 1_000_000, Max_Symbols => 10_000,
      Max_Symbol_Instances => 10_000, Max_Segments => 1_000, Max_Table_Lines => 1_000, Max_Patterns => 1_000,
      Max_Aggregation_Instances => 1_000, Max_Working_Bytes => 64 * 1024 * 1024, Max_Pixel_Operations => 20_000_000,
      others => <>);

   --  Every prefix of several streams, and every byte flipped, ends in a
   --  result: never an exception, never an internal invariant failure.
   procedure Test_Truncation_And_Corruption (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Names : constant array (1 .. 10) of Ada.Strings.Unbounded.Unbounded_String :=
        [Ada.Strings.Unbounded.To_Unbounded_String ("generic.arith.template 0.tpgdon"),
         Ada.Strings.Unbounded.To_Unbounded_String ("generic.extended.at"),
         Ada.Strings.Unbounded.To_Unbounded_String ("generic.mmr.no_eofb"),
         Ada.Strings.Unbounded.To_Unbounded_String ("generic.unknown_length.mmr"),
         Ada.Strings.Unbounded.To_Unbounded_String ("refinement.chain"),
         Ada.Strings.Unbounded.To_Unbounded_String ("text.arith.op 2.refine"),
         Ada.Strings.Unbounded.To_Unbounded_String ("text.huffman.variant 4"),
         Ada.Strings.Unbounded.To_Unbounded_String ("symbols.refagg.huffman.rtemplate 0"),
         Ada.Strings.Unbounded.To_Unbounded_String ("halftone.variant 3"),
         Ada.Strings.Unbounded.To_Unbounded_String ("page.striped_unknown_height")];
      Failures : Natural := 0;
      Runs     : Natural := 0;

      procedure Check (Label : String; Data, Globals : Jpeglib.Streams.Byte_Array) is
         Result : constant Jpeglib.Results.Result := Outcome (Data, Globals, Robust_Limits);
      begin
         Runs := Runs + 1;
         Assert (Code_Of (Result) /= Jpeglib.Errors.Internal_Invariant_Failed, Label & ": " & Describe (Result));
         if not Jpeglib.Results.Succeeded (Result) then
            Failures := Failures + 1;
         end if;
      end Check;
   begin
      for Name of Names loop
         declare
            Item    : constant Cases.Case_Item := Find_Case (Ada.Strings.Unbounded.To_String (Name));
            Data    : constant Jpeglib.Streams.Byte_Array := Enc.To_Array (Item.Data);
            Globals : constant Jpeglib.Streams.Byte_Array := Enc.To_Array (Item.Globals);
         begin
            for Last in Data'First - 1 .. Data'Last - 1 loop
               Check (Ada.Strings.Unbounded.To_String (Name) & " cut at" & Last'Image, Data (Data'First .. Last),
                      Globals);
            end loop;
            for Last in Globals'First - 1 .. Globals'Last - 1 loop
               Check (Ada.Strings.Unbounded.To_String (Name) & " globals cut at" & Last'Image, Data,
                      Globals (Globals'First .. Last));
            end loop;
            for K in Data'Range loop
               for Mask of Jpeglib.Streams.Byte_Array'[16#FF#, 16#01#, 16#80#] loop
                  declare
                     Changed : Jpeglib.Streams.Byte_Array := Data;
                  begin
                     Changed (K) := Changed (K) xor Mask;
                     Check (Ada.Strings.Unbounded.To_String (Name) & " byte" & K'Image & " flipped", Changed,
                            Globals);
                  end;
               end loop;
            end loop;
         end;
      end loop;
      Assert (Failures > Runs / 3, "most damaged streams are rejected:" & Failures'Image & " of" & Runs'Image);
   end Test_Truncation_And_Corruption;

   type Name_List is array (Positive range <>) of Ada.Strings.Unbounded.Unbounded_String;

   --  T.88 Amendment 2: GBTEMPLATE 0 with EXTTEMPLATE 1 and twelve AT pixels.
   procedure Test_Extended_Template (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      use Enc;
      use Jpeglib.Errors;
      State : Long_Long_Integer := 12_345;

      function Next (Modulus : Positive) return Natural is
      begin
         State := (State * 1_103_515_245 + 12_345) mod 2 ** 31;
         return Natural ((State / 65_536) mod Long_Long_Integer (Modulus));
      end Next;

      --  A pixel of the field of Figure 7 at most Reach away.
      function Random_Pixel (Reach : Positive) return AT_Pixel is
         Y : constant Integer := -Next (Reach + 1);
      begin
         return (if Y = 0 then (-1 - Next (Reach), 0) else (Next (2 * Reach + 1) - Reach, Y));
      end Random_Pixel;

      function Region (Data : Bytes; Kind : Natural := 38; Width, Height : Natural) return Jpeglib.Streams.Byte_Array
      is (To_Array (Cases.Page_Stream (Width, Height, Segment (11, Kind, 1, Data))));

      --  The twelve pixels of Figure 3(a) (template 0) that are not among
      --  Figure 3(b)'s four fixed pixels, the AT pixels last.
      type Pixel_List is array (1 .. 12) of AT_Pixel;
      Small : constant Image := Pattern (12, 6, 80);
      Twelve_Far : constant Extended_AT_Pixels :=
        [(-9, 0), (3, -7), (-1, -1), (0, -2), (2, -1), (-20, -2),
         (-3, 0), (-4, 0), (8, -3), (3, -1), (-2, -2), (1, -9)];
   begin
      --  A template-0 region whose AT pixels move anywhere is an extended
      --  region of the same sixteen pixels: Figure 3(b)'s four fixed pixels
      --  are fixed pixels of Figure 3(a), so its twelve AT pixels can take the
      --  other twelve, in any order. The coded data is the same and must
      --  decode to the same bitmap. Round 1 uses both nominal layouts, which
      --  cover the same sixteen pixels.
      for Round in 1 .. 60 loop
         declare
            I      : constant Image := Pattern (19 + Round mod 23, 7 + Round mod 9, Round, 15 + Round mod 60);
            Four   : AT_Pixels := Nominal (0);
            List   : Pixel_List;
            Twelve : Extended_AT_Pixels;
            Normal : Bytes;
            Ext    : Bytes;
         begin
            if Round > 1 then
               for K in Four'Range loop
                  Four (K) := Random_Pixel (1 + Round mod 9);
               end loop;
            end if;
            List := [(-1, -2), (0, -2), (1, -2), (-2, -1), (2, -1), (-4, 0), (-3, 0), (-2, 0),
                     Four (1), Four (2), Four (3), Four (4)];
            if Round = 1 then
               Twelve := Extended_Nominal;
            else
               for K in reverse 2 .. List'Last loop   --  a shuffle
                  declare
                     J    : constant Positive := 1 + Next (K);
                     Swap : constant AT_Pixel := List (K);
                  begin
                     List (K) := List (J);
                     List (J) := Swap;
                  end;
               end loop;
               for K in Twelve'Range loop
                  Twelve (K) := List (K);
               end loop;
            end if;
            Normal := Generic_Region_Data (I, 0, 0, Pixels => Four);
            --  Region information (17 bytes), flags, 8 AT bytes, coded data.
            for K in 1 .. 17 loop
               Ext.Append (Normal (K));
            end loop;
            Put_U8 (Ext, 16#10#);
            for P of Twelve loop
               Put_U8 (Ext, Long_Long_Integer (P.X) mod 256);
               Put_U8 (Ext, Long_Long_Integer (P.Y) mod 256);
            end loop;
            for K in 27 .. Natural (Normal.Length) loop
               Ext.Append (Normal (K));
            end loop;
            Expect_Page ("template 0, round" & Round'Image, Region (Normal, 38, I.Width, I.Height), No_Bytes, I);
            Expect_Page ("same pixels, extended, round" & Round'Image, Region (Ext, 38, I.Width, I.Height), No_Bytes,
                         I);
         end;
      end loop;
      --  The test encoder's extended template (its own gathering order), with
      --  AT pixels far and near, up to the field's limits of -128 .. 127.
      for Round in 1 .. 40 loop
         declare
            I      : constant Image := Pattern (30 + Round mod 31, 10 + Round mod 13, 100 + Round, 10 + Round mod 70);
            Twelve : Extended_AT_Pixels;
            Kind   : constant Natural := (if Round mod 3 = 0 then 39 else 38);
         begin
            for K in Twelve'Range loop
               Twelve (K) := Random_Pixel (if K = 12 then 127 else 1 + (Round * K) mod 30);
            end loop;
            if Round = 40 then
               Twelve (1) := (-128, 0);
               Twelve (2) := (127, -1);
               Twelve (3) := (-128, -128);
            end if;
            Expect_Page ("extended template, round" & Round'Image,
                         Region (Extended_Generic_Region_Data (I, 0, 0, Twelve), Kind, I.Width, I.Height), No_Bytes,
                         I);
         end;
      end loop;
      --  AT pixels outside the field of Figure 7.
      for K in 1 .. 12 loop
         for Bad of Pixel_List'[(0, 0), (1, 0), (0, 1), (-3, 2), others => (5, 0)] loop
            declare
               Twelve : Extended_AT_Pixels := Extended_Nominal;
            begin
               Twelve (K) := Bad;
               Expect_Failure ("AT pixel" & K'Image & " at" & Bad.X'Image & Bad.Y'Image,
                               Page (Segment (11, 38, 1, Extended_Generic_Region_Data (Small, 1, 1, Twelve))),
                               No_Bytes, Frame_Invalid_Definition, "generic.at_pixel");
            end;
         end loop;
      end loop;
      --  TPGDON with the extended template has no defined SLTP context.
      Expect_Failure ("TPGDON", Page (Segment (11, 38, 1, Extended_Generic_Region_Data (Small, 1, 1, TPGDON => True))),
                      No_Bytes, Unsupported_Feature, "generic.extended_template_tpgdon");
      --  The AT flags field is 24 bytes: cut inside it.
      declare
         Full : constant Bytes := Extended_Generic_Region_Data (Small, 1, 1);
         Cut  : Bytes;
      begin
         for K in 1 .. 17 + 1 + 23 loop
            Cut.Append (Full (K));
         end loop;
         Expect_Failure ("AT flags cut at 23 bytes", Page (Segment (11, 38, 1, Cut)), No_Bytes, Source_Unexpected_EOI);
      end;
      --  EXTTEMPLATE is unused with MMR or with GBTEMPLATE 1 .. 3 (Table 2
      --  note e)): the region decodes as without it.
      for Template in 1 .. 3 loop
         Expect_Page ("EXTTEMPLATE with template" & Template'Image,
                      Page (Segment (11, 38, 1,
                                     Patched (Generic_Region_Data (Small, 1, 1, Template => Template,
                                                                   Pixels => Nominal (Template)),
                                              18, Jpeglib.Byte (Template * 2 + 16)))),
                      No_Bytes, Sub_Image (Small, -1, -1, 16, 8));
      end loop;
      --  An intermediate extended region, refined onto the page.
      declare
         Base    : constant Image := Pattern (24, 14, 77);
         Refined : Image := Base;
      begin
         for K in 0 .. 30 loop
            Set (Refined, (K * 5) mod 24, (K * 3) mod 14, 1 - Get (Refined, (K * 5) mod 24, (K * 3) mod 14));
         end loop;
         Expect_Page ("intermediate extended region",
                      To_Array (Cases.Page_Stream
                        (24, 14, Segment (11, 36, 1, Extended_Generic_Region_Data (Base, 0, 0, Twelve_Far))
                                 & Segment (12, 42, 1, Refinement_Region_Data (Refined, Base, 0, 0), [1 => 11]))),
                      No_Bytes, Refined);
      end;
      --  A file whose header flags (D.4.2) say that 12 AT pixels are used.
      declare
         File : Bytes := File_Header (True, 1)
           & Cases.Page_Stream (16, 8, Segment (11, 38, 1, Extended_Generic_Region_Data (Small, 1, 1)));
      begin
         Assert (File.Element (9) = 1, "sequential file header flags");
         File.Replace_Element (9, 5);
         Expect_Page ("file header bit 2", To_Array (File), No_Bytes, Sub_Image (Small, -1, -1, 16, 8), JBIG2.File);
      end;
      Expect_Page ("EXTTEMPLATE with MMR",
                   Page (Segment (11, 38, 1, Patched (Generic_Region_Data (Small, 1, 1, MMR => True), 18, 17))),
                   No_Bytes, Sub_Image (Small, -1, -1, 16, 8));
   end Test_Extended_Template;

   --  The conformance data of T.88 (08/2018) Annex K -------------------------

   function Fixture (Name : String) return Jpeglib.Streams.Byte_Array is
      Text : constant String := Project_Tools.Files.Read_Raw_File
        (Project_Tools.Files.Join (Jpeglib_Testing.Fixtures.Project_Root, "tests/fixtures/jbig2/" & Name));
      Data : Jpeglib.Streams.Byte_Array (1 .. Text'Length);
   begin
      for K in Data'Range loop
         Data (K) := Jpeglib.Byte (Character'Pos (Text (Text'First + K - 1)));
      end loop;
      return Data;
   end Fixture;

   --  A 1-bit Windows bitmap (as the Annex K data uses): 1 where the pixel's
   --  palette colour is black.
   function Read_BMP (Data : Jpeglib.Streams.Byte_Array) return Enc.Image is
      function U32 (At_Byte : Natural) return Natural is
        (Natural (Data (Data'First + At_Byte)) + 256 * Natural (Data (Data'First + At_Byte + 1))
         + 65_536 * Natural (Data (Data'First + At_Byte + 2)) + 16_777_216 * Natural (Data (Data'First + At_Byte + 3)));
      Offset  : constant Natural := U32 (10);
      Width   : constant Natural := U32 (18);
      Height  : constant Natural := U32 (22);
      Palette : constant Natural := 14 + U32 (14);
      Stride  : constant Natural := (Width + 31) / 32 * 4;
      function Black (Index : Natural) return Boolean is
        (for all K in 0 .. 2 => Data (Data'First + Palette + 4 * Index + K) = 0);
      Result  : Enc.Image := Enc.Blank (Width, Height);
   begin
      Assert (Data (Data'First .. Data'First + 1) = [66, 77] and then Natural (Data (Data'First + 28)) = 1,
              "a 1-bit BMP");
      Assert (Black (0) /= Black (1), "a black and white palette");
      for Y in 0 .. Height - 1 loop
         for X in 0 .. Width - 1 loop
            declare
               Row   : constant Natural := Offset + (Height - 1 - Y) * Stride;   --  rows bottom-up
               Index : constant Natural := Natural (Data (Data'First + Row + X / 8)) / 2 ** (7 - X mod 8) mod 2;
            begin
               Enc.Set (Result, X, Y, (if Black (Index) then 1 else 0));
            end;
         end loop;
      end loop;
      return Result;
   end Read_BMP;

   --  The Annex K streams were made by the Annex K sample software, whose
   --  symbol dictionaries and text regions Poppler, MuPDF and this decoder
   --  all refuse (their export flags give more symbols than defined, and
   --  the text regions refer to no symbol dictionary). Their generic
   --  regions are sound: each covers the whole 64 x 56 page with OR, and
   --  the text region draws into the 37 x 8 rectangle at (4, 1) only. So a
   --  page of the stream's page information and generic region alone must
   --  equal the reconstructed image outside that rectangle, and within it
   --  have no black pixel the image lacks.
   procedure Test_ITU_Conformance (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      One : constant Enc.Image := Read_BMP (Fixture ("codeStreamTest1.bmp"));

      procedure Check (Name : String; Generic_First, Generic_Last : Positive; Flags : Jpeglib.Byte) is
         Data  : constant Jpeglib.Streams.Byte_Array := Fixture (Name);
         --  The page information segment (number 0) is bytes 14 .. 43.
         Page  : constant Jpeglib.Streams.Byte_Array :=
           Data (14 .. 43) & Data (Generic_First .. Generic_Last)
           & [0, 0, 0, 9, 49, 0, 1, 0, 0, 0, 0];   --  end of page
         Info   : JBIG2.Page_Info;
         Pixels : Enc.Bytes;
         Result : Jpeglib.Results.Result;
      begin
         Assert (Natural (Data (Generic_First + 4)) mod 64 = 39 and then Data (Generic_First + 28) = Flags,
                 Name & ": an immediate lossless generic region with flags" & Flags'Image);
         Assert (Data (Generic_First + 11 .. Generic_First + 26)
                 = Jpeglib.Streams.Byte_Array'[0, 0, 0, 64, 0, 0, 0, 56, 0, 0, 0, 0, 0, 0, 0, 0],
                 Name & ": the region is the whole page");
         Decode (Page, No_Bytes, (others => <>), Info, Pixels, Result);
         Assert (Jpeglib.Results.Succeeded (Result), Name & ": " & Describe (Result));
         for Y in 0 .. 55 loop
            for X in 0 .. 63 loop
               declare
                  Got  : constant Natural := Natural (Pixels.Element (Y * 8 + X / 8 + 1)) / 2 ** (7 - X mod 8) mod 2;
                  Want : constant Natural := Enc.Get (One, X, Y);
               begin
                  if X in 4 .. 40 and then Y in 1 .. 8 then
                     Assert (Got <= Want, Name & ": black pixel in the text rectangle at" & X'Image & Y'Image);
                  else
                     Assert (Got = Want, Name & ": pixel" & X'Image & Y'Image);
                  end if;
               end;
            end loop;
         end loop;
      end Check;
   begin
      Assert (One.Width = 64 and then One.Height = 56, "codeStreamTest1.bmp is 64 x 56");
      Check ("codeStreamTest1_TT2.jb2", 139, 288, 0);    --  template 0
      Check ("codeStreamTest1_TT3.jb2", 134, 283, 0);    --  template 0
      Check ("codeStreamTest1_TT4.jb2", 134, 271, 2);    --  template 1
      Check ("codeStreamTest1_TT5.jb2", 171, 320, 0);    --  template 0
      Check ("codeStreamTest1_TT7.jb2", 134, 299, 16);   --  template 0, EXTTEMPLATE 1
      --  The whole files fail cleanly.
      for Name of Name_List'[Ada.Strings.Unbounded.To_Unbounded_String ("codeStreamTest1_TT7.jb2"),
                             Ada.Strings.Unbounded.To_Unbounded_String ("codeStreamTest1_TT1.jb2"),
                             Ada.Strings.Unbounded.To_Unbounded_String ("codeStreamTest2_TT6.jb2"),
                             Ada.Strings.Unbounded.To_Unbounded_String ("codeStreamTest3_TT8.jb2")]
      loop
         declare
            Result : constant Jpeglib.Results.Result :=
              Outcome (Fixture (Ada.Strings.Unbounded.To_String (Name)), No_Bytes, Kind => JBIG2.File);
         begin
            Assert (not Jpeglib.Results.Succeeded (Result)
                    and then Code_Of (Result) /= Jpeglib.Errors.Internal_Invariant_Failed,
                    Ada.Strings.Unbounded.To_String (Name) & ": " & Describe (Result));
         end;
      end loop;
   end Test_ITU_Conformance;

   --  Each caller-visible limit stops a stream that needs a little more.
   procedure Test_Limits (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      use Jpeglib.Errors;

      procedure Expect_Limit (Case_Name : String; Opts : JBIG2.Options; Code : Error_Code; Identifier : String) is
         Item : constant Cases.Case_Item := Find_Case (Case_Name);
      begin
         Expect_Failure (Case_Name & " / " & Identifier, Enc.To_Array (Item.Data), Enc.To_Array (Item.Globals), Code,
                         Identifier, Opts);
         --  The same stream decodes with the defaults.
         Expect_Page (Case_Name, Enc.To_Array (Item.Data), Enc.To_Array (Item.Globals), Item.Expected);
      end Expect_Limit;

      O : JBIG2.Options;
   begin
      O := (others => <>);
      O.Max_Page_Pixels := 44 * 27 - 1;
      Expect_Limit ("generic.arith.template 0", O, Pixel_Count_Exceeded, "limit.page_pixels");
      O := (others => <>);
      O.Max_Region_Pixels := 37 * 23 - 1;
      Expect_Limit ("generic.arith.template 0", O, Pixel_Count_Exceeded, "limit.region_pixels");
      O := (others => <>);
      O.Max_Segments := 2;
      Expect_Limit ("generic.arith.template 0", O, Metadata_Limit_Exceeded, "limit.segments");
      O := (others => <>);
      O.Max_Symbols := 5;
      Expect_Limit ("text.arith.corner 1", O, Metadata_Limit_Exceeded, "limit.symbols");
      O := (others => <>);
      O.Max_Symbol_Instances := 13;
      Expect_Limit ("text.arith.corner 1", O, Metadata_Limit_Exceeded, "limit.symbol_instances");
      O := (others => <>);
      O.Max_Table_Lines := 2;
      Expect_Limit ("text.huffman.user_tables", O, Metadata_Limit_Exceeded, "limit.table_lines");
      O := (others => <>);
      O.Max_Patterns := 7;
      Expect_Limit ("halftone.variant 2", O, Metadata_Limit_Exceeded, "limit.patterns");
      O := (others => <>);
      O.Max_Aggregation_Instances := 2;
      Expect_Limit ("symbols.refagg.arith.rtemplate 1", O, Metadata_Limit_Exceeded, "limit.aggregation_instances");
      O := (others => <>);
      O.Max_Working_Bytes := 2_000;
      Expect_Limit ("generic.mmr", O, Output_Limit_Exceeded, "limit.working_bytes");
      O := (others => <>);
      O.Max_Pixel_Operations := 1_000;
      Expect_Limit ("generic.arith.template 0", O, Output_Limit_Exceeded, "limit.pixel_operations");
   end Test_Limits;

   Calls   : Natural := 0;
   Stop_At : Natural := 0;

   function Counting return Boolean is
   begin
      Calls := Calls + 1;
      return Calls /= Stop_At;
   end Counting;

   --  Cancellation at every poll of a few streams fails with
   --  Operation_Cancelled, and the decoder never polls again.
   procedure Test_Cancellation (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Opts : JBIG2.Options;
   begin
      Opts.Continue := Counting'Access;
      for Name of Name_List'[Ada.Strings.Unbounded.To_Unbounded_String ("text.huffman.variant 4"),
                             Ada.Strings.Unbounded.To_Unbounded_String ("symbols.refagg.arith.rtemplate 0"),
                             Ada.Strings.Unbounded.To_Unbounded_String ("halftone.variant 5"),
                             Ada.Strings.Unbounded.To_Unbounded_String ("generic.mmr.long_runs")]
      loop
         declare
            Label   : constant String := Ada.Strings.Unbounded.To_String (Name);
            Item    : constant Cases.Case_Item := Find_Case (Label);
            Data    : constant Jpeglib.Streams.Byte_Array := Enc.To_Array (Item.Data);
            Globals : constant Jpeglib.Streams.Byte_Array := Enc.To_Array (Item.Globals);
            Total   : Natural;
         begin
            Calls := 0;
            Stop_At := 0;
            Expect_Page (Label, Data, Globals, Item.Expected, Opts => Opts);
            Total := Calls;
            Assert (Total >= Item.Expected.Height, Label & ": polled at least once per row:" & Total'Image);
            for Stop in 1 .. Total loop
               Calls := 0;
               Stop_At := Stop;
               declare
                  Result : constant Jpeglib.Results.Result := Outcome (Data, Globals, Opts);
               begin
                  Assert (Code_Of (Result) = Jpeglib.Errors.Operation_Cancelled,
                          Label & ": stop" & Stop'Image & ": " & Describe (Result));
                  Assert (Calls = Stop, Label & ": polled after False, stop" & Stop'Image);
               end;
            end loop;
         end;
      end loop;
   end Test_Cancellation;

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
      Register_Routine (T, Test_Cases_Not_Blank'Access, "JBIG2 test cases are not one colour");
      Register_Routine (T, Test_Organisations'Access, "embedded, sequential and random-access organisations");
      Register_Routine (T, Test_API'Access, "two-phase API: page information, output length, page match");
      Register_Routine (T, Test_Striped'Access, "striped pages of unknown height");
      Register_Routine (T, Test_Malformed'Access, "malformed and unsupported input");
      Register_Routine (T, Test_Extended_Template'Access, "extended template (T.88 Amendment 2), 12 AT pixels");
      Register_Routine (T, Test_ITU_Conformance'Access, "T.88 Annex K conformance data, extended template");
      Register_Routine (T, Test_Truncation_And_Corruption'Access, "every truncation and flipped byte ends in a result");
      Register_Routine (T, Test_Limits'Access, "caller-visible limits");
      Register_Routine (T, Test_Cancellation'Access, "cancellation at every poll");
   end Register_Tests;

end Jpeglib_Testing.Test_JBIG2;
