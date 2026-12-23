with Ada.Directories;
with AUnit.Assertions;
with Jpeglib.Coefficients.Encoding;
with Jpeglib.Decoding;
with Jpeglib.Encoding;
with Jpeglib.Errors;
with Jpeglib.Images;
with Jpeglib.Internal.Baseline_Encoder;
with Jpeglib.Internal.Library_Policy;
with Jpeglib.Internal.Markers;
with Jpeglib.Internal.Quantization;
with Jpeglib.Internal.Writers;
with Jpeglib.Limits;
with Jpeglib.Metadata;
with Jpeglib.Results;
with Jpeglib.Streams;
with Project_Tools.Files;
with Project_Tools.Processes;
with Jpeglib_Testing.Tool_Output;

package body Jpeglib_Testing.Test_Header_Fixes is
   use AUnit.Assertions;
   use type Jpeglib.Byte;
   use type Jpeglib.Byte_Count;
   use type Jpeglib.Marker_Code;
   use type Jpeglib.Encoded_Color_Model;
   use type Jpeglib.Frame_Mode;
   use type Jpeglib.Streams.Byte_Array;
   use type Jpeglib.Destination_Offset;
   use type Jpeglib.Coefficients.DCT_Block;
   use type Jpeglib.Errors.Error_Code;
   use type Jpeglib.Coefficients.Quantized_Coefficient;

   package JC renames Jpeglib.Coefficients;
   package JCE renames Jpeglib.Coefficients.Encoding;
   package JD renames Jpeglib.Decoding;
   package JE renames Jpeglib.Encoding;
   package JI renames Jpeglib.Images;
   package Markers renames Jpeglib.Internal.Markers;
   package Policy renames Jpeglib.Internal.Library_Policy;
   package Writers renames Jpeglib.Internal.Writers;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("header writers and encode validation");
   end Name;

   type Encoded (Last : Natural) is record
      Data : aliased Jpeglib.Streams.Byte_Array (1 .. Last);
   end record;

   --  One marker segment of a stream: its marker, the index of its FF byte and its length field (0 for
   --  SOI and EOI).
   type Segment is record
      Marker : Jpeglib.Marker_Code := 0;
      Start : Positive := 1;
      Length : Natural := 0;
   end record;

   type Segment_List is array (Positive range 1 .. 64) of Segment;

   type Parsed_Stream is record
      Items : Segment_List;
      Count : Natural := 0;
   end record;

   Comment_Payload : aliased constant Jpeglib.Streams.Byte_Array := [16#54#, 16#45#, 16#53#, 16#54#, 1, 2, 3, 4];

   function Code (Value : Jpeglib.Results.Result) return String is
     (Jpeglib.Errors.Error_Code'Image (Value.First_Error.Code));

   --  The marker segments of Data in order; entropy-coded data after each SOS is skipped.
   function Parse (Data : Jpeglib.Streams.Byte_Array) return Parsed_Stream is
      Result : Parsed_Stream;
      Index : Positive := Data'First;
      Marker : Jpeglib.Byte;
   begin
      while Index < Data'Last and then Result.Count < Segment_List'Last loop
         exit when Data (Index) /= 16#FF#;
         Marker := Data (Index + 1);
         if Marker = 16#FF# then
            Index := Index + 1;
         else
            Result.Count := Result.Count + 1;
            Result.Items (Result.Count) := (Jpeglib.Marker_Code (Marker), Index, 0);
            if Marker in 16#D8# | 16#D9# then
               Index := Index + 2;
            else
               Result.Items (Result.Count).Length := Natural (Data (Index + 2)) * 256 + Natural (Data (Index + 3));
               Index := Index + 2 + Result.Items (Result.Count).Length;
               if Marker = 16#DA# then
                  while Index < Data'Last
                    and then not (Data (Index) = 16#FF#
                                  and then Data (Index + 1) /= 0
                                  and then Data (Index + 1) not in 16#D0# .. 16#D7#)
                  loop
                     Index := Index + 1;
                  end loop;
               end if;
            end if;
         end if;
      end loop;
      return Result;
   end Parse;

   function Count_Of (Stream : Parsed_Stream; Marker : Jpeglib.Marker_Code) return Natural is
      Total : Natural := 0;
   begin
      for Position in 1 .. Stream.Count loop
         if Stream.Items (Position).Marker = Marker then
            Total := Total + 1;
         end if;
      end loop;
      return Total;
   end Count_Of;

   --  The position in Stream of the first segment with Marker, or 0.
   function Find (Stream : Parsed_Stream; Marker : Jpeglib.Marker_Code) return Natural is
   begin
      for Position in 1 .. Stream.Count loop
         if Stream.Items (Position).Marker = Marker then
            return Position;
         end if;
      end loop;
      return 0;
   end Find;

   function Is_Frame (Marker : Jpeglib.Marker_Code) return Boolean is
     (Marker in 16#C0# .. 16#CF# and then Marker not in 16#C4# | 16#C8# | 16#CC#);

   function Is_Differential_Frame (Marker : Jpeglib.Marker_Code) return Boolean is
     (Marker in 16#C5# .. 16#C7# | 16#CD# .. 16#CF#);

   --  Payload byte Offset (0 first) of the segment at Position in Stream.
   function Payload_Byte
     (Data : Jpeglib.Streams.Byte_Array;
      Stream : Parsed_Stream;
      Position : Positive;
      Offset : Natural) return Jpeglib.Byte is
     (Data (Stream.Items (Position).Start + 4 + Offset));

   function Pattern (Index : Positive) return Jpeglib.Byte is
     (Jpeglib.Byte ((Index * 7 + (Index / 13) * 3) mod 256));

   function Bytes_Of (Format : JI.Pixel_Format) return Positive is (Positive (JI.Bytes_Per_Pixel (Format)));

   --  Encodes a Width x Height Pattern picture; Outcome is the encode result.
   function Encode
     (Mode : JE.Encoding_Mode;
      Format : JI.Pixel_Format;
      Outcome : out Jpeglib.Results.Result;
      Progressive : JE.Progressive_Script := JE.No_Progressive;
      Subsampling : JE.Chroma_Subsampling := JE.Subsampling_420;
      With_Comment : Boolean := False;
      Width : Positive := 16;
      Height : Positive := 8) return Encoded
   is
      Input : aliased Jpeglib.Streams.Byte_Array := [1 .. Width * Height * Bytes_Of (Format) => 0];
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 65_536 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Coder : JE.Encoder;
   begin
      for Index in Input'Range loop
         Input (Index) := Pattern (Index);
      end loop;
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      JE.Initialize
        (Coder,
         Target'Access,
         (Quality => 90, Mode => Mode, Progressive => Progressive, Subsampling => Subsampling, others => <>));
      if With_Comment then
         Outcome := JE.Add_Metadata_Segment (Coder, Markers.COM, Comment_Payload'Access);
         Assert (Jpeglib.Results.Succeeded (Outcome), "comment segment rejected");
      end if;
      Outcome :=
        JE.Encode_Image
          (Coder,
           (Descriptor =>
              (Width => Jpeglib.Image_Width (Width),
               Height => Jpeglib.Image_Height (Height),
               Format => Format,
               Stride => Jpeglib.Row_Stride (Width * Bytes_Of (Format)),
               Accessible_Bytes => Jpeglib.Byte_Count (Input'Length)),
            Storage => Input'Unchecked_Access));
      declare
         Last : constant Natural := Natural (Jpeglib.Streams.Offset (Target));
      begin
         return (Last => Last, Data => Storage (1 .. Last));
      end;
   end Encode;

   function Encode_Ok
     (Mode : JE.Encoding_Mode;
      Format : JI.Pixel_Format;
      Label : String;
      Subsampling : JE.Chroma_Subsampling := JE.Subsampling_420;
      With_Comment : Boolean := False;
      Width : Positive := 16;
      Height : Positive := 8) return Encoded
   is
      Outcome : Jpeglib.Results.Result;
      Item : constant Encoded :=
        Encode
          (Mode, Format, Outcome,
           Subsampling => Subsampling, With_Comment => With_Comment, Width => Width, Height => Height);
   begin
      Assert (Jpeglib.Results.Succeeded (Outcome), Label & " encode failed: " & Code (Outcome));
      return Item;
   end Encode_Ok;

   --  Decodes Item into Format; Pixels receives the picture and Info the header.
   procedure Decode
     (Item : Encoded;
      Format : JI.Pixel_Format;
      Width : Positive;
      Height : Positive;
      Pixels : out Jpeglib.Streams.Byte_Array;
      Info : out JD.Image_Info;
      Label : String)
   is
      Data : aliased constant Jpeglib.Streams.Byte_Array := Item.Data;
      Output : aliased Jpeglib.Streams.Byte_Array := [1 .. Width * Height * Bytes_Of (Format) => 0];
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      View : JI.Mutable_Image_View :=
        (Descriptor =>
           (Width => Jpeglib.Image_Width (Width),
            Height => Jpeglib.Image_Height (Height),
            Format => Format,
            Stride => Jpeglib.Row_Stride (Width * Bytes_Of (Format)),
            Accessible_Bytes => Jpeglib.Byte_Count (Output'Length)),
         Storage => Output'Unchecked_Access);
      Outcome : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Source, Data'Unchecked_Access);
      JD.Initialize (Decoder, Source'Access, (Output_Format => Format, others => <>));
      Outcome := JD.Decode_Image (Decoder, View);
      Assert (Jpeglib.Results.Succeeded (Outcome), Label & " jpeglib decode failed: " & Code (Outcome));
      Pixels := Output;
      Info := JD.Header (Decoder);
   end Decode;

   function Zero_Blocks (Count : Positive) return JC.DCT_Block_Array is
     ([1 .. Count => [others => 0]]);

   --  Blocks with a small deterministic DC and low-frequency AC content.
   function Some_Blocks (Count : Positive) return JC.DCT_Block_Array is
      Blocks : JC.DCT_Block_Array := Zero_Blocks (Count);
   begin
      for Index in Blocks'Range loop
         Blocks (Index) (0) := JC.Quantized_Coefficient ((Index * 5) mod 40) - 20;
         Blocks (Index) (1) := JC.Quantized_Coefficient (Index mod 7) - 3;
         Blocks (Index) (8) := JC.Quantized_Coefficient (Index mod 5) - 2;
      end loop;
      return Blocks;
   end Some_Blocks;

   ---------------------------------------------------------------------------------------------------
   --  Finding 1: DHP has the frame-header syntax (T.81 B.3.2), each Tq being 0.

   procedure Check_DHP
     (Item : Encoded;
      Components : Jpeglib.Streams.Byte_Array;
      Label : String)
   is
      Stream : constant Parsed_Stream := Parse (Item.Data);
      DHP : constant Natural := Find (Stream, Markers.DHP);
      Frame : Natural := 0;
      Nf : constant Natural := Components'Length;
   begin
      Assert (DHP > 0, Label & " has no DHP");
      for Position in DHP + 1 .. Stream.Count loop
         if Is_Frame (Stream.Items (Position).Marker) then
            Frame := Position;
            exit;
         end if;
      end loop;
      Assert (Frame > DHP, Label & " DHP does not precede the first frame");
      for Position in 1 .. DHP - 1 loop
         Assert (not Is_Frame (Stream.Items (Position).Marker), Label & " a frame precedes DHP");
      end loop;
      Assert (Stream.Items (DHP).Length = 8 + 3 * Nf, Label & " DHP length is not 8 + 3 Nf");
      Assert (Payload_Byte (Item.Data, Stream, DHP, 5) = Jpeglib.Byte (Nf), Label & " DHP Nf mismatch");
      for Offset in 0 .. 4 loop
         Assert
           (Payload_Byte (Item.Data, Stream, DHP, Offset) = Payload_Byte (Item.Data, Stream, Frame, Offset),
            Label & " DHP P/Y/X differ from the first frame");
      end loop;
      for K in 0 .. Nf - 1 loop
         Assert
           (Payload_Byte (Item.Data, Stream, DHP, 6 + 3 * K) = Components (Components'First + K),
            Label & " DHP component identifier mismatch");
         Assert
           (Payload_Byte (Item.Data, Stream, DHP, 7 + 3 * K) = Payload_Byte (Item.Data, Stream, Frame, 7 + 3 * K),
            Label & " DHP sampling factors differ from the frame");
         Assert (Payload_Byte (Item.Data, Stream, DHP, 8 + 3 * K) = 0, Label & " DHP Tq is not 0");
      end loop;
   end Check_DHP;

   procedure DHP_Frame_Syntax (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Gray : constant Encoded := Encode_Ok (JE.Hierarchical_Sequential_DCT, JI.Gray_8, "gray DCT");
      Colour : constant Encoded :=
        Encode_Ok (JE.Hierarchical_Sequential_DCT, JI.RGB_24, "YCbCr DCT", Width => 16, Height => 16);
      Lossless : constant Encoded := Encode_Ok (JE.Hierarchical_Lossless_Huffman, JI.RGB_24, "lossless RGB");
      Stream : constant Parsed_Stream := Parse (Colour.Data);
      Frame : constant Natural := Find (Stream, Markers.SOF0);
   begin
      Check_DHP (Gray, [1 => 1], "hierarchical gray DCT");
      Check_DHP (Colour, [1, 2, 3], "hierarchical YCbCr DCT");
      Check_DHP (Lossless, [Character'Pos ('R'), Character'Pos ('G'), Character'Pos ('B')], "hierarchical RGB");
      Assert (Frame > 0, "hierarchical YCbCr has no SOF0");
      Assert (Payload_Byte (Colour.Data, Stream, Frame, 11) = 1, "YCbCr SOF0 chroma Tq is not 1");
   end DHP_Frame_Syntax;

   ---------------------------------------------------------------------------------------------------
   --  Finding 2: a differential frame only follows DHP and a non-differential frame (T.81 Annex J).

   procedure Differential_Hierarchical_Sequence (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      type Mode_List is array (Positive range <>) of JE.Encoding_Mode;
      Modes : constant Mode_List :=
        [JE.Differential_Sequential_DCT, JE.Arithmetic_Differential_Sequential_DCT,
         JE.Hierarchical_Differential_Sequential_DCT, JE.Hierarchical_Arithmetic_Differential_Sequential_DCT,
         JE.Differential_Lossless_Huffman, JE.Arithmetic_Differential_Lossless,
         JE.Hierarchical_Differential_Lossless_Huffman, JE.Hierarchical_Arithmetic_Differential_Lossless];
      Outcome : Jpeglib.Results.Result;
   begin
      for Mode of Modes loop
         declare
            Label : constant String := JE.Encoding_Mode'Image (Mode);
            Lossless : constant Boolean :=
              Mode in JE.Differential_Lossless_Huffman | JE.Arithmetic_Differential_Lossless
                | JE.Hierarchical_Differential_Lossless_Huffman | JE.Hierarchical_Arithmetic_Differential_Lossless;
            Item : constant Encoded := Encode_Ok (Mode, JI.Gray_8, Label);
            Stream : constant Parsed_Stream := Parse (Item.Data);
            DHP : constant Natural := Find (Stream, Markers.DHP);
            Frames : Natural := 0;
            Pixels : Jpeglib.Streams.Byte_Array (1 .. 16 * 8);
            Info : JD.Image_Info;
         begin
            Assert (DHP > 0, Label & " wrote no DHP");
            for Position in 1 .. Stream.Count loop
               if Is_Frame (Stream.Items (Position).Marker) then
                  Frames := Frames + 1;
                  Assert (Position > DHP, Label & " frame before DHP");
                  if Frames = 1 then
                     Assert
                       (not Is_Differential_Frame (Stream.Items (Position).Marker),
                        Label & " first frame is differential");
                  else
                     Assert
                       (Is_Differential_Frame (Stream.Items (Position).Marker),
                        Label & " later frame is not differential");
                  end if;
               end if;
            end loop;
            Assert (Frames = 2, Label & " frame count is not 2:" & Frames'Image);
            Decode (Item, JI.Gray_8, 16, 8, Pixels, Info, Label);
            Assert (Info.Hierarchical, Label & " decoder does not report a hierarchical stream");
            if Lossless then
               Assert (Info.Mode = Jpeglib.Lossless, Label & " first frame mode is not lossless");
               declare
                  Expected : Jpeglib.Streams.Byte_Array (Pixels'Range);
               begin
                  for Index in Expected'Range loop
                     Expected (Index) := Pattern (Index);
                  end loop;
                  Assert (Pixels = Expected, Label & " lossless pixels differ");
               end;
            end if;
         end;
      end loop;

      --  T.81 J.1: differential frames may be progressive; a progressive script writes SOF2 then a
      --  differential progressive frame (SOF6) of zero coefficients, which the decoder reads back.
      declare
         Item : constant Encoded :=
           Encode (JE.Differential_Sequential_DCT, JI.Gray_8, Outcome, Progressive => JE.Balanced_Progressive);
         Stream : constant Parsed_Stream := Parse (Item.Data);
         Pixels : Jpeglib.Streams.Byte_Array (1 .. 16 * 8);
         Info : JD.Image_Info;
      begin
         Assert (Jpeglib.Results.Succeeded (Outcome), "differential progressive encode failed");
         Assert (Find (Stream, Markers.DHP) > 0, "differential progressive wrote no DHP");
         Assert (Find (Stream, Markers.SOF2) > 0, "differential progressive wrote no SOF2");
         Assert (Find (Stream, Markers.SOF6) > Find (Stream, Markers.SOF2), "differential progressive wrote no SOF6");
         Decode (Item, JI.Gray_8, 16, 8, Pixels, Info, "differential progressive");
         Assert (Info.Mode = Jpeglib.Progressive_DCT, "differential progressive first frame mode mismatch");
      end;
   end Differential_Hierarchical_Sequence;

   ---------------------------------------------------------------------------------------------------
   --  Finding 3: JFIF only for one or three (YCbCr) components; Adobe APP14 for RGB (transform 0), CMYK
   --  (0) and YCCK (2); nothing for two components. The header follows SOI, before caller metadata.

   type Application_Kind is (JFIF, Adobe_0, Adobe_2, None);

   procedure Check_Application_Header
     (Data : Jpeglib.Streams.Byte_Array;
      Expected : Application_Kind;
      Label : String)
   is
      Stream : constant Parsed_Stream := Parse (Data);
      Header : constant Natural := 2;
      Comment : constant Natural := Find (Stream, Markers.COM);
   begin
      Assert (Stream.Count > 3 and then Stream.Items (1).Marker = Markers.SOI, Label & " does not start with SOI");
      case Expected is
         when JFIF =>
            Assert (Stream.Items (Header).Marker = Markers.APP0, Label & " has no APP0 after SOI");
            Assert
              (Data (Stream.Items (Header).Start + 4 .. Stream.Items (Header).Start + 8)
               = [16#4A#, 16#46#, 16#49#, 16#46#, 0],
               Label & " APP0 is not JFIF");
            Assert (Count_Of (Stream, Markers.APP0) = 1, Label & " APP0 count");
            Assert (Count_Of (Stream, Markers.APP14) = 0, Label & " unexpected APP14");
            Assert (Comment = Header + 1, Label & " metadata does not follow JFIF");
         when Adobe_0 | Adobe_2 =>
            Assert (Stream.Items (Header).Marker = Markers.APP14, Label & " has no APP14 after SOI");
            Assert (Stream.Items (Header).Length = 14, Label & " APP14 length");
            Assert
              (Data (Stream.Items (Header).Start + 4 .. Stream.Items (Header).Start + 8)
               = [16#41#, 16#64#, 16#6F#, 16#62#, 16#65#],
               Label & " APP14 is not Adobe");
            Assert
              (Payload_Byte (Data, Stream, Header, 11) = (if Expected = Adobe_0 then 0 else 2),
               Label & " Adobe transform mismatch");
            Assert (Count_Of (Stream, Markers.APP0) = 0, Label & " unexpected JFIF APP0");
            Assert (Count_Of (Stream, Markers.APP14) = 1, Label & " APP14 count");
            Assert (Comment = Header + 1, Label & " metadata does not follow APP14");
         when None =>
            Assert (Count_Of (Stream, Markers.APP0) = 0, Label & " unexpected JFIF APP0");
            Assert (Count_Of (Stream, Markers.APP14) = 0, Label & " unexpected APP14");
            Assert (Comment = Header, Label & " metadata does not follow SOI");
      end case;
   end Check_Application_Header;

   procedure Application_Headers (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      procedure Image_Case
        (Mode : JE.Encoding_Mode;
         Format : JI.Pixel_Format;
         Expected : Application_Kind;
         Model : Jpeglib.Encoded_Color_Model)
      is
         Label : constant String := JE.Encoding_Mode'Image (Mode) & " " & JI.Pixel_Format'Image (Format);
         Item : constant Encoded := Encode_Ok (Mode, Format, Label, With_Comment => True);
         Pixels : Jpeglib.Streams.Byte_Array (1 .. 16 * 8 * Bytes_Of (Format));
         Info : JD.Image_Info;
      begin
         Check_Application_Header (Item.Data, Expected, Label);
         Decode (Item, Format, 16, 8, Pixels, Info, Label);
         if Model /= Jpeglib.Unknown then
            Assert
              (Info.Color_Model = Model,
               Label & " decoded colour model " & Jpeglib.Encoded_Color_Model'Image (Info.Color_Model));
         end if;
      end Image_Case;

      Segments : constant Jpeglib.Metadata.Encode_Segment_Array :=
        [1 => (Marker => Markers.COM, Payload => Comment_Payload'Access)];
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 8_192 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;
   begin
      Image_Case (JE.Sequential_DCT, JI.Gray_8, JFIF, Jpeglib.Grayscale);
      Image_Case (JE.Sequential_DCT, JI.RGB_24, JFIF, Jpeglib.YCbCr);
      Image_Case (JE.Arithmetic_Sequential_DCT, JI.RGB_24, JFIF, Jpeglib.YCbCr);
      Image_Case (JE.Lossless_Huffman, JI.Gray_8, JFIF, Jpeglib.Grayscale);
      Image_Case (JE.Lossless_Huffman, JI.RGB_24, Adobe_0, Jpeglib.RGB);
      Image_Case (JE.Arithmetic_Lossless, JI.RGB_24, Adobe_0, Jpeglib.RGB);
      Image_Case (JE.Hierarchical_Lossless_Huffman, JI.RGB_24, Adobe_0, Jpeglib.RGB);
      Image_Case (JE.Sequential_DCT, JI.CMYK_32, Adobe_0, Jpeglib.CMYK);
      Image_Case (JE.Lossless_Huffman, JI.CMYK_32, Adobe_0, Jpeglib.CMYK);
      Image_Case (JE.Sequential_DCT, JI.YCCK_32, Adobe_2, Jpeglib.YCCK);
      Image_Case (JE.Arithmetic_Lossless, JI.YCCK_32, Adobe_2, Jpeglib.YCCK);
      Image_Case (JE.Sequential_DCT, JI.Gray_Alpha_16, None, Jpeglib.Unknown);
      Image_Case (JE.Lossless_Huffman, JI.Gray_Alpha_16, None, Jpeglib.Unknown);

      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Outcome :=
        JCE.Encode_YCCK_Twelve_Bit
          (Target, 8, 8, Some_Blocks (4), Optimize_Huffman => True, Encoded_Metadata => Segments);
      Assert (Jpeglib.Results.Succeeded (Outcome), "coefficient YCCK encode failed: " & Code (Outcome));
      Check_Application_Header
        (Storage (1 .. Natural (Jpeglib.Streams.Offset (Target))), Adobe_2, "coefficient YCCK");

      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Outcome :=
        JCE.Encode_CMYK_Twelve_Bit
          (Target, 8, 8, Some_Blocks (4), Optimize_Huffman => True, Encoded_Metadata => Segments);
      Assert (Jpeglib.Results.Succeeded (Outcome), "coefficient CMYK encode failed: " & Code (Outcome));
      Check_Application_Header
        (Storage (1 .. Natural (Jpeglib.Streams.Offset (Target))), Adobe_0, "coefficient CMYK");
   end Application_Headers;

   --  The lossless RGB stream (Adobe APP14 transform 0, components R, G, B) decodes to the source
   --  colours through ffmpeg, the external lossless decoder of docs/external_reference_matrix.md.
   procedure Lossless_RGB_FFmpeg_Colours (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      FFmpeg : constant String := Project_Tools.Processes.Locate_Command ("ffmpeg");
      Item : constant Encoded := Encode_Ok (JE.Lossless_Huffman, JI.RGB_24, "lossless RGB");
      Path : constant String :=
        Ada.Directories.Compose (Ada.Directories.Current_Directory, "headers-fix-lossless-rgb.jpg");
      Content : String (1 .. Item.Last);
      Expected : String (1 .. 16 * 8 * 3);
      Status : Integer;
   begin
      Assert (FFmpeg'Length > 0, "ffmpeg is not installed; it is a required external reference");
      for Index in Content'Range loop
         Content (Index) := Character'Val (Item.Data (Index));
      end loop;
      for Index in Expected'Range loop
         Expected (Index) := Character'Val (Pattern (Index));
      end loop;
      Project_Tools.Files.Write_Raw_File (Path, Content);
      declare
         --  Through a file: captured standard output loses a final line feed byte (Tool_Output).
         Raw_Path : constant String := Tool_Output.Scratch_Path ("headers-fix-lossless-rgb", "rgb24");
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
                  Project_Tools.Processes.Argument ("rgb24"),
                  Project_Tools.Processes.Argument (Raw_Path)]),
              Raw_Path,
              Status);
      begin
         Ada.Directories.Delete_File (Path);
         Assert (Status = 0, "ffmpeg failed on the lossless RGB stream");
         Assert (Output = Expected, "ffmpeg decoded the lossless RGB stream to other colours");
      end;
   end Lossless_RGB_FFmpeg_Colours;

   ---------------------------------------------------------------------------------------------------
   --  Finding 4: 16-bit DQT (Pq = 1) for 12-bit precision only (T.81 B.2.4.1).

   procedure DQT_Sixteen_Bit (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Wide : constant Jpeglib.Internal.Quantization.Quantization_Table := [others => 400];
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 8_192 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Table_Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 256 => 0];
      Table_Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;
      Blocks : JC.DCT_Block_Array := Zero_Blocks (1);
   begin
      Jpeglib.Streams.Open (Table_Target, Table_Storage'Unchecked_Access);
      Outcome := Writers.Write_DQT (Table_Target, 0, Wide, Precision => 8);
      Assert (Outcome.First_Error.Code = Jpeglib.Errors.Table_Invalid_Definition, "8-bit DQT accepted 400");
      Assert (Jpeglib.Streams.Offset (Table_Target) = 0, "rejected 8-bit DQT wrote bytes");

      Outcome := Writers.Write_DQT (Table_Target, 0, Wide, Precision => 12);
      Assert (Jpeglib.Results.Succeeded (Outcome), "12-bit 16-bit DQT failed: " & Code (Outcome));
      Assert (Jpeglib.Streams.Offset (Table_Target) = 2 + 2 + 1 + 128, "16-bit DQT size");
      Assert (Table_Storage (1 .. 7) = [16#FF#, 16#DB#, 0, 131, 16#10#, 1, 144], "16-bit DQT bytes");

      --  A 12-bit stream whose DQT is replaced by the 16-bit table decodes through jpeglib with it:
      --  a DC-only block with DC 4 and Q0 400 gives samples 2048 + 4 * 400 / 8 = 2248.
      Blocks (1) (0) := 4;
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Outcome := JCE.Encode_Grayscale_Twelve_Bit (Target, 8, 8, Blocks, Quality => 50, Optimize_Huffman => True);
      Assert (Jpeglib.Results.Succeeded (Outcome), "12-bit encode failed: " & Code (Outcome));
      declare
         Last : constant Natural := Natural (Jpeglib.Streams.Offset (Target));
         Stream : constant Parsed_Stream := Parse (Storage (1 .. Last));
         DQT : constant Natural := Find (Stream, Markers.DQT);
         First : constant Positive := Stream.Items (DQT).Start;
         After : constant Positive := First + 2 + Stream.Items (DQT).Length;
         Spliced : aliased constant Jpeglib.Streams.Byte_Array :=
           Storage (1 .. First - 1) & Table_Storage (1 .. 133) & Storage (After .. Last);
         Raw : aliased Jpeglib.Streams.Byte_Array := [1 .. 8 * 8 * 2 => 0];
         Source : aliased Jpeglib.Streams.Memory_Source;
         Decoder : JD.Decoder;
         Views : JD.Raw_Component_View_Array :=
           [1 =>
              (Width => 8, Height => 8, Stride => 16, Accessible_Bytes => 128, Storage => Raw'Unchecked_Access)];
         Sample : Natural;
      begin
         Assert (DQT > 0 and then Stream.Items (DQT).Length = 67, "12-bit stream has no 8-bit DQT");
         Jpeglib.Streams.Open (Source, Spliced'Unchecked_Access);
         JD.Initialize (Decoder, Source'Access, (Raw_Precision => JD.Preserve_Source_Precision, others => <>));
         Outcome := JD.Decode_Raw_Components (Decoder, Views);
         Assert (Jpeglib.Results.Succeeded (Outcome), "16-bit DQT stream decode failed: " & Code (Outcome));
         for Index in 0 .. 63 loop
            Sample := Natural (Raw (1 + 2 * Index)) * 256 + Natural (Raw (2 + 2 * Index));
            Assert (Sample in 2247 .. 2249, "16-bit DQT sample" & Sample'Image & " is not 2248");
         end loop;
      end;
   end DQT_Sixteen_Bit;

   ---------------------------------------------------------------------------------------------------
   --  Finding 5: scan headers are validated before writing (T.81 B.2.3, G.1.1.1, Table H.1).

   procedure SOS_Validation (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 256 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;

      procedure Expect (Outcome : Jpeglib.Results.Result; Legal : Boolean; Label : String) is
      begin
         if Legal then
            Assert (Jpeglib.Results.Succeeded (Outcome), Label & " was rejected: " & Code (Outcome));
            Assert (Jpeglib.Streams.Offset (Target) > 0, Label & " wrote nothing");
         else
            Assert
              (Outcome.First_Error.Code = Jpeglib.Errors.Scan_Invalid_Definition,
               Label & " was not rejected with Scan_Invalid_Definition: " & Code (Outcome));
            Assert (Jpeglib.Streams.Offset (Target) = 0, Label & " wrote bytes");
         end if;
         Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      end Expect;
   begin
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Expect (Writers.Write_SOS_Lossless_Grayscale (Target, Predictor => 0), False, "lossless predictor 0");
      Expect (Writers.Write_SOS_Lossless_Grayscale (Target, Predictor => 8), False, "lossless predictor 8");
      Expect
        (Writers.Write_SOS_Lossless_Grayscale (Target, Predictor => 1, Point_Transform => 8), False,
         "lossless point transform 8 at P 8");
      Expect
        (Writers.Write_SOS_Lossless_Grayscale (Target, Predictor => 7, Point_Transform => 7), True,
         "lossless predictor 7, point transform 7");
      Expect (Writers.Write_SOS_Lossless_RGB (Target, Predictor => 9), False, "lossless RGB predictor 9");
      Expect (Writers.Write_SOS_Lossless_CMYK (Target, Predictor => 63), False, "lossless CMYK predictor 63");
      Expect (Writers.Write_SOS_Lossless_Gray_Alpha (Target, Predictor => 0), False, "lossless gray-alpha 0");
      Expect (Writers.Write_SOS_Grayscale_Progressive (Target, 0, 5), False, "DC scan with Se 5");
      Expect (Writers.Write_SOS_Grayscale_Progressive (Target, 6, 5), False, "AC scan with Ss > Se");
      Expect
        (Writers.Write_SOS_Grayscale_Progressive (Target, 1, 63, Ah => 3, Al => 1), False,
         "refinement with Ah /= Al + 1");
      Expect (Writers.Write_SOS_Grayscale_Progressive (Target, 0, 0, Ah => 2, Al => 1), True, "DC refinement");
      Expect (Writers.Write_SOS_Grayscale_Progressive (Target, 1, 63, Al => 13), True, "AC first scan Al 13");
      Expect (Writers.Write_SOS_Grayscale_Progressive (Target, 0, 63), False, "sequential scan");
      Expect
        (Writers.Write_SOS_Grayscale_Progressive (Target, 0, 63, Al => 1), False, "sequential scan with Al 1");
      Expect
        (Writers.Write_SOS_YCbCr_Progressive_DC (Target, Spectral_Start => 1, Spectral_End => 63), False,
         "three-component AC scan");
      Expect (Writers.Write_SOS_YCbCr_Progressive_DC (Target, Al => 13), True, "interleaved DC scan");
      Expect
        (Writers.Write_SOS_Component_Progressive (Target, 1, 0, 63, Ah => 1, Al => 0), False,
         "component scan 0 .. 63 with Ah 1");
      Expect (Writers.Write_SOS_Component_Progressive (Target, 2, 1, 5), True, "component AC band");
   end SOS_Validation;

   ---------------------------------------------------------------------------------------------------
   --  Finding 6: Library_Policy states the frame and scan rules correctly.

   procedure Library_Policy_Rules (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      Assert (Policy.Frame_Precision_Is_Legal (Jpeglib.Baseline_DCT, 8), "baseline P 8");
      Assert (not Policy.Frame_Precision_Is_Legal (Jpeglib.Baseline_DCT, 12), "baseline P 12");
      Assert (Policy.Frame_Precision_Is_Legal (Jpeglib.Extended_Sequential_DCT, 12), "extended P 12");
      Assert (not Policy.Frame_Precision_Is_Legal (Jpeglib.Extended_Sequential_DCT, 10), "extended P 10");
      Assert (not Policy.Frame_Precision_Is_Legal (Jpeglib.Progressive_DCT, 9), "progressive P 9");
      Assert (Policy.Frame_Precision_Is_Legal (Jpeglib.Differential_Sequential_DCT, 12), "differential P 12");
      Assert (Policy.Frame_Precision_Is_Legal (Jpeglib.Lossless, 10), "lossless P 10");
      Assert (not Policy.Frame_Precision_Is_Legal (Jpeglib.Unsupported_Frame, 8), "unsupported frame");

      Assert
        (Policy.Scan_Header_Is_Legal (Jpeglib.Extended_Sequential_DCT, 12, 3, 3, 0, 63, 0, 0),
         "extended sequential scan rejected");
      Assert
        (Policy.Scan_Header_Is_Legal (Jpeglib.Differential_Sequential_DCT, 8, 1, 1, 0, 63, 0, 0),
         "differential sequential scan rejected");
      Assert
        (not Policy.Scan_Header_Is_Legal (Jpeglib.Baseline_DCT, 8, 1, 1, 0, 62, 0, 0), "baseline Se 62");
      Assert
        (not Policy.Scan_Header_Is_Legal (Jpeglib.Baseline_DCT, 8, 1, 1, 0, 63, 0, 1), "baseline Al 1");
      Assert
        (not Policy.Scan_Header_Is_Legal (Jpeglib.Progressive_DCT, 8, 3, 3, 1, 63, 0, 0),
         "multi-component AC scan accepted");
      Assert
        (not Policy.Scan_Header_Is_Legal (Jpeglib.Progressive_DCT, 8, 1, 1, 1, 63, 2, 0),
         "refinement Ah 2 Al 0 accepted");
      Assert
        (Policy.Scan_Header_Is_Legal (Jpeglib.Progressive_DCT, 8, 1, 1, 1, 63, 1, 0), "AC refinement rejected");
      Assert
        (Policy.Scan_Header_Is_Legal (Jpeglib.Progressive_DCT, 8, 3, 3, 0, 0, 0, 1), "DC scan rejected");
      Assert (not Policy.Scan_Header_Is_Legal (Jpeglib.Progressive_DCT, 8, 1, 1, 0, 5, 0, 0), "DC scan Se 5");
      Assert (not Policy.Scan_Header_Is_Legal (Jpeglib.Baseline_DCT, 8, 1, 2, 0, 63, 0, 0), "Ns above Nf");
      Assert (not Policy.Scan_Header_Is_Legal (Jpeglib.Baseline_DCT, 8, 5, 5, 0, 63, 0, 0), "Ns 5");
      Assert (not Policy.Scan_Header_Is_Legal (Jpeglib.Lossless, 8, 1, 1, 0, 0, 0, 0), "lossless predictor 0");
      Assert
        (Policy.Scan_Header_Is_Legal (Jpeglib.Differential_Lossless, 8, 1, 1, 0, 0, 0, 0),
         "differential lossless predictor 0 rejected");
      Assert (not Policy.Scan_Header_Is_Legal (Jpeglib.Lossless, 8, 1, 1, 1, 0, 0, 8), "lossless Pt 8 at P 8");
      Assert (Policy.Scan_Header_Is_Legal (Jpeglib.Lossless, 12, 1, 1, 1, 0, 0, 8), "lossless Pt 8 at P 12");
      Assert (not Policy.Scan_Header_Is_Legal (Jpeglib.Lossless, 8, 1, 1, 1, 3, 0, 0), "lossless Se 3");
   end Library_Policy_Rules;

   ---------------------------------------------------------------------------------------------------
   --  Finding 7: DCT frames take precision 8 or 12 only (T.81 B.2.2, Table B.2).

   procedure DCT_Precision (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      package BE renames Jpeglib.Internal.Baseline_Encoder;
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 8_192 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;
      Layouts : constant JC.Component_Block_Layout_Array := [(1, 1), (1, 1), (1, 1)];

      procedure Expect_Rejected (Label : String) is
      begin
         Assert
           (Outcome.First_Error.Code = Jpeglib.Errors.Frame_Invalid_Definition,
            Label & " was not rejected with Frame_Invalid_Definition: " & Code (Outcome));
         Assert (Jpeglib.Streams.Offset (Target) = 0, Label & " wrote bytes");
      end Expect_Rejected;
   begin
      for Precision in Jpeglib.Sample_Precision range 9 .. 11 loop
         Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
         Outcome := BE.Encode_Grayscale_Coefficients (Target, 8, 8, Some_Blocks (1), Precision => Precision);
         Expect_Rejected ("grayscale P" & Precision'Image);
         Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
         Outcome :=
           BE.Encode_Progressive_Grayscale_Coefficients (Target, 8, 8, Some_Blocks (1), Precision => Precision);
         Expect_Rejected ("progressive grayscale P" & Precision'Image);
         Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
         Outcome := BE.Encode_CMYK_Coefficients (Target, 8, 8, Some_Blocks (4), Precision => Precision);
         Expect_Rejected ("CMYK P" & Precision'Image);
         Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
         Outcome := BE.Encode_YCbCr_Coefficients (Target, 8, 8, Some_Blocks (3), Layouts, Precision => Precision);
         Expect_Rejected ("YCbCr P" & Precision'Image);
         Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
         Outcome :=
           BE.Encode_Progressive_YCbCr_Coefficients (Target, 8, 8, Some_Blocks (3), Layouts, Precision => Precision);
         Expect_Rejected ("progressive YCbCr P" & Precision'Image);
      end loop;
      for Precision in Jpeglib.Sample_Precision range 8 .. 12 loop
         if Precision in 8 | 12 then
            Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
            Outcome :=
              BE.Encode_Grayscale_Coefficients
                (Target, 8, 8, Some_Blocks (1), Optimize_Huffman => True, Precision => Precision);
            Assert (Jpeglib.Results.Succeeded (Outcome), "grayscale P" & Precision'Image & ": " & Code (Outcome));
         end if;
      end loop;
   end DCT_Precision;

   ---------------------------------------------------------------------------------------------------
   --  Finding 8: Max_Output_Bytes bounds the coefficient encoders' stream; the metadata limits apply.

   procedure Coefficient_Limits (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 65_536 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;
      Blocks : constant JC.DCT_Block_Array := Some_Blocks (64);
      Segments : constant Jpeglib.Metadata.Encode_Segment_Array :=
        [1 => (Marker => Markers.COM, Payload => Comment_Payload'Access)];
      Full_Size : Jpeglib.Byte_Count;

      function Run (Bounds : Jpeglib.Limits.Limit_Set) return Jpeglib.Results.Result is
      begin
         Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
         return JCE.Encode_Grayscale_Baseline
           (Target, 64, 64, Blocks, Encoded_Metadata => Segments, Encode_Limits => Bounds);
      end Run;
   begin
      Outcome := Run (Jpeglib.Limits.Default_Limits);
      Assert (Jpeglib.Results.Succeeded (Outcome), "unbounded encode failed: " & Code (Outcome));
      Full_Size := Jpeglib.Byte_Count (Jpeglib.Streams.Offset (Target));

      Outcome := Run ((Jpeglib.Limits.Default_Limits with delta Max_Output_Bytes => Full_Size));
      Assert (Jpeglib.Results.Succeeded (Outcome), "encode at the exact output limit failed: " & Code (Outcome));
      Outcome := Run ((Jpeglib.Limits.Default_Limits with delta Max_Output_Bytes => Full_Size - 1));
      Assert
        (Outcome.First_Error.Code = Jpeglib.Errors.Output_Limit_Exceeded,
         "encode one byte over Max_Output_Bytes: " & Code (Outcome));
      Assert
        (Jpeglib.Byte_Count (Jpeglib.Streams.Offset (Target)) <= Full_Size - 1, "stream passed Max_Output_Bytes");
      Outcome := Run ((Jpeglib.Limits.Default_Limits with delta Max_Output_Bytes => 200));
      Assert (Outcome.First_Error.Code = Jpeglib.Errors.Output_Limit_Exceeded, "200-byte output limit ignored");
      Assert (Jpeglib.Streams.Offset (Target) <= 200, "stream passed a 200-byte limit");

      Outcome := Run ((Jpeglib.Limits.Default_Limits with delta Max_Metadata_Bytes => 4));
      Assert (Outcome.First_Error.Code = Jpeglib.Errors.Metadata_Limit_Exceeded, "Max_Metadata_Bytes ignored");
      Assert (Jpeglib.Streams.Offset (Target) = 0, "metadata-limited encode wrote bytes");
      Outcome := Run ((Jpeglib.Limits.Default_Limits with delta Max_Metadata_Segment_Bytes => 7));
      Assert
        (Outcome.First_Error.Code = Jpeglib.Errors.Metadata_Limit_Exceeded, "Max_Metadata_Segment_Bytes ignored");
      Assert (Jpeglib.Streams.Offset (Target) = 0, "segment-limited encode wrote bytes");
      Outcome := Run ((Jpeglib.Limits.Default_Limits with delta Max_Metadata_Segments => 0));
      Assert (Outcome.First_Error.Code = Jpeglib.Errors.Metadata_Limit_Exceeded, "Max_Metadata_Segments ignored");
      Assert (Jpeglib.Streams.Offset (Target) = 0, "count-limited encode wrote bytes");
   end Coefficient_Limits;

   ---------------------------------------------------------------------------------------------------
   --  Finding 9: coefficients are checked against the categories of T.81 F.1.2.1 and F.1.2.2.

   procedure Coefficient_Ranges (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 65_536 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;

      function With_Value
        (Count : Positive;
         Index : Jpeglib.Coefficient_Index;
         Value : JC.Quantized_Coefficient) return JC.DCT_Block_Array
      is
         Blocks : JC.DCT_Block_Array := Zero_Blocks (Count);
      begin
         Blocks (1) (Index) := Value;
         return Blocks;
      end With_Value;

      procedure Expect_Rejected (Label : String) is
      begin
         Assert
           (Outcome.First_Error.Code = Jpeglib.Errors.Coefficient_Invalid_Encoding,
            Label & " was not rejected with Coefficient_Invalid_Encoding: " & Code (Outcome));
         Assert (Jpeglib.Streams.Offset (Target) = 0, Label & " wrote bytes");
      end Expect_Rejected;

      Extremes : JC.DCT_Block_Array := Zero_Blocks (2);
   begin
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Outcome := JCE.Encode_Grayscale_Baseline (Target, 8, 8, With_Value (1, 0, 1_500), Optimize_Huffman => True);
      Expect_Rejected ("8-bit DC 1500");
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Outcome := JCE.Encode_Grayscale_Baseline (Target, 8, 8, With_Value (1, 0, -1_025), Optimize_Huffman => True);
      Expect_Rejected ("8-bit DC -1025");
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Outcome := JCE.Encode_Grayscale_Baseline (Target, 8, 8, With_Value (1, 1, 1_500), Optimize_Huffman => True);
      Expect_Rejected ("8-bit AC 1500");
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Outcome :=
        JCE.Encode_Grayscale_Progressive (Target, 8, 8, With_Value (1, 9, -1_024), Optimize_Huffman => True);
      Expect_Rejected ("8-bit progressive AC -1024");
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Outcome :=
        JCE.Encode_YCbCr_Baseline (Target, 8, 8, With_Value (3, 0, 2_000), [(1, 1), (1, 1), (1, 1)]);
      Expect_Rejected ("8-bit YCbCr DC 2000");
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Outcome :=
        JCE.Encode_Grayscale_Twelve_Bit (Target, 8, 8, With_Value (1, 0, 16_384), Optimize_Huffman => True);
      Expect_Rejected ("12-bit DC 16384");
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Outcome :=
        JCE.Encode_CMYK_Twelve_Bit (Target, 8, 8, With_Value (4, 5, 16_384), Optimize_Huffman => True);
      Expect_Rejected ("12-bit AC 16384");

      --  The extremes of the 8-bit range give a DC difference of 2047, category 11, and decode back.
      Extremes (1) (0) := -1_024;
      Extremes (2) (0) := 1_023;
      Extremes (2) (63) := -1_023;
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Outcome := JCE.Encode_Grayscale_Baseline (Target, 16, 8, Extremes, Optimize_Huffman => True);
      Assert (Jpeglib.Results.Succeeded (Outcome), "8-bit extremes rejected: " & Code (Outcome));
      declare
         Data : aliased constant Jpeglib.Streams.Byte_Array :=
           Storage (1 .. Natural (Jpeglib.Streams.Offset (Target)));
         Source : aliased Jpeglib.Streams.Memory_Source;
         Decoder : JD.Decoder;
         Decoded : JC.DCT_Block_Array := Zero_Blocks (2);
         Count : Jpeglib.Block_Count;
      begin
         Jpeglib.Streams.Open (Source, Data'Unchecked_Access);
         JD.Initialize (Decoder, Source'Access);
         Outcome := JD.Decode_Coefficients (Decoder, Decoded, Count);
         Assert (Jpeglib.Results.Succeeded (Outcome), "8-bit extremes decode failed: " & Code (Outcome));
         Assert (Decoded (1) = Extremes (1) and then Decoded (2) = Extremes (2), "8-bit extremes changed");
      end;
   end Coefficient_Ranges;

   ---------------------------------------------------------------------------------------------------
   --  Finding 10: a wrong block count is a frame-definition error, not an output limit.

   procedure Block_Count_Error (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 8_192 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;

      procedure Expect_Rejected (Label : String) is
      begin
         Assert
           (Outcome.First_Error.Code = Jpeglib.Errors.Frame_Invalid_Definition,
            Label & " was not rejected with Frame_Invalid_Definition: " & Code (Outcome));
         Assert (Jpeglib.Streams.Offset (Target) = 0, Label & " wrote bytes");
         Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      end Expect_Rejected;
   begin
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Outcome := JCE.Encode_Grayscale_Baseline (Target, 16, 8, Some_Blocks (1));
      Expect_Rejected ("baseline grayscale");
      Outcome := JCE.Encode_Grayscale_Twelve_Bit (Target, 16, 8, Some_Blocks (3));
      Expect_Rejected ("12-bit grayscale");
      Outcome := JCE.Encode_Grayscale_Progressive (Target, 8, 16, Some_Blocks (1));
      Expect_Rejected ("progressive grayscale");
      Outcome := JCE.Encode_CMYK_Twelve_Bit (Target, 8, 8, Some_Blocks (3));
      Expect_Rejected ("12-bit CMYK");
      Outcome := JCE.Encode_YCCK_Twelve_Bit (Target, 8, 8, Some_Blocks (5));
      Expect_Rejected ("12-bit YCCK");
      Outcome := JCE.Encode_YCbCr_Baseline (Target, 8, 8, Some_Blocks (2), [(1, 1), (1, 1), (1, 1)]);
      Expect_Rejected ("baseline YCbCr");
      Outcome := Jpeglib.Internal.Baseline_Encoder.Encode_Grayscale_Coefficients (Target, 8, 8, Some_Blocks (2));
      Expect_Rejected ("internal grayscale");
   end Block_Count_Error;

   ---------------------------------------------------------------------------------------------------
   --  Finding 11: YCbCr block grids must be the MCU grids T.81 A.2.4 gives for Width and Height.

   procedure YCbCr_Grid (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 8_192 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;
      Sampled : constant JC.Component_Block_Layout_Array := [(2, 2), (1, 1), (1, 1)];
      Full : constant JC.Component_Block_Layout_Array := [(2, 1), (2, 1), (2, 1)];

      type Variant is (Baseline, Twelve_Bit, Progressive);
      type Picture_Size is record
         Width : Jpeglib.Image_Width;
         Height : Jpeglib.Image_Height;
      end record;
      type Size_List is array (Positive range <>) of Picture_Size;
      Wrong_Shapes : constant Size_List := [(32, 16), (16, 17), (33, 9)];

      function Run
        (Kind : Variant;
         Width : Jpeglib.Image_Width;
         Height : Jpeglib.Image_Height;
         Layouts : JC.Component_Block_Layout_Array) return Jpeglib.Results.Result
      is
         Blocks : constant JC.DCT_Block_Array := Some_Blocks (Positive (JC.Total_Block_Count (Layouts)));
      begin
         Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
         case Kind is
            when Baseline =>
               return JCE.Encode_YCbCr_Baseline (Target, Width, Height, Blocks, Layouts, Optimize_Huffman => True);
            when Twelve_Bit =>
               return JCE.Encode_YCbCr_Twelve_Bit (Target, Width, Height, Blocks, Layouts, Optimize_Huffman => True);
            when Progressive =>
               return JCE.Encode_YCbCr_Progressive (Target, Width, Height, Blocks, Layouts);
         end case;
      end Run;
   begin
      for Kind in Variant loop
         declare
            Label : constant String := Variant'Image (Kind);
         begin
            Outcome := Run (Kind, 16, 16, Sampled);
            Assert (Jpeglib.Results.Succeeded (Outcome), Label & " 4:2:0 16x16 rejected: " & Code (Outcome));
            Outcome := Run (Kind, 9, 9, Sampled);
            Assert (Jpeglib.Results.Succeeded (Outcome), Label & " 4:2:0 9x9 rejected: " & Code (Outcome));
            Outcome := Run (Kind, 16, 8, Full);
            Assert (Jpeglib.Results.Succeeded (Outcome), Label & " 4:4:4 16x8 rejected: " & Code (Outcome));
            for Shape of Wrong_Shapes loop
               Outcome := Run (Kind, Shape.Width, Shape.Height, Sampled);
               Assert
                 (Outcome.First_Error.Code = Jpeglib.Errors.Frame_Invalid_Definition,
                  Label & " 4:2:0 grid accepted for a picture of another size: " & Code (Outcome));
               Assert (Jpeglib.Streams.Offset (Target) = 0, Label & " mismatched grid wrote bytes");
            end loop;
            Outcome := Run (Kind, 24, 8, Full);
            Assert
              (Outcome.First_Error.Code = Jpeglib.Errors.Frame_Invalid_Definition,
               Label & " 4:4:4 grid accepted for 24x8: " & Code (Outcome));
         end;
      end loop;
   end YCbCr_Grid;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, DHP_Frame_Syntax'Access, "headers_fix.dhp_frame_syntax");
      Register_Routine
        (T, Differential_Hierarchical_Sequence'Access, "headers_fix.differential_hierarchical_sequence");
      Register_Routine (T, Application_Headers'Access, "headers_fix.application_headers");
      Register_Routine (T, Lossless_RGB_FFmpeg_Colours'Access, "headers_fix.lossless_rgb_ffmpeg_colours");
      Register_Routine (T, DQT_Sixteen_Bit'Access, "headers_fix.dqt_sixteen_bit");
      Register_Routine (T, SOS_Validation'Access, "headers_fix.sos_validation");
      Register_Routine (T, Library_Policy_Rules'Access, "headers_fix.library_policy_rules");
      Register_Routine (T, DCT_Precision'Access, "headers_fix.dct_precision");
      Register_Routine (T, Coefficient_Limits'Access, "headers_fix.coefficient_limits");
      Register_Routine (T, Coefficient_Ranges'Access, "headers_fix.coefficient_ranges");
      Register_Routine (T, Block_Count_Error'Access, "headers_fix.block_count_error");
      Register_Routine (T, YCbCr_Grid'Access, "headers_fix.ycbcr_grid");
   end Register_Tests;
end Jpeglib_Testing.Test_Header_Fixes;
