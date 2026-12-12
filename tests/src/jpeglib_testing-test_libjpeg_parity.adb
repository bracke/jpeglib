with AUnit.Assertions;

with Jpeglib;
with Jpeglib.Decoding;
with Jpeglib.Images;
with Jpeglib.Results;
with Jpeglib.Streams;
with Jpeglib_Testing.Fixtures;
with Project_Tools.Files;

package body Jpeglib_Testing.Test_Libjpeg_Parity is
   use AUnit.Assertions;
   use type Jpeglib.Byte;
   use type Jpeglib.Decoding.Decoder_State;

   Width : constant := 37;
   Height : constant := 21;
   Picture_Bytes : constant := Width * Height * 3;

   procedure Decodes_420 (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Decodes_422 (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Decodes_440 (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Decodes_444 (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Decodes_420_Progressive (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Decodes_420_Progressive_Restart (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Decodes_Large_Progressive (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Decodes_420_Arithmetic (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Decodes_420_Arithmetic_Without_DAC (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Decodes_420_Arithmetic_Separate_Scans (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Decodes_420_Progressive_Arithmetic (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Decodes_420_Progressive_Restart_Arithmetic (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Decodes_420_Progressive_Jpeglib_Arithmetic (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Replicates_When_Asked (T : in out AUnit.Test_Cases.Test_Case'Class);

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("libjpeg_parity");
   end Name;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Decodes_420'Access, "libjpeg_parity.ycbcr_420");
      Register_Routine (T, Decodes_422'Access, "libjpeg_parity.ycbcr_422");
      Register_Routine (T, Decodes_440'Access, "libjpeg_parity.ycbcr_440");
      Register_Routine (T, Decodes_444'Access, "libjpeg_parity.ycbcr_444");
      Register_Routine (T, Decodes_420_Progressive'Access, "libjpeg_parity.ycbcr_420_progressive");
      Register_Routine
        (T, Decodes_420_Progressive_Restart'Access, "libjpeg_parity.ycbcr_420_progressive_restart");
      Register_Routine
        (T, Decodes_Large_Progressive'Access, "libjpeg_parity.ycbcr_420_progressive_12_megapixel");
      Register_Routine (T, Decodes_420_Arithmetic'Access, "libjpeg_parity.ycbcr_420_arithmetic");
      Register_Routine (T, Decodes_420_Arithmetic_Without_DAC'Access, "libjpeg_parity.ycbcr_420_arithmetic_no_dac");
      Register_Routine
        (T, Decodes_420_Arithmetic_Separate_Scans'Access, "libjpeg_parity.ycbcr_420_arithmetic_separate_scans_restart");
      Register_Routine
        (T, Decodes_420_Progressive_Arithmetic'Access, "libjpeg_parity.ycbcr_420_progressive_arithmetic");
      Register_Routine
        (T,
         Decodes_420_Progressive_Restart_Arithmetic'Access,
         "libjpeg_parity.ycbcr_420_progressive_restart_arithmetic");
      Register_Routine
        (T,
         Decodes_420_Progressive_Jpeglib_Arithmetic'Access,
         "libjpeg_parity.ycbcr_420_progressive_restart_jpeglib_arithmetic");
      Register_Routine (T, Replicates_When_Asked'Access, "libjpeg_parity.replicate_samples");
   end Register_Tests;

   function Fixture_Bytes (File_Name : String) return Jpeglib.Streams.Byte_Array is
      Text : constant String :=
        Project_Tools.Files.Read_Raw_File
          (Project_Tools.Files.Join
             (Project_Tools.Files.Join (Jpeglib_Testing.Fixtures.Project_Root, "tests/fixtures/libjpeg"),
              File_Name));
      Result : Jpeglib.Streams.Byte_Array (1 .. Text'Length);
   begin
      for Index in Text'Range loop
         Result (Index - Text'First + 1) := Jpeglib.Byte (Character'Pos (Text (Index)));
      end loop;

      return Result;
   end Fixture_Bytes;

   --  Decode Stem.jpg to RGB_24 with Method.
   function Decode
     (Stem : String;
      Method : Jpeglib.Decoding.Upsampling_Method) return Jpeglib.Streams.Byte_Array
   is
      Storage : aliased constant Jpeglib.Streams.Byte_Array := Fixture_Bytes (Stem & ".jpg");
      Pixels : aliased Jpeglib.Streams.Byte_Array := [1 .. Picture_Bytes => 0];
      View : Jpeglib.Images.Mutable_Image_View :=
        (Descriptor =>
           (Width => Width,
            Height => Height,
            Format => Jpeglib.Images.RGB_24,
            Stride => Jpeglib.Row_Stride (Width * 3),
            Accessible_Bytes => Picture_Bytes),
         Storage => Pixels'Unchecked_Access);
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : Jpeglib.Decoding.Decoder;
      Outcome : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
      Jpeglib.Decoding.Initialize (Decoder, Source'Access, (Upsampling => Method, others => <>));
      Outcome := Jpeglib.Decoding.Decode_Image (Decoder, View);
      Assert (Jpeglib.Results.Succeeded (Outcome), Stem & " decode failed");
      Assert (Jpeglib.Decoding.State (Decoder) = Jpeglib.Decoding.Completed, Stem & " decode did not complete");
      return Pixels;
   end Decode;

   --  Decode Stem.jpg with the default options and require every sample to
   --  be the one libjpeg decoded, in Expected_Stem.rgb.
   procedure Assert_Matches_Libjpeg (Stem : String; Expected_Stem : String) is
      Expected : constant Jpeglib.Streams.Byte_Array := Fixture_Bytes (Expected_Stem & ".rgb");
      Actual : constant Jpeglib.Streams.Byte_Array :=
        Decode (Stem, Jpeglib.Decoding.Options'(others => <>).Upsampling);
   begin
      Assert (Expected'Length = Picture_Bytes, Stem & " expected pixel fixture has the wrong size");
      for Index in Actual'Range loop
         if Actual (Index) /= Expected (Index) then
            Assert
              (False,
               Stem & " differs from libjpeg at byte" & Natural'Image (Index - 1)
               & ": got" & Jpeglib.Byte'Image (Actual (Index))
               & ", libjpeg" & Jpeglib.Byte'Image (Expected (Index)));
         end if;
      end loop;
   end Assert_Matches_Libjpeg;

   --  As above, against libjpeg's samples in Stem.rgb.
   procedure Assert_Matches_Libjpeg (Stem : String) is
   begin
      Assert_Matches_Libjpeg (Stem, Stem);
   end Assert_Matches_Libjpeg;

   procedure Decodes_420 (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      Assert_Matches_Libjpeg ("ycbcr-420");
   end Decodes_420;

   procedure Decodes_422 (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      Assert_Matches_Libjpeg ("ycbcr-422");
   end Decodes_422;

   procedure Decodes_440 (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      Assert_Matches_Libjpeg ("ycbcr-440");
   end Decodes_440;

   procedure Decodes_444 (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      Assert_Matches_Libjpeg ("ycbcr-444");
   end Decodes_444;

   procedure Decodes_420_Progressive (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      Assert_Matches_Libjpeg ("ycbcr-420-progressive");
   end Decodes_420_Progressive;

   procedure Decodes_420_Progressive_Restart (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      --  libjpeg's progression with a restart every two MCUs: every scan
      --  kind -- interleaved DC first and refinement, AC first and AC
      --  refinement bands -- restarts, so end-of-band runs end at each
      --  interval. A smooth left part next to a noisy right one gives
      --  refinement scans end-of-band runs over blocks whose earlier
      --  coefficients each take a correction bit.
      Assert_Matches_Libjpeg ("ycbcr-420-progressive-restart");
   end Decodes_420_Progressive_Restart;

   --  The arithmetic-coded pictures below are libjpeg-turbo's lossless
   --  transcodes (jpegtran -arithmetic) of the Huffman ones, so they decode
   --  to the same samples.

   procedure Decodes_420_Arithmetic (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      Assert_Matches_Libjpeg ("ycbcr-420-arithmetic", "ycbcr-420");
   end Decodes_420_Arithmetic;

   procedure Decodes_420_Arithmetic_Without_DAC (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      --  The same picture with its DAC segment taken out: the tables take
      --  T.81's default conditioning, which that segment restated.
      Assert_Matches_Libjpeg ("ycbcr-420-arithmetic-no-dac", "ycbcr-420");
   end Decodes_420_Arithmetic_Without_DAC;

   procedure Decodes_420_Arithmetic_Separate_Scans (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      --  A sequential scan per component with a restart every three
      --  blocks: the luma scan covers the blocks the samples reach, not
      --  the MCUs' padding.
      Assert_Matches_Libjpeg ("ycbcr-420-separate-arithmetic", "ycbcr-420");
   end Decodes_420_Arithmetic_Separate_Scans;

   procedure Decodes_420_Progressive_Arithmetic (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      --  libjpeg's progression: DC first and refinement, AC first and
      --  refinement bands, each table's statistics starting afresh.
      Assert_Matches_Libjpeg ("ycbcr-420-progressive-arithmetic", "ycbcr-420-progressive");
   end Decodes_420_Progressive_Arithmetic;

   procedure Decodes_420_Progressive_Restart_Arithmetic (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      --  The same progression with a restart every two MCUs.
      Assert_Matches_Libjpeg
        ("ycbcr-420-progressive-restart-arithmetic", "ycbcr-420-progressive-restart");
   end Decodes_420_Progressive_Restart_Arithmetic;

   procedure Decodes_420_Progressive_Jpeglib_Arithmetic (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      --  jpeglib's own arithmetic-coded progression, a scan per component
      --  with a restart every three blocks and DC conditioning L = 5,
      --  U = 10: libjpeg decoded it to the samples in the .rgb.
      Assert_Matches_Libjpeg ("ycbcr-420-progressive-restart-jpeglib-arithmetic");
   end Decodes_420_Progressive_Jpeglib_Arithmetic;

   procedure Decodes_Large_Progressive (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Large_Width : constant := 4000;
      Large_Height : constant := 3000;
      type Point is record
         X : Natural;
         Y : Natural;
         Red : Jpeglib.Byte;
         Green : Jpeglib.Byte;
         Blue : Jpeglib.Byte;
      end record;
      --  libjpeg-turbo's samples at the corners, inside the square and on
      --  its edges.
      Points : constant array (1 .. 6) of Point :=
        [(0, 0, 90, 140, 199),
         (1500, 1000, 221, 60, 40),
         (3999, 2999, 90, 140, 199),
         (1000, 800, 155, 82, 99),
         (999, 799, 98, 138, 190),
         (2600, 2100, 130, 102, 142)];
      Storage : aliased constant Jpeglib.Streams.Byte_Array :=
        Fixture_Bytes ("ycbcr-420-progressive-4000x3000.jpg");
      Pixels : constant Jpeglib.Streams.Byte_Array_Access :=
        new Jpeglib.Streams.Byte_Array'(1 .. Large_Width * Large_Height * 3 => 0);
      Outcome : Jpeglib.Results.Result;
      Raised : Boolean := False;

      --  A 12-megapixel progressive photo (PIL, quality 75) on an 8 MB
      --  stack: the decoder kept a coefficient map for every block on the
      --  stack, 96 MB for this picture, and overflowed it.
      task Decode_On_Small_Stack with Storage_Size => 8 * 1024 * 1024;

      task body Decode_On_Small_Stack is
         View : Jpeglib.Images.Mutable_Image_View :=
           (Descriptor =>
              (Width => Large_Width,
               Height => Large_Height,
               Format => Jpeglib.Images.RGB_24,
               Stride => Jpeglib.Row_Stride (Large_Width * 3),
               Accessible_Bytes => Jpeglib.Byte_Count (Pixels'Length)),
            Storage => Pixels);
         Source : aliased Jpeglib.Streams.Memory_Source;
         Decoder : Jpeglib.Decoding.Decoder;
      begin
         Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
         Jpeglib.Decoding.Initialize (Decoder, Source'Access);
         Outcome := Jpeglib.Decoding.Decode_Image (Decoder, View);
      exception
         when Storage_Error =>
            Raised := True;
      end Decode_On_Small_Stack;
   begin
      while not Decode_On_Small_Stack'Terminated loop
         delay 0.01;
      end loop;

      Assert (not Raised, "12-megapixel progressive decode overflowed an 8 MB stack");
      Assert (Jpeglib.Results.Succeeded (Outcome), "12-megapixel progressive decode failed");
      for Item of Points loop
         declare
            Offset : constant Positive := (Item.Y * Large_Width + Item.X) * 3 + 1;
         begin
            Assert
              (Pixels (Offset) = Item.Red
               and then Pixels (Offset + 1) = Item.Green
               and then Pixels (Offset + 2) = Item.Blue,
               "12-megapixel progressive sample at" & Natural'Image (Item.X) & "," & Natural'Image (Item.Y)
               & " differs from libjpeg");
         end;
      end loop;
   end Decodes_Large_Progressive;

   procedure Replicates_When_Asked (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      use type Jpeglib.Streams.Byte_Array;
   begin
      --  Replicated chroma is not filtered, so a subsampled picture with
      --  hard colour edges decodes differently; a full-resolution one has
      --  nothing to upsample and decodes the same either way.
      Assert
        (Decode ("ycbcr-420", Jpeglib.Decoding.Replicate_Samples)
         /= Decode ("ycbcr-420", Jpeglib.Decoding.Fancy_Upsampling),
         "replicated 4:2:0 chroma matched the filtered chroma");
      Assert
        (Decode ("ycbcr-444", Jpeglib.Decoding.Replicate_Samples)
         = Decode ("ycbcr-444", Jpeglib.Decoding.Fancy_Upsampling),
         "4:4:4 decode depended on the upsampling method");
   end Replicates_When_Asked;
end Jpeglib_Testing.Test_Libjpeg_Parity;
