with AUnit.Assertions;
with Jpeglib.Decoding;
with Jpeglib.Encoding;
with Jpeglib.Errors;
with Jpeglib.Images;
with Jpeglib.Internal.Writers;
with Jpeglib.Results;
with Jpeglib.Streams;
with Project_Tools.Files;
with Project_Tools.Processes;

package body Jpeglib_Testing.Test_Encoder_Cleanup is
   use AUnit.Assertions;
   use type Jpeglib.Byte;
   use type Jpeglib.Destination_Offset;
   use type Jpeglib.Errors.Error_Code;
   use type Jpeglib.Streams.Byte_Array;

   package JD renames Jpeglib.Decoding;
   package JE renames Jpeglib.Encoding;
   package Images renames Jpeglib.Images;
   package Writers renames Jpeglib.Internal.Writers;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("DCT encoder cleanup");
   end Name;

   Room : constant := 262_144;

   --  An encoded stream.
   type Encoded (Last : Natural) is record
      Data : Jpeglib.Streams.Byte_Array (1 .. Last);
   end record;

   function Code (Item : Jpeglib.Results.Result) return Jpeglib.Errors.Error_Code is
     (if Jpeglib.Results.Succeeded (Item) then Jpeglib.Errors.No_Error else Item.First_Error.Code);

   function Image (Item : Jpeglib.Results.Result) return String is (Jpeglib.Errors.Error_Code'Image (Code (Item)));

   function To_String (Data : Jpeglib.Streams.Byte_Array) return String is
      Result : String (1 .. Data'Length);
   begin
      for K in Result'Range loop
         Result (K) := Character'Val (Natural (Data (Data'First + K - 1)));
      end loop;
      return Result;
   end To_String;

   --  A textured Width x Height picture of Format: every channel varies inside each 8x8 block, so the
   --  blocks have many nonzero AC coefficients, and differs between channels.
   function Textured (Width : Positive; Height : Positive; Format : Images.Pixel_Format)
     return Jpeglib.Streams.Byte_Array
   is
      Bytes : constant Positive := Positive (Images.Bytes_Per_Pixel (Format));
      Result : Jpeglib.Streams.Byte_Array (1 .. Width * Height * Bytes);
   begin
      for Y in 0 .. Height - 1 loop
         for X in 0 .. Width - 1 loop
            for C in 0 .. Bytes - 1 loop
               Result (1 + (Y * Width + X) * Bytes + C) :=
                 Jpeglib.Byte ((X * (7 + C) + Y * (13 - 2 * C) + (X * Y + 5 * C) mod 31 + 40 * C) mod 256);
            end loop;
         end loop;
      end loop;
      return Result;
   end Textured;

   --  A Width x Height picture of Format whose 8x8 blocks are flat and whose block values step by 3 in
   --  raster order, so that no two blocks in a row of the scan have the same DC: the DC difference
   --  category 0 occurs in no block of the first frame, only in the zero-residual frame.
   function Stepped (Width : Positive; Height : Positive; Format : Images.Pixel_Format)
     return Jpeglib.Streams.Byte_Array
   is
      Bytes : constant Positive := Positive (Images.Bytes_Per_Pixel (Format));
      Columns : constant Positive := (Width + 7) / 8;
      Result : Jpeglib.Streams.Byte_Array (1 .. Width * Height * Bytes);
      Block : Natural;
   begin
      for Y in 0 .. Height - 1 loop
         for X in 0 .. Width - 1 loop
            Block := (Y / 8) * Columns + X / 8;
            for C in 0 .. Bytes - 1 loop
               Result (1 + (Y * Width + X) * Bytes + C) :=
                 Jpeglib.Byte (if C mod 2 = 0 then 20 + 3 * Block + C else 200 - 3 * Block - C);
            end loop;
         end loop;
      end loop;
      return Result;
   end Stepped;

   --  Encode a picture through Jpeglib.Encoding; the encode must succeed.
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
      Storage : constant Jpeglib.Streams.Byte_Array_Access := new Jpeglib.Streams.Byte_Array'(1 .. Room => 0);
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
      declare
         Last : constant Natural := Natural (Jpeglib.Streams.Offset (Target));
      begin
         return (Last => Last, Data => Storage (1 .. Last));
      end;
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

   --  A file in the temporary directory for one external decode.
   function Temp_Path (Label : String; Extension : String) return String is
      Name : String := "jpeglib-encoder-cleanup-" & Label & "." & Extension;
   begin
      for Item of Name loop
         if Item not in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '.' then
            Item := '-';
         end if;
      end loop;
      return Project_Tools.Files.Join (Project_Tools.Files.Temp_Dir, Name);
   end Temp_Path;

   --  ImageMagick (libjpeg-turbo) decodes Item to raw Map ("cmyk", "gray", "rgb") samples. The samples
   --  go through a file: captured standard output loses a final line feed byte.
   function Magick_Decode (Item : Encoded; Map : String; Label : String) return String is
      Magick : constant String := Project_Tools.Processes.Locate_Command ("magick");
      Path : constant String := Temp_Path (Label, Map);
      Status : aliased Integer := -1;
   begin
      Assert (Magick /= "", "ImageMagick 'magick' is not on PATH");
      Project_Tools.Files.Delete_File_If_Present (Path);
      declare
         Ignored : constant String :=
           Project_Tools.Processes.Command_Output
             (Magick,
              Project_Tools.Processes.Arguments
                ([Project_Tools.Processes.Argument ("jpeg:-"),
                  Project_Tools.Processes.Argument ("-depth"),
                  Project_Tools.Processes.Argument ("8"),
                  Project_Tools.Processes.Argument (Map & ":" & Path)]),
              Input => To_String (Item.Data),
              Status => Status'Access);
         pragma Unreferenced (Ignored);
      begin
         Assert (Status = 0, Label & ": ImageMagick rejected the stream");
      end;
      declare
         Samples : constant String := Project_Tools.Files.Read_Raw_File (Path);
      begin
         Project_Tools.Files.Delete_File_If_Present (Path);
         return Samples;
      end;
   end Magick_Decode;

   --  ffmpeg decodes Item to raw Pixel_Format ("rgb24") samples, written to a file as for Magick_Decode.
   function FFmpeg_Decode (Item : Encoded; Pixel_Format : String; Label : String) return String is
      FFmpeg : constant String := Project_Tools.Processes.Locate_Command ("ffmpeg");
      Path : constant String := Temp_Path (Label, "jpg");
      Raw_Path : constant String := Temp_Path (Label, Pixel_Format);
      Status : aliased Integer := -1;
   begin
      Assert (FFmpeg /= "", "ffmpeg is not on PATH");
      Project_Tools.Files.Write_Raw_File (Path, To_String (Item.Data));
      Project_Tools.Files.Delete_File_If_Present (Raw_Path);
      declare
         Ignored : constant String :=
           Project_Tools.Processes.Command_Output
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
              Status => Status'Access);
         pragma Unreferenced (Ignored);
      begin
         Project_Tools.Files.Delete_File_If_Present (Path);
         Assert (Status = 0, Label & ": ffmpeg rejected the stream");
      end;
      declare
         Samples : constant String := Project_Tools.Files.Read_Raw_File (Raw_Path);
      begin
         Project_Tools.Files.Delete_File_If_Present (Raw_Path);
         return Samples;
      end;
   end FFmpeg_Decode;

   --  The number of DHT markers in Item (entropy-coded data stuffs every 0xFF with 0x00, B.1.1.5).
   function DHT_Count (Item : Encoded) return Natural is
      Count : Natural := 0;
   begin
      for K in Item.Data'First .. Item.Data'Last - 1 loop
         if Item.Data (K) = 16#FF# and then Item.Data (K + 1) = 16#C4# then
            Count := Count + 1;
         end if;
      end loop;
      return Count;
   end DHT_Count;

   --  Encode Pixels with the standard tables and with Optimize_Huffman, and check: the optimized stream
   --  is smaller, declares no more DHT segments, and decodes with jpeglib to exactly the pixels of the
   --  standard stream (the quantized coefficients are the same; only their entropy coding differs).
   procedure Check_Optimized
     (Base : JE.Options;
      Width : Positive;
      Height : Positive;
      Format : Images.Pixel_Format;
      Pixels : Jpeglib.Streams.Byte_Array;
      Label : String)
   is
      Optimizing : JE.Options := Base;
   begin
      Optimizing.Optimize_Huffman := True;
      declare
         Plain : constant Encoded := Encode_Picture (Base, Width, Height, Format, Pixels, Label & " standard");
         Tuned : constant Encoded := Encode_Picture (Optimizing, Width, Height, Format, Pixels, Label & " optimized");
      begin
         Assert (Tuned.Last < Plain.Last,
                 Label & ": optimized stream of" & Tuned.Last'Image & " bytes is not smaller than the"
                 & Plain.Last'Image & " of the standard tables");
         Assert (DHT_Count (Tuned) <= DHT_Count (Plain), Label & ": optimized stream declares more tables");
         Assert (Decode_Picture (Tuned, Width, Height, Format, Label & " optimized")
                 = Decode_Picture (Plain, Width, Height, Format, Label & " standard"),
                 Label & ": optimized and standard streams decode differently");
      end;
   end Check_Optimized;

   ---------------------------------------------------------------------------------------------------
   --  Item 1: Optimize_Huffman for grey+alpha.

   --  T.81 K.2: tables built from the symbol statistics of the image. Grey+alpha shares one DC and one AC
   --  table between its two components (the frame declares table 0 for both), built over both
   --  components' symbols, with one DC prediction per component reset at every restart (F.1.1.5.1).
   procedure Gray_Alpha_Optimized (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Width : constant := 45;
      Height : constant := 37;
      Pixels : constant Jpeglib.Streams.Byte_Array := Textured (Width, Height, Images.Gray_Alpha_16);
   begin
      Check_Optimized ((others => <>), Width, Height, Images.Gray_Alpha_16, Pixels, "grey+alpha sequential");
      Check_Optimized
        ((Restart => 3, others => <>), Width, Height, Images.Gray_Alpha_16, Pixels, "grey+alpha restart 3");
      Check_Optimized
        ((Progressive => JE.Balanced_Progressive, others => <>), Width, Height, Images.Gray_Alpha_16, Pixels,
         "grey+alpha progressive refined");
      Check_Optimized
        ((Progressive => JE.Fast_Preview_Progressive, Restart => 2, others => <>), Width, Height,
         Images.Gray_Alpha_16, Pixels, "grey+alpha progressive restart 2");
   end Gray_Alpha_Optimized;

   ---------------------------------------------------------------------------------------------------
   --  Item 1: Optimize_Huffman for CMYK, checked by libjpeg-turbo and ffmpeg as well.

   procedure Check_CMYK_External (Base : JE.Options; Label : String) is
      Width : constant := 45;
      Height : constant := 37;
      Pixels : constant Jpeglib.Streams.Byte_Array := Textured (Width, Height, Images.CMYK_32);
      Optimizing : JE.Options := Base;
   begin
      Check_Optimized (Base, Width, Height, Images.CMYK_32, Pixels, Label);
      Optimizing.Optimize_Huffman := True;
      declare
         Plain : constant Encoded := Encode_Picture (Base, Width, Height, Images.CMYK_32, Pixels, Label);
         Tuned : constant Encoded := Encode_Picture (Optimizing, Width, Height, Images.CMYK_32, Pixels, Label);
         Magick_Plain : constant String := Magick_Decode (Plain, "cmyk", Label & " standard");
         Magick_Tuned : constant String := Magick_Decode (Tuned, "cmyk", Label & " optimized");
         FFmpeg_Plain : constant String := FFmpeg_Decode (Plain, "rgb24", Label & " standard");
         FFmpeg_Tuned : constant String := FFmpeg_Decode (Tuned, "rgb24", Label & " optimized");
      begin
         Assert (Magick_Plain'Length = Width * Height * 4, Label & ": ImageMagick sample count");
         Assert (Magick_Tuned = Magick_Plain, Label & ": ImageMagick decodes the optimized stream differently");
         Assert (FFmpeg_Plain'Length = Width * Height * 3,
                 Label & ": ffmpeg gave" & FFmpeg_Plain'Length'Image & " bytes");
         Assert (FFmpeg_Tuned = FFmpeg_Plain, Label & ": ffmpeg decodes the optimized stream differently");
      end;
   end Check_CMYK_External;

   procedure CMYK_Optimized (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      Check_CMYK_External ((others => <>), "CMYK sequential");
      Check_CMYK_External ((Restart => 4, others => <>), "CMYK restart 4");
      Check_CMYK_External ((Progressive => JE.Balanced_Progressive, others => <>), "CMYK progressive refined");
      Check_CMYK_External
        ((Progressive => JE.Fast_Preview_Progressive, Restart => 3, others => <>), "CMYK progressive restart 3");
   end CMYK_Optimized;

   --  The Photo, Graphic and Small_File presets set Optimize_Huffman (with the quality and script given
   --  here); for CMYK and grey+alpha it now takes effect: each preset's stream is smaller than the same
   --  options with the standard tables.
   procedure Presets_Optimize (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Width : constant := 45;
      Height : constant := 37;
      CMYK : constant Jpeglib.Streams.Byte_Array := Textured (Width, Height, Images.CMYK_32);
      Gray_Alpha : constant Jpeglib.Streams.Byte_Array := Textured (Width, Height, Images.Gray_Alpha_16);

      procedure Check (Preset : JE.Encoding_Preset; Without : JE.Options) is
         With_Preset : constant JE.Options := (Preset => Preset, others => <>);
         Label : constant String := JE.Encoding_Preset'Image (Preset);
      begin
         Assert (Encode_Picture (With_Preset, Width, Height, Images.CMYK_32, CMYK, Label & " CMYK").Last
                 < Encode_Picture (Without, Width, Height, Images.CMYK_32, CMYK, Label & " CMYK plain").Last,
                 Label & ": CMYK preset tables not optimized");
         Assert (Encode_Picture
                   (With_Preset, Width, Height, Images.Gray_Alpha_16, Gray_Alpha, Label & " grey+alpha").Last
                 < Encode_Picture
                     (Without, Width, Height, Images.Gray_Alpha_16, Gray_Alpha, Label & " grey+alpha plain").Last,
                 Label & ": grey+alpha preset tables not optimized");
      end Check;
   begin
      Check (JE.Photo_Preset, (Quality => 90, Progressive => JE.Balanced_Progressive, others => <>));
      Check (JE.Graphic_Preset, (Quality => 92, Progressive => JE.No_Progressive, others => <>));
      Check (JE.Small_File_Preset, (Quality => 55, Progressive => JE.Fast_Preview_Progressive, others => <>));
   end Presets_Optimize;

   --  Annex J: a hierarchical encode appends a differential frame of zero residuals coded with the same
   --  tables, so the optimized tables must also hold DC category 0 and EOB for it. The stepped picture
   --  has no DC difference of 0 in its first frame, so a table counted without the zero-residual frame
   --  has no code for category 0 and the second frame cannot be coded.
   procedure Hierarchical_Optimized (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Width : constant := 48;
      Height : constant := 40;
      type Mode_List is array (Positive range <>) of JE.Encoding_Mode;
      Modes : constant Mode_List :=
        [JE.Differential_Sequential_DCT, JE.Hierarchical_Sequential_DCT, JE.Hierarchical_Differential_Sequential_DCT];
   begin
      for Mode of Modes loop
         Check_Optimized
           ((Mode => Mode, others => <>), Width, Height, Images.Gray_Alpha_16,
            Stepped (Width, Height, Images.Gray_Alpha_16), "grey+alpha " & JE.Encoding_Mode'Image (Mode));
         Check_Optimized
           ((Mode => Mode, others => <>), Width, Height, Images.CMYK_32,
            Stepped (Width, Height, Images.CMYK_32), "CMYK " & JE.Encoding_Mode'Image (Mode));
      end loop;
   end Hierarchical_Optimized;

   ---------------------------------------------------------------------------------------------------
   --  Item 4: explicit sequential and progressive one-component scan header writers.

   --  T.81 Table B.3: a sequential scan has Ss = 0, Se = 63, Ah = Al = 0; G.1.1.1.1: a progressive
   --  scan codes the DC coefficient alone (Ss = Se = 0) or an AC band (1 <= Ss <= Se <= 63). The
   --  progressive writers now refuse a sequential scan, and the sequential writer writes the bytes
   --  the arithmetic sequential encoders wrote through the progressive writer before.
   procedure SOS_Writer_Modes (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Storage : constant Jpeglib.Streams.Byte_Array_Access := new Jpeglib.Streams.Byte_Array'(1 .. 64 => 0);
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Target, Storage);
      Outcome := Writers.Write_SOS_Component_Progressive (Target, Character'Pos ('C'), 0, 63);
      Assert (Code (Outcome) = Jpeglib.Errors.Scan_Invalid_Definition,
              "progressive component writer accepted a sequential scan: " & Image (Outcome));
      Outcome := Writers.Write_SOS_Grayscale_Progressive (Target, 0, 63);
      Assert (Code (Outcome) = Jpeglib.Errors.Scan_Invalid_Definition,
              "progressive grey writer accepted a sequential scan: " & Image (Outcome));
      Assert (Jpeglib.Streams.Offset (Target) = 0, "a refused scan header wrote bytes");

      Outcome := Writers.Write_SOS_Component (Target, Character'Pos ('M'), DC_Table => 1, AC_Table => 2);
      Assert (Jpeglib.Results.Succeeded (Outcome), "sequential component writer failed: " & Image (Outcome));
      Assert (Jpeglib.Streams.Offset (Target) = 10, "sequential scan header length");
      Assert (Storage (1 .. 10) = [16#FF#, 16#DA#, 0, 8, 1, Character'Pos ('M'), 16#12#, 0, 63, 0],
              "sequential scan header bytes");

      Outcome := Writers.Write_SOS_Component_Progressive (Target, Character'Pos ('K'), 0, 0, Ah => 1, Al => 0);
      Assert (Jpeglib.Results.Succeeded (Outcome), "progressive DC refinement header failed: " & Image (Outcome));
      Outcome := Writers.Write_SOS_Component_Progressive (Target, Character'Pos ('K'), 1, 63, Al => 2);
      Assert (Jpeglib.Results.Succeeded (Outcome), "progressive AC header failed: " & Image (Outcome));
   end SOS_Writer_Modes;

   --  The arithmetic sequential CMYK encode writes one sequential SOS per component through the
   --  sequential writer, Ss = 0, Se = 63, Ah = Al = 0, and its stream decodes.
   procedure Arithmetic_Sequential_Scans (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Width : constant := 21;
      Height : constant := 13;
      Pixels : constant Jpeglib.Streams.Byte_Array := Textured (Width, Height, Images.CMYK_32);
      Item : constant Encoded :=
        Encode_Picture
          ((Mode => JE.Arithmetic_Sequential_DCT, others => <>), Width, Height, Images.CMYK_32, Pixels,
           "arithmetic CMYK");
      Scans : Natural := 0;
      Decoded : constant Jpeglib.Streams.Byte_Array :=
        Decode_Picture (Item, Width, Height, Images.CMYK_32, "arithmetic CMYK");
      pragma Unreferenced (Decoded);
   begin
      for K in Item.Data'First .. Item.Data'Last - 9 loop
         if Item.Data (K) = 16#FF# and then Item.Data (K + 1) = 16#DA# then
            Scans := Scans + 1;
            Assert (Item.Data (K + 2 .. K + 4) = [0, 8, 1], "arithmetic sequential SOS is not one component");
            Assert (Item.Data (K + 7 .. K + 9) = [0, 63, 0], "arithmetic sequential SOS is not 0 .. 63, 0");
         end if;
      end loop;
      Assert (Scans = 4, "arithmetic sequential CMYK wrote" & Scans'Image & " scans instead of 4");
   end Arithmetic_Sequential_Scans;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Gray_Alpha_Optimized'Access, "encoder_cleanup.gray_alpha_optimized");
      Register_Routine (T, CMYK_Optimized'Access, "encoder_cleanup.cmyk_optimized");
      Register_Routine (T, Presets_Optimize'Access, "encoder_cleanup.presets_optimize");
      Register_Routine (T, Hierarchical_Optimized'Access, "encoder_cleanup.hierarchical_optimized");
      Register_Routine (T, SOS_Writer_Modes'Access, "encoder_cleanup.sos_writer_modes");
      Register_Routine (T, Arithmetic_Sequential_Scans'Access, "encoder_cleanup.arithmetic_sequential_scans");
   end Register_Tests;
end Jpeglib_Testing.Test_Encoder_Cleanup;
