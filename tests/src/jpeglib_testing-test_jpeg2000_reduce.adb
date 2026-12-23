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

package body Jpeglib_Testing.Test_JPEG2000_Reduce is

   use AUnit.Assertions;
   use type Interfaces.Integer_64;
   use type Jpeglib.Byte;
   use type Jpeglib.Errors.Error_Code;

   package J renames Jpeglib.JPEG2000;
   package W renames Jpeglib_Testing.J2K_Writer;
   package Errors renames Jpeglib.Errors;

   use type J.Sample_Count;
   use type J.Channel_Count;
   use type J.Dimension;
   use type J.Header_Info;
   use type J.Precision_Bits;
   use type J.Subsampling_Factor;
   use type J.Wide_Sample_Array;
   use type Interfaces.Unsigned_32;
   use type Jpeglib.Streams.Byte_Array;

   subtype Bytes is Jpeglib.Streams.Byte_Array;
   subtype Int64 is Interfaces.Integer_64;
   type Wide_Access is access J.Wide_Sample_Array;
   procedure Free is new Ada.Unchecked_Deallocation (J.Wide_Sample_Array, Wide_Access);

   function Image (N : Integer) return String is
      S : constant String := N'Image;
   begin
      return S (S'First + 1 .. S'Last);
   end Image;

   function Describe (R : Jpeglib.Results.Result) return String is
     (Errors.Error_Code'Image (R.First_Error.Code) & " detail" & R.First_Error.Context.Detail'Image);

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

   function Ceil_Div (A, B : Int64) return Int64 is ((A + B - 1) / B);

   --  Reads the reduced header and decodes with Opts; Output is null when
   --  either failed.
   procedure Decode_Reduced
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
         return;
      end if;
      Assert (Decoded = Info, "Decode_Wide reports the header Read_Reduced_Header reported");
   end Decode_Reduced;

   --  Every reduction against OpenJPEG ------------------------------------

   type Text is access constant String;
   function "+" (S : String) return Text is (new String'(S));

   type Reduced_Fixture is record
      Name      : Text;
      Levels    : Natural;   --  the smallest NL of any tile-component
      Tolerance : Int64;     --  0 for 5/3, 1 for 9/7
      Wide      : Boolean;   --  .planar16le oracles, else .planar8
   end record;

   Fixtures : constant array (Positive range <>) of Reduced_Fixture :=
     [(+"pillow-rgb-53-rpcl-tiles.j2k", 2, 0, False),
      (+"writer-mct-markers-offsets.j2k", 2, 0, False),
      (+"writer-subsampled-411.j2k", 2, 0, False),
      (+"writer-subsampled-tiles.j2k", 2, 0, False),
      (+"ffmpeg-yuv420-53-sop-eph.jp2", 6, 0, False),
      (+"ffmpeg-yuv410-53-pcrl.jp2", 6, 0, False),
      (+"ffmpeg-rgb-53-cprl-tiles.jp2", 6, 0, False),
      (+"pillow-rgb-97-pcrl-layers.jp2", 3, 1, False),
      (+"ffmpeg-gray16-97.jp2", 6, 1, True),
      (+"magick-rgb-rlcp.jp2", 3, 0, False),
      (+"ffmpeg-pal8.jp2", 6, 0, False),
      (+"pillow-rgba-53-cprl.jp2", 2, 0, False),
      (+"writer-signed-16-bit.j2k", 2, 0, True),
      (+"writer-ppm-tiles.j2k", 2, 0, False),
      (+"writer-progression-changes.j2k", 2, 0, False),
      (+"writer-region-of-interest.j2k", 2, 0, False)];

   --  The reduced geometry B-15 gives, from the full header.
   procedure Check_Geometry (Label : String; Full, Reduced : J.Header_Info; N : Natural) is
      D : constant Int64 := 2 ** N;
      X0 : constant Int64 := Int64 (Full.X_Offset);
      Y0 : constant Int64 := Int64 (Full.Y_Offset);
      X1 : constant Int64 := X0 + Int64 (Full.Width);
      Y1 : constant Int64 := Y0 + Int64 (Full.Height);
   begin
      Assert (Reduced.Reduce = N and then Reduced.Levels = Full.Levels, Label & ": Reduce and Levels");
      Assert (Int64 (Reduced.Width) = Ceil_Div (X1, D) - Ceil_Div (X0, D)
              and then Int64 (Reduced.Height) = Ceil_Div (Y1, D) - Ceil_Div (Y0, D)
              and then Int64 (Reduced.X_Offset) = Ceil_Div (X0, D)
              and then Int64 (Reduced.Y_Offset) = Ceil_Div (Y0, D), Label & ": image area");
      Assert (Reduced.Channels = Full.Channels and then Reduced.Components = Full.Components
              and then Reduced.Colour_Space = Full.Colour_Space, Label & ": channels");
      for C in 1 .. Full.Channels loop
         declare
            XR : constant Int64 := Int64 (Full.Channel (C).X_Subsampling);
            YR : constant Int64 := Int64 (Full.Channel (C).Y_Subsampling);
            Ch : constant J.Channel_Info := Reduced.Channel (C);
         begin
            Assert (Int64 (Ch.Width) = Ceil_Div (Ceil_Div (X1, XR), D) - Ceil_Div (Ceil_Div (X0, XR), D)
                    and then Int64 (Ch.Height) = Ceil_Div (Ceil_Div (Y1, YR), D) - Ceil_Div (Ceil_Div (Y0, YR), D),
                    Label & ": grid of channel" & C'Image);
            Assert (Ch.Precision = Full.Channel (C).Precision and then Ch.Signed = Full.Channel (C).Signed
                    and then Ch.X_Subsampling = Full.Channel (C).X_Subsampling, Label & ": channel" & C'Image);
         end;
      end loop;
   end Check_Geometry;

   procedure Check_Fixture (Item : Reduced_Fixture) is
      Data : constant Bytes := Load (Item.Name.all);
      Full : J.Header_Info;
      Result : Jpeglib.Results.Result;
   begin
      J.Read_Header (Data, (others => <>), Full, Result);
      Assert (Jpeglib.Results.Succeeded (Result), Item.Name.all & ": " & Describe (Result));
      Assert (Full.Levels = Item.Levels and then Full.Reduce = 0, Item.Name.all & ": Read_Header levels");
      --  Read_Header ignores Reduce.
      declare
         Same : J.Header_Info;
      begin
         J.Read_Header (Data, (Reduce => 1, others => <>), Same, Result);
         Assert (Jpeglib.Results.Succeeded (Result) and then Same = Full, Item.Name.all & ": Read_Header and Reduce");
         J.Read_Reduced_Header (Data, (others => <>), Same, Result);
         Assert (Jpeglib.Results.Succeeded (Result) and then Same = Full, Item.Name.all & ": reduction 0");
      end;
      for N in 1 .. Item.Levels loop
         declare
            Label  : constant String := Item.Name.all & " reduced by" & N'Image;
            Oracle : constant Bytes :=
              Load (Item.Name.all & ".r" & Image (N) & ".oracle." & (if Item.Wide then "planar16le" else "planar8"));
            Info   : J.Header_Info;
            Output : Wide_Access;
            Worst  : Int64 := 0;
         begin
            Decode_Reduced (Data, (Reduce => N, others => <>), Info, Output, Result);
            Assert (Jpeglib.Results.Succeeded (Result), Label & ": " & Describe (Result));
            Check_Geometry (Label, Full, Info, N);
            Assert (Oracle'Length = Natural (J.Required_Length (Info)) * (if Item.Wide then 2 else 1),
                    Label & ": oracle size");
            for K in 0 .. Natural (J.Required_Length (Info)) - 1 loop
               declare
                  Expected : Int64;
               begin
                  if Item.Wide then
                     Expected := Int64 (Oracle (Oracle'First + 2 * K))
                       + 256 * Int64 (Oracle (Oracle'First + 2 * K + 1));
                     if Info.Channel (1).Signed and then Expected >= 2 ** 15 then
                        Expected := Expected - 2 ** 16;
                     end if;
                  else
                     Expected := Int64 (Oracle (Oracle'First + K));
                  end if;
                  Worst := Int64'Max (Worst, abs (Output (J.Sample_Index (K + 1)) - Expected));
               end;
            end loop;
            Free (Output);
            Assert (Worst <= Item.Tolerance, Label & ": differs from OpenJPEG by" & Worst'Image);
         end;
      end loop;
      --  One more than the smallest number of levels is refused, by the
      --  header query and by Decode_Wide, before any sample is written.
      declare
         Info   : J.Header_Info;
         Output : J.Wide_Sample_Array (1 .. J.Required_Length (Full)) := [others => -7];
         Opts   : constant J.Options := (Reduce => Item.Levels + 1, others => <>);
      begin
         J.Read_Reduced_Header (Data, Opts, Info, Result);
         Assert (Result.First_Error.Code = Errors.Invalid_State
                 and then Result.First_Error.Context.Detail = Long_Long_Integer (Item.Levels),
                 Item.Name.all & ": too large a reduction: " & Describe (Result));
         J.Decode_Wide (Data, Opts, Output, Info, Result);
         Assert (Result.First_Error.Code = Errors.Invalid_State
                 and then Result.First_Error.Context.Detail = Long_Long_Integer (Item.Levels),
                 Item.Name.all & ": too large a reduction, Decode_Wide: " & Describe (Result));
         Assert ((for all V of Output => V = -7), Item.Name.all & ": nothing written");
         J.Read_Reduced_Header (Data, (Reduce => Natural'Last, others => <>), Info, Result);
         Assert (Result.First_Error.Code = Errors.Invalid_State, Item.Name.all & ": Natural'Last");
      end;
   end Check_Fixture;

   procedure Test_Oracles (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      for Item of Fixtures loop
         Check_Fixture (Item);
      end loop;
   end Test_Oracles;

   --  Codestream surgery ----------------------------------------------------

   function U32_At (Data : Bytes; At_Pos : Positive) return Natural is
     (Natural (Data (At_Pos)) * 2 ** 24 + Natural (Data (At_Pos + 1)) * 2 ** 16
      + Natural (Data (At_Pos + 2)) * 2 ** 8 + Natural (Data (At_Pos + 3)));

   function Find (Data : Bytes; Marker : Jpeglib.Byte; From : Positive := 1) return Natural is
   begin
      for K in From .. Data'Last - 1 loop
         if Data (K) = 16#FF# and then Data (K + 1) = Marker then
            return K;
         end if;
      end loop;
      return 0;
   end Find;

   --  The main header's COD segment.
   function COD_Of (Data : Bytes) return Bytes is
      At_Pos : constant Positive := Find (Data, 16#52#);
      Length : constant Natural := Natural (Data (At_Pos + 2)) * 256 + Natural (Data (At_Pos + 3));
   begin
      Assert (At_Pos < Find (Data, 16#90#), "COD in the main header");
      return Data (At_Pos .. At_Pos + 1 + Length);
   end COD_Of;

   --  The tile-part of tile Tile (one per tile), from SOT to its end;
   --  with Extra its tile-part header gets Extra after SOT and Psot grows.
   function Tile_Part (Data : Bytes; Tile : Natural; Extra : Bytes := []) return Bytes is
      At_Pos : Positive := Find (Data, 16#90#);
   begin
      loop
         declare
            Index : constant Natural := Natural (Data (At_Pos + 4)) * 256 + Natural (Data (At_Pos + 5));
            Psot  : constant Natural := U32_At (Data, At_Pos + 6);
         begin
            Assert (Psot > 0, "Psot given");
            if Index = Tile then
               return Data (At_Pos .. At_Pos + 5) & W.U32 (Int64 (Psot + Extra'Length))
                 & Data (At_Pos + 10 .. At_Pos + 11) & Extra & Data (At_Pos + 12 .. At_Pos + Psot - 1);
            end if;
            At_Pos := At_Pos + Psot;
         end;
      end loop;
   end Tile_Part;

   --  Tiles coded with 3 and with 1 decomposition levels in one codestream:
   --  the odd tiles come from a codestream coded with 1 level and carry its
   --  COD in their tile-part headers. The largest reduction is 1, and each
   --  tile reduces as the codestream it came from does.
   procedure Test_Mixed_Levels (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      P : W.Params := (Width => 37, Height => 29, X0 => 3, Y0 => 5, Tile_W => 16, Tile_H => 12,
                       Tile_X0 => 1, Tile_Y0 => 2, Components => 2, Levels => 3, others => <>);
   begin
      P.Comp (2).XR := 2;
      P.Comp (2).YR := 3;
      declare
         Source : constant W.Sample_Array := W.Test_Image (P, Seed => 11);
         A      : constant Bytes := W.Encode (P, Source);
         B      : constant Bytes := W.Encode ((P with delta Levels => 1), Source);
         TX     : constant Natural := (Int64'Pos (Ceil_Div (Int64 (P.X0 + P.Width - P.Tile_X0), 16)));
         TY     : constant Natural := (Int64'Pos (Ceil_Div (Int64 (P.Y0 + P.Height - P.Tile_Y0), 12)));
         --  The tile-parts from Tile on, then EOC.
         function Parts_From (Tile : Natural) return Bytes is
           (if Tile = TX * TY then [16#FF#, 16#D9#]
            elsif Tile mod 2 = 1 then Tile_Part (B, Tile, COD_Of (B)) & Parts_From (Tile + 1)
            else Tile_Part (A, Tile) & Parts_From (Tile + 1));
         Mixed  : constant Bytes := A (A'First .. Find (A, 16#90#) - 1) & Parts_From (0);
         Info   : J.Header_Info;
         Result : Jpeglib.Results.Result;
         Out_A, Out_B, Out_M : Wide_Access;
      begin
         J.Read_Header (Mixed, (others => <>), Info, Result);
         Assert (Jpeglib.Results.Succeeded (Result) and then Info.Levels = 3, "main header levels");
         J.Read_Reduced_Header (Mixed, (others => <>), Info, Result);
         Assert (Jpeglib.Results.Succeeded (Result) and then Info.Levels = 1, "tile levels: " & Describe (Result));
         --  Lossless at full resolution.
         Decode_Reduced (Mixed, (others => <>), Info, Out_M, Result);
         Assert (Jpeglib.Results.Succeeded (Result), "full: " & Describe (Result));
         for K in Source'Range loop
            Assert (Out_M (J.Sample_Index (K)) = Source (K), "full: sample" & K'Image);
         end loop;
         Free (Out_M);
         --  Reduced by 1, tile by tile like A or B.
         Decode_Reduced (A, (Reduce => 1, others => <>), Info, Out_A, Result);
         Assert (Jpeglib.Results.Succeeded (Result), "A: " & Describe (Result));
         Decode_Reduced (B, (Reduce => 1, others => <>), Info, Out_B, Result);
         Assert (Jpeglib.Results.Succeeded (Result), "B: " & Describe (Result));
         Decode_Reduced (Mixed, (Reduce => 1, others => <>), Info, Out_M, Result);
         Assert (Jpeglib.Results.Succeeded (Result), "mixed: " & Describe (Result));
         for C in 1 .. Info.Channels loop
            declare
               XR   : constant Int64 := Int64 (P.Comp (Positive (C)).XR);
               YR   : constant Int64 := Int64 (P.Comp (Positive (C)).YR);
               Ch   : constant J.Channel_Info := Info.Channel (C);
               Base : constant J.Sample_Count := J.Channel_Offset (Info, C);
               U0   : constant Int64 := Ceil_Div (Ceil_Div (Int64 (P.X0), XR), 2);
               V0   : constant Int64 := Ceil_Div (Ceil_Div (Int64 (P.Y0), YR), 2);
               --  The tile column or row a reduced coordinate lies in.
               function Tile_Of (U : Int64; Origin, Size, R : Int64) return Natural is
                  K : Natural := 0;
               begin
                  while U >= Ceil_Div (Ceil_Div (Origin + Int64 (K + 1) * Size, R), 2) loop
                     K := K + 1;
                  end loop;
                  return K;
               end Tile_Of;
            begin
               for Y in 0 .. Int64 (Ch.Height) - 1 loop
                  for X in 0 .. Int64 (Ch.Width) - 1 loop
                     declare
                        Tile  : constant Natural := Tile_Of (V0 + Y, Int64 (P.Tile_Y0), 12, YR) * TX
                          + Tile_Of (U0 + X, Int64 (P.Tile_X0), 16, XR);
                        Index : constant J.Sample_Index :=
                          J.Sample_Index (Base + J.Sample_Count (Y * Int64 (Ch.Width) + X) + 1);
                        Want  : constant Int64 := (if Tile mod 2 = 1 then Out_B (Index) else Out_A (Index));
                     begin
                        Assert (Out_M (Index) = Want, "mixed: channel" & C'Image & " at" & X'Image & Y'Image);
                     end;
                  end loop;
               end loop;
            end;
         end loop;
         Free (Out_A);
         Free (Out_B);
         Free (Out_M);
         --  2 exceeds the odd tiles' levels.
         J.Read_Reduced_Header (Mixed, (Reduce => 2, others => <>), Info, Result);
         Assert (Result.First_Error.Code = Errors.Invalid_State and then Result.First_Error.Context.Detail = 1,
                 "mixed reduced by 2: " & Describe (Result));
         declare
            Output : J.Wide_Sample_Array (1 .. J.Sample_Count (Source'Length));
         begin
            J.Decode_Wide (Mixed, (Reduce => 2, others => <>), Output, Info, Result);
            Assert (Result.First_Error.Code = Errors.Invalid_State, "mixed Decode_Wide by 2: " & Describe (Result));
         end;
      end;
   end Test_Mixed_Levels;

   --  The discarded resolution's code-block data is not decoded: with the
   --  body of the highest resolution's packet (after its EPH marker, the
   --  last packet in RLCP order) overwritten, the full decode changes but the
   --  reduced decode is the same as that of the intact codestream.
   procedure Test_Discarded_Data (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      P : constant W.Params := (Width => 37, Height => 29, Levels => 2, Order => W.RLCP, EPH => True,
                                others => <>);
      Source : constant W.Sample_Array := W.Test_Image (P, Seed => 5);
      Clean  : constant Bytes := W.Encode (P, Source);
      Broken : Bytes := Clean;
      Last_EPH : Natural := 0;
      Info   : J.Header_Info;
      Result : Jpeglib.Results.Result;
      Good, Bad : Wide_Access;
   begin
      loop
         declare
            Next : constant Natural := Find (Clean, 16#92#, Last_EPH + 1);
         begin
            exit when Next = 0;
            Last_EPH := Next;
         end;
      end loop;
      Assert (Last_EPH > 0 and then Last_EPH + 2 < Clean'Last - 1, "the last packet has a body");
      for K in Last_EPH + 2 .. Clean'Last - 2 loop
         Broken (K) := 16#00#;
      end loop;
      Decode_Reduced (Broken, (others => <>), Info, Bad, Result);
      if Jpeglib.Results.Succeeded (Result) then
         Assert ((for some K in Source'Range => Bad (J.Sample_Index (K)) /= Source (K)),
                 "the overwritten data matters at full resolution");
         Free (Bad);
      end if;
      for N in 1 .. 2 loop
         Decode_Reduced (Clean, (Reduce => N, others => <>), Info, Good, Result);
         Assert (Jpeglib.Results.Succeeded (Result), "clean: " & Describe (Result));
         Decode_Reduced (Broken, (Reduce => N, others => <>), Info, Bad, Result);
         Assert (Jpeglib.Results.Succeeded (Result), "broken: " & Describe (Result));
         Assert (Good.all = Bad.all, "reduced by" & N'Image & ": the discarded data was used");
         Free (Good);
         Free (Bad);
      end loop;
   end Test_Discarded_Data;

   --  Limits, cancellation and empty reduced grids.
   procedure Test_Edges (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      --  A 1 x 1 image at an odd offset: reduced grids may be empty
      --  (ceil (X1 / 2 ** N) = ceil (X0 / 2 ** N)).
      P : constant W.Params := (Width => 1, Height => 3, X0 => 5, Y0 => 4, Levels => 4, others => <>);
      Source : constant W.Sample_Array := W.Test_Image (P, Seed => 3);
      Data   : constant Bytes := W.Encode (P, Source);
      Info   : J.Header_Info;
      Output : Wide_Access;
      Result : Jpeglib.Results.Result;
   begin
      for N in 0 .. 4 loop
         Decode_Reduced (Data, (Reduce => N, others => <>), Info, Output, Result);
         Assert (Jpeglib.Results.Succeeded (Result), "tiny reduced by" & N'Image & ": " & Describe (Result));
         Assert (Int64 (Info.Width) = Ceil_Div (6, 2 ** N) - Ceil_Div (5, 2 ** N)
                 and then Int64 (Info.Height) = Ceil_Div (7, 2 ** N) - Ceil_Div (4, 2 ** N),
                 "tiny reduced by" & N'Image & ": area");
         if N = 0 then
            Assert (Output (1) = Source (1), "tiny: sample");
         end if;
         Free (Output);
      end loop;
      --  The reduced output is checked against the reduced length only.
      declare
         Short : J.Wide_Sample_Array (1 .. 2);
         Q     : constant W.Params := (Width => 8, Height => 8, Levels => 2, others => <>);
         Small : constant Bytes := W.Encode (Q, W.Test_Image (Q));
      begin
         J.Decode_Wide (Small, (Reduce => 1, others => <>), Short, Info, Result);
         Assert (Result.First_Error.Code = Errors.Output_Limit_Exceeded
                 and then Result.First_Error.Context.Detail = 16, "short output: " & Describe (Result));
         J.Decode_Wide (Small, (Reduce => 2, others => <>), Short, Info, Result);
         Assert (Result.First_Error.Code = Errors.Output_Limit_Exceeded
                 and then Result.First_Error.Context.Detail = 4, "short output by 2: " & Describe (Result));
      end;
   end Test_Edges;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("JPEG 2000 resolution reduction");
   end Name;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Test_Oracles'Access, "every reduction of 16 fixtures matches OpenJPEG; too large refused");
      Register_Routine (T, Test_Mixed_Levels'Access, "tiles with 3 and 1 levels: per-tile reduction, limit 1");
      Register_Routine (T, Test_Discarded_Data'Access, "discarded resolutions' code-block data is not decoded");
      Register_Routine (T, Test_Edges'Access, "empty reduced grids and the reduced output length");
   end Register_Tests;

end Jpeglib_Testing.Test_JPEG2000_Reduce;
