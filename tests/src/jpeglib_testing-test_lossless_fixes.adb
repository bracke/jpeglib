with AUnit.Assertions;
with Jpeglib.Decoding;
with Jpeglib.Encoding;
with Jpeglib.Errors;
with Jpeglib.Images;
with Jpeglib.Internal.Arithmetic;
with Jpeglib.Internal.Bit_Streams;
with Jpeglib.Internal.Encoder_Lossless_Scans;
with Jpeglib.Internal.Huffman;
with Jpeglib.Internal.Markers;
with Jpeglib.Internal.Writers;
with Jpeglib.Results;
with Jpeglib.Streams;
with Project_Tools.Processes;
with Jpeglib_Testing.Tool_Output;

package body Jpeglib_Testing.Test_Lossless_Fixes is
   use AUnit.Assertions;
   use type Jpeglib.Byte;
   use type Jpeglib.Marker_Code;
   use type Jpeglib.Streams.Byte_Array;
   use type Jpeglib.Errors.Error_Code;
   use type Jpeglib.Restart_Interval;
   use type Jpeglib.Images.Pixel_Format;

   package JD renames Jpeglib.Decoding;
   package JE renames Jpeglib.Encoding;
   package Img renames Jpeglib.Images;
   package Writers renames Jpeglib.Internal.Writers;
   package Markers renames Jpeglib.Internal.Markers;
   package Arith renames Jpeglib.Internal.Arithmetic;

   subtype Bytes is Jpeglib.Streams.Byte_Array;

   FFmpeg : constant String := Project_Tools.Processes.Locate_Command ("ffmpeg");

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("lossless coding fixes");
   end Name;

   function Code (Item : Jpeglib.Results.Result) return Jpeglib.Errors.Error_Code is
     (if Jpeglib.Results.Succeeded (Item) then Jpeglib.Errors.No_Error else Item.First_Error.Code);

   --  Deterministic noise bytes covering the whole 0 .. 255 range.
   function Noise (Length : Positive; Seed : Natural) return Bytes is
      State : Long_Long_Integer := Long_Long_Integer (Seed) + 12_345;
      Result : Bytes (1 .. Length);
   begin
      for Item of Result loop
         State := (State * 1_103_515_245 + 12_345) mod 2 ** 31;
         Item := Jpeglib.Byte ((State / 65_536) mod 256);
      end loop;
      return Result;
   end Noise;

   function To_String (Data : Bytes) return String is
      Result : String (1 .. Data'Length);
   begin
      for Index in Data'Range loop
         Result (Index - Data'First + 1) := Character'Val (Natural (Data (Index)));
      end loop;
      return Result;
   end To_String;

   function To_Bytes (Data : String) return Bytes is
      Result : Bytes (1 .. Data'Length);
   begin
      for Index in Data'Range loop
         Result (Index - Data'First + 1) := Jpeglib.Byte (Character'Pos (Data (Index)));
      end loop;
      return Result;
   end To_Bytes;

   --  Decodes Data with ffmpeg's mjpeg decoder (which reads Huffman lossless JPEG) to raw Pix_Fmt, written
   --  to a file (Tool_Output: captured standard output loses a final line feed byte).
   function FFmpeg_Decode (Data : Bytes; Pix_Fmt : String; Label : String) return Bytes is
      use Project_Tools.Processes;
      Status : Integer;
      Path : constant String := Tool_Output.Scratch_Path ("lossless-fix-" & Label, Pix_Fmt);
   begin
      Assert (FFmpeg /= "", "ffmpeg, the external oracle for Huffman lossless JPEG, is not on PATH");
      declare
         Output : constant String :=
           Tool_Output.File_Output
             (FFmpeg,
              Arguments
                ([Argument ("-v"), Argument ("error"), Argument ("-y"), Argument ("-f"), Argument ("mjpeg"),
                  Argument ("-i"), Argument ("pipe:0"), Argument ("-f"), Argument ("rawvideo"),
                  Argument ("-pix_fmt"), Argument (Pix_Fmt), Argument (Path)]),
              Path,
              Status,
              Input => To_String (Data));
      begin
         Assert (Status = 0, Label & ": ffmpeg could not decode the stream");
         return To_Bytes (Output);
      end;
   end FFmpeg_Decode;

   type Encoded (Last : Natural) is record
      Outcome : Jpeglib.Results.Result;
      Data : Bytes (1 .. Last);
   end record;

   function Encode
     (Options : JE.Options;
      Width : Positive;
      Height : Positive;
      Format : Img.Pixel_Format;
      Input : Bytes) return Encoded
   is
      Pixel : constant Natural := Natural (Img.Bytes_Per_Pixel (Format));
      Source : aliased Bytes := Input;
      Storage : aliased Bytes := [1 .. 65_536 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Coder : JE.Encoder;
      Outcome : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      JE.Initialize (Coder, Target'Access, Options);
      Outcome :=
        JE.Encode_Image
          (Coder,
           (Descriptor =>
              (Width => Jpeglib.Image_Width (Width), Height => Jpeglib.Image_Height (Height), Format => Format,
               Stride => Jpeglib.Row_Stride (Width * Pixel), Accessible_Bytes => Jpeglib.Byte_Count (Source'Length)),
            Storage => Source'Unchecked_Access));
      declare
         Last : constant Natural :=
           (if Jpeglib.Results.Succeeded (Outcome) then Natural (Jpeglib.Streams.Offset (Target)) else 0);
      begin
         return (Last => Last, Outcome => Outcome, Data => Storage (1 .. Last));
      end;
   end Encode;

   function Lossless
     (Predictor : Jpeglib.Lossless_Predictor_Selection;
      Point_Transform : Jpeglib.Lossless_Point_Transform_Value := 0;
      Restart : Jpeglib.Restart_Interval := 0;
      Arithmetic : Boolean := False) return JE.Options is
     ((Mode => (if Arithmetic then JE.Arithmetic_Lossless else JE.Lossless_Huffman),
       Lossless_Predictor => Predictor,
       Lossless_Point_Transform => Point_Transform,
       Restart => Restart,
       others => <>));

   --  Decodes Data with jpeglib into Pixels, Width x Height pixels of Format.
   procedure Decode
     (Data : Bytes;
      Width : Positive;
      Height : Positive;
      Format : Img.Pixel_Format;
      Outcome : out Jpeglib.Results.Result;
      Pixels : out Bytes)
   is
      Pixel : constant Natural := Natural (Img.Bytes_Per_Pixel (Format));
      Input : aliased Bytes := Data;
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      Storage : aliased Bytes := [1 .. Width * Height * Pixel => 0];
      View : Img.Mutable_Image_View :=
        (Descriptor =>
           (Width => Jpeglib.Image_Width (Width), Height => Jpeglib.Image_Height (Height), Format => Format,
            Stride => Jpeglib.Row_Stride (Width * Pixel), Accessible_Bytes => Jpeglib.Byte_Count (Storage'Length)),
         Storage => Storage'Unchecked_Access);
   begin
      Jpeglib.Streams.Open (Source, Input'Unchecked_Access);
      JD.Initialize (Decoder, Source'Access, (Output_Format => Format, others => <>));
      Outcome := JD.Decode_Image (Decoder, View);
      Pixels := Storage;
   end Decode;

   --  Pt low bits of every sample cleared, as a lossless decoder outputs them (T.81 H.2.2).
   function Transformed (Data : Bytes; Point_Transform : Natural) return Bytes is
      Result : Bytes := Data;
   begin
      for Item of Result loop
         Item := Jpeglib.Byte (Natural (Item) / 2 ** Point_Transform * 2 ** Point_Transform);
      end loop;
      return Result;
   end Transformed;

   --  Encodes Input, then requires both ffmpeg and jpeglib to decode it to Expected.
   procedure Check_Huffman_Against_FFmpeg
     (Options : JE.Options;
      Width : Positive;
      Height : Positive;
      Format : Img.Pixel_Format;
      Input : Bytes;
      Expected : Bytes;
      Label : String)
   is
      Item : constant Encoded := Encode (Options, Width, Height, Format, Input);
      Outcome : Jpeglib.Results.Result;
      Pixels : Bytes (Input'Range);
   begin
      Assert (Jpeglib.Results.Succeeded (Item.Outcome), Label & ": encode failed: " & Code (Item.Outcome)'Image);
      Assert
        (FFmpeg_Decode (Item.Data, (if Format = Img.Gray_8 then "gray" else "rgb24"), Label) = Expected,
         Label & ": ffmpeg decodes other samples");
      Decode (Item.Data, Width, Height, Format, Outcome, Pixels);
      Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": jpeglib decode failed: " & Code (Outcome)'Image);
      Assert (Pixels = Expected, Label & ": jpeglib decodes other samples");
   end Check_Huffman_Against_FFmpeg;

   Width : constant := 13;
   Height : constant := 7;

   --  T.81 H.1.2.1: after a restart, the first line uses Ra and its first sample 2 ** (P - Pt - 1);
   --  the encoder used the selected two-dimensional predictor across the interval boundary.
   procedure Restart_Resets_Prediction (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      for Restart in Jpeglib.Restart_Interval range 1 .. 2 loop
         for Predictor in Jpeglib.Lossless_Predictor_Selection range 1 .. 7 loop
            declare
               Gray : constant Bytes := Noise (Width * Height, Natural (Predictor));
               Colour : constant Bytes := Noise (Width * Height * 3, 100 + Natural (Predictor));
               Label : constant String :=
                 "restart" & Jpeglib.Restart_Interval'Image (Restart * Width) & " predictor" & Predictor'Image;
            begin
               Check_Huffman_Against_FFmpeg
                 (Lossless (Predictor, Restart => Restart * Width), Width, Height, Img.Gray_8, Gray, Gray,
                  "grey " & Label);
               Check_Huffman_Against_FFmpeg
                 (Lossless (Predictor, Restart => Restart * Width), Width, Height, Img.RGB_24, Colour, Colour,
                  "RGB " & Label);
            end;
         end loop;
      end loop;
   end Restart_Resets_Prediction;

   --  T.81 H.1.1: "the restart interval shall be an integer multiple of the number of MCU in an
   --  MCU-row". The encoder refuses other intervals and the decoder rejects streams that use one.
   procedure Restart_Interval_Covers_Rows (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Gray : constant Bytes := Noise (Width * Height, 7);
      --  A 2 x 2 grey image of 128, every sample a restart interval of its own (DRI 1, width 2), each
      --  coded as category 0 ("00" in the standard luminance DC table) and padded with 1 bits.
      Stream : constant Bytes :=
        [16#FF#, 16#D8#,
         16#FF#, 16#C4#, 0, 31, 0, 0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0,
         0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11,
         16#FF#, 16#C3#, 0, 11, 8, 0, 2, 0, 2, 1, 1, 16#11#, 0,
         16#FF#, 16#DD#, 0, 4, 0, 1,
         16#FF#, 16#DA#, 0, 8, 1, 1, 0, 1, 0, 0,
         16#3F#, 16#FF#, 16#D0#, 16#3F#, 16#FF#, 16#D1#, 16#3F#, 16#FF#, 16#D2#, 16#3F#,
         16#FF#, 16#D9#];
      Outcome : Jpeglib.Results.Result;
      Pixels : Bytes (1 .. 4);
   begin
      for Arithmetic in Boolean loop
         declare
            Item : constant Encoded :=
              Encode (Lossless (1, Restart => 5, Arithmetic => Arithmetic), Width, Height, Img.Gray_8, Gray);
         begin
            Assert
              (Code (Item.Outcome) = Jpeglib.Errors.Restart_Invalid_State,
               "an interval of 5 on 13-sample rows must be refused, got " & Code (Item.Outcome)'Image);
         end;
      end loop;

      Decode (Stream, 2, 2, Img.Gray_8, Outcome, Pixels);
      Assert
        (Code (Outcome) = Jpeglib.Errors.Restart_Invalid_State,
         "a lossless stream restarting inside a row must be rejected, got " & Code (Outcome)'Image);
   end Restart_Interval_Covers_Rows;

   --  T.81 Table H.1, note a: predictors 5 and 6 halve with an arithmetic right shift, rounding
   --  towards minus infinity; the decoder and encoder truncated towards zero.
   procedure Predictors_Shift_Right (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      --  A 3 x 3 grey image whose differences are all -3 but the eighth, +2 (category 2 is the only
      --  code, "0", followed by two bits).
      function Stream (Selection : Jpeglib.Byte) return Bytes is
        [16#FF#, 16#D8#,
         16#FF#, 16#C4#, 0, 20, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2,
         16#FF#, 16#C3#, 0, 11, 8, 0, 3, 0, 3, 1, 1, 16#11#, 0,
         16#FF#, 16#DA#, 0, 8, 1, 1, 0, Selection, 0, 0,
         0, 0, 2, 31,
         16#FF#, 16#D9#];

      --  The samples, worked out by hand from Table H.1; ffmpeg decodes the streams to the same.
      Expected_5 : constant Bytes := [125, 122, 119, 122, 117, 112, 119, 118, 112];
      Expected_6 : constant Bytes := [125, 122, 119, 122, 117, 113, 119, 117, 110];
      Outcome : Jpeglib.Results.Result;
      Pixels : Bytes (1 .. 9);
   begin
      Assert (FFmpeg_Decode (Stream (5), "gray", "predictor 5") = Expected_5, "ffmpeg predictor 5 reference");
      Assert (FFmpeg_Decode (Stream (6), "gray", "predictor 6") = Expected_6, "ffmpeg predictor 6 reference");
      Decode (Stream (5), 3, 3, Img.Gray_8, Outcome, Pixels);
      Assert (Jpeglib.Results.Succeeded (Outcome) and then Pixels = Expected_5, "predictor 5 decode");
      Decode (Stream (6), 3, 3, Img.Gray_8, Outcome, Pixels);
      Assert (Jpeglib.Results.Succeeded (Outcome) and then Pixels = Expected_6, "predictor 6 decode");

      for Predictor in Jpeglib.Lossless_Predictor_Selection range 5 .. 6 loop
         declare
            Gray : constant Bytes := Noise (Width * Height, 20 + Natural (Predictor));
            Colour : constant Bytes := Noise (Width * Height * 3, 30 + Natural (Predictor));
         begin
            Check_Huffman_Against_FFmpeg
              (Lossless (Predictor), Width, Height, Img.Gray_8, Gray, Gray, "grey predictor" & Predictor'Image);
            Check_Huffman_Against_FFmpeg
              (Lossless (Predictor), Width, Height, Img.RGB_24, Colour, Colour, "RGB predictor" & Predictor'Image);
         end;
      end loop;
   end Predictors_Shift_Right;

   --  T.81 H.2.2: the decoder multiplies its output by 2 ** Pt; jpeglib returned the samples as coded.
   procedure Point_Transform_Restored (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      for Point_Transform in Jpeglib.Lossless_Point_Transform_Value range 1 .. 3 loop
         for Predictor in Jpeglib.Lossless_Predictor_Selection range 1 .. 4 loop
            declare
               Gray : constant Bytes := Noise (Width * Height, 40 + Natural (Point_Transform));
               Colour : constant Bytes := Noise (Width * Height * 3, 50 + Natural (Point_Transform));
               Label : constant String := "Pt" & Point_Transform'Image & " predictor" & Predictor'Image;
            begin
               Check_Huffman_Against_FFmpeg
                 (Lossless (Predictor, Point_Transform, Restart => Width), Width, Height, Img.Gray_8, Gray,
                  Transformed (Gray, Natural (Point_Transform)), "grey " & Label);
               Check_Huffman_Against_FFmpeg
                 (Lossless (Predictor, Point_Transform), Width, Height, Img.RGB_24, Colour,
                  Transformed (Colour, Natural (Point_Transform)), "RGB " & Label);
            end;
         end loop;
      end loop;
   end Point_Transform_Restored;

   --  A decision of the arithmetic coder: the statistics bin and the bit.
   type Decision is record
      Bin : Natural;
      Bit : Jpeglib.Internal.Bit_Streams.Bit_Value;
   end record;
   type Decision_List is array (Positive range <>) of Decision;

   --  An arithmetic lossless stream (SOF11, DAC 16#A5#, predictor 1): Frame writes the SOF and SOS,
   --  then the decisions are coded with one statistics area of 158 bins.
   function Arithmetic_Stream (RGB : Boolean; Width, Height : Positive; Decisions : Decision_List) return Bytes is
      Storage : aliased Bytes := [1 .. 512 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;

      procedure Require (Outcome : Jpeglib.Results.Result) is
      begin
         Assert (Jpeglib.Results.Succeeded (Outcome), "arithmetic stream writer: " & Code (Outcome)'Image);
      end Require;
   begin
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Require (Writers.Write_Marker (Target, Markers.SOI));
      Require (Writers.Write_DAC (Target, Arith.DC, 0, 16#A5#));
      if RGB then
         Require (Writers.Write_SOF11_RGB (Target, Jpeglib.Image_Width (Width), Jpeglib.Image_Height (Height)));
         Require (Writers.Write_SOS_Lossless_RGB (Target, Predictor => 1, Point_Transform => 0));
      else
         Require
           (Writers.Write_SOF11_Grayscale (Target, Jpeglib.Image_Width (Width), Jpeglib.Image_Height (Height)));
         Require (Writers.Write_SOS_Lossless_Grayscale (Target, Predictor => 1, Point_Transform => 0));
      end if;
      declare
         Coder : Arith.Encoder (Target'Access);
         Bins : Arith.Probability_Bin_Array (0 .. 157) := [others => Arith.Initial_Probability_Bin];
      begin
         for Item of Decisions loop
            Require (Arith.Encode_Bit (Coder, Bins (Item.Bin), Item.Bit));
         end loop;
         Require (Arith.Finish (Coder));
      end;
      Require (Writers.Write_Marker (Target, Markers.EOI));
      return Storage (1 .. Natural (Jpeglib.Streams.Offset (Target)));
   end Arithmetic_Stream;

   --  Data from its first SOS marker on: the scan header and the entropy-coded data.
   function From_Scan (Data : Bytes) return Bytes is
   begin
      for Index in Data'First .. Data'Last - 1 loop
         if Data (Index) = 16#FF# and then Jpeglib.Marker_Code (Data (Index + 1)) = Markers.SOS then
            return Data (Index .. Data'Last);
         end if;
      end loop;
      Assert (False, "no SOS marker");
      return Data;
   end From_Scan;

   --  Decodes Stream with jpeglib, requires Samples, and requires the encoder to code Samples to the
   --  same scan.
   procedure Check_Arithmetic
     (Stream : Bytes;
      Samples : Bytes;
      Width, Height : Positive;
      Format : Img.Pixel_Format;
      Label : String)
   is
      Outcome : Jpeglib.Results.Result;
      Pixels : Bytes (Samples'Range);
      Item : constant Encoded := Encode (Lossless (1, Arithmetic => True), Width, Height, Format, Samples);
   begin
      Decode (Stream, Width, Height, Format, Outcome, Pixels);
      Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": decode failed: " & Code (Outcome)'Image);
      Assert (Pixels = Samples, Label & ": the decoder reads other samples");
      Assert (Jpeglib.Results.Succeeded (Item.Outcome), Label & ": encode failed: " & Code (Item.Outcome)'Image);
      Assert (From_Scan (Item.Data) = From_Scan (Stream), Label & ": the encoder writes another scan");
   end Check_Arithmetic;

   --  T.81 H.1.2.3, Figure H.2 and Table H.3: the decisions are conditioned on the differences to the
   --  left (Da) and above (Db), not on the previous difference as for DC coefficients. The decisions
   --  below are worked out by hand for a 2 x 2 image with predictor 1 and L = 5, U = 10 (small means
   --  17 .. 1024), following the decision tree of T.81 F.1.4.1.
   procedure Arithmetic_Two_Dimensional_Context (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      --  Samples 108, 128 / 111, 110: differences -20 (from 128), +20 (Ra), +3 (Rb), -1 (Ra).
      Decisions : constant Decision_List :=
        [ --  (0, 0), -20: Da = Db = 0, S0 = 0; V /= 0, negative, Sz = 19 >= 1 at SN = 3; X1 = 100 ..
          --  X4 = 103 say Sz >= 2, 4, 8, 16, X5 = 104 says Sz < 32; magnitude bits 0011 at M5 = 118.
          (0, 1), (1, 1), (3, 1), (100, 1), (101, 1), (102, 1), (103, 1), (104, 0),
          (118, 0), (118, 0), (118, 1), (118, 1),
          --  (0, 1), +20: Da = -20 is small negative, Db = 0 (first line): S0 = 40; SP = 42.
          (40, 1), (41, 0), (42, 1), (100, 1), (101, 1), (102, 1), (103, 1), (104, 0),
          (118, 0), (118, 0), (118, 1), (118, 1),
          --  (1, 0), +3: Da = 0 (line start), Db = -20 small negative: S0 = 8; Sz = 2: X1 = 1, X2 = 0,
          --  magnitude bit 0 at M2 = 115.
          (8, 1), (9, 0), (10, 1), (100, 1), (101, 0), (115, 0),
          --  (1, 1), -1: Da = +3 is zero class, Db = +20 small positive: S0 = 4; Sz = 0 at SN = 7.
          (4, 1), (5, 1), (7, 0)];
   begin
      Check_Arithmetic
        (Arithmetic_Stream (False, 2, 2, Decisions), [108, 128, 111, 110], 2, 2, Img.Gray_8, "2 x 2 grey");
   end Arithmetic_Two_Dimensional_Context;

   --  T.81 B.2.3: a table destination selects "an arithmetic coding conditioning table destination
   --  and an associated statistics area", so components that use the same table share statistics;
   --  jpeglib kept one statistics area a component.
   procedure Arithmetic_Shared_Statistics (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      --  One pixel 129, 128, 128, all three components with table 0: +1 (V /= 0, positive, Sz = 0),
      --  then 0 and 0, both in bin S0 = 0 the first difference adapted.
      Decisions : constant Decision_List := [(0, 1), (1, 0), (2, 0), (0, 0), (0, 0)];
   begin
      Check_Arithmetic (Arithmetic_Stream (True, 1, 1, Decisions), [129, 128, 128], 1, 1, Img.RGB_24, "1 x 1 RGB");
   end Arithmetic_Shared_Statistics;

   --  Decodes Data into raw component planes of the given sizes.
   procedure Decode_Raw
     (Data : Bytes;
      Widths, Heights : Bytes;
      Outcome : out Jpeglib.Results.Result;
      Planes : out Bytes)
   is
      Input : aliased Bytes := Data;
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      Storage : array (Widths'Range) of Jpeglib.Streams.Byte_Array_Access;
      Views : JD.Raw_Component_View_Array (1 .. Widths'Length);
      Next : Positive := Planes'First;
   begin
      for Index in Widths'Range loop
         Storage (Index) := new Bytes'([1 .. Natural (Widths (Index)) * Natural (Heights (Index)) => 0]);
         Views (Jpeglib.Component_Index (Index - Widths'First + 1)) :=
           (Width => Natural (Widths (Index)), Height => Natural (Heights (Index)),
            Stride => Jpeglib.Row_Stride (Widths (Index)), Accessible_Bytes => Storage (Index)'Length,
            Storage => Storage (Index));
      end loop;
      Jpeglib.Streams.Open (Source, Input'Unchecked_Access);
      JD.Initialize (Decoder, Source'Access);
      Outcome := JD.Decode_Raw_Components (Decoder, Views);
      Planes := [others => 0];
      for Index in Widths'Range loop
         Planes (Next .. Next + Storage (Index)'Length - 1) := Storage (Index).all;
         Next := Next + Storage (Index)'Length;
      end loop;
   end Decode_Raw;

   --  T.81 A.2.2: a scan of one component is in raster order "regardless of the values of H1 and V1";
   --  the decoder read a 2 x 2 sampled component in 2 x 2 blocks.
   procedure Non_Interleaved_Raster_Order (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Y : aliased constant Bytes := Noise (16, 60);
      Cb : aliased constant Bytes := Noise (4, 61);
      Cr : aliased constant Bytes := Noise (4, 62);
      Storage : aliased Bytes := [1 .. 1024 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;
      Planes : Bytes (1 .. 24);

      procedure Require (Result : Jpeglib.Results.Result) is
      begin
         Assert (Jpeglib.Results.Succeeded (Result), "separate-scan stream writer: " & Code (Result)'Image);
      end Require;

      procedure Scan (Identifier : Jpeglib.Byte; Plane : Bytes; Side : Positive) is
         Copy : aliased constant Bytes := Plane;
      begin
         Require (Writers.Write_Segment (Target, Markers.SOS, [1, Identifier, 0, 4, 0, 0]));
         Require
           (Jpeglib.Internal.Encoder_Lossless_Scans.Encode_Lossless_Gray_Scan
              (Target,
               (Descriptor =>
                  (Width => Jpeglib.Image_Width (Side), Height => Jpeglib.Image_Height (Side), Format => Img.Gray_8,
                   Stride => Jpeglib.Row_Stride (Side), Accessible_Bytes => Jpeglib.Byte_Count (Plane'Length)),
                Storage => Copy'Unchecked_Access),
               Jpeglib.Internal.Huffman.Standard_Luminance_DC,
               Restart => 0,
               Predictor_Selection => 4,
               Point_Transform => 0));
      end Scan;
   begin
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Require (Writers.Write_Marker (Target, Markers.SOI));
      Require
        (Writers.Write_DHT (Target, Jpeglib.Internal.Huffman.DC, 0, Jpeglib.Internal.Huffman.Standard_Luminance_DC));
      Require
        (Writers.Write_Segment (Target, Markers.SOF3, [8, 0, 4, 0, 4, 3, 1, 16#22#, 0, 2, 16#11#, 0, 3, 16#11#, 0]));
      Scan (1, Y, 4);
      Scan (2, Cb, 2);
      Scan (3, Cr, 2);
      Require (Writers.Write_Marker (Target, Markers.EOI));

      Decode_Raw (Storage (1 .. Natural (Jpeglib.Streams.Offset (Target))), [4, 2, 2], [4, 2, 2], Outcome, Planes);
      Assert (Jpeglib.Results.Succeeded (Outcome), "separate scans decode failed: " & Code (Outcome)'Image);
      Assert (Planes = Y & Cb & Cr, "a separate scan of a sampled component was read out of raster order");
   end Non_Interleaved_Raster_Order;

   --  T.81 A.2.4: in an interleaved lossless scan the encoder extends each component to a multiple of
   --  Hi samples and Vi lines and the decoder drops those samples; jpeglib skipped them and lost
   --  synchronisation. ffmpeg writes such a 4:2:0 image of 13 x 7 and is the reference decoder.
   --  ffmpeg is asked for yuvj420p, full range as coded; yuv420p would rescale the samples.
   procedure Interleaved_Padding_Samples (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      use Project_Tools.Processes;
   begin
      Assert (FFmpeg /= "", "ffmpeg is not on PATH");
      for Prediction in 1 .. 3 loop
         declare
            Status : aliased Integer := -1;
            Image : constant Bytes :=
              To_Bytes
                (Command_Output
                   (FFmpeg,
                    Arguments
                      ([Argument ("-v"), Argument ("error"), Argument ("-f"), Argument ("lavfi"),
                        Argument ("-i"), Argument ("testsrc=size=13x7:rate=1,format=yuvj420p"),
                        Argument ("-frames:v"), Argument ("1"), Argument ("-c:v"), Argument ("ljpeg"),
                        Argument ("-strict"), Argument ("-1"), Argument ("-pred"), Argument (Prediction'Image),
                        Argument ("-f"), Argument ("image2pipe"), Argument ("pipe:1")]),
                    Status => Status'Access));
            Label : constant String := "ffmpeg 4:2:0 lossless, prediction" & Prediction'Image;
            Planes : Bytes (1 .. 13 * 7 + 2 * 7 * 4);
            Outcome : Jpeglib.Results.Result;
         begin
            Assert (Status = 0 and then Image'Length > 0, Label & ": ffmpeg could not write the image");
            Decode_Raw (Image, [13, 7, 7], [7, 4, 4], Outcome, Planes);
            Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": decode failed: " & Code (Outcome)'Image);
            Assert (Planes = FFmpeg_Decode (Image, "yuvj420p", Label), Label & ": planes differ from ffmpeg's");
         end;
      end loop;
   end Interleaved_Padding_Samples;

   --  A point transform must leave a bit of the samples (the first prediction is 2 ** (P - Pt - 1));
   --  Pt = P raised Constraint_Error and was reported as Internal_Invariant_Failed.
   procedure Point_Transform_Below_Precision (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Stream : constant Bytes :=
        [16#FF#, 16#D8#,
         16#FF#, 16#C4#, 0, 20, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
         16#FF#, 16#C3#, 0, 11, 8, 0, 1, 0, 1, 1, 1, 16#11#, 0,
         16#FF#, 16#DA#, 0, 8, 1, 1, 0, 1, 0, 8,
         16#7F#,
         16#FF#, 16#D9#];
      Outcome : Jpeglib.Results.Result;
      Pixels : Bytes (1 .. 1);
   begin
      Decode (Stream, 1, 1, Img.Gray_8, Outcome, Pixels);
      Assert
        (Code (Outcome) = Jpeglib.Errors.Scan_Invalid_Definition,
         "Pt = P must be an invalid scan, got " & Code (Outcome)'Image);
   end Point_Transform_Below_Precision;

   --  Lossless JPEG has no colour transform: YCCK_32 samples are coded as given, and only the
   --  Adobe APP14 segment (transform 2) tells a reader that they are YCCK. The unused YCCK flag of
   --  the scan writers is gone; this pins the behaviour, which did not change.
   procedure YCCK_Samples_As_Given (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Samples : constant Bytes := Noise (2 * 2 * 4, 70);

      function Has_Adobe_Transform_2 (Data : Bytes) return Boolean is
      begin
         for Index in Data'First .. Data'Last - 15 loop
            if Data (Index) = 16#FF# and then Data (Index + 1) = 16#EE#
              and then Data (Index + 4 .. Index + 8) = [16#41#, 16#64#, 16#6F#, 16#62#, 16#65#]
            then
               return Data (Index + 15) = 2;
            end if;
         end loop;
         return False;
      end Has_Adobe_Transform_2;
   begin
      for Arithmetic in Boolean loop
         declare
            YCCK : constant Encoded := Encode (Lossless (4, Arithmetic => Arithmetic), 2, 2, Img.YCCK_32, Samples);
            CMYK : constant Encoded := Encode (Lossless (4, Arithmetic => Arithmetic), 2, 2, Img.CMYK_32, Samples);
            Outcome : Jpeglib.Results.Result;
            Planes : Bytes (1 .. 16);
            Expected : Bytes (1 .. 16);
         begin
            Assert (Jpeglib.Results.Succeeded (YCCK.Outcome) and then Jpeglib.Results.Succeeded (CMYK.Outcome),
                    "four-component lossless encode failed");
            Assert (Has_Adobe_Transform_2 (YCCK.Data), "YCCK_32 input must be marked YCCK in APP14");
            Assert (not Has_Adobe_Transform_2 (CMYK.Data), "CMYK_32 input must not be marked YCCK");
            Assert (From_Scan (YCCK.Data) = From_Scan (CMYK.Data), "the YCCK and CMYK scans must be the same");
            for Pixel in 0 .. 3 loop
               for Component in 0 .. 3 loop
                  Expected (Component * 4 + Pixel + 1) := Samples (Pixel * 4 + Component + 1);
               end loop;
            end loop;
            Decode_Raw (YCCK.Data, [2, 2, 2, 2], [2, 2, 2, 2], Outcome, Planes);
            Assert (Jpeglib.Results.Succeeded (Outcome), "YCCK raw decode failed: " & Code (Outcome)'Image);
            Assert (Planes = Expected, "YCCK samples must be coded as given");
         end;
      end loop;
   end YCCK_Samples_As_Given;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Restart_Resets_Prediction'Access, "lossless_fix.restart_resets_prediction");
      Register_Routine (T, Restart_Interval_Covers_Rows'Access, "lossless_fix.restart_interval_whole_rows");
      Register_Routine (T, Predictors_Shift_Right'Access, "lossless_fix.predictors_5_6_shift_right");
      Register_Routine (T, Point_Transform_Restored'Access, "lossless_fix.point_transform_output");
      Register_Routine (T, Arithmetic_Two_Dimensional_Context'Access, "lossless_fix.arithmetic_two_dimensional_model");
      Register_Routine (T, Arithmetic_Shared_Statistics'Access, "lossless_fix.arithmetic_shared_statistics");
      Register_Routine (T, Non_Interleaved_Raster_Order'Access, "lossless_fix.non_interleaved_raster_order");
      Register_Routine (T, Interleaved_Padding_Samples'Access, "lossless_fix.interleaved_padding_samples");
      Register_Routine (T, Point_Transform_Below_Precision'Access, "lossless_fix.point_transform_below_precision");
      Register_Routine (T, YCCK_Samples_As_Given'Access, "lossless_fix.ycck_samples_as_given");
   end Register_Tests;
end Jpeglib_Testing.Test_Lossless_Fixes;
