with Ada.Containers.Indefinite_Vectors;
with Ada.Directories;
with Ada.Exceptions;
with Ada.Strings.Unbounded;
with Ada.Unchecked_Deallocation;
with AUnit.Assertions;
with Interfaces;
with Jpeglib.Errors;
with Jpeglib.Internal.J2K;
with Jpeglib.Internal.J2K.Tiles;
with Jpeglib.Internal.J2K.Wavelets;
with Jpeglib.JPEG2000;
with Jpeglib.Results;
with Jpeglib.Streams;
with Jpeglib_Testing.Fixtures;
with Jpeglib_Testing.J2K_Cases;
with Jpeglib_Testing.J2K_Writer;
with Project_Tools.Files;

package body Jpeglib_Testing.Test_JPEG2000_Tiles is

   use AUnit.Assertions;
   use Ada.Strings.Unbounded;
   use type Interfaces.Integer_32;
   use type Interfaces.Integer_64;
   use type Jpeglib.Byte;
   use type Jpeglib.Byte_Count;
   use type Jpeglib.Errors.Error_Code;

   package J renames Jpeglib.JPEG2000;
   package W renames Jpeglib_Testing.J2K_Writer;
   package Cases renames Jpeglib_Testing.J2K_Cases;
   package Errors renames Jpeglib.Errors;
   package JT renames Jpeglib.Internal.J2K.Tiles;
   package WT renames Jpeglib.Internal.J2K.Wavelets;

   use type J.Sample_Count;
   use type J.Channel_Count;
   use type J.Header_Info;
   use type J.Sample_Array;
   use type Jpeglib.Streams.Byte_Array;

   subtype Bytes is Jpeglib.Streams.Byte_Array;
   subtype Int64 is Interfaces.Integer_64;

   type Sample_Access is access J.Sample_Array;
   type Wide_Access is access J.Wide_Sample_Array;
   type Flag_Array is array (J.Sample_Index range <>) of Boolean;
   type Flag_Access is access Flag_Array;
   procedure Free is new Ada.Unchecked_Deallocation (J.Sample_Array, Sample_Access);
   procedure Free is new Ada.Unchecked_Deallocation (J.Wide_Sample_Array, Wide_Access);
   procedure Free is new Ada.Unchecked_Deallocation (Flag_Array, Flag_Access);

   function Code_Of (R : Jpeglib.Results.Result) return Errors.Error_Code is (R.First_Error.Code);

   function Describe (R : Jpeglib.Results.Result) return String is
     (Errors.Error_Code'Image (R.First_Error.Code) & " detail" & R.First_Error.Context.Detail'Image);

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

   package Name_Vectors is new Ada.Containers.Indefinite_Vectors (Positive, String);
   package Name_Sorting is new Name_Vectors.Generic_Sorting;

   --  Every JPEG 2000 fixture (codestream or file), sorted.
   function Fixture_Names return Name_Vectors.Vector is
      Result : Name_Vectors.Vector;
      Search : Ada.Directories.Search_Type;
      Item   : Ada.Directories.Directory_Entry_Type;
   begin
      Ada.Directories.Start_Search (Search, Directory, "*", [Ada.Directories.Ordinary_File => True, others => False]);
      while Ada.Directories.More_Entries (Search) loop
         Ada.Directories.Get_Next_Entry (Search, Item);
         declare
            Name : constant String := Ada.Directories.Simple_Name (Item);
            Ext  : constant String := Ada.Directories.Extension (Name);
         begin
            if Ext = "j2k" or else Ext = "jp2" or else Ext = "jpx" or else Ext = "jpf" then
               Result.Append (Name);
            end if;
         end;
      end loop;
      Ada.Directories.End_Search (Search);
      Name_Sorting.Sort (Result);
      Assert (Natural (Result.Length) >= 20, "the JPEG 2000 fixtures are found");
      return Result;
   end Fixture_Names;

   --  Whether every channel of Info fits Integer_32 samples.
   function Fits_32 (Info : J.Header_Info) return Boolean is
     (for all K in 1 .. Info.Channels =>
        Natural (Info.Channel (K).Precision) + (if Info.Channel (K).Signed then 0 else 1) <= 32);

   --  The tile collector ---------------------------------------------------

   Expected      : J.Header_Info;
   Assembled     : Sample_Access;
   Seen          : Flag_Access;
   Previous_Tile : Integer := -1;
   Calls         : Natural := 0;
   Cancel_At     : Integer := -1;
   Raise_At      : Integer := -1;
   Problem       : Unbounded_String;

   procedure Note (Text : String) is
   begin
      if Problem = Null_Unbounded_String then
         Problem := To_Unbounded_String (Text);
      end if;
   end Note;

   --  Copies each tile's samples into Assembled at Decode's positions and
   --  checks that each lands once, inside its channel, in tile order.
   procedure Collect (View : J.Tile_View; Continue : out Boolean) is
      Tile : constant Natural := J.Tile_Index (View);
   begin
      Calls := Calls + 1;
      Continue := Tile /= Cancel_At;
      if Tile = Raise_At then
         raise Program_Error with "sink failure";
      end if;
      if Tile <= Previous_Tile then
         Note ("tile" & Tile'Image & " after tile" & Previous_Tile'Image);
      end if;
      Previous_Tile := Tile;
      if J.Channels (View) /= Expected.Channels then
         Note ("channel count");
         return;
      end if;
      for K in 1 .. J.Channels (View) loop
         declare
            Width  : constant Natural := Natural (Expected.Channel (K).Width);
            Height : constant Natural := Natural (Expected.Channel (K).Height);
            Base   : constant J.Sample_Count := J.Channel_Offset (Expected, K);
         begin
            if J.First_X (View, K) > J.Last_X (View, K) or else J.Last_X (View, K) > Width
              or else J.First_Y (View, K) > J.Last_Y (View, K) or else J.Last_Y (View, K) > Height
            then
               Note ("tile" & Tile'Image & " channel" & K'Image & ": area outside the channel");
            else
               for Y in J.First_Y (View, K) .. J.Last_Y (View, K) - 1 loop
                  for X in J.First_X (View, K) .. J.Last_X (View, K) - 1 loop
                     declare
                        Index : constant J.Sample_Index :=
                          Base + J.Sample_Count (Y) * J.Sample_Count (Width) + J.Sample_Count (X) + 1;
                     begin
                        if Seen (Index) then
                           Note ("tile" & Tile'Image & " channel" & K'Image & ": a sample delivered twice");
                        end if;
                        Seen (Index) := True;
                        Assembled (Index) := J.Sample (View, K, X, Y);
                     end;
                  end loop;
               end loop;
            end if;
         end;
      end loop;
   end Collect;

   --  Runs Decode_Tiles with the collector, for the image Read_Reduced_Header
   --  reports with Opts.
   procedure Run_Tiles (Data : Bytes; Opts : J.Options; Info : out J.Header_Info; Result : out Jpeglib.Results.Result)
   is
      Header : Jpeglib.Results.Result;
   begin
      J.Read_Reduced_Header (Data, (Opts with delta Max_Working_Bytes => 2 ** 30), Expected, Header);
      Assert (Jpeglib.Results.Succeeded (Header), "header: " & Describe (Header));
      if Assembled /= null then
         Free (Assembled);
         Free (Seen);
      end if;
      Assembled := new J.Sample_Array (1 .. J.Required_Length (Expected));
      Assembled.all := [others => -1];
      Seen := new Flag_Array (1 .. J.Required_Length (Expected));
      Seen.all := [others => False];
      Previous_Tile := -1;
      Calls := 0;
      Problem := Null_Unbounded_String;
      J.Decode_Tiles (Data, Opts, Info, Collect'Access, Result);
   end Run_Tiles;

   procedure Reset_Collector is
   begin
      Cancel_At := -1;
      Raise_At := -1;
   end Reset_Collector;

   --  Decode_Tiles against Decode -------------------------------------------

   --  Decode_Tiles assembled equals Decode, which equals Decode_Wide, with
   --  every sample delivered exactly once and the tiles in order.
   procedure Check_Tiles (Label : String; Data : Bytes; Opts : J.Options) is
      Info, Got : J.Header_Info;
      Result    : Jpeglib.Results.Result;
      Wide      : Wide_Access;
      Narrow    : Sample_Access;
   begin
      Reset_Collector;
      J.Read_Reduced_Header (Data, Opts, Info, Result);
      Assert (Jpeglib.Results.Succeeded (Result), Label & ": header: " & Describe (Result));
      Wide := new J.Wide_Sample_Array (1 .. J.Required_Length (Info));
      J.Decode_Wide (Data, Opts, Wide.all, Got, Result);
      Assert (Jpeglib.Results.Succeeded (Result), Label & ": Decode_Wide: " & Describe (Result));
      if not Fits_32 (Info) then
         Run_Tiles (Data, Opts, Got, Result);
         Assert (Code_Of (Result) = Errors.Unsupported_Feature and then Calls = 0,
                 Label & ": Decode_Tiles of wide samples: " & Describe (Result));
         Free (Wide);
         return;
      end if;
      Narrow := new J.Sample_Array (1 .. J.Required_Length (Info));
      J.Decode (Data, Opts, Narrow.all, Got, Result);
      Assert (Jpeglib.Results.Succeeded (Result), Label & ": Decode: " & Describe (Result));
      Assert ((for all K in Narrow'Range => Int64 (Narrow (K)) = Wide (K)), Label & ": Decode = Decode_Wide");
      Run_Tiles (Data, Opts, Got, Result);
      Assert (Jpeglib.Results.Succeeded (Result), Label & ": Decode_Tiles: " & Describe (Result));
      Assert (Got = Info, Label & ": Decode_Tiles reports the reduced header");
      Assert (Problem = Null_Unbounded_String, Label & ": " & To_String (Problem));
      Assert (Calls = Info.Tiles, Label & ": one Sink call per tile");
      Assert ((for all F of Seen.all => F), Label & ": every sample delivered");
      Assert (Assembled.all = Narrow.all, Label & ": Decode_Tiles = Decode");
      Free (Wide);
      Free (Narrow);
   end Check_Tiles;

   procedure Test_Tiles_Match_Decode (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      for Name of Fixture_Names loop
         declare
            Data   : constant Bytes := Load (Name);
            Full   : J.Header_Info;
            Result : Jpeglib.Results.Result;
         begin
            J.Read_Reduced_Header (Data, (others => <>), Full, Result);
            Assert (Jpeglib.Results.Succeeded (Result), Name & ": " & Describe (Result));
            for N in 0 .. Full.Levels loop
               Check_Tiles (Name & " reduced by" & N'Image, Data, (Reduce => N, others => <>));
            end loop;
         end;
      end loop;
      --  Every test-encoder case, the wide and odd ones included.
      for Id in Cases.Case_Id loop
         declare
            P    : constant W.Params := Cases.Params_For (Id);
            Data : constant Bytes := W.Encode (P, W.Test_Image (P, Cases.Seed_For (Id)));
         begin
            for N in 0 .. Natural'Min (P.Levels, 1) loop
               Check_Tiles (Id'Image & " reduced by" & N'Image, Data, (Reduce => N, others => <>));
            end loop;
         end;
      end loop;
   end Test_Tiles_Match_Decode;

   --  Working_Bytes_Needed --------------------------------------------------

   --  The measured need is exact: every decode succeeds with it as the
   --  limit and fails with one byte less.
   procedure Check_Working_Bytes (Label : String; Data : Bytes; Opts : J.Options) is
      Need, Again : Jpeglib.Byte_Count;
      Info, Got   : J.Header_Info;
      Result      : Jpeglib.Results.Result;
      Output      : Wide_Access;
   begin
      Reset_Collector;
      J.Working_Bytes_Needed (Data, Opts, Need, Result);
      Assert (Jpeglib.Results.Succeeded (Result) and then Need > 0, Label & ": measured: " & Describe (Result));
      J.Read_Reduced_Header (Data, Opts, Info, Result);
      Output := new J.Wide_Sample_Array (1 .. J.Required_Length (Info));
      J.Decode_Wide (Data, (Opts with delta Max_Working_Bytes => Need), Output.all, Got, Result);
      Assert (Jpeglib.Results.Succeeded (Result), Label & ": Decode_Wide within the need: " & Describe (Result));
      J.Decode_Wide (Data, (Opts with delta Max_Working_Bytes => Need - 1), Output.all, Got, Result);
      Assert (Code_Of (Result) = Errors.Output_Limit_Exceeded,
              Label & ": Decode_Wide one byte short: " & Describe (Result));
      Free (Output);
      if Fits_32 (Info) then
         Run_Tiles (Data, (Opts with delta Max_Working_Bytes => Need), Got, Result);
         Assert (Jpeglib.Results.Succeeded (Result), Label & ": Decode_Tiles within the need: " & Describe (Result));
         Run_Tiles (Data, (Opts with delta Max_Working_Bytes => Need - 1), Got, Result);
         Assert (Code_Of (Result) = Errors.Output_Limit_Exceeded,
                 Label & ": Decode_Tiles one byte short: " & Describe (Result));
      end if;
      --  The measurement itself is bounded by the limit it is given.
      J.Working_Bytes_Needed (Data, (Opts with delta Max_Working_Bytes => Need), Again, Result);
      Assert (Jpeglib.Results.Succeeded (Result) and then Again = Need, Label & ": measured within the need");
      J.Working_Bytes_Needed (Data, (Opts with delta Max_Working_Bytes => Need - 1), Again, Result);
      Assert (Code_Of (Result) = Errors.Output_Limit_Exceeded and then Again = 0,
              Label & ": measured one byte short: " & Describe (Result));
   end Check_Working_Bytes;

   procedure Test_Working_Bytes (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      for Name of Fixture_Names loop
         declare
            Data   : constant Bytes := Load (Name);
            Full   : J.Header_Info;
            Result : Jpeglib.Results.Result;
         begin
            J.Read_Reduced_Header (Data, (others => <>), Full, Result);
            for N in 0 .. Full.Levels loop
               Check_Working_Bytes (Name & " reduced by" & N'Image, Data, (Reduce => N, others => <>));
            end loop;
         end;
      end loop;
      for Id in Cases.Case_Id loop
         declare
            P : constant W.Params := Cases.Params_For (Id);
         begin
            Check_Working_Bytes (Id'Image, W.Encode (P, W.Test_Image (P, Cases.Seed_For (Id))), (others => <>));
         end;
      end loop;
   end Test_Working_Bytes;

   --  Plane widths ----------------------------------------------------------

   --  A smooth image: it codes into little data, so the planes dominate the
   --  working memory.
   function Smooth (P : W.Params) return W.Sample_Array is
      Result : W.Sample_Array (1 .. W.Sample_Count (P));
      At_K   : Positive := 1;
   begin
      for C in 1 .. P.Components loop
         for Y in 0 .. W.Component_Height (P, C) - 1 loop
            for X in 0 .. W.Component_Width (P, C) - 1 loop
               Result (At_K) := Int64 ((X * 3 + Y * 2 + C * 17) mod 2 ** P.Comp (C).Precision);
               At_K := At_K + 1;
            end loop;
         end loop;
      end loop;
      return Result;
   end Smooth;

   --  Encodes Source, checks that Decode_Tiles (or Decode_Wide, for wide
   --  samples) returns it, and returns the measured working memory.
   function Lossless_Need (Label : String; P : W.Params; Source : W.Sample_Array) return Int64 is
      Data   : constant Bytes := W.Encode (P, Source);
      Need   : Jpeglib.Byte_Count;
      Info   : J.Header_Info;
      Result : Jpeglib.Results.Result;
   begin
      Reset_Collector;
      J.Working_Bytes_Needed (Data, (others => <>), Need, Result);
      Assert (Jpeglib.Results.Succeeded (Result), Label & ": measured: " & Describe (Result));
      Run_Tiles (Data, (Max_Working_Bytes => Need, others => <>), Info, Result);
      Assert (Jpeglib.Results.Succeeded (Result), Label & ": Decode_Tiles: " & Describe (Result));
      Assert ((for all K in Source'Range => Int64 (Assembled (J.Sample_Index (K))) = Source (K)),
              Label & ": lossless");
      return Int64 (Need);
   end Lossless_Need;

   --  An ordinary 8-bit RGB image in one tile gets 32-bit planes: its
   --  working memory is about half of the 8 bytes per sample 64-bit planes
   --  took.
   procedure Test_Plane_Width_Memory (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      P : W.Params := (Width => 256, Height => 256, Components => 3, MCT => True, Levels => 5,
                       Block_W => 6, Block_H => 6, others => <>);
      N : constant Int64 := 3 * 256 * 256;
   begin
      declare
         Source : constant W.Sample_Array := Smooth (P);
         Need   : constant Int64 := Lossless_Need ("8-bit", P, Source);
         Data   : constant Bytes := W.Encode (P, Source);
         Info   : J.Header_Info;
         Result : Jpeglib.Results.Result;
      begin
         Assert (Need >= 4 * N and then Need < 4 * N + N / 2,
                 "8-bit RGB: 32-bit planes, about 4 bytes per sample:" & Need'Image);
         Run_Tiles (Data, (Max_Working_Bytes => Jpeglib.Byte_Count (5 * N), others => <>), Info, Result);
         Assert (Jpeglib.Results.Succeeded (Result), "8-bit RGB in 5 bytes per sample: " & Describe (Result));
         Run_Tiles (Data, (Max_Working_Bytes => Jpeglib.Byte_Count (4 * N), others => <>), Info, Result);
         Assert (Code_Of (Result) = Errors.Output_Limit_Exceeded,
                 "8-bit RGB in 4 bytes per sample: " & Describe (Result));
      end;
      --  24-bit samples exceed the bound: 64-bit planes, still lossless.
      for C in 1 .. 3 loop
         P.Comp (C).Precision := 24;
      end loop;
      declare
         Need : constant Int64 := Lossless_Need ("24-bit", P, Smooth (P));
      begin
         Assert (Need >= 8 * N and then Need < 8 * N + N / 2, "24-bit RGB: 64-bit planes:" & Need'Image);
      end;
      --  Seven guard bits on 12-bit samples exceed it too.
      for C in 1 .. 3 loop
         P.Comp (C).Precision := 12;
      end loop;
      P.Guard := 7;
      declare
         Need : constant Int64 := Lossless_Need ("12-bit, 7 guard bits", P, Smooth (P));
      begin
         Assert (Need >= 8 * N, "12-bit RGB with 7 guard bits: 64-bit planes:" & Need'Image);
      end;
      --  Two guard bits on 12-bit samples do not.
      P.Guard := 2;
      declare
         Need : constant Int64 := Lossless_Need ("12-bit", P, Smooth (P));
      begin
         Assert (Need < 4 * N + N / 2, "12-bit RGB: 32-bit planes:" & Need'Image);
      end;
   end Test_Plane_Width_Memory;

   --  The inverse RCT's headroom decides: parameters whose wavelet bound
   --  fits 32 bits but whose RCT bound does not get 64-bit planes with the
   --  component transform and 32-bit planes without it.
   procedure Test_RCT_Headroom (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      N : constant Int64 := 3 * 128 * 128;
      --  The test encoder's magnitude bits (E-2): Mb = guard + precision +
      --  gain - 1, its exponents one higher with the component transform.
      function Bits (Guard, Precision, Levels : Natural; MCT : Boolean) return JT.Bit_Count_Array is
        [for R in 0 .. Levels => Guard + Precision + (if R = 0 then 0 else 2) + (if MCT then 1 else 0) - 1];
   begin
      for Precision in 4 .. 24 loop
         for Guard in 0 .. 7 loop
            for Levels in 1 .. 6 loop
               if JT.Reversible_Bound (Bits (Guard, Precision, Levels, False)) <= JT.Integer_32_Limit
                 and then JT.Reversible_Bound (Bits (Guard, Precision, Levels, True)) <= JT.Integer_32_Limit
                 and then JT.RCT_Bound (JT.Reversible_Bound (Bits (Guard, Precision, Levels, True)))
                          > JT.Integer_32_Limit
               then
                  declare
                     P : W.Params := (Width => 128, Height => 128, Components => 3, Levels => Levels,
                                      Guard => Guard, Block_W => 6, Block_H => 6, others => <>);
                  begin
                     for C in 1 .. 3 loop
                        P.Comp (C).Precision := Precision;
                     end loop;
                     declare
                        Label : constant String := Precision'Image & "-bit," & Guard'Image & " guard bits,"
                          & Levels'Image & " levels";
                        Plain : constant Int64 := Lossless_Need (Label, P, Smooth (P));
                        Mixed : constant Int64 :=
                          Lossless_Need (Label & ", RCT", (P with delta MCT => True), Smooth (P));
                     begin
                        Assert (Plain < 8 * N, Label & ": 32-bit planes without the RCT:" & Plain'Image);
                        Assert (Mixed >= 8 * N, Label & ": 64-bit planes with the RCT:" & Mixed'Image);
                     end;
                  end;
                  return;
               end if;
            end loop;
         end loop;
      end loop;
      Assert (False, "parameters at the RCT's margin");
   end Test_RCT_Headroom;

   --  The SIZ marker segment's Ssiz bytes (and a JP2 ihdr's BPC) set to
   --  Precision - 1 for every component.
   function With_Precision (Data : Bytes; Precision : Positive) return Bytes is
      Result : Bytes := Data;
   begin
      for K in Result'First .. Result'Last - 8 loop
         if Result (K) = 16#FF# and then Result (K + 1) = 16#51# then
            declare
               Count : constant Natural := Natural (Result (K + 38)) * 256 + Natural (Result (K + 39));
            begin
               for C in 0 .. Count - 1 loop
                  Result (K + 40 + 3 * C) := Jpeglib.Byte (Precision - 1);
               end loop;
               return Result;
            end;
         elsif Result (K .. K + 3) = [16#69#, 16#68#, 16#64#, 16#72#] then   --  'ihdr'
            Result (K + 14) := Jpeglib.Byte (Precision - 1);
         end if;
      end loop;
      raise Program_Error with "no SIZ";
   end With_Precision;

   --  9/7 components of at most 16 bits get Float planes, of 17 bits
   --  Long_Float: the measured need grows by exactly 4 bytes per sample and
   --  per wavelet line sample.
   procedure Test_Real_Plane_Width (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      procedure Check (Name : String) is
         Data   : constant Bytes := Load (Name);
         Wider  : constant Bytes := With_Precision (Data, 17);
         Info   : J.Header_Info;
         Result : Jpeglib.Results.Result;
         Narrow, Wide : Jpeglib.Byte_Count;
         Samples, Lines : Int64 := 0;
      begin
         J.Read_Header (Data, (others => <>), Info, Result);
         Assert (Info.Tiles = 1 and then Info.Levels > 0, Name & ": one tile");
         for K in 1 .. Info.Channels loop
            Samples := Samples + Int64 (Info.Channel (K).Width) * Int64 (Info.Channel (K).Height);
            Lines := Lines + Int64'Max (Int64 (Info.Channel (K).Width), Int64 (Info.Channel (K).Height)) + 8;
         end loop;
         J.Working_Bytes_Needed (Data, (others => <>), Narrow, Result);
         Assert (Jpeglib.Results.Succeeded (Result), Name & ": " & Describe (Result));
         J.Working_Bytes_Needed (Wider, (others => <>), Wide, Result);
         Assert (Jpeglib.Results.Succeeded (Result), Name & " at 17 bits: " & Describe (Result));
         Assert (Int64 (Wide) - Int64 (Narrow) = 4 * (Samples + Lines),
                 Name & ": Float planes below 17 bits, Long_Float at 17:" & Narrow'Image & Wide'Image);
         Check_Tiles (Name & " at 17 bits", Wider, (others => <>));
         Check_Working_Bytes (Name & " at 17 bits", Wider, (others => <>));
      end Check;
   begin
      Check ("ffmpeg-gray16-97.jp2");
      Check ("pillow-rgb-97-pcrl-layers.jp2");
   end Test_Real_Plane_Width;

   --  The bounds ----------------------------------------------------------

   Seed : Interfaces.Unsigned_64 := 16#2545_F491_4F6C_DD1D#;

   function Next return Int64 is
      use type Interfaces.Unsigned_64;
   begin
      Seed := Seed * 6_364_136_223_846_793_005 + 1_442_695_040_888_963_407;
      return Int64 (Interfaces.Shift_Right (Seed, 33));
   end Next;

   --  The values of the bit counts the 5/3 bound turns into 32-bit planes,
   --  and the inverse transforms on extreme and random coefficients never
   --  exceed the bounds.
   procedure Test_Bounds (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      package Filter_53 is new WT.Filter_53 (Int64, WT.Int64_Plane);
      package Filter_97 is new WT.Filter_97 (Long_Float, WT.Real_Plane);
      S : Jpeglib.Internal.J2K.Session;
      --  8-bit samples, 2 guard bits, 5 levels: Mb 9 for LL, 11 above (E-2).
      Ordinary : constant JT.Bit_Count_Array := [9, 11, 11, 11, 11, 11];
      Deep     : constant JT.Bit_Count_Array := [25, 27, 27, 27, 27, 27];
   begin
      Assert (JT.RCT_Bound (JT.Reversible_Bound (Ordinary)) <= JT.Integer_32_Limit, "8-bit, 5 levels: 32 bits");
      Assert (JT.Reversible_Bound (Deep) > JT.Integer_32_Limit, "24-bit, 5 levels: 64 bits");
      Assert (JT.Reversible_Bound ([61, 61, 61]) = JT.Saturation, "saturation");
      Assert (JT.Reversible_Bound ([5]) = 2 ** 5, "no level: the coefficients");
      Assert (JT.Irreversible_Bound ([0 .. 3 => 2.0 ** 190]) = JT.Real_Saturation, "real saturation");
      for Levels in 1 .. 4 loop
         for Bits in 1 .. 7 loop
            for Trial in 1 .. 24 loop
               declare
                  X0     : constant Int64 := Int64 (Trial mod 3);
                  Y0     : constant Int64 := Int64 (Trial mod 2);
                  Width  : constant Int64 := 5 + Int64 (Trial mod 9);
                  Height : constant Int64 := 3 + Int64 (Trial mod 7);
                  Max    : constant Int64 := 2 ** Bits - 1;
                  Extents : WT.Extent_Array (0 .. Levels);
                  Plane  : WT.Int64_Plane (0 .. Width * Height - 1);
                  Real   : WT.Real_Plane (0 .. Width * Height - 1);
                  Line   : WT.Int64_Plane (0 .. Int64'Max (Width, Height) + 7);
                  Real_Line : WT.Real_Plane (0 .. Int64'Max (Width, Height) + 7);
                  Bound  : constant Int64 := JT.Reversible_Bound ([0 .. Levels => Bits]);
                  Real_Bound : constant Long_Float := JT.Irreversible_Bound ([0 .. Levels => Long_Float (Max)]);
                  function Ceil (A, B : Int64) return Int64 is ((A + B - 1) / B);
               begin
                  for R in 0 .. Levels loop
                     declare
                        D : constant Int64 := 2 ** (Levels - R);
                     begin
                        Extents (R) := (U0 => Ceil (X0, D), U1 => Ceil (X0 + Width, D),
                                        V0 => Ceil (Y0, D), V1 => Ceil (Y0 + Height, D));
                     end;
                  end loop;
                  for K in Plane'Range loop
                     --  Extremes of random sign in most trials, uniform values in the others.
                     Plane (K) := (if Trial mod 4 /= 0 then (if Next mod 2 = 0 then Max else -Max)
                                   else Next mod (2 * Max + 1) - Max);
                     Real (K) := Long_Float (Plane (K));
                  end loop;
                  Filter_53.Inverse (S, Plane, Width, Extents, Line);
                  Filter_97.Inverse (S, Real, Width, Extents, Real_Line);
                  for K in Plane'Range loop
                     Assert (abs Plane (K) <= Bound,
                             "5/3 bound, levels" & Levels'Image & " bits" & Bits'Image & " trial" & Trial'Image
                             & ":" & Plane (K)'Image & " >" & Bound'Image);
                     Assert (abs Real (K) <= Real_Bound, "9/7 bound, levels" & Levels'Image & " trial" & Trial'Image);
                  end loop;
               end;
            end loop;
         end loop;
      end loop;
      --  The component transforms.
      for Trial in 1 .. 2_000 loop
         declare
            A  : constant Int64 := 1 + Next mod 100_000;
            Y  : constant array (0 .. 2) of Int64 :=
              [for I in 0 .. 2 =>
                 (if Trial mod 2 = 0 then (if Next mod 2 = 0 then A else -A) else Next mod (2 * A + 1) - A)];
            G  : constant Int64 := Y (0) - (Y (1) + Y (2) - (if Y (1) + Y (2) < 0 then 3 else 0)) / 4;
            Bound : constant Int64 := JT.RCT_Bound (A);
            F  : constant Long_Float := Long_Float (A);
            ICT : constant Long_Float := JT.ICT_Bound (F);
         begin
            Assert (abs (Y (2) + G) <= Bound and then abs G <= Bound and then abs (Y (1) + G) <= Bound, "RCT bound");
            Assert (abs (Long_Float (Y (0)) + 1.402 * Long_Float (Y (2))) <= ICT
                    and then abs (Long_Float (Y (0)) + 1.772 * Long_Float (Y (1))) <= ICT, "ICT bound");
         end;
      end loop;
   end Test_Bounds;

   --  Hostile parameters ----------------------------------------------------

   --  Every QCD and QCC marker segment of the main header with Guard guard
   --  bits and every exponent Exponent (reversible, no quantization).
   function With_Quantization (Data : Bytes; Guard, Exponent : Natural) return Bytes is
      Result : Bytes := Data;
      K      : Natural := Result'First;
   begin
      while K < Result'Last - 4 loop
         exit when Result (K) = 16#FF# and then Result (K + 1) = 16#90#;   --  the first SOT
         if Result (K) = 16#FF# and then Result (K + 1) in 16#5C# | 16#5D# then
            declare
               Length : constant Natural := Natural (Result (K + 2)) * 256 + Natural (Result (K + 3));
               First  : constant Positive := K + (if Result (K + 1) = 16#5C# then 4 else 5);
            begin
               Result (First) := Jpeglib.Byte (Guard * 32);
               for B in First + 1 .. K + 1 + Length loop
                  Result (B) := Jpeglib.Byte (Exponent * 8);
               end loop;
               K := K + 2 + Length;
            end;
         else
            K := K + 1;
         end if;
      end loop;
      return Result;
   end With_Quantization;

   --  Every RGN marker segment's shift set to Shift.
   function With_ROI_Shift (Data : Bytes; Shift : Natural) return Bytes is
      Result : Bytes := Data;
      Found  : Boolean := False;
   begin
      for K in Result'First .. Result'Last - 6 loop
         if Result (K) = 16#FF# and then Result (K + 1) = 16#5E# then
            Result (K + 6) := Jpeglib.Byte (Shift);
            Found := True;
         end if;
      end loop;
      Assert (Found, "an RGN marker segment");
      return Result;
   end With_ROI_Shift;

   --  Each entry point returns a Result that is not a decoder defect.
   procedure Check_Hostile (Label : String; Data : Bytes) is
      Info   : J.Header_Info;
      Result : Jpeglib.Results.Result;
      Need   : Jpeglib.Byte_Count;
      Output : J.Wide_Sample_Array (1 .. 1);
   begin
      Reset_Collector;
      J.Read_Reduced_Header (Data, (others => <>), Info, Result);
      if Jpeglib.Results.Succeeded (Result) then
         declare
            Full : J.Wide_Sample_Array (1 .. J.Required_Length (Info));
         begin
            J.Decode_Wide (Data, (others => <>), Full, Info, Result);
         end;
      else
         J.Decode_Wide (Data, (others => <>), Output, Info, Result);
      end if;
      Assert (Code_Of (Result) /= Errors.Internal_Invariant_Failed, Label & ": Decode_Wide: " & Describe (Result));
      J.Working_Bytes_Needed (Data, (others => <>), Need, Result);
      Assert (Code_Of (Result) /= Errors.Internal_Invariant_Failed, Label & ": measure: " & Describe (Result));
      J.Read_Reduced_Header (Data, (others => <>), Info, Result);
      if Jpeglib.Results.Succeeded (Result) and then Fits_32 (Info) then
         Run_Tiles (Data, (others => <>), Info, Result);
         Assert (Code_Of (Result) /= Errors.Internal_Invariant_Failed, Label & ": Decode_Tiles: " & Describe (Result));
      end if;
   end Check_Hostile;

   procedure Test_Hostile_Parameters (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      P    : constant W.Params := (Width => 33, Height => 31, Components => 3, MCT => True, Levels => 3, others => <>);
      Base : constant Bytes := W.Encode (P, W.Test_Image (P, 9));
      ROI_P : constant W.Params := Cases.Params_For (Cases.Region_Of_Interest);
      ROI  : constant Bytes := W.Encode (ROI_P, W.Test_Image (ROI_P, 4));
      Deep : W.Params := (Width => 19, Height => 13, Levels => 32, Guard => 7, others => <>);
      type Natural_Array is array (Positive range <>) of Natural;
      Exponents : constant Natural_Array := [0, 1, 8, 20, 25, 31];
      Shifts    : constant Natural_Array := [1, 30, 37, 60, 61, 62, 100, 255];
   begin
      for Guard in 0 .. 7 loop
         for Exponent of Exponents loop
            Check_Hostile ("guard" & Guard'Image & " exponent" & Exponent'Image,
                           With_Quantization (Base, Guard, Exponent));
         end loop;
      end loop;
      for Shift of Shifts loop
         Check_Hostile ("ROI shift" & Shift'Image, With_ROI_Shift (ROI, Shift));
         Check_Hostile ("ROI shift" & Shift'Image & ", guard 7, exponent 31",
                        With_Quantization (With_ROI_Shift (ROI, Shift), 7, 31));
      end loop;
      --  28-bit samples, 7 guard bits, 32 levels: the bound saturates and
      --  the 64-bit planes still decode exactly.
      Deep.Comp (1).Precision := 28;
      declare
         Source : constant W.Sample_Array := W.Test_Image (Deep, 3);
         Data   : constant Bytes := W.Encode (Deep, Source);
         Info   : J.Header_Info;
         Result : Jpeglib.Results.Result;
         Output : J.Wide_Sample_Array (1 .. Source'Length);
      begin
         J.Decode_Wide (Data, (others => <>), Output, Info, Result);
         Assert (Jpeglib.Results.Succeeded (Result), "28-bit, 32 levels: " & Describe (Result));
         Assert ((for all K in Source'Range => Output (J.Sample_Index (K)) = Source (K)), "28-bit, 32 levels");
         Check_Hostile ("28-bit, 32 levels", Data);
      end;
   end Test_Hostile_Parameters;

   --  Sink cancellation -----------------------------------------------------

   procedure Test_Sink_Cancellation (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      P      : constant W.Params := Cases.Params_For (Cases.PPM_Tiles);
      Data   : constant Bytes := W.Encode (P, W.Test_Image (P, 2));
      Info   : J.Header_Info;
      Result : Jpeglib.Results.Result;
      Tiles  : Natural;
   begin
      J.Read_Header (Data, (others => <>), Info, Result);
      Tiles := Info.Tiles;
      Assert (Tiles >= 4, "several tiles");
      declare
         type Natural_Array is array (Positive range <>) of Natural;
         Stops : constant Natural_Array := [0, Tiles / 2, Tiles - 1];
      begin
      for Stop of Stops loop
         Reset_Collector;
         Cancel_At := Stop;
         Run_Tiles (Data, (others => <>), Info, Result);
         Assert (Code_Of (Result) = Errors.Operation_Cancelled
                 and then Result.First_Error.Context.Detail = Long_Long_Integer (Stop),
                 "cancelled at tile" & Stop'Image & ": " & Describe (Result));
         Assert (Calls = Stop + 1, "cancelled at tile" & Stop'Image & ": no tile after it");
         Assert (Problem = Null_Unbounded_String, To_String (Problem));
      end loop;
      Assert ((for all F of Seen.all => F), "cancelled at the last tile: every sample was delivered");
      end;
      --  An exception in Sink stops the decode and propagates.
      Reset_Collector;
      Raise_At := 1;
      begin
         Run_Tiles (Data, (others => <>), Info, Result);
         Assert (False, "the Sink's exception propagates");
      exception
         when E : Program_Error =>
            Assert (Ada.Exceptions.Exception_Message (E) = "sink failure" and then Calls = 2, "the Sink's exception");
      end;
      Reset_Collector;
   end Test_Sink_Cancellation;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("JPEG 2000 tile output and working memory");
   end Name;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Test_Tiles_Match_Decode'Access,
                        "Decode_Tiles = Decode for every fixture and reduction, each sample once");
      Register_Routine (T, Test_Working_Bytes'Access,
                        "Working_Bytes_Needed is the exact peak for every fixture and reduction");
      Register_Routine (T, Test_Plane_Width_Memory'Access,
                        "32-bit 5/3 planes halve 8-bit working memory; 64-bit above the bound");
      Register_Routine (T, Test_RCT_Headroom'Access, "the RCT headroom decides the plane width");
      Register_Routine (T, Test_Real_Plane_Width'Access, "Float 9/7 planes up to 16 bits, Long_Float above");
      Register_Routine (T, Test_Bounds'Access, "the plane bounds hold for extreme coefficients");
      Register_Routine (T, Test_Hostile_Parameters'Access, "hostile guard, exponent, ROI and level parameters");
      Register_Routine (T, Test_Sink_Cancellation'Access, "Sink cancellation at the first, middle, last tile");
   end Register_Tests;

end Jpeglib_Testing.Test_JPEG2000_Tiles;
