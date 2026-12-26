with AUnit.Assertions;
with Jpeglib.Coefficients;
with Jpeglib.Coefficients.Encoding;
with Jpeglib.Decoding;
with Jpeglib.Encoding;
with Jpeglib.Errors;
with Jpeglib.Images;
with Jpeglib.Internal.Arithmetic;
with Jpeglib.Internal.Baseline_Encoder;
with Jpeglib.Internal.Encoder_Arithmetic_Scans;
with Jpeglib.Internal.Encoder_Headers;
with Jpeglib.Internal.Encoder_Planes;
with Jpeglib.Internal.Encoder_Progressive_Scans;
with Jpeglib.Internal.Huffman;
with Jpeglib.Internal.Image_Blocks;
with Jpeglib.Internal.Markers;
with Jpeglib.Internal.Quantization;
with Jpeglib.Internal.Writers;
with Jpeglib.Results;
with Jpeglib.Streams;
with Project_Tools.Files;
with Project_Tools.Processes;
with Jpeglib_Testing.Tool_Output;

package body Jpeglib_Testing.Test_Entropy_Fixes is
   use AUnit.Assertions;
   use type Jpeglib.Byte;
   use type Jpeglib.Byte_Count;
   use type Jpeglib.Destination_Offset;
   use type Jpeglib.Restart_Interval;
   use type Jpeglib.Source_Offset;
   use type Jpeglib.Coefficients.Quantized_Coefficient;
   use type Jpeglib.Images.Pixel_Format;
   use type Jpeglib.Coefficients.DCT_Block_Array;
   use type Jpeglib.Errors.Error_Code;
   use type Jpeglib.Streams.Byte_Array;

   package JC renames Jpeglib.Coefficients;
   package JD renames Jpeglib.Decoding;
   package JE renames Jpeglib.Encoding;
   package Images renames Jpeglib.Images;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("entropy coding and Huffman optimization fixes");
   end Name;

   Room : constant := 262_144;

   --  An encoded stream.
   type Encoded (Last : Natural) is record
      Data : Jpeglib.Streams.Byte_Array (1 .. Last);
   end record;

   function New_Storage return Jpeglib.Streams.Byte_Array_Access is
     (new Jpeglib.Streams.Byte_Array'(1 .. Room => 0));

   function Code (Item : Jpeglib.Results.Result) return Jpeglib.Errors.Error_Code is
     (if Jpeglib.Results.Succeeded (Item) then Jpeglib.Errors.No_Error else Item.First_Error.Code);

   function Image (Item : Jpeglib.Results.Result) return String is (Jpeglib.Errors.Error_Code'Image (Code (Item)));

   function Taken
     (Storage : Jpeglib.Streams.Byte_Array_Access;
      Target : Jpeglib.Streams.Fixed_Buffer_Destination) return Encoded
   is
      Last : constant Natural := Natural (Jpeglib.Streams.Offset (Target));
   begin
      return (Last => Last, Data => Storage (1 .. Last));
   end Taken;

   function To_String (Data : Jpeglib.Streams.Byte_Array) return String is
      Result : String (1 .. Data'Length);
   begin
      for K in Result'Range loop
         Result (K) := Character'Val (Natural (Data (Data'First + K - 1)));
      end loop;
      return Result;
   end To_String;

   --  Encode a Width x Height picture of Format through Jpeglib.Encoding; the encode must succeed.
   function Encode_Picture
     (Options : JE.Options;
      Width : Positive;
      Height : Positive;
      Format : Images.Pixel_Format;
      Pixels : Jpeglib.Streams.Byte_Array;
      Label : String) return Encoded
   is
      Bytes : constant Natural := Natural (Images.Bytes_Per_Pixel (Format));
      Input : constant Jpeglib.Streams.Const_Byte_Array_Access := new Jpeglib.Streams.Byte_Array'(Pixels);
      Storage : constant Jpeglib.Streams.Byte_Array_Access := New_Storage;
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Coder : JE.Encoder;
      Outcome : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Target, Storage);
      JE.Initialize (Coder, Target'Access, Options);
      Outcome :=
        JE.Encode_Image
          (Coder,
           (Descriptor =>
              (Width => Jpeglib.Image_Width (Width),
               Height => Jpeglib.Image_Height (Height),
               Format => Format,
               Stride => Jpeglib.Row_Stride (Width * Bytes),
               Accessible_Bytes => Jpeglib.Byte_Count (Pixels'Length)),
            Storage => Input));
      Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": encode failed with " & Image (Outcome));
      return Taken (Storage, Target);
   end Encode_Picture;

   --  Decode Item with jpeglib into Format; the decode must succeed.
   function Decode_Picture
     (Item : Encoded;
      Width : Positive;
      Height : Positive;
      Format : Images.Pixel_Format;
      Label : String) return Jpeglib.Streams.Byte_Array
   is
      Bytes : constant Natural := Natural (Images.Bytes_Per_Pixel (Format));
      Data : constant Jpeglib.Streams.Const_Byte_Array_Access := new Jpeglib.Streams.Byte_Array'(Item.Data);
      Storage : constant Jpeglib.Streams.Byte_Array_Access :=
        new Jpeglib.Streams.Byte_Array'(1 .. Width * Height * Bytes => 0);
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      View : Images.Mutable_Image_View :=
        (Descriptor =>
           (Width => Jpeglib.Image_Width (Width),
            Height => Jpeglib.Image_Height (Height),
            Format => Format,
            Stride => Jpeglib.Row_Stride (Width * Bytes),
            Accessible_Bytes => Jpeglib.Byte_Count (Width * Height * Bytes)),
         Storage => Storage);
      Outcome : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Source, Data);
      JD.Initialize (Decoder, Source'Access, (Output_Format => Format, others => <>));
      Outcome := JD.Decode_Image (Decoder, View);
      Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": jpeglib decode failed with " & Image (Outcome));
      return Storage.all;
   end Decode_Picture;

   --  Decode the quantized coefficients of Item with jpeglib; the decode must succeed.
   function Decode_Blocks (Item : Encoded; Count : Positive; Label : String) return JC.DCT_Block_Array is
      Data : constant Jpeglib.Streams.Const_Byte_Array_Access := new Jpeglib.Streams.Byte_Array'(Item.Data);
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      Blocks : JC.DCT_Block_Array (1 .. Count) := [others => [others => 0]];
      Decoded : Jpeglib.Block_Count;
      Outcome : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Source, Data);
      JD.Initialize (Decoder, Source'Access);
      Outcome := JD.Decode_Coefficients (Decoder, Blocks, Decoded);
      Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": coefficient decode failed with " & Image (Outcome));
      return Blocks;
   end Decode_Blocks;

   --  ImageMagick (libjpeg-turbo) decodes Item to raw Map ("gray" or "rgb") samples, written to a file
   --  (Tool_Output: captured standard output loses a final line feed byte).
   function Magick_Decode (Item : Encoded; Map : String; Label : String) return String is
      Magick : constant String := Project_Tools.Processes.Locate_Command ("magick");
      Path : constant String := Tool_Output.Scratch_Path ("entropy-fix-" & Label, Map);
      Status : Integer;
   begin
      Assert (Magick /= "", "ImageMagick 'magick' is not on PATH");
      declare
         Output : constant String :=
           Tool_Output.File_Output
             (Magick,
              Project_Tools.Processes.Arguments
                ([Project_Tools.Processes.Argument ("jpeg:-"),
                  Project_Tools.Processes.Argument ("-depth"),
                  Project_Tools.Processes.Argument ("8"),
                  Project_Tools.Processes.Argument (Map & ":" & Path)]),
              Path,
              Status,
              Input => To_String (Item.Data));
      begin
         Assert (Status = 0, Label & ": ImageMagick rejected the stream");
         return Output;
      end;
   end Magick_Decode;

   --  ffmpeg decodes Item to raw Pixel_Format ("gray", "rgb24") samples, written to a file as for
   --  Magick_Decode.
   function FFmpeg_Decode (Item : Encoded; Pixel_Format : String; Label : String) return String is
      FFmpeg : constant String := Project_Tools.Processes.Locate_Command ("ffmpeg");
      Path : constant String := Tool_Output.Scratch_Path ("entropy-fix-" & Label, "jpg");
      Raw_Path : constant String := Tool_Output.Scratch_Path ("entropy-fix-" & Label, Pixel_Format);
      Status : Integer;
   begin
      Assert (FFmpeg /= "", "ffmpeg is not on PATH");
      Project_Tools.Files.Write_Raw_File (Path, To_String (Item.Data));
      declare
         Output : constant String :=
           Tool_Output.File_Output
             (FFmpeg,
              Project_Tools.Processes.Arguments
                ([Project_Tools.Processes.Argument ("-v"),
                  Project_Tools.Processes.Argument ("error"),
                  Project_Tools.Processes.Argument ("-y"),
                  Project_Tools.Processes.Argument ("-i"),
                  Project_Tools.Processes.Argument (Path),
                  Project_Tools.Processes.Argument ("-f"),
                  Project_Tools.Processes.Argument ("rawvideo"),
                  Project_Tools.Processes.Argument ("-pix_fmt"),
                  Project_Tools.Processes.Argument (Pixel_Format),
                  Project_Tools.Processes.Argument (Raw_Path)]),
              Raw_Path,
              Status);
      begin
         Project_Tools.Files.Delete_File_If_Present (Path);
         Assert (Status = 0, Label & ": ffmpeg rejected the stream");
         return Output;
      end;
   end FFmpeg_Decode;

   --  Both strings have the same length and differ by at most Tolerance in every byte.
   procedure Assert_Close (Got : String; Expected : String; Tolerance : Natural; Label : String) is
      Worst : Natural := 0;
   begin
      Assert (Got'Length = Expected'Length,
              Label & ": length" & Got'Length'Image & " instead of" & Expected'Length'Image);
      for K in 0 .. Got'Length - 1 loop
         Worst :=
           Natural'Max
             (Worst,
              abs (Character'Pos (Got (Got'First + K)) - Character'Pos (Expected (Expected'First + K))));
      end loop;
      Assert (Worst <= Tolerance, Label & ": a sample differs by" & Worst'Image);
   end Assert_Close;

   function Count_Restart_Markers (Item : Encoded) return Natural is
      Count : Natural := 0;
   begin
      for K in Item.Data'First .. Item.Data'Last - 1 loop
         if Item.Data (K) = 16#FF# and then Item.Data (K + 1) in 16#D0# .. 16#D7# then
            Count := Count + 1;
         end if;
      end loop;
      return Count;
   end Count_Restart_Markers;

   function DC_Block (DC : JC.Quantized_Coefficient) return JC.DCT_Block is ([0 => DC, others => 0]);

   --  T.81 E.1.4 and F.1.1.5.1: the DC prediction is reset to 0 at the start of every restart
   --  interval. Three one-MCU intervals whose DC differences after each reset (0, 4, 3: categories
   --  0, 3 and 2) differ from the differences without the later resets (0, 4, -1: categories 0, 3 and
   --  1), so a table counted without them has no code for category 2.
   procedure Optimizer_Restart_Intervals (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Gray : constant JC.DCT_Block_Array := [DC_Block (0), DC_Block (4), DC_Block (3)];
      Colour : constant JC.DCT_Block_Array := Gray & Gray & Gray;
      Storage : constant Jpeglib.Streams.Byte_Array_Access := New_Storage;
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Target, Storage);
      Outcome :=
        Jpeglib.Coefficients.Encoding.Encode_Grayscale_Baseline
          (Target, Width => 24, Height => 8, Blocks => Gray, Restart => 1, Optimize_Huffman => True);
      Assert (Jpeglib.Results.Succeeded (Outcome), "grey, optimized, restart 1: " & Image (Outcome));
      declare
         Item : constant Encoded := Taken (Storage, Target);
      begin
         Assert (Count_Restart_Markers (Item) = 2, "two restart markers between three intervals");
         Assert (Decode_Blocks (Item, 3, "grey") = Gray, "grey coefficients round trip");
         Assert_Close
           (Magick_Decode (Item, "gray", "grey"),
            To_String (Decode_Picture (Item, 24, 8, Images.Gray_8, "grey")),
            1,
            "grey: ImageMagick against jpeglib");
      end;

      Jpeglib.Streams.Open (Target, Storage);
      Outcome :=
        Jpeglib.Coefficients.Encoding.Encode_YCbCr_Baseline
          (Target,
           Width => 24,
           Height => 8,
           Blocks => Colour,
           Layouts => [1 .. 3 => (Width_In_Blocks => 3, Height_In_Blocks => 1)],
           Restart => 1,
           Optimize_Huffman => True);
      Assert (Jpeglib.Results.Succeeded (Outcome), "YCbCr, optimized, restart 1: " & Image (Outcome));
      declare
         Item : constant Encoded := Taken (Storage, Target);
      begin
         --  Decode_Coefficients returns an interleaved scan's blocks in MCU order.
         Assert (Decode_Blocks (Item, 9, "YCbCr")
                 = [DC_Block (0), DC_Block (0), DC_Block (0), DC_Block (4), DC_Block (4), DC_Block (4),
                    DC_Block (3), DC_Block (3), DC_Block (3)],
                 "YCbCr coefficients round trip");
         Assert_Close
           (Magick_Decode (Item, "rgb", "YCbCr"),
            FFmpeg_Decode (Item, "rgb24", "optimizer-restart"),
            2,
            "YCbCr: ImageMagick against ffmpeg");
      end;
   end Optimizer_Restart_Intervals;

   --  T.81 A.2.3, F.1.2.1.1 and E.1.4: in the interleaved grey-alpha scan each MCU is one grey and one
   --  alpha block, each component has its own DC prediction, and the restart interval counts MCUs.
   procedure Gray_Alpha_Component_Predictors (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Width : constant := 32;
      Height : constant := 16;
      Pixels : Jpeglib.Streams.Byte_Array (1 .. Width * Height * 2);
   begin
      for Y in 0 .. Height - 1 loop
         for X in 0 .. Width - 1 loop
            declare
               Block : constant Natural := X / 8 + 4 * (Y / 8);
               K : constant Positive := 1 + (Y * Width + X) * 2;
            begin
               Pixels (K) := Jpeglib.Byte (30 + 25 * Block);
               Pixels (K + 1) := Jpeglib.Byte (240 - 20 * Block);
            end;
         end loop;
      end loop;

      for Restart in Jpeglib.Restart_Interval range 0 .. 1 loop
         declare
            Item : constant Encoded :=
              Encode_Picture
                ((Quality => 95, Restart => Restart, others => <>),
                 Width, Height, Images.Gray_Alpha_16, Pixels, "grey-alpha");
         begin
            Assert (Count_Restart_Markers (Item) = (if Restart = 0 then 0 else 7),
                    "one restart marker between each two of the eight MCUs:" & Count_Restart_Markers (Item)'Image);
            Assert_Close
              (To_String (Decode_Picture (Item, Width, Height, Images.Gray_Alpha_16, "grey-alpha")),
               To_String (Pixels),
               3,
               "grey-alpha restart" & Restart'Image & ": jpeglib against the source");
         end;
      end loop;
   end Gray_Alpha_Component_Predictors;

   --  T.81 A.2.2: a non-interleaved scan codes ceil (x / 8) by ceil (y / 8) blocks of its component,
   --  not the MCU padding of an interleaved scan. A 20 x 12 picture at 4:2:0 has two 16 x 16 MCUs, so
   --  the Y grid is 4 x 2 blocks but the Y scans code 3 x 2.
   procedure Progressive_Coefficient_Component_Blocks (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Layouts : constant JC.Component_Block_Layout_Array :=
        [1 => (Width_In_Blocks => 4, Height_In_Blocks => 2),
         2 | 3 => (Width_In_Blocks => 2, Height_In_Blocks => 1)];
      Blocks : JC.DCT_Block_Array (1 .. 12) := [others => [others => 0]];
      Storage : constant Jpeglib.Streams.Byte_Array_Access := New_Storage;
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;

      type Variant is record
         Refine : Boolean;
         Optimize : Boolean;
         Restart : Jpeglib.Restart_Interval;
      end record;
      Variants : constant array (1 .. 4) of Variant :=
        [(False, False, 0), (True, False, 0), (True, True, 1), (False, True, 2)];
   begin
      for I in 0 .. 7 loop
         Blocks (1 + I) :=
           [0 => JC.Quantized_Coefficient ((I * 7) mod 11 - 5),
            1 => JC.Quantized_Coefficient ((if I mod 2 = 0 then 12 else -9) + I),
            8 => JC.Quantized_Coefficient (5 - I),
            9 => JC.Quantized_Coefficient (I mod 3),
            others => 0];
      end loop;
      Blocks (9) := [0 => 3, 1 => 4, others => 0];
      Blocks (10) := [0 => -2, 1 => -3, others => 0];
      Blocks (11) := [0 => -4, 8 => 2, others => 0];
      Blocks (12) := [0 => 2, 8 => -5, others => 0];

      Jpeglib.Streams.Open (Target, Storage);
      Outcome :=
        Jpeglib.Coefficients.Encoding.Encode_YCbCr_Baseline
          (Target, Width => 20, Height => 12, Blocks => Blocks, Layouts => Layouts);
      Assert (Jpeglib.Results.Succeeded (Outcome), "baseline reference: " & Image (Outcome));
      declare
         Reference : constant Encoded := Taken (Storage, Target);
         Magick_Expected : constant String := Magick_Decode (Reference, "rgb", "baseline");
         FFmpeg_Expected : constant String := FFmpeg_Decode (Reference, "rgb24", "baseline");
         Jpeglib_Expected : constant Jpeglib.Streams.Byte_Array :=
           Decode_Picture (Reference, 20, 12, Images.RGB_24, "baseline");
      begin
         for V of Variants loop
            Jpeglib.Streams.Open (Target, Storage);
            Outcome :=
              Jpeglib.Coefficients.Encoding.Encode_YCbCr_Progressive
                (Target,
                 Width => 20,
                 Height => 12,
                 Blocks => Blocks,
                 Layouts => Layouts,
                 Restart => V.Restart,
                 Refine => V.Refine,
                 Optimize_Huffman => V.Optimize);
            declare
               Label : constant String :=
                 "progressive refine " & V.Refine'Image & " optimize " & V.Optimize'Image
                 & " restart" & V.Restart'Image;
               Item : constant Encoded := Taken (Storage, Target);
            begin
               Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": " & Image (Outcome));
               Assert_Close (Magick_Decode (Item, "rgb", Label), Magick_Expected, 2, Label & ": ImageMagick");
               Assert_Close (FFmpeg_Decode (Item, "rgb24", "progressive"), FFmpeg_Expected, 2, Label & ": ffmpeg");
               Assert (Decode_Picture (Item, 20, 12, Images.RGB_24, Label) = Jpeglib_Expected,
                       Label & ": jpeglib decodes the baseline picture");
            end;
         end loop;
      end;
   end Progressive_Coefficient_Component_Blocks;

   --  An AC refinement scan codes its symbols with the AC table, so a definition that does not
   --  compile is reported as such before anything is coded, as for the other scans.
   procedure AC_Refinement_Table_Checked (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      package Scans renames Jpeglib.Internal.Encoder_Progressive_Scans;
      Empty : Jpeglib.Internal.Huffman.Huffman_Definition;
      --  Coefficient 1 becomes nonzero at bit 0: the first symbol would be 16#01#.
      Blocks : constant JC.DCT_Block_Array := [1 => [1 => 1, others => 0]];
      Storage : constant Jpeglib.Streams.Byte_Array_Access := New_Storage;
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Target, Storage);
      Outcome :=
        Scans.Encode_Progressive_Component_Scan
          (Target, Empty, Blocks, Restart => 0, DC_Scan => False, Refinement => True, Al => 0);
      Assert (Code (Outcome) = Jpeglib.Errors.Huffman_Invalid_Definition, "component scan: " & Image (Outcome));
      Assert (Outcome.First_Error.Context.Detail = 0,
              "the compile failure, not the missing code of symbol" & Outcome.First_Error.Context.Detail'Image);

      Jpeglib.Streams.Open (Target, Storage);
      Outcome :=
        Scans.Encode_Progressive_Component_Grid
          (Target, Empty, Blocks, 1, 1, 1, Restart => 0, DC_Scan => False, Refinement => True, Al => 0);
      Assert (Code (Outcome) = Jpeglib.Errors.Huffman_Invalid_Definition, "component grid: " & Image (Outcome));
      Assert (Outcome.First_Error.Context.Detail = 0,
              "grid: the compile failure, not the missing code of symbol"
              & Outcome.First_Error.Context.Detail'Image);
   end AC_Refinement_Table_Checked;

   --  Optimize_Huffman with refinement scans (T.81 G.1.2.3) builds tables from every scan's symbols
   --  instead of falling back to the Annex K tables; the coefficients and the pictures stay the same.
   procedure Optimized_Refinement_Tables (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Width : constant := 37;
      Height : constant := 21;
      RGB : Jpeglib.Streams.Byte_Array (1 .. Width * Height * 3);
      Gray : Jpeglib.Streams.Byte_Array (1 .. Width * Height);
      Blocks : JC.DCT_Block_Array (1 .. 6);
      CMYK : JC.DCT_Block_Array (1 .. 8);
      Storage : constant Jpeglib.Streams.Byte_Array_Access := New_Storage;
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;
   begin
      for Y in 0 .. Height - 1 loop
         for X in 0 .. Width - 1 loop
            declare
               K : constant Positive := 1 + (Y * Width + X) * 3;
            begin
               RGB (K) := Jpeglib.Byte ((X * 7 + Y * 3) mod 256);
               RGB (K + 1) := Jpeglib.Byte ((X * X + Y * 5) mod 256);
               RGB (K + 2) := Jpeglib.Byte ((X * Y) mod 256);
               Gray (1 + Y * Width + X) := Jpeglib.Byte ((X * 11 + Y * Y) mod 256);
            end;
         end loop;
      end loop;

      for Format in Images.Pixel_Format range Images.Gray_8 .. Images.RGB_24 loop
         if Format /= Images.Gray_Alpha_16 then
            declare
               Pixels : constant Jpeglib.Streams.Byte_Array := (if Format = Images.Gray_8 then Gray else RGB);
               Map : constant String := (if Format = Images.Gray_8 then "gray" else "rgb");
               Label : constant String := "balanced progressive " & Format'Image;
               Plain : constant Encoded :=
                 Encode_Picture
                   ((Quality => 85, Progressive => JE.Balanced_Progressive, Restart => 3, others => <>),
                    Width, Height, Format, Pixels, Label);
               Optimized : constant Encoded :=
                 Encode_Picture
                   ((Quality => 85,
                     Progressive => JE.Balanced_Progressive,
                     Restart => 3,
                     Optimize_Huffman => True,
                     others => <>),
                    Width, Height, Format, Pixels, Label & " optimized");
            begin
               Assert (Optimized.Last < Plain.Last,
                       Label & ": optimized tables are smaller:" & Optimized.Last'Image
                       & " against" & Plain.Last'Image);
               Assert_Close (Magick_Decode (Optimized, Map, Label), Magick_Decode (Plain, Map, Label), 0,
                             Label & ": ImageMagick decodes the same picture");
               Assert_Close
                 (FFmpeg_Decode (Optimized, (if Format = Images.Gray_8 then "gray" else "rgb24"), "refine-opt"),
                  FFmpeg_Decode (Plain, (if Format = Images.Gray_8 then "gray" else "rgb24"), "refine-plain"),
                  0,
                  Label & ": ffmpeg decodes the same picture");
               Assert (Decode_Picture (Optimized, Width, Height, Format, Label)
                       = Decode_Picture (Plain, Width, Height, Format, Label),
                       Label & ": jpeglib decodes the same picture");
            end;
         end if;
      end loop;

      --  Coefficients with all three bit planes and runs over 16 that the refinement scans code.
      for I in Blocks'Range loop
         Blocks (I) := [others => 0];
         Blocks (I) (0) := JC.Quantized_Coefficient (I * 13 - 40);
         Blocks (I) (1) := JC.Quantized_Coefficient (I * 3 - 7);
         Blocks (I) (8) := JC.Quantized_Coefficient (5 - I);
         Blocks (I) (63) := JC.Quantized_Coefficient (I mod 4);
         Blocks (I) (27) := JC.Quantized_Coefficient (-I);
      end loop;
      Jpeglib.Streams.Open (Target, Storage);
      Outcome :=
        Jpeglib.Coefficients.Encoding.Encode_Grayscale_Progressive
          (Target, Width => 24, Height => 16, Blocks => Blocks, Restart => 2, Refine => True,
           Optimize_Huffman => True);
      Assert (Jpeglib.Results.Succeeded (Outcome), "grey coefficients: " & Image (Outcome));
      declare
         Optimized : constant Encoded := Taken (Storage, Target);
      begin
         Assert (Decode_Blocks (Optimized, 6, "grey coefficients") = Blocks, "grey coefficients round trip");
         Jpeglib.Streams.Open (Target, Storage);
         Outcome :=
           Jpeglib.Coefficients.Encoding.Encode_Grayscale_Progressive
             (Target, Width => 24, Height => 16, Blocks => Blocks, Restart => 2, Refine => True);
         declare
            Plain : constant Encoded := Taken (Storage, Target);
         begin
            Assert (Plain.Data /= Optimized.Data, "grey coefficients: Optimize_Huffman changes the tables");
            Assert_Close (Magick_Decode (Optimized, "gray", "grey coefficients"),
                          Magick_Decode (Plain, "gray", "grey coefficients"), 0,
                          "grey coefficients: ImageMagick decodes the same picture");
         end;
      end;

      for I in CMYK'Range loop
         CMYK (I) := [0 => JC.Quantized_Coefficient (I * 9 - 30), 1 => JC.Quantized_Coefficient (7 - I * 2),
                      9 => JC.Quantized_Coefficient (I mod 3 - 1), others => 0];
      end loop;
      Jpeglib.Streams.Open (Target, Storage);
      Outcome :=
        Jpeglib.Internal.Baseline_Encoder.Encode_Progressive_CMYK_Coefficients
          (Target, Width => 16, Height => 8, Blocks => CMYK, Restart => 1, Refine => True,
           Optimize_Huffman => True);
      Assert (Jpeglib.Results.Succeeded (Outcome), "CMYK coefficients: " & Image (Outcome));
      Assert (Decode_Blocks (Taken (Storage, Target), 8, "CMYK coefficients") = CMYK,
              "CMYK coefficients round trip");
   end Optimized_Refinement_Tables;

   --  The zero-residual differential frame of a hierarchical encode codes DC category 0 and EOB for
   --  every block with the first frame's tables; optimized tables must have codes for them although
   --  the first frame, whose luma DC differences are never 0, needs no category 0.
   procedure Hierarchical_Optimized_Tables (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Width : constant := 64;
      Height : constant := 8;
      Gray : Jpeglib.Streams.Byte_Array (1 .. Width * Height);
      RGB : Jpeglib.Streams.Byte_Array (1 .. Width * Height * 3);
      Options : constant JE.Options :=
        (Mode => JE.Hierarchical_Sequential_DCT,
         Optimize_Huffman => True,
         Subsampling => JE.Subsampling_444,
         others => <>);
   begin
      for X in 0 .. Width - 1 loop
         for Y in 0 .. Height - 1 loop
            Gray (1 + Y * Width + X) := Jpeglib.Byte (16 + 30 * (X / 8));
            RGB (1 + (Y * Width + X) * 3 .. 3 + (Y * Width + X) * 3) := [others => Jpeglib.Byte (16 + 30 * (X / 8))];
         end loop;
      end loop;

      declare
         Item : constant Encoded := Encode_Picture (Options, Width, Height, Images.Gray_8, Gray, "hierarchical grey");
      begin
         Assert_Close (To_String (Decode_Picture (Item, Width, Height, Images.Gray_8, "hierarchical grey")),
                       To_String (Gray), 2, "hierarchical grey: jpeglib against the source");
      end;

      declare
         Item : constant Encoded := Encode_Picture (Options, Width, Height, Images.RGB_24, RGB, "hierarchical RGB");
      begin
         Assert_Close (To_String (Decode_Picture (Item, Width, Height, Images.RGB_24, "hierarchical RGB")),
                       To_String (RGB), 3, "hierarchical RGB: jpeglib against the source");
      end;
   end Hierarchical_Optimized_Tables;

   --  The arithmetic coder uses the conditioning the stream declares for the table the SOS names: a
   --  scan naming DC table 2, which no DAC defines, is coded with T.81's default (L = 0, U = 1), as a
   --  decoder reads it.
   procedure Arithmetic_Declared_Conditioning (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Blocks : constant JC.DCT_Block_Array :=
        [[0 => 5, 1 => -3, 8 => 2, others => 0], [0 => -3, 2 => 7, 63 => -1, others => 0]];
      Storage : constant Jpeglib.Streams.Byte_Array_Access := New_Storage;
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;

      procedure Check (Step : Jpeglib.Results.Result; Label : String) is
      begin
         Assert (Jpeglib.Results.Succeeded (Step), Label & ": " & Image (Step));
      end Check;
   begin
      Jpeglib.Streams.Open (Target, Storage);
      Check (Jpeglib.Internal.Writers.Write_Marker (Target, Jpeglib.Internal.Markers.SOI), "SOI");
      Check (Jpeglib.Internal.Writers.Write_DQT (Target, 0, Jpeglib.Internal.Quantization.Luma_Table_For_Quality (75)),
             "DQT");
      Check (Jpeglib.Internal.Writers.Write_DAC (Target, Jpeglib.Internal.Arithmetic.DC, 0, 16#A5#), "DAC");
      Check (Jpeglib.Internal.Encoder_Headers.Write_DCT_SOF_Grayscale (Target, Jpeglib.Internal.Markers.SOF9, 16, 8),
             "SOF9");
      Outcome :=
        Jpeglib.Internal.Encoder_Arithmetic_Scans.Encode_Arithmetic_Component_Blocks
          (Target, 1, Blocks, Restart => 0, DC_Table => 2, AC_Table => 2);
      Check (Outcome, "scan");
      Check (Jpeglib.Internal.Writers.Write_Marker (Target, Jpeglib.Internal.Markers.EOI), "EOI");
      Assert (Decode_Blocks (Taken (Storage, Target), 2, "arithmetic table 2") = Blocks,
              "the coefficients decode with the conditioning of table 2");
   end Arithmetic_Declared_Conditioning;

   --  The progressive arithmetic scans reject coefficients outside -32767 .. 32767 as their siblings
   --  do, before writing anything.
   procedure Arithmetic_Fast_Preview_Range (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Storage : constant Jpeglib.Streams.Byte_Array_Access := New_Storage;
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;
   begin
      for Refine in Boolean loop
         Jpeglib.Streams.Open (Target, Storage);
         Outcome :=
           Jpeglib.Internal.Encoder_Arithmetic_Scans.Encode_Arithmetic_Progressive_Fast_Preview_Blocks
             (Target, [1 => [0 => 40_000, others => 0]], Restart => 0, Refine => Refine);
         Assert (Code (Outcome) = Jpeglib.Errors.Unsupported_Feature, "out-of-range DC: " & Image (Outcome));
         Assert (Jpeglib.Streams.Offset (Target) = 0, "nothing is written");
      end loop;
   end Arithmetic_Fast_Preview_Range;

   --  T.81 F.1.2.2.1: an AC symbol is RRRRSSSS; a coefficient of magnitude category 16 after 14 zeros
   --  would give 14 * 16 + 16 = 16#F0#, the ZRL symbol. The coders reject it.
   procedure AC_Category_16_Rejected (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      --  Natural index 5 is zigzag position 15.
      Blocks : constant JC.DCT_Block_Array := [1 => [5 => 32_768, others => 0]];
      Storage : constant Jpeglib.Streams.Byte_Array_Access := New_Storage;
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;
   begin
      for Optimize in Boolean loop
         Jpeglib.Streams.Open (Target, Storage);
         Outcome :=
           Jpeglib.Internal.Baseline_Encoder.Encode_Grayscale_Coefficients
             (Target, 8, 8, Blocks, Optimize_Huffman => Optimize);
         Assert (Code (Outcome) = Jpeglib.Errors.Coefficient_Invalid_Encoding,
                 "sequential, optimize " & Optimize'Image & ": " & Image (Outcome));

         Jpeglib.Streams.Open (Target, Storage);
         Outcome :=
           Jpeglib.Internal.Baseline_Encoder.Encode_Progressive_Grayscale_Coefficients
             (Target, 8, 8, Blocks, Optimize_Huffman => Optimize);
         Assert (Code (Outcome) = Jpeglib.Errors.Coefficient_Invalid_Encoding,
                 "progressive, optimize " & Optimize'Image & ": " & Image (Outcome));
      end loop;
   end AC_Category_16_Rejected;

   --  Fill_CMYK_Planes reports the samples of all four planes and fills each from its own 'First.
   procedure CMYK_Plane_Sample_Count (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Pixels : constant Jpeglib.Streams.Const_Byte_Array_Access :=
        new Jpeglib.Streams.Byte_Array'[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16];
      Input : constant Images.Image_View :=
        (Descriptor => (Width => 2, Height => 2, Format => Images.CMYK_32, Stride => 8, Accessible_Bytes => 16),
         Storage => Pixels);
      C : Jpeglib.Streams.Byte_Array (1 .. 4) := [others => 0];
      M : Jpeglib.Streams.Byte_Array (11 .. 14) := [others => 0];
      Y : Jpeglib.Streams.Byte_Array (21 .. 24) := [others => 0];
      K : Jpeglib.Streams.Byte_Array (31 .. 34) := [others => 0];
      Result : constant Jpeglib.Internal.Image_Blocks.Plane_Result :=
        Jpeglib.Internal.Encoder_Planes.Fill_CMYK_Planes (Input, C, M, Y, K, YCCK => False);
   begin
      Assert (Jpeglib.Results.Succeeded (Result.Outcome), "split: " & Image (Result.Outcome));
      Assert (Result.Samples_Written = 16, "samples of all four planes:" & Result.Samples_Written'Image);
      Assert (C = [1, 5, 9, 13] and then M = [2, 6, 10, 14] and then Y = [3, 7, 11, 15]
              and then K = [4, 8, 12, 16], "each plane holds its component");
   end CMYK_Plane_Sample_Count;

   --  An 8 x 8 grey picture of value 16#0A# (a line feed) at quality 100 decodes to that value exactly
   --  (one DC coefficient, quantizer 1), so the decoded samples end in byte 16#0A#. The external decoders
   --  read through standard output (Command_Output) lost that final byte and came back one sample short;
   --  read through a file (Tool_Output) all 64 arrive.
   procedure Final_Line_Feed_Sample (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Pixels : constant Jpeglib.Streams.Byte_Array (1 .. 64) := [others => 16#0A#];
      Item : constant Encoded :=
        Encode_Picture ((Quality => 100, others => <>), 8, 8, Images.Gray_8, Pixels, "line feed");
      Expected : constant String := To_String (Pixels);
   begin
      Assert (To_String (Decode_Picture (Item, 8, 8, Images.Gray_8, "line feed")) = Expected,
              "jpeglib decodes the flat picture exactly");
      Assert (Magick_Decode (Item, "gray", "line-feed") = Expected,
              "ImageMagick's samples, ending in 16#0A#, must arrive whole");
      Assert (FFmpeg_Decode (Item, "gray", "line-feed") = Expected,
              "ffmpeg's samples, ending in 16#0A#, must arrive whole");
   end Final_Line_Feed_Sample;

   --  A memory source with a type of its own. The entropy reader has a fast path for Memory_Source itself, by its
   --  tag; this one gives it the same bytes through the interface that every other source uses.
   type Plain_Source is limited new Jpeglib.Streams.Memory_Source with null record;

   --  Decoding noise, whole, cut short and damaged, gives the same samples and the same error from a memory
   --  source and from another source. Noise at quality 100 holds many stuffed FF bytes, which the fast path takes
   --  itself; restart markers, a marker in the middle of the data and the end of the data are left to the
   --  other one.
   procedure Memory_Source_Fast_Path (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      use type Jpeglib.Errors.Error;

      --  Neither side is a multiple of 8: blocks at the right and at the bottom are stored in part.
      Width : constant := 61;
      Height : constant := 45;

      Pixels : Jpeglib.Streams.Byte_Array (1 .. Width * Height);
      Seed : Natural := 12_345;

      --  Decode Data to raw samples from Source.
      procedure Decode
        (Source : aliased in out Jpeglib.Streams.Source'Class;
         Samples : Jpeglib.Streams.Byte_Array_Access;
         Outcome : out Jpeglib.Results.Result)
      is
         Decoder : JD.Decoder;
         Views : JD.Raw_Component_View_Array (1 .. 1) :=
           [1 =>
              (Width => Width,
               Height => Height,
               Stride => Width,
               Accessible_Bytes => Width * Height,
               Storage => Samples)];
      begin
         JD.Initialize (Decoder, Source'Unchecked_Access, (others => <>));
         Outcome := JD.Decode_Raw_Components (Decoder, Views);
      end Decode;

      Fast_Samples : constant Jpeglib.Streams.Byte_Array_Access := new Jpeglib.Streams.Byte_Array'(Pixels'Range => 0);
      Plain_Samples : constant Jpeglib.Streams.Byte_Array_Access := new Jpeglib.Streams.Byte_Array'(Pixels'Range => 0);
      Failures : Natural := 0;

      procedure Compare (Data : Jpeglib.Streams.Byte_Array; Label : String) is
         Bytes : constant Jpeglib.Streams.Const_Byte_Array_Access := new Jpeglib.Streams.Byte_Array'(Data);
         Fast : aliased Jpeglib.Streams.Memory_Source;
         Plain : aliased Plain_Source;
         Fast_Outcome, Plain_Outcome : Jpeglib.Results.Result;
      begin
         Jpeglib.Streams.Open (Fast, Bytes);
         Open (Plain, Bytes);
         Decode (Fast, Fast_Samples, Fast_Outcome);
         Decode (Plain, Plain_Samples, Plain_Outcome);
         Assert (Fast_Outcome.First_Error = Plain_Outcome.First_Error,
                 Label & ": " & Image (Fast_Outcome) & " and " & Image (Plain_Outcome) & " differ");
         if Jpeglib.Results.Succeeded (Fast_Outcome) then
            Assert (Fast_Samples.all = Plain_Samples.all, Label & ": the samples differ");
         else
            Failures := Failures + 1;
         end if;
      end Compare;
   begin
      for Item of Pixels loop
         Seed := (Seed * 1_103 + 12_345) mod 65_536;
         Item := Jpeglib.Byte (Seed / 256);
      end loop;

      for Restart in Jpeglib.Restart_Interval range 0 .. 1 loop
         declare
            Item : constant Encoded :=
              Encode_Picture
                ((Quality => 100, Restart => Restart * 5, others => <>), Width, Height, Images.Gray_8, Pixels,
                 "noise");
            Label : constant String := "restart" & Restart'Image;
            Picture : constant Jpeglib.Streams.Byte_Array :=
              Decode_Picture (Item, Width, Height, Images.Gray_8, Label);
            Stuffed : Natural := 0;
            Damaged : Jpeglib.Streams.Byte_Array := Item.Data;
         begin
            for K in 1 .. Item.Last - 1 loop
               if Item.Data (K) = 16#FF# and then Item.Data (K + 1) = 0 then
                  Stuffed := Stuffed + 1;
               end if;
            end loop;
            Assert (Stuffed > 8, Label & ": only" & Stuffed'Image & " stuffed bytes");

            Compare (Item.Data, Label);
            Assert (Failures = 0 and then Fast_Samples.all = Picture,
                    Label & ": the raw samples are not the picture's");
            Compare (Item.Data & Item.Data, Label & " twice");

            for Last in 1 .. Item.Last - 1 loop
               if Last mod 13 = 0 or else Last > Item.Last - 40 then
                  Compare (Item.Data (1 .. Last), Label & " cut at" & Last'Image);
               end if;
            end loop;
            for Place in 1 .. Item.Last loop
               if Place mod 29 = 0 or else Item.Data (Place) = 16#FF# then
                  for Value of Jpeglib.Streams.Byte_Array'[0, 16#D1#, 16#FF#] loop
                     Damaged (Place) := Value;
                     Compare (Damaged, Label & " byte" & Place'Image & " =" & Value'Image);
                  end loop;
                  Damaged (Place) := Item.Data (Place);
               end if;
            end loop;
            Assert (Failures > 0, Label & ": no damage was noticed");
            Failures := 0;
         end;
      end loop;
   end Memory_Source_Fast_Path;

   --  The questions asked by a decode, and the one answered with no (0: none).
   Questions : Natural := 0;
   Refused : Natural := 0;

   function Answer return Boolean is
   begin
      Questions := Questions + 1;
      return Questions /= Refused;
   end Answer;

   --  A decode that can be cancelled gives the same samples and errors from a memory source, read by the fast path,
   --  as from another source, and asks its caller as often: whole, damaged, and cancelled at every question.
   procedure Polled_Memory_Source_Fast_Path (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      use type Jpeglib.Errors.Error;

      Width : constant := 157;
      Height : constant := 131;

      Pixels : Jpeglib.Streams.Byte_Array (1 .. Width * Height);
      Seed : Natural := 54_321;

      type Report is record
         Outcome : Jpeglib.Results.Result;
         Asked : Natural;
      end record;

      function Decode
        (Source : aliased in out Jpeglib.Streams.Source'Class; Samples : Jpeglib.Streams.Byte_Array_Access)
         return Report
      is
         Decoder : JD.Decoder;
         Views : JD.Raw_Component_View_Array (1 .. 1) :=
           [1 =>
              (Width => Width,
               Height => Height,
               Stride => Width,
               Accessible_Bytes => Width * Height,
               Storage => Samples)];
         Outcome : Jpeglib.Results.Result;
      begin
         Questions := 0;
         JD.Initialize (Decoder, Source'Unchecked_Access, (Continue => Answer'Access, others => <>));
         Outcome := JD.Decode_Raw_Components (Decoder, Views);
         return (Outcome, Questions);
      end Decode;

      Fast_Samples : constant Jpeglib.Streams.Byte_Array_Access := new Jpeglib.Streams.Byte_Array'(Pixels'Range => 0);
      Plain_Samples : constant Jpeglib.Streams.Byte_Array_Access := new Jpeglib.Streams.Byte_Array'(Pixels'Range => 0);

      function Compare (Data : Jpeglib.Streams.Byte_Array; Label : String) return Report is
         Bytes : constant Jpeglib.Streams.Const_Byte_Array_Access := new Jpeglib.Streams.Byte_Array'(Data);
         Fast : aliased Jpeglib.Streams.Memory_Source;
         Plain : aliased Plain_Source;
         Fast_Report, Plain_Report : Report;
      begin
         Jpeglib.Streams.Open (Fast, Bytes);
         Open (Plain, Bytes);
         Fast_Report := Decode (Fast, Fast_Samples);
         Plain_Report := Decode (Plain, Plain_Samples);
         Assert (Fast_Report.Outcome.First_Error = Plain_Report.Outcome.First_Error,
                 Label & ": " & Image (Fast_Report.Outcome) & " and " & Image (Plain_Report.Outcome) & " differ");
         Assert (Fast_Report.Asked = Plain_Report.Asked,
                 Label & ": asked" & Fast_Report.Asked'Image & " and" & Plain_Report.Asked'Image & " times");
         Assert (Jpeglib.Streams.Offset (Fast) = Offset (Plain), Label & ": the sources differ");
         if Jpeglib.Results.Succeeded (Fast_Report.Outcome) then
            Assert (Fast_Samples.all = Plain_Samples.all, Label & ": the samples differ");
         end if;
         return Fast_Report;
      end Compare;
   begin
      for Item of Pixels loop
         Seed := (Seed * 1_103 + 12_345) mod 65_536;
         Item := Jpeglib.Byte (Seed / 256);
      end loop;

      for Restart in Jpeglib.Restart_Interval range 0 .. 1 loop
         declare
            Item : constant Encoded :=
              Encode_Picture
                ((Quality => 100, Restart => Restart * 5, others => <>), Width, Height, Images.Gray_8, Pixels,
                 "noise");
            Label : constant String := "polled, restart" & Restart'Image;
            Picture : constant Jpeglib.Streams.Byte_Array :=
              Decode_Picture (Item, Width, Height, Images.Gray_8, Label);
            Damaged : Jpeglib.Streams.Byte_Array := Item.Data;
            Whole, Part : Report;
         begin
            Refused := 0;
            Whole := Compare (Item.Data, Label);
            Assert (Jpeglib.Results.Succeeded (Whole.Outcome) and then Fast_Samples.all = Picture,
                    Label & ": the raw samples are not the picture's");
            Assert (Whole.Asked >= 4, Label & ": asked only" & Whole.Asked'Image & " times");

            for Place in 1 .. Item.Last loop
               if Place mod 211 = 0 then
                  Damaged (Place) := 16#FF#;
                  Part := Compare (Damaged, Label & " damaged at" & Place'Image);
                  Damaged (Place) := Item.Data (Place);
                  Part := Compare (Item.Data (1 .. Place), Label & " cut at" & Place'Image);
               end if;
            end loop;

            for Question in 1 .. Whole.Asked loop
               Refused := Question;
               Part := Compare (Item.Data, Label & " cancelled at" & Question'Image);
               Assert (Part.Outcome.First_Error.Code = Jpeglib.Errors.Operation_Cancelled
                       and then Part.Asked = Question,
                       Label & ": not cancelled at question" & Question'Image);
            end loop;
            Refused := 0;
         end;
      end loop;
   end Polled_Memory_Source_Fast_Path;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Optimizer_Restart_Intervals'Access, "entropy_fix.optimizer_restart_intervals");
      Register_Routine (T, Final_Line_Feed_Sample'Access, "entropy_fix.final_line_feed_sample");
      Register_Routine (T, Gray_Alpha_Component_Predictors'Access, "entropy_fix.gray_alpha_component_predictors");
      Register_Routine
        (T, Progressive_Coefficient_Component_Blocks'Access, "entropy_fix.progressive_coefficient_component_blocks");
      Register_Routine (T, AC_Refinement_Table_Checked'Access, "entropy_fix.ac_refinement_table_checked");
      Register_Routine (T, Optimized_Refinement_Tables'Access, "entropy_fix.optimized_refinement_tables");
      Register_Routine (T, Hierarchical_Optimized_Tables'Access, "entropy_fix.hierarchical_optimized_tables");
      Register_Routine (T, Arithmetic_Declared_Conditioning'Access, "entropy_fix.arithmetic_declared_conditioning");
      Register_Routine (T, Arithmetic_Fast_Preview_Range'Access, "entropy_fix.arithmetic_fast_preview_range");
      Register_Routine (T, AC_Category_16_Rejected'Access, "entropy_fix.ac_category_16_rejected");
      Register_Routine (T, CMYK_Plane_Sample_Count'Access, "entropy_fix.cmyk_plane_sample_count");
      Register_Routine (T, Memory_Source_Fast_Path'Access, "entropy_fix.memory_source_fast_path");
      Register_Routine
        (T, Polled_Memory_Source_Fast_Path'Access, "entropy_fix.polled_memory_source_fast_path");
   end Register_Tests;
end Jpeglib_Testing.Test_Entropy_Fixes;
