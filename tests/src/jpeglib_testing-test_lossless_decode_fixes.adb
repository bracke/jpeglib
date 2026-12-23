with Ada.Exceptions;
with Ada.Strings.Unbounded;
with Ada.Unchecked_Deallocation;
with AUnit.Assertions;
with Jpeglib.Coefficients;
with Jpeglib.Decoding;
with Jpeglib.Errors;
with Jpeglib.Images;
with Jpeglib.Internal.Colors;
with Jpeglib.Limits;
with Jpeglib.Results;
with Jpeglib.Streams;
with Project_Tools.Processes;
with Jpeglib_Testing.Tool_Output;

package body Jpeglib_Testing.Test_Lossless_Decode_Fixes is
   use AUnit.Assertions;
   use type Jpeglib.Byte;
   use type Jpeglib.Streams.Byte_Array;
   use type Jpeglib.Errors.Error_Code;
   use type Jpeglib.Coefficients.Quantized_Coefficient;
   use type Jpeglib.Sample_Precision;
   use type Jpeglib.Byte_Count;
   use type Jpeglib.Pixel_Count;
   use type Jpeglib.MCU_Count;
   use type Jpeglib.Row_Stride;

   package JD renames Jpeglib.Decoding;
   package Img renames Jpeglib.Images;

   subtype Bytes is Jpeglib.Streams.Byte_Array;
   subtype Bytes_Access is Jpeglib.Streams.Byte_Array_Access;

   procedure Free is new Ada.Unchecked_Deallocation (Bytes, Bytes_Access);

   FFmpeg : constant String := Project_Tools.Processes.Locate_Command ("ffmpeg");

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("lossless decoding fixes");
   end Name;

   function Code (Item : Jpeglib.Results.Result) return Jpeglib.Errors.Error_Code is
     (if Jpeglib.Results.Succeeded (Item) then Jpeglib.Errors.No_Error else Item.First_Error.Code);

   ---------------------------------------------------------------------------------------------------
   --  A Huffman lossless stream writer, independent of jpeglib's encoder (which writes P = 8 only).

   --  The samples of one component, row-major.
   type Sample_Plane is array (Natural range <>) of Natural;
   type Plane_Access is access Sample_Plane;
   type Plane_List is array (Positive range <>) of Plane_Access;

   procedure Free is new Ada.Unchecked_Deallocation (Sample_Plane, Plane_Access);

   procedure Free (Planes : in out Plane_List) is
   begin
      for Plane of Planes loop
         Free (Plane);
      end loop;
   end Free;

   --  Deterministic noise in 0 .. 2 ** Bits - 1.
   function Noise (Length : Positive; Bits : Positive; Seed : Natural) return Plane_Access is
      State : Long_Long_Integer := Long_Long_Integer (Seed) + 4_242;
      Result : constant Plane_Access := new Sample_Plane (0 .. Length - 1);
   begin
      for Item of Result.all loop
         State := (State * 1_103_515_245 + 12_345) mod 2 ** 31;
         Item := Natural ((State / 16) mod 2 ** Bits);
      end loop;
      return Result;
   end Noise;

   function Floor_Half (Value : Integer) return Integer is
     (if Value >= 0 then Value / 2 else -((1 - Value) / 2));

   --  T.81 Table H.1 with the arithmetic right shift of predictors 5 and 6.
   function Predict (Selection : Positive; Ra, Rb, Rc : Integer) return Integer is
     (case Selection is
         when 1 => Ra,
         when 2 => Rb,
         when 3 => Rc,
         when 4 => Ra + Rb - Rc,
         when 5 => Ra + Floor_Half (Rb - Rc),
         when 6 => Rb + Floor_Half (Ra - Rc),
         when others => (Ra + Rb) / 2);

   type Stream_Writer (Capacity : Natural) is record
      Data : Bytes (1 .. Capacity);
      Last : Natural := 0;
      Bits : Natural := 0;
      Count : Natural := 0;
   end record;
   type Writer_Access is access Stream_Writer;

   procedure Free is new Ada.Unchecked_Deallocation (Stream_Writer, Writer_Access);

   procedure Put (W : in out Stream_Writer; Item : Bytes) is
   begin
      W.Data (W.Last + 1 .. W.Last + Item'Length) := Item;
      W.Last := W.Last + Item'Length;
   end Put;

   procedure Put_Bits (W : in out Stream_Writer; Value : Natural; Length : Natural) is
   begin
      for Index in reverse 0 .. Length - 1 loop
         W.Bits := W.Bits * 2 + (Value / 2 ** Index) mod 2;
         W.Count := W.Count + 1;
         if W.Count = 8 then
            Put (W, [Jpeglib.Byte (W.Bits)]);
            if W.Bits = 16#FF# then
               Put (W, [0]);
            end if;
            W.Bits := 0;
            W.Count := 0;
         end if;
      end loop;
   end Put_Bits;

   function High (Value : Natural) return Jpeglib.Byte is (Jpeglib.Byte (Value / 256));
   function Low (Value : Natural) return Jpeglib.Byte is (Jpeglib.Byte (Value mod 256));

   --  A lossless (SOF3) stream of Width x Height samples at precision P, one component per plane, every
   --  component sampled 1 x 1 and coded in one interleaved scan with Huffman table 0: SSSS = 0 is "0",
   --  SSSS = 1 .. 16 are the six-bit codes 100000 .. 101111. With Adobe_Transform >= 0 an Adobe APP14
   --  segment with that transform follows SOI. The planes hold the samples at full precision; the
   --  point transform drops their low Pt bits (T.81 H.1.1).
   function Lossless_Stream
     (Precision : Positive;
      Width : Positive;
      Height : Positive;
      Planes : Plane_List;
      Predictor : Positive := 1;
      Point_Transform : Natural := 0;
      Adobe_Transform : Integer := -1) return Bytes_Access
   is
      Count : constant Natural := Planes'Length;
      W : Writer_Access := new Stream_Writer (Width * Height * Count * 6 + 1_024);
      Initial : constant Integer := 2 ** (Precision - Point_Transform - 1);
      Result : Bytes_Access;

      function Shifted (Plane : Positive; Column, Row : Natural) return Integer is
        (Planes (Plane) (Row * Width + Column) / 2 ** Point_Transform);
   begin
      Put (W.all, [16#FF#, 16#D8#]);
      if Adobe_Transform >= 0 then
         Put (W.all, [16#FF#, 16#EE#, 0, 14, 16#41#, 16#64#, 16#6F#, 16#62#, 16#65#, 0, 100, 0, 0, 0, 0,
                      Jpeglib.Byte (Adobe_Transform)]);
      end if;
      Put (W.all, [16#FF#, 16#C4#, 0, 36, 0, 1, 0, 0, 0, 0, 16, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
      for Symbol in 0 .. 16 loop
         Put (W.all, [Jpeglib.Byte (Symbol)]);
      end loop;
      Put (W.all, [16#FF#, 16#C3#, 0, Jpeglib.Byte (8 + 3 * Count), Jpeglib.Byte (Precision),
                   High (Height), Low (Height), High (Width), Low (Width), Jpeglib.Byte (Count)]);
      for Index in 1 .. Count loop
         Put (W.all, [Jpeglib.Byte (Index), 16#11#, 0]);
      end loop;
      Put (W.all, [16#FF#, 16#DA#, 0, Jpeglib.Byte (6 + 2 * Count), Jpeglib.Byte (Count)]);
      for Index in 1 .. Count loop
         Put (W.all, [Jpeglib.Byte (Index), 0]);
      end loop;
      Put (W.all, [Jpeglib.Byte (Predictor), 0, Jpeglib.Byte (Point_Transform)]);

      for Row in 0 .. Height - 1 loop
         for Column in 0 .. Width - 1 loop
            for Plane in 1 .. Count loop
               declare
                  Prediction : constant Integer :=
                    (if Row = 0 and then Column = 0 then Initial
                     elsif Row = 0 then Shifted (Plane, Column - 1, Row)
                     elsif Column = 0 then Shifted (Plane, Column, Row - 1)
                     else Predict
                            (Predictor,
                             Shifted (Plane, Column - 1, Row),
                             Shifted (Plane, Column, Row - 1),
                             Shifted (Plane, Column - 1, Row - 1)));
                  --  T.81 H.1.2.2: the difference modulo 2 ** 16, in -32767 .. 32768.
                  Modular : constant Natural := (Shifted (Plane, Column, Row) - Prediction) mod 2 ** 16;
                  Difference : constant Integer := (if Modular > 32_768 then Modular - 2 ** 16 else Modular);
                  Category : Natural := 0;
               begin
                  while Category < 16 and then abs Difference >= 2 ** Category loop
                     Category := Category + 1;
                  end loop;
                  if Category = 0 then
                     Put_Bits (W.all, 0, 1);
                  else
                     Put_Bits (W.all, 31 + Category, 6);
                     if Category < 16 then
                        Put_Bits
                          (W.all,
                           (if Difference > 0 then Difference else Difference + 2 ** Category - 1),
                           Category);
                     end if;
                  end if;
               end;
            end loop;
         end loop;
      end loop;
      if W.Count > 0 then
         Put_Bits (W.all, 2 ** (8 - W.Count) - 1, 8 - W.Count);
      end if;
      Put (W.all, [16#FF#, 16#D9#]);
      Result := new Bytes'(W.Data (1 .. W.Last));
      Free (W);
      return Result;
   end Lossless_Stream;

   ---------------------------------------------------------------------------------------------------
   --  Decoding helpers.

   function Constant_View (Data : Bytes_Access) return Jpeglib.Streams.Const_Byte_Array_Access is
     (Jpeglib.Streams.Const_Byte_Array_Access (Data));

   --  Decodes Data with Decode_Image into Format; Pixels is allocated here.
   procedure Decode_Image
     (Data : Bytes_Access;
      Width, Height : Positive;
      Format : Img.Pixel_Format;
      Outcome : out Jpeglib.Results.Result;
      Pixels : out Bytes_Access;
      Decode_Limits : Jpeglib.Limits.Limit_Set := Jpeglib.Limits.Default_Limits;
      Raw_Precision : JD.Raw_Precision_Policy := JD.Scale_To_Output_Precision)
   is
      Pixel : constant Natural := Natural (Img.Bytes_Per_Pixel (Format));
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      View : Img.Mutable_Image_View;
   begin
      Pixels := new Bytes (1 .. Width * Height * Pixel);
      Pixels.all := [others => 0];
      View :=
        (Descriptor =>
           (Width => Jpeglib.Image_Width (Width), Height => Jpeglib.Image_Height (Height), Format => Format,
            Stride => Jpeglib.Row_Stride (Width * Pixel), Accessible_Bytes => Jpeglib.Byte_Count (Pixels'Length)),
         Storage => Pixels);
      Jpeglib.Streams.Open (Source, Constant_View (Data));
      JD.Initialize
        (Decoder, Source'Access,
         (Output_Format => Format, Raw_Precision => Raw_Precision, others => <>),
         Decode_Limits);
      Outcome := JD.Decode_Image (Decoder, View);
   end Decode_Image;

   --  Decodes Data with Decode_Raw_Components, every component Width x Height, at the source precision
   --  (Preserve_Source_Precision), two bytes most significant first above 8 bits. Planes gets the
   --  samples, component after component.
   procedure Decode_Raw
     (Data : Bytes_Access;
      Width, Height : Positive;
      Components : Positive;
      Outcome : out Jpeglib.Results.Result;
      Planes : out Plane_List;
      Decode_Limits : Jpeglib.Limits.Limit_Set := Jpeglib.Limits.Default_Limits)
   is
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      Views : JD.Raw_Component_View_Array (1 .. Jpeglib.Component_Index (Components));
      Info : JD.Image_Info;
      Sample_Bytes : Positive;
   begin
      Jpeglib.Streams.Open (Source, Constant_View (Data));
      JD.Initialize (Decoder, Source'Access, (Raw_Precision => JD.Preserve_Source_Precision, others => <>),
                     Decode_Limits);
      Outcome := JD.Read_Header (Decoder);
      Planes := [others => null];
      if not Jpeglib.Results.Succeeded (Outcome) then
         return;
      end if;
      Info := JD.Header (Decoder);
      Sample_Bytes := (if Info.Precision <= 8 then 1 else 2);
      for View of Views loop
         View :=
           (Width => Width, Height => Height, Stride => Jpeglib.Row_Stride (Width * Sample_Bytes),
            Accessible_Bytes => Jpeglib.Byte_Count (Width * Height * Sample_Bytes),
            Storage => new Bytes'([1 .. Width * Height * Sample_Bytes => 0]));
      end loop;
      Outcome := JD.Decode_Raw_Components (Decoder, Views);
      for Index in Planes'Range loop
         declare
            View : JD.Raw_Component_View renames Views (Jpeglib.Component_Index (Index - Planes'First + 1));
            Storage : Bytes_Access := View.Storage;
         begin
            Planes (Index) := new Sample_Plane (0 .. Width * Height - 1);
            for Sample in Planes (Index)'Range loop
               Planes (Index) (Sample) :=
                 (if Sample_Bytes = 1 then Natural (Storage (Sample + 1))
                  else Natural (Storage (2 * Sample + 1)) * 256 + Natural (Storage (2 * Sample + 2)));
            end loop;
            Free (Storage);
         end;
      end loop;
   end Decode_Raw;

   --  Runs ffmpeg's mjpeg decoder, which reads Huffman lossless JPEG of any precision, on Data and
   --  returns its raw Pix_Fmt output, written to a file (Tool_Output: captured standard output loses a
   --  final line feed byte).
   function FFmpeg_Decode (Data : Bytes; Pix_Fmt : String; Label : String) return String is
      use Project_Tools.Processes;
      Status : Integer;
      Input : String (1 .. Data'Length);
      Path : constant String := Tool_Output.Scratch_Path ("lossless-decode-fix-" & Label, Pix_Fmt);
   begin
      Assert (FFmpeg /= "", "ffmpeg, the external oracle for Huffman lossless JPEG, is not on PATH");
      for Index in Data'Range loop
         Input (Index - Data'First + 1) := Character'Val (Natural (Data (Index)));
      end loop;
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
              Input => Input);
      begin
         Assert (Status = 0, Label & ": ffmpeg could not decode the stream");
         return Output;
      end;
   end FFmpeg_Decode;

   --  Plane of P-bit samples as ffmpeg decodes it: to gray (8 bits) for P <= 8, else to gray16le, every
   --  sample shifted left to the top of the output, by 8 - P or 16 - P bits.
   function FFmpeg_Gray (Plane : Sample_Plane; Precision : Positive) return String is
      Wide : constant Boolean := Precision > 8;
      Shift : constant Natural := (if Wide then 16 else 8) - Precision;
      Result : String (1 .. (if Wide then 2 else 1) * Plane'Length);
   begin
      for Index in Plane'Range loop
         declare
            Value : constant Natural := Plane (Index) * 2 ** Shift;
         begin
            if Wide then
               Result (2 * (Index - Plane'First) + 1) := Character'Val (Value mod 256);
               Result (2 * (Index - Plane'First) + 2) := Character'Val (Value / 256);
            else
               Result (Index - Plane'First + 1) := Character'Val (Value);
            end if;
         end;
      end loop;
      return Result;
   end FFmpeg_Gray;

   --  Plane with the low Point_Transform bits of every sample cleared.
   function Transformed (Plane : Sample_Plane; Point_Transform : Natural) return Sample_Plane is
      Result : Sample_Plane := Plane;
   begin
      for Item of Result loop
         Item := Item / 2 ** Point_Transform * 2 ** Point_Transform;
      end loop;
      return Result;
   end Transformed;

   ---------------------------------------------------------------------------------------------------
   --  Item 1: the reconstructed samples were a stack array of four bytes a sample, and Decode_Image and
   --  Decode_Raw_Components went through a 256-byte coefficient block a sample (4 GiB for 4096 x 4096,
   --  refused by Max_Coefficient_Bytes) and byte planes on the stack.

   Large_Side : constant := 4_096;

   --  The value of the large test picture at Column, Row: 64 x 64 tiles, most differences zero.
   function Tile (Column, Row : Natural) return Natural is ((Column / 64 * 7 + Row / 64 * 13) mod 256);

   --  A 4096 x 4096 grey picture decodes with the default limits in a task with a 1 MiB stack, through
   --  Decode_Image and through Decode_Raw_Components: 64 MiB of samples on the heap, not the stack.
   procedure Large_Grey_Image_On_Heap (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Plane : Plane_Access := new Sample_Plane (0 .. Large_Side * Large_Side - 1);
      Stream : Bytes_Access;
      Image_Outcome, Raw_Outcome : Jpeglib.Results.Result;
      Pixels : Bytes_Access;
      Raw : Plane_List (1 .. 1);
      Raised : Boolean := False;
   begin
      for Row in 0 .. Large_Side - 1 loop
         for Column in 0 .. Large_Side - 1 loop
            Plane (Row * Large_Side + Column) := Tile (Column, Row);
         end loop;
      end loop;
      Stream := Lossless_Stream (8, Large_Side, Large_Side, [1 => Plane]);
      declare
         task Worker with Storage_Size => 1_024 * 1_024;
         task body Worker is
         begin
            Decode_Image (Stream, Large_Side, Large_Side, Img.Gray_8, Image_Outcome, Pixels);
            Decode_Raw (Stream, Large_Side, Large_Side, 1, Raw_Outcome, Raw);
         exception
            when others =>
               Raised := True;
         end Worker;
      begin
         null;
      end;
      Assert (not Raised, "decoding 4096 x 4096 in a task with a 1 MiB stack raised (stack overflow)");
      Assert (Jpeglib.Results.Succeeded (Image_Outcome), "Decode_Image failed: " & Code (Image_Outcome)'Image);
      Assert (Jpeglib.Results.Succeeded (Raw_Outcome), "Decode_Raw_Components failed: " & Code (Raw_Outcome)'Image);
      for Index in Plane'Range loop
         if Natural (Pixels (Index + 1)) /= Plane (Index) or else Raw (1) (Index) /= Plane (Index) then
            Assert (False, "sample" & Index'Image & " differs");
         end if;
      end loop;
      Free (Pixels);
      Free (Stream);
      Free (Plane);
      Free (Raw);
   end Large_Grey_Image_On_Heap;

   --  Decode_Coefficients of a 512 x 512 lossless picture in a task with a 512 KiB stack: its 1 MiB of
   --  reconstructed samples is on the heap.
   procedure Coefficient_Samples_On_Heap (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Side : constant := 512;
      Plane : Plane_Access := Noise (Side * Side, 8, 3);
      Stream : Bytes_Access := Lossless_Stream (8, Side, Side, [1 => Plane], Predictor => 4);
      type Block_Access is access Jpeglib.Coefficients.DCT_Block_Array;
      procedure Free is new Ada.Unchecked_Deallocation (Jpeglib.Coefficients.DCT_Block_Array, Block_Access);
      Blocks : Block_Access := new Jpeglib.Coefficients.DCT_Block_Array (1 .. Side * Side);
      Outcome : Jpeglib.Results.Result;
      Decoded : Jpeglib.Block_Count := 0;
      Raised : Boolean := False;
   begin
      declare
         task Worker with Storage_Size => 512 * 1_024;
         task body Worker is
            Source : aliased Jpeglib.Streams.Memory_Source;
            Decoder : JD.Decoder;
         begin
            Jpeglib.Streams.Open (Source, Constant_View (Stream));
            JD.Initialize (Decoder, Source'Access);
            Outcome := JD.Decode_Coefficients (Decoder, Blocks.all, Decoded);
         exception
            when others =>
               Raised := True;
         end Worker;
      begin
         null;
      end;
      Assert (not Raised, "Decode_Coefficients in a task with a 512 KiB stack raised (stack overflow)");
      Assert (Jpeglib.Results.Succeeded (Outcome), "Decode_Coefficients failed: " & Code (Outcome)'Image);
      Assert (Natural (Decoded) = Side * Side, "one block a sample");
      for Index in Plane'Range loop
         if Blocks (Index + 1) (0) /= Jpeglib.Coefficients.Quantized_Coefficient (Plane (Index)) then
            Assert (False, "sample" & Index'Image & " differs");
         end if;
      end loop;
      Free (Blocks);
      Free (Stream);
      Free (Plane);
   end Coefficient_Samples_On_Heap;

   --  The samples are charged against Max_Allocation_Bytes (four bytes a sample here, a 64 x 64 grey
   --  picture: 16384 bytes) by every decode, Decode_Coefficients included, which did not count them; one
   --  byte less fails with Output_Limit_Exceeded. Decode_Image also charges its byte plane (4096 bytes).
   procedure Samples_Charged_To_Allocation_Limit (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Side : constant := 64;
      Plane : Plane_Access := Noise (Side * Side, 8, 5);
      Stream : Bytes_Access := Lossless_Stream (8, Side, Side, [1 => Plane]);
      Blocks : Jpeglib.Coefficients.DCT_Block_Array (1 .. Side * Side);
      Pixels : Bytes_Access;
      Outcome : Jpeglib.Results.Result;

      function Coefficients (Allowed : Jpeglib.Byte_Count) return Jpeglib.Results.Result is
         Source : aliased Jpeglib.Streams.Memory_Source;
         Decoder : JD.Decoder;
         Decoded : Jpeglib.Block_Count;
      begin
         Jpeglib.Streams.Open (Source, Constant_View (Stream));
         JD.Initialize (Decoder, Source'Access, (others => <>), (Max_Allocation_Bytes => Allowed, others => <>));
         return JD.Decode_Coefficients (Decoder, Blocks, Decoded);
      end Coefficients;
   begin
      Assert (Jpeglib.Results.Succeeded (Coefficients (Side * Side * 4)), "16384 bytes are enough");
      Outcome := Coefficients (Side * Side * 4 - 1);
      Assert (Code (Outcome) = Jpeglib.Errors.Output_Limit_Exceeded,
              "16383 bytes must fail with Output_Limit_Exceeded, got " & Code (Outcome)'Image);
      Assert (Outcome.First_Error.Context.Detail = Side * Side * 4, "the detail is the bytes needed");

      Decode_Image (Stream, Side, Side, Img.Gray_8, Outcome, Pixels,
                    (Max_Allocation_Bytes => Side * Side * 5, others => <>));
      Assert (Jpeglib.Results.Succeeded (Outcome), "20480 bytes are enough for Decode_Image: " & Code (Outcome)'Image);
      Free (Pixels);
      Decode_Image (Stream, Side, Side, Img.Gray_8, Outcome, Pixels,
                    (Max_Allocation_Bytes => Side * Side * 5 - 1, others => <>));
      Assert (Code (Outcome) = Jpeglib.Errors.Output_Limit_Exceeded,
              "20479 bytes must fail Decode_Image with Output_Limit_Exceeded, got " & Code (Outcome)'Image);
      Free (Pixels);
      Free (Stream);
      Free (Plane);
   end Samples_Charged_To_Allocation_Limit;

   --  Decode_Image of a lossless frame of more than four components (Max_Components raised) allocated each
   --  byte plane with an aggregate allocator; they are allocated and cleared on the heap, and charged to
   --  Max_Allocation_Bytes with the samples (five bytes a sample here). Six 1024 x 1024 components decode in a
   --  task with a 512 KiB stack, their first four the RGBA output; for 64 x 64, 6 x 4096 x 5 bytes are enough
   --  and one less fails with Output_Limit_Exceeded. One plane (1 MiB) is larger than that stack, so a plane
   --  on the stack overflows it. The decode itself needs between 224 and 256 KiB on x86_64 Linux (its frames
   --  hold header and table records), and more on Windows, so 256 KiB was too tight there.
   procedure Wide_Frame_Planes_On_Heap (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Side : constant := 1_024;
      Six : constant Jpeglib.Limits.Limit_Set := (Max_Components => 6, others => <>);
      Planes : Plane_List (1 .. 6);
      Stream : Bytes_Access;
      Pixels : Bytes_Access;
      Outcome : Jpeglib.Results.Result;
      Raised : Boolean := False;
      Message : Ada.Strings.Unbounded.Unbounded_String;
   begin
      for Index in Planes'Range loop
         Planes (Index) := Noise (Side * Side, 8, 60 + Index);
      end loop;
      Stream := Lossless_Stream (8, Side, Side, Planes);
      declare
         task Worker with Storage_Size => 512 * 1_024;
         task body Worker is
         begin
            Decode_Image (Stream, Side, Side, Img.RGBA_32, Outcome, Pixels, Six);
         exception
            when Error : others =>
               Raised := True;
               Message := Ada.Strings.Unbounded.To_Unbounded_String
                 (Ada.Exceptions.Exception_Information (Error));
         end Worker;
      begin
         null;
      end;
      Assert (not Raised, "six components in a task with a 512 KiB stack raised: "
              & Ada.Strings.Unbounded.To_String (Message));
      Assert (Jpeglib.Results.Succeeded (Outcome), "Decode_Image failed: " & Code (Outcome)'Image);
      for Pixel in 0 .. Side * Side - 1 loop
         for Channel in 1 .. 4 loop
            if Natural (Pixels (Pixel * 4 + Channel)) /= Planes (Channel) (Pixel) then
               Assert (False, "pixel" & Pixel'Image & " channel" & Channel'Image & " differs");
            end if;
         end loop;
      end loop;
      Free (Pixels);
      Free (Stream);
      Free (Planes);

      declare
         Small : constant := 64;
         Small_Planes : Plane_List (1 .. 6);
         Needed : constant Jpeglib.Byte_Count := 6 * Small * Small * 5;
      begin
         for Index in Small_Planes'Range loop
            Small_Planes (Index) := Noise (Small * Small, 8, 70 + Index);
         end loop;
         Stream := Lossless_Stream (8, Small, Small, Small_Planes);
         Decode_Image (Stream, Small, Small, Img.RGBA_32, Outcome, Pixels,
                       (Max_Components => 6, Max_Allocation_Bytes => Needed, others => <>));
         Assert (Jpeglib.Results.Succeeded (Outcome), "122880 bytes are enough: " & Code (Outcome)'Image);
         Free (Pixels);
         Decode_Image (Stream, Small, Small, Img.RGBA_32, Outcome, Pixels,
                       (Max_Components => 6, Max_Allocation_Bytes => Needed - 1, others => <>));
         Assert (Code (Outcome) = Jpeglib.Errors.Output_Limit_Exceeded,
                 "122879 bytes must fail with Output_Limit_Exceeded, got " & Code (Outcome)'Image);
         Free (Pixels);
         Free (Stream);
         Free (Small_Planes);
      end;
   end Wide_Frame_Planes_On_Heap;

   ---------------------------------------------------------------------------------------------------
   --  Item 2: a sample count beyond Natural raised Constraint_Error while the sample array was elaborated
   --  (outside any handler); it is now Integer_Overflow, as Decoding_Support.Lossless_Sample_Count reports
   --  a total beyond Block_Count.

   procedure Sample_Count_Overflow_Reported (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      --  A 65535 x 65535 grey lossless frame: 4,294,836,225 samples, above Natural'Last.
      Stream : Bytes_Access :=
        new Bytes'
          [16#FF#, 16#D8#,
           16#FF#, 16#C4#, 0, 20, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
           16#FF#, 16#C3#, 0, 11, 8, 16#FF#, 16#FF#, 16#FF#, 16#FF#, 1, 1, 16#11#, 0,
           16#FF#, 16#DA#, 0, 8, 1, 1, 0, 1, 0, 0,
           0, 0,
           16#FF#, 16#D9#];
      Raised_Limits : constant Jpeglib.Limits.Limit_Set :=
        (Max_Pixels => 2 ** 33, Max_MCUs => 2 ** 33, others => <>);
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array (1 .. 1);
      Decoded : Jpeglib.Block_Count;
      Outcome : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Source, Constant_View (Stream));
      JD.Initialize (Decoder, Source'Access, (others => <>), Raised_Limits);
      begin
         Outcome := JD.Decode_Coefficients (Decoder, Blocks, Decoded);
      exception
         when Constraint_Error =>
            Assert (False, "a sample count beyond Natural raised Constraint_Error");
      end;
      Assert (Code (Outcome) = Jpeglib.Errors.Integer_Overflow,
              "a sample count beyond Natural must fail with Integer_Overflow, got " & Code (Outcome)'Image);
      Assert (Outcome.First_Error.Context.Detail = 65_535 * 65_535, "the detail is the count");
      Free (Stream);
   end Sample_Count_Overflow_Reported;

   ---------------------------------------------------------------------------------------------------
   --  Item 3: every lossless precision of T.81 Table B.2, P = 2 .. 16 (only 8 and 12 were accepted).

   --  The samples a Decode_Image into Gray_8 writes for a P-bit sample: rounded to nearest,
   --  Sample x 255 / (2 ** P - 1), as Scale_To_Output_Precision rescales raw output.
   function Scaled (Sample : Natural; Precision : Positive) return Natural is
     (Natural ((Long_Long_Integer (Sample) * 255 + Long_Long_Integer ((2 ** Precision - 1) / 2))
               / Long_Long_Integer (2 ** Precision - 1)));

   procedure Every_Lossless_Precision (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Width : constant := 37;
      Height : constant := 11;
   begin
      for Precision in 2 .. 16 loop
         for Components in 1 .. 3 loop
            declare
               Predictor : constant Positive := 1 + (Precision + Components) mod 7;
               Point_Transform : constant Natural := (if Components = 2 then Precision / 3 else 0);
               Label : constant String :=
                 "P" & Precision'Image & "," & Components'Image & " components, predictor" & Predictor'Image
                 & ", Pt" & Point_Transform'Image;
               Planes : Plane_List (1 .. Components);
               Decoded : Plane_List (1 .. Components);
               Stream : Bytes_Access;
               Outcome : Jpeglib.Results.Result;
               Pixels : Bytes_Access;
               Source : aliased Jpeglib.Streams.Memory_Source;
               Decoder : JD.Decoder;
            begin
               for Index in Planes'Range loop
                  Planes (Index) := Noise (Width * Height, Precision, Precision * 10 + Index);
               end loop;
               Stream := Lossless_Stream (Precision, Width, Height, Planes, Predictor, Point_Transform);

               Jpeglib.Streams.Open (Source, Constant_View (Stream));
               JD.Initialize (Decoder, Source'Access);
               Outcome := JD.Read_Header (Decoder);
               Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": header refused: " & Code (Outcome)'Image);
               Assert (JD.Header (Decoder).Precision = Jpeglib.Sample_Precision (Precision), Label & ": precision");

               Decode_Raw (Stream, Width, Height, Components, Outcome, Decoded);
               Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": raw decode failed: " & Code (Outcome)'Image);
               for Index in Planes'Range loop
                  Assert (Decoded (Index).all = Transformed (Planes (Index).all, Point_Transform),
                          Label & ": raw samples of component" & Index'Image);
               end loop;

               if Components = 1 then
                  --  Decode_Image rescales to 8 bits whatever the raw precision policy says.
                  for Policy in JD.Raw_Precision_Policy loop
                     Decode_Image
                       (Stream, Width, Height, Img.Gray_8, Outcome, Pixels, Raw_Precision => Policy);
                     Assert (Jpeglib.Results.Succeeded (Outcome),
                             Label & ": image decode under " & Policy'Image & ": " & Code (Outcome)'Image);
                     for Index in Planes (1)'Range loop
                        Assert (Natural (Pixels (Index + 1)) = Scaled (Planes (1) (Index), Precision),
                                Label & ": Gray_8 sample" & Index'Image & " under " & Policy'Image);
                     end loop;
                     Free (Pixels);
                  end loop;
               end if;

               if Components = 1 then
                  Assert
                    (FFmpeg_Decode (Stream.all, (if Precision > 8 then "gray16le" else "gray"), Label)
                     = FFmpeg_Gray (Planes (1).all, Precision),
                          Label & ": ffmpeg decodes other samples");
               end if;
               Free (Stream);
               Free (Planes);
               Free (Decoded);
            end;
         end loop;
      end loop;
   end Every_Lossless_Precision;

   --  T.81 H.1.2.2, Table H.2: at P = 16 the difference 32768 (also -32768, the same modulo 2 ** 16) is
   --  SSSS = 16 with no extra bits. Samples alternating between 0, 32768 and 65535 with predictor 1 code
   --  it. ffmpeg is no oracle here: its decoder reads 16 extra bits after SSSS = 16 (get_xbits in
   --  mjpeg_decode_dc), so it decodes this stream to other samples; the reference is Table H.2.
   procedure Sixteen_Bit_Difference_32768 (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Width : constant := 6;
      Height : constant := 3;
      Plane : Plane_Access :=
        new Sample_Plane'[0, 32_768, 0, 65_535, 32_767, 65_535,
                          32_768, 0, 32_768, 0, 1, 32_769,
                          65_535, 32_767, 65_535, 0, 32_768, 0];
      Stream : Bytes_Access := Lossless_Stream (16, Width, Height, [1 => Plane]);
      Outcome : Jpeglib.Results.Result;
      Decoded : Plane_List (1 .. 1);
   begin
      Decode_Raw (Stream, Width, Height, 1, Outcome, Decoded);
      Assert (Jpeglib.Results.Succeeded (Outcome), "16-bit decode failed: " & Code (Outcome)'Image);
      Assert (Decoded (1).all = Plane.all, "16-bit samples with differences of 32768");
      Free (Decoded);
      Free (Stream);
      Free (Plane);
   end Sixteen_Bit_Difference_32768;

   --  T.81 Table B.3: a lossless scan's point transform is 0 .. 15; at P = 16 the values 14 and 15 were
   --  refused (Al was capped at 13, the progressive limit), and Pt >= P is still refused.
   procedure Point_Transform_Up_To_15 (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Width : constant := 9;
      Height : constant := 4;
      Plane : Plane_Access := Noise (Width * Height, 16, 77);
      Outcome : Jpeglib.Results.Result;
      Decoded : Plane_List (1 .. 1);
   begin
      for Point_Transform in 13 .. 15 loop
         declare
            Stream : Bytes_Access :=
              Lossless_Stream (16, Width, Height, [1 => Plane], Predictor => 7, Point_Transform => Point_Transform);
            Expected : constant Sample_Plane := Transformed (Plane.all, Point_Transform);
         begin
            Assert (FFmpeg_Decode (Stream.all, "gray16le", "Pt" & Point_Transform'Image) = FFmpeg_Gray (Expected, 16),
                    "ffmpeg decodes other samples at Pt" & Point_Transform'Image);
            Decode_Raw (Stream, Width, Height, 1, Outcome, Decoded);
            Assert (Jpeglib.Results.Succeeded (Outcome),
                    "Pt" & Point_Transform'Image & " refused: " & Code (Outcome)'Image);
            Assert (Decoded (1).all = Expected, "Pt" & Point_Transform'Image & " samples");
            Free (Decoded);
            Free (Stream);
         end;
      end loop;

      declare
         Small : Plane_Access := Noise (Width * Height, 4, 78);
         Stream : Bytes_Access := Lossless_Stream (4, Width, Height, [1 => Small], Point_Transform => 3);
      begin
         --  Make the point transform equal to P = 4: the last SOS byte before the entropy data.
         for Index in Stream'First .. Stream'Last - 1 loop
            if Stream (Index) = 16#FF# and then Stream (Index + 1) = 16#DA# then
               Stream (Index + 9) := 4;
               exit;
            end if;
         end loop;
         Decode_Raw (Stream, Width, Height, 1, Outcome, Decoded);
         Assert (Code (Outcome) = Jpeglib.Errors.Scan_Invalid_Definition,
                 "Pt = P must be refused with Scan_Invalid_Definition, got " & Code (Outcome)'Image);
         Free (Decoded);
         Free (Stream);
         Free (Small);
      end;
      Free (Plane);
   end Point_Transform_Up_To_15;

   ---------------------------------------------------------------------------------------------------
   --  Item 4: a four-component lossless frame under an Adobe APP14 transform 2 is YCCK; CMYK_32 output
   --  converts it to CMYK as the DCT path does (libjpeg's ycck_cmyk_convert), YCCK_32 output keeps the
   --  coded samples.

   procedure YCCK_Converted_Like_DCT (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Width : constant := 7;
      Height : constant := 5;
      Planes : Plane_List (1 .. 4);
      Stream : Bytes_Access;
      Outcome : Jpeglib.Results.Result;
      Pixels : Bytes_Access;
      Expected : aliased Bytes := [1 .. Width * Height * 4 => 0];
      Expected_View : Img.Mutable_Image_View :=
        (Descriptor =>
           (Width => Width, Height => Height, Format => Img.CMYK_32, Stride => Width * 4,
            Accessible_Bytes => Width * Height * 4),
         Storage => Expected'Unchecked_Access);
   begin
      for Index in Planes'Range loop
         Planes (Index) := Noise (Width * Height, 8, 90 + Index);
      end loop;
      Stream := Lossless_Stream (8, Width, Height, Planes, Predictor => 1, Adobe_Transform => 2);
      for Row in 0 .. Height - 1 loop
         for Column in 0 .. Width - 1 loop
            declare
               Index : constant Natural := Row * Width + Column;
            begin
               Jpeglib.Internal.Colors.Write_YCCK
                 (Expected_View, Column, Row, Jpeglib.Byte (Planes (1) (Index)), Jpeglib.Byte (Planes (2) (Index)),
                  Jpeglib.Byte (Planes (3) (Index)), Jpeglib.Byte (Planes (4) (Index)));
            end;
         end loop;
      end loop;

      Decode_Image (Stream, Width, Height, Img.CMYK_32, Outcome, Pixels);
      Assert (Jpeglib.Results.Succeeded (Outcome), "CMYK_32 decode failed: " & Code (Outcome)'Image);
      Assert (Pixels.all = Expected, "lossless YCCK must convert to CMYK as the DCT path converts it");
      --  Y = 255, Cb = Cr = 128 is white RGB, so C = M = Y = 0; K is kept.
      Free (Pixels);

      Decode_Image (Stream, Width, Height, Img.YCCK_32, Outcome, Pixels);
      Assert (Jpeglib.Results.Succeeded (Outcome), "YCCK_32 decode failed: " & Code (Outcome)'Image);
      for Index in 0 .. Width * Height - 1 loop
         for Channel in 1 .. 4 loop
            Assert (Natural (Pixels (Index * 4 + Channel)) = Planes (Channel) (Index), "YCCK_32 keeps the samples");
         end loop;
      end loop;
      Free (Pixels);
      Free (Stream);
      Free (Planes);
   end YCCK_Converted_Like_DCT;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Large_Grey_Image_On_Heap'Access, "lossless_decode_fix.large_grey_image_on_heap");
      Register_Routine (T, Coefficient_Samples_On_Heap'Access, "lossless_decode_fix.coefficient_samples_on_heap");
      Register_Routine
        (T, Samples_Charged_To_Allocation_Limit'Access, "lossless_decode_fix.samples_charged_to_allocation_limit");
      Register_Routine (T, Sample_Count_Overflow_Reported'Access, "lossless_decode_fix.sample_count_overflow_reported");
      Register_Routine (T, Every_Lossless_Precision'Access, "lossless_decode_fix.every_lossless_precision");
      Register_Routine (T, Sixteen_Bit_Difference_32768'Access, "lossless_decode_fix.sixteen_bit_difference_32768");
      Register_Routine (T, Point_Transform_Up_To_15'Access, "lossless_decode_fix.point_transform_up_to_15");
      Register_Routine (T, YCCK_Converted_Like_DCT'Access, "lossless_decode_fix.ycck_converted_like_dct");
      Register_Routine (T, Wide_Frame_Planes_On_Heap'Access, "lossless_decode_fix.wide_frame_planes_on_heap");
   end Register_Tests;
end Jpeglib_Testing.Test_Lossless_Decode_Fixes;
