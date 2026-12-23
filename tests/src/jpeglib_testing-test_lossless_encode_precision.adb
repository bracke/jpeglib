with Ada.Unchecked_Deallocation;
with AUnit.Assertions;
with Jpeglib.Decoding;
with Jpeglib.Encoding;
with Jpeglib.Errors;
with Jpeglib.Images;
with Jpeglib.Results;
with Jpeglib.Streams;
with Jpeglib_Testing.Tool_Output;
with Project_Tools.Processes;

package body Jpeglib_Testing.Test_Lossless_Encode_Precision is
   use AUnit.Assertions;
   use type Jpeglib.Byte;
   use type Jpeglib.Errors.Error_Code;
   use type Jpeglib.Sample_Precision;
   use type Jpeglib.Frame_Mode;
   use type Jpeglib.Entropy_Mode;
   use type Jpeglib.Component_Count;
   use type Jpeglib.Destination_Offset;
   use type Jpeglib.Encoding.Encoder_State;
   use type Jpeglib.Encoding.Encoding_Mode;
   use type Jpeglib.Streams.Byte_Array;

   package JD renames Jpeglib.Decoding;
   package JE renames Jpeglib.Encoding;

   subtype Bytes is Jpeglib.Streams.Byte_Array;
   subtype Bytes_Access is Jpeglib.Streams.Byte_Array_Access;

   procedure Free is new Ada.Unchecked_Deallocation (Bytes, Bytes_Access);

   FFmpeg : constant String := Project_Tools.Processes.Locate_Command ("ffmpeg");

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("lossless encoding at every precision");
   end Name;

   function Code (Item : Jpeglib.Results.Result) return Jpeglib.Errors.Error_Code is
     (if Jpeglib.Results.Succeeded (Item) then Jpeglib.Errors.No_Error else Item.First_Error.Code);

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

   --  Deterministic noise in 0 .. 2 ** Bits - 1, with the extremes 0 and 2 ** Bits - 1 at the start.
   function Noise (Length : Positive; Bits : Positive; Seed : Natural) return Plane_Access is
      State : Long_Long_Integer := Long_Long_Integer (Seed) + 7_331;
      Result : constant Plane_Access := new Sample_Plane (0 .. Length - 1);
   begin
      for Item of Result.all loop
         State := (State * 1_103_515_245 + 12_345) mod 2 ** 31;
         Item := Natural ((State / 16) mod 2 ** Bits);
      end loop;
      Result (0) := 2 ** Bits - 1;
      if Length > 1 then
         Result (1) := 0;
      end if;
      return Result;
   end Noise;

   --  Plane with the low Point_Transform bits of every sample cleared, as a decoder reconstructs it.
   function Transformed (Plane : Sample_Plane; Point_Transform : Natural) return Sample_Plane is
      Result : Sample_Plane := Plane;
   begin
      for Item of Result loop
         Item := Item / 2 ** Point_Transform * 2 ** Point_Transform;
      end loop;
      return Result;
   end Transformed;

   type Coding is (Huffman_Coding, Arithmetic_Coding);

   function Mode_Of (Kind : Coding) return JE.Encoding_Mode is
     (case Kind is
         when Huffman_Coding => JE.Lossless_Huffman,
         when Arithmetic_Coding => JE.Arithmetic_Lossless);

   --  Views of Planes, two bytes a sample in Byte_Order, each row followed by two padding bytes.
   function Views
     (Planes : Plane_List;
      Width, Height : Positive;
      Byte_Order : JE.Raw_Sample_Byte_Order) return JE.Raw_Component_View_Array
   is
      Stride : constant Positive := Width * 2 + 2;
      Result : JE.Raw_Component_View_Array (1 .. Jpeglib.Component_Index (Planes'Length));
   begin
      for Index in Result'Range loop
         declare
            Plane : Sample_Plane renames Planes (Planes'First + Natural (Index) - 1).all;
            Storage : constant Bytes_Access := new Bytes'[1 .. Stride * Height => 16#5A#];
         begin
            for Row in 0 .. Height - 1 loop
               for Column in 0 .. Width - 1 loop
                  declare
                     Value : constant Natural := Plane (Row * Width + Column);
                     High : constant Jpeglib.Byte := Jpeglib.Byte (Value / 256 mod 256);
                     Low : constant Jpeglib.Byte := Jpeglib.Byte (Value mod 256);
                     At_Byte : constant Positive := Row * Stride + Column * 2 + 1;
                  begin
                     case Byte_Order is
                        when JE.Most_Significant_Byte_First =>
                           Storage (At_Byte .. At_Byte + 1) := [High, Low];
                        when JE.Least_Significant_Byte_First =>
                           Storage (At_Byte .. At_Byte + 1) := [Low, High];
                     end case;
                  end;
               end loop;
            end loop;
            Result (Index) :=
              (Width => Width, Height => Height, Stride => Jpeglib.Row_Stride (Stride),
               Accessible_Bytes => Jpeglib.Byte_Count (Stride * Height), Storage => Storage);
         end;
      end loop;
      return Result;
   end Views;

   procedure Free (Items : in out JE.Raw_Component_View_Array) is
   begin
      for Item of Items loop
         Free (Item.Storage);
      end loop;
   end Free;

   --  Encodes Planes with Encode_Raw_Lossless; Stream gets the bytes written (also after a failure),
   --  State the encoder's state afterwards.
   procedure Encode
     (Planes : Plane_List;
      Width, Height : Positive;
      Precision : Positive;
      Kind : Coding;
      Outcome : out Jpeglib.Results.Result;
      Stream : out Bytes_Access;
      State : out JE.Encoder_State;
      Predictor : Positive := 1;
      Point_Transform : Natural := 0;
      Restart : Natural := 0;
      Byte_Order : JE.Raw_Sample_Byte_Order := JE.Most_Significant_Byte_First;
      Mode : JE.Encoding_Mode := JE.Sequential_DCT)
   is
      Storage : Bytes_Access := new Bytes'[1 .. Width * Height * Planes'Length * 6 + 4_096 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Coder : JE.Encoder;
      Input : JE.Raw_Component_View_Array := Views (Planes, Width, Height, Byte_Order);
   begin
      Jpeglib.Streams.Open (Target, Storage);
      JE.Initialize
        (Coder, Target'Access,
         (Mode => (if Mode = JE.Sequential_DCT then Mode_Of (Kind) else Mode),
          Lossless_Predictor => Jpeglib.Lossless_Predictor_Selection (Predictor),
          Lossless_Point_Transform => Jpeglib.Lossless_Point_Transform_Value (Point_Transform),
          Restart => Jpeglib.Restart_Interval (Restart),
          others => <>));
      Outcome := JE.Encode_Raw_Lossless (Coder, Input, Jpeglib.Sample_Precision (Precision), Byte_Order);
      State := JE.State (Coder);
      Stream := new Bytes'(Storage (1 .. Natural (Jpeglib.Streams.Offset (Target))));
      Free (Storage);
      Free (Input);
   end Encode;

   --  Decodes Data with Decode_Raw_Components at the source precision; Planes gets the samples.
   procedure Decode_Raw
     (Data : Bytes_Access;
      Width, Height : Positive;
      Outcome : out Jpeglib.Results.Result;
      Info : out JD.Image_Info;
      Planes : out Plane_List)
   is
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      Views : JD.Raw_Component_View_Array (1 .. Jpeglib.Component_Index (Planes'Length));
      Sample_Bytes : Positive;
   begin
      Planes := [others => null];
      Jpeglib.Streams.Open (Source, Jpeglib.Streams.Const_Byte_Array_Access (Data));
      JD.Initialize (Decoder, Source'Access, (Raw_Precision => JD.Preserve_Source_Precision, others => <>));
      Outcome := JD.Read_Header (Decoder);
      if not Jpeglib.Results.Succeeded (Outcome) then
         return;
      end if;
      Info := JD.Header (Decoder);
      if Natural (Info.Components) /= Planes'Length then
         Outcome := Jpeglib.Results.Failure (Jpeglib.Errors.Frame_Invalid_Definition);
         return;
      end if;
      Sample_Bytes := (if Info.Precision <= 8 then 1 else 2);
      for View of Views loop
         View :=
           (Width => Width, Height => Height, Stride => Jpeglib.Row_Stride (Width * Sample_Bytes),
            Accessible_Bytes => Jpeglib.Byte_Count (Width * Height * Sample_Bytes),
            Storage => new Bytes'[1 .. Width * Height * Sample_Bytes => 0]);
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

   --  ffmpeg's mjpeg decoder output for Data in Pix_Fmt, through a file (Tool_Output).
   function FFmpeg_Decode (Data : Bytes; Pix_Fmt : String; Label : String) return String is
      use Project_Tools.Processes;
      Status : Integer;
      Input : String (1 .. Data'Length);
      Path : constant String := Tool_Output.Scratch_Path ("lossless-encode-" & Label, Pix_Fmt);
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

   --  Plane of P-bit samples as ffmpeg decodes it: gray (8 bits) for P <= 8, else gray16le, every sample
   --  shifted to the top of the output, by 8 - P or 16 - P bits.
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

   --  The byte offset just after the SOS segment of Data, or 0.
   function Entropy_Start (Data : Bytes) return Natural is
   begin
      for Index in Data'First .. Data'Last - 3 loop
         if Data (Index) = 16#FF# and then Data (Index + 1) = 16#DA# then
            return Index + 2 + Natural (Data (Index + 2)) * 256 + Natural (Data (Index + 3));
         end if;
      end loop;
      return 0;
   end Entropy_Start;

   --  Encodes and decodes one case and compares the samples; Label names the case.
   procedure Round_Trip
     (Precision : Positive;
      Kind : Coding;
      Components : Positive;
      Predictor : Positive;
      Point_Transform : Natural;
      Restart_Rows : Natural;
      Byte_Order : JE.Raw_Sample_Byte_Order;
      Seed : Natural)
   is
      Width : constant := 13;
      Height : constant := 9;
      Label : constant String :=
        "P" & Precision'Image & " " & Kind'Image & "," & Components'Image & " components, predictor"
        & Predictor'Image & ", Pt" & Point_Transform'Image & ", restart rows" & Restart_Rows'Image & ", "
        & Byte_Order'Image;
      Planes : Plane_List (1 .. Components);
      Decoded : Plane_List (1 .. Components);
      Stream : Bytes_Access;
      Outcome : Jpeglib.Results.Result;
      State : JE.Encoder_State;
      Info : JD.Image_Info;
   begin
      for Index in Planes'Range loop
         Planes (Index) := Noise (Width * Height, Precision, Seed + Index);
      end loop;
      Encode
        (Planes, Width, Height, Precision, Kind, Outcome, Stream, State, Predictor, Point_Transform,
         Restart_Rows * Width, Byte_Order);
      Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": encode failed: " & Code (Outcome)'Image);
      Assert (State = JE.Completed, Label & ": encoder not Completed");

      Decode_Raw (Stream, Width, Height, Outcome, Info, Decoded);
      Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": decode failed: " & Code (Outcome)'Image);
      Assert (Info.Precision = Jpeglib.Sample_Precision (Precision), Label & ": frame precision");
      Assert (Info.Mode = Jpeglib.Lossless, Label & ": lossless frame");
      Assert (Info.Entropy = (if Kind = Huffman_Coding then Jpeglib.Huffman else Jpeglib.Arithmetic),
              Label & ": entropy coding");
      Assert (Info.Components = Jpeglib.Component_Count (Components), Label & ": components");
      Assert (Natural (Info.Lossless_Predictor) = Predictor, Label & ": predictor");
      Assert (Natural (Info.Lossless_Point_Transform) = Point_Transform, Label & ": point transform");
      Assert (Natural (Info.Restart) = Restart_Rows * Width, Label & ": restart interval");
      for Index in Planes'Range loop
         Assert (Decoded (Index).all = Transformed (Planes (Index).all, Point_Transform),
                 Label & ": samples of component" & Index'Image);
      end loop;
      Free (Stream);
      Free (Planes);
      Free (Decoded);
   end Round_Trip;

   ---------------------------------------------------------------------------------------------------
   --  Every precision P = 2 .. 16, both codings, every predictor with one to four components and restart
   --  intervals of one or two rows, and every point transform 0 .. P - 1, round-tripped through jpeglib's
   --  decoder (which reads Table B.2's precisions, T.81 H.1.2.1 predictions and Table H.2 categories).

   procedure Every_Precision_Round_Trip (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      for Precision in 2 .. 16 loop
         for Kind in Coding loop
            for Predictor in 1 .. 7 loop
               Round_Trip
                 (Precision, Kind,
                  Components => 1 + (Precision + Predictor) mod 4,
                  Predictor => Predictor,
                  Point_Transform => (Precision + Predictor) mod 3 mod Precision,
                  Restart_Rows => (Precision + 2 * Predictor) mod 3,
                  Byte_Order =>
                    (if Predictor mod 2 = 0 then JE.Most_Significant_Byte_First else JE.Least_Significant_Byte_First),
                  Seed => Precision * 100 + Predictor * 10);
            end loop;
            for Point_Transform in 0 .. Precision - 1 loop
               Round_Trip
                 (Precision, Kind,
                  Components => 1 + Point_Transform mod 2,
                  Predictor => 1 + Point_Transform mod 7,
                  Point_Transform => Point_Transform,
                  Restart_Rows => Point_Transform mod 2,
                  Byte_Order => JE.Most_Significant_Byte_First,
                  Seed => Precision * 1_000 + Point_Transform);
            end loop;
         end loop;
      end loop;
   end Every_Precision_Round_Trip;

   ---------------------------------------------------------------------------------------------------
   --  ffmpeg (an independent decoder of Huffman lossless JPEG at any precision) decodes the Huffman streams
   --  of every P /= 8, every predictor, with point transforms and restarts, to the same samples. ffmpeg
   --  reads 16 extra bits after SSSS = 16, which T.81 Table H.2 forbids, so no case may code the
   --  difference 32768: below P = 16 no difference reaches it (|d| < 2 ** P), and at P = 16 the samples
   --  are kept below 2 ** 15, which bounds every prediction and difference below 2 ** 15 too.

   procedure Huffman_Streams_Decoded_By_FFmpeg (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Width : constant := 21;
      Height : constant := 10;
   begin
      for Precision in 2 .. 16 loop
         if Precision /= 8 then
            for Predictor in 1 .. 7 loop
               declare
                  Point_Transform : constant Natural := (Precision + Predictor) mod 4 mod (Precision - 1);
                  Restart : constant Natural := (Predictor mod 3) * Width;
                  Label : constant String :=
                    "P" & Precision'Image & " predictor" & Predictor'Image & " Pt" & Point_Transform'Image
                    & " restart" & Restart'Image;
                  Planes : Plane_List (1 .. 1) :=
                    [1 => Noise (Width * Height, Natural'Min (Precision, 15), Precision * 7 + Predictor)];
                  Stream : Bytes_Access;
                  Outcome : Jpeglib.Results.Result;
                  State : JE.Encoder_State;
               begin
                  Encode
                    (Planes, Width, Height, Precision, Huffman_Coding, Outcome, Stream, State, Predictor,
                     Point_Transform, Restart);
                  Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": encode failed: " & Code (Outcome)'Image);
                  Assert
                    (FFmpeg_Decode (Stream.all, (if Precision > 8 then "gray16le" else "gray"), Label)
                     = FFmpeg_Gray (Transformed (Planes (1).all, Point_Transform), Precision),
                     Label & ": ffmpeg decodes other samples");
                  Free (Stream);
                  Free (Planes);
               end;
            end loop;
         end if;
      end loop;
   end Huffman_Streams_Decoded_By_FFmpeg;

   ---------------------------------------------------------------------------------------------------
   --  T.81 H.1.2.2, Table H.2: at P = 16 the difference 32768 is SSSS = 16 and "no extra bits are
   --  appended". Samples alternating 0 and 32768 with predictor 1 code it for every sample (the first is
   --  predicted by 2 ** 15): the Huffman table then holds category 16 with a one-bit code, so 32 samples
   --  take 32 bits, 4 bytes of entropy-coded data (plus any stuffed zero bytes), where 16 extra bits
   --  each would take 68 bytes. Both codings round-trip it, and a picture mixing 32768 with other
   --  differences too.

   procedure Difference_32768_Without_Extra_Bits (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Width : constant := 32;
      Alternating : Plane_List (1 .. 1) := [1 => new Sample_Plane (0 .. Width - 1)];
      Mixed : Plane_List (1 .. 1) :=
        [1 => new Sample_Plane'[0, 32_768, 0, 65_535, 32_767, 65_535,
                                32_768, 0, 32_768, 0, 1, 32_769,
                                65_535, 32_767, 65_535, 0, 32_768, 0]];
      Stream : Bytes_Access;
      Outcome : Jpeglib.Results.Result;
      State : JE.Encoder_State;
      Info : JD.Image_Info;
      Decoded : Plane_List (1 .. 1);
   begin
      for Index in Alternating (1)'Range loop
         Alternating (1) (Index) := (if Index mod 2 = 0 then 0 else 32_768);
      end loop;

      Encode (Alternating, Width, 1, 16, Huffman_Coding, Outcome, Stream, State);
      Assert (Jpeglib.Results.Succeeded (Outcome), "alternating: encode failed: " & Code (Outcome)'Image);
      declare
         First : constant Natural := Entropy_Start (Stream.all);
         Entropy_Bytes : Natural := 0;
      begin
         Assert (First > 0, "alternating: no SOS segment");
         for Index in First .. Stream'Last - 2 loop
            if not (Stream (Index) = 0 and then Index > First and then Stream (Index - 1) = 16#FF#) then
               Entropy_Bytes := Entropy_Bytes + 1;
            end if;
         end loop;
         Assert (Stream (Stream'Last - 1 .. Stream'Last) = [16#FF#, 16#D9#], "alternating: EOI ends the stream");
         Assert (Entropy_Bytes = 4,
                 "alternating: 32 differences of 32768 must take one bit each, 4 bytes, not" & Entropy_Bytes'Image);
      end;
      Decode_Raw (Stream, Width, 1, Outcome, Info, Decoded);
      Assert (Jpeglib.Results.Succeeded (Outcome), "alternating: decode failed: " & Code (Outcome)'Image);
      Assert (Decoded (1).all = Alternating (1).all, "alternating: samples");
      Free (Decoded);
      Free (Stream);

      for Kind in Coding loop
         for Restart_Rows in 0 .. 1 loop
            Encode (Mixed, 6, 3, 16, Kind, Outcome, Stream, State, Restart => Restart_Rows * 6);
            Assert (Jpeglib.Results.Succeeded (Outcome), Kind'Image & ": mixed encode failed: " & Code (Outcome)'Image);
            Decode_Raw (Stream, 6, 3, Outcome, Info, Decoded);
            Assert (Jpeglib.Results.Succeeded (Outcome), Kind'Image & ": mixed decode failed: " & Code (Outcome)'Image);
            Assert (Decoded (1).all = Mixed (1).all, Kind'Image & ": mixed samples with differences of 32768");
            Free (Decoded);
            Free (Stream);
         end loop;
      end loop;
      Free (Alternating);
      Free (Mixed);
   end Difference_32768_Without_Extra_Bits;

   ---------------------------------------------------------------------------------------------------
   --  A sample above 2 ** P - 1 is refused with Coefficient_Invalid_Encoding (the sample as detail) before
   --  anything is written, in either byte order, not clamped or masked; 2 ** P - 1 itself is accepted.
   --  Other invalid requests fail with their own codes, also before anything is written.

   procedure Out_Of_Range_Samples_Refused (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Width : constant := 5;
      Height : constant := 4;
      Stream : Bytes_Access;
      Outcome : Jpeglib.Results.Result;
      State : JE.Encoder_State;

      procedure Expect_Refusal
        (Planes : Plane_List;
         Precision : Positive;
         Expected : Jpeglib.Errors.Error_Code;
         Label : String;
         Kind : Coding := Huffman_Coding;
         Point_Transform : Natural := 0;
         Restart : Natural := 0;
         Byte_Order : JE.Raw_Sample_Byte_Order := JE.Most_Significant_Byte_First;
         Mode : JE.Encoding_Mode := JE.Sequential_DCT) is
      begin
         Encode
           (Planes, Width, Height, Precision, Kind, Outcome, Stream, State,
            Point_Transform => Point_Transform, Restart => Restart, Byte_Order => Byte_Order, Mode => Mode);
         Assert (Code (Outcome) = Expected,
                 Label & ": expected " & Expected'Image & ", got " & Code (Outcome)'Image);
         Assert (State = JE.Failed, Label & ": the encoder must be Failed");
         Assert (Stream'Length = 0, Label & ": nothing may be written, got" & Stream'Length'Image & " bytes");
         Free (Stream);
      end Expect_Refusal;
   begin
      for Precision in 2 .. 15 loop
         for Kind in Coding loop
            for Byte_Order in JE.Raw_Sample_Byte_Order loop
               declare
                  Label : constant String := "P" & Precision'Image & " " & Kind'Image & " " & Byte_Order'Image;
                  Planes : Plane_List (1 .. 3) :=
                    [Noise (Width * Height, Precision, 1), Noise (Width * Height, Precision, 2),
                     Noise (Width * Height, Precision, 3)];
               begin
                  Encode (Planes, Width, Height, Precision, Kind, Outcome, Stream, State, Byte_Order => Byte_Order);
                  Assert (Jpeglib.Results.Succeeded (Outcome),
                          Label & ": samples up to 2 ** P - 1 refused: " & Code (Outcome)'Image);
                  Free (Stream);

                  Planes (2) (Width * Height - 1) := 2 ** Precision;
                  Expect_Refusal
                    (Planes, Precision, Jpeglib.Errors.Coefficient_Invalid_Encoding, Label & ", sample 2 ** P",
                     Kind => Kind, Byte_Order => Byte_Order);
                  Assert (Outcome.First_Error.Context.Detail = 2 ** Precision, Label & ": the detail is the sample");
                  Planes (2) (Width * Height - 1) := 65_535;
                  Expect_Refusal
                    (Planes, Precision, Jpeglib.Errors.Coefficient_Invalid_Encoding, Label & ", sample 65535",
                     Kind => Kind, Byte_Order => Byte_Order);
                  Free (Planes);
               end;
            end loop;
         end loop;
      end loop;

      declare
         Planes : Plane_List (1 .. 1) := [1 => Noise (Width * Height, 10, 4)];
         Five : constant Plane_List (1 .. 5) := [others => Planes (1)];
      begin
         Expect_Refusal (Planes, 10, Jpeglib.Errors.Scan_Invalid_Definition, "Pt = P", Point_Transform => 10);
         Expect_Refusal (Planes, 10, Jpeglib.Errors.Scan_Invalid_Definition, "Pt > P", Point_Transform => 15);
         Expect_Refusal (Planes, 10, Jpeglib.Errors.Restart_Invalid_State, "restart of 1.5 rows", Restart => 7);
         Expect_Refusal (Five, 10, Jpeglib.Errors.Frame_Invalid_Definition, "five components");
         Expect_Refusal
           (Planes, 10, Jpeglib.Errors.Unsupported_Feature, "DCT mode", Mode => JE.Arithmetic_Sequential_DCT);
         Expect_Refusal
           (Planes, 10, Jpeglib.Errors.Unsupported_Feature, "hierarchical lossless mode",
            Mode => JE.Hierarchical_Lossless_Huffman);
         Free (Planes);
      end;

      --  Encode_Image codes 8-bit samples: a point transform of 8 or more leaves no bit (T.81 A.4).
      declare
         Pixels : constant Jpeglib.Streams.Const_Byte_Array_Access := new Bytes'[1 .. 16 => 7];
         Storage : Bytes_Access := new Bytes'[1 .. 4_096 => 0];
         Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
         Coder : JE.Encoder;
      begin
         for Kind in Coding loop
            Jpeglib.Streams.Open (Target, Storage);
            JE.Initialize (Coder, Target'Access, (Mode => Mode_Of (Kind), Lossless_Point_Transform => 8, others => <>));
            Outcome :=
              JE.Encode_Image
                (Coder,
                 (Descriptor =>
                    (Width => 4, Height => 4, Format => Jpeglib.Images.Gray_8, Stride => 4, Accessible_Bytes => 16),
                  Storage => Pixels));
            Assert (Code (Outcome) = Jpeglib.Errors.Scan_Invalid_Definition,
                    Kind'Image & ": Encode_Image with Pt = 8 must fail with Scan_Invalid_Definition, got "
                    & Code (Outcome)'Image);
            Assert (Jpeglib.Streams.Offset (Target) = 0, Kind'Image & ": Encode_Image with Pt = 8 wrote bytes");
         end loop;
         Free (Storage);
      end;
   end Out_Of_Range_Samples_Refused;

   --  The lossless scan writer kept its two rows of differences on the stack, components x width x 4 bytes
   --  each: 1 MiB each for 65535 columns of four components. A 65535 x 2 image of four components encodes,
   --  Huffman and arithmetic, through Encode_Raw_Lossless and (8-bit CMYK) Encode_Image, in a task with a
   --  256 KiB stack, and decodes to its samples.
   procedure Wide_Rows_On_Heap (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Width : constant := 65_535;
      Height : constant := 2;
      Planes : Plane_List (1 .. 4);
      CMYK : Bytes_Access := new Bytes (1 .. Width * Height * 4);
   begin
      for Index in Planes'Range loop
         Planes (Index) := Noise (Width * Height, 8, 40 + Index);
      end loop;
      for Pixel in 0 .. Width * Height - 1 loop
         for Index in Planes'Range loop
            CMYK (Pixel * 4 + Index) := Jpeglib.Byte (Planes (Index) (Pixel));
         end loop;
      end loop;

      for Kind in Coding loop
         for Through_Image in Boolean loop
            declare
               Label : constant String := Kind'Image & (if Through_Image then " Encode_Image" else " raw");
               Stream : Bytes_Access;
               Outcome : Jpeglib.Results.Result := Jpeglib.Results.Success;
               State : JE.Encoder_State;
               Raised : Boolean := False;
               Decoded : Plane_List (1 .. 4);
               Info : JD.Image_Info;
            begin
               declare
                  task Worker with Storage_Size => 256 * 1_024;
                  task body Worker is
                  begin
                     if Through_Image then
                        declare
                           Storage : Bytes_Access := new Bytes (1 .. Width * Height * 8 + 65_536);
                           Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
                           Coder : JE.Encoder;
                        begin
                           Jpeglib.Streams.Open (Target, Storage);
                           JE.Initialize (Coder, Target'Access, (Mode => Mode_Of (Kind), others => <>));
                           Outcome :=
                             JE.Encode_Image
                               (Coder,
                                (Descriptor =>
                                   (Width => Width, Height => Height, Format => Jpeglib.Images.CMYK_32,
                                    Stride => Jpeglib.Row_Stride (Width * 4),
                                    Accessible_Bytes => Jpeglib.Byte_Count (CMYK'Length)),
                                 Storage => CMYK));
                           State := JE.State (Coder);
                           Stream := new Bytes (1 .. Natural (Jpeglib.Streams.Offset (Target)));
                           Stream.all := Storage (Stream'Range);
                           Free (Storage);
                        end;
                     else
                        Encode (Planes, Width, Height, 8, Kind, Outcome, Stream, State);
                     end if;
                  exception
                     when others =>
                        Raised := True;
                  end Worker;
               begin
                  null;
               end;
               Assert (not Raised, Label & ": encoding in a task with a 256 KiB stack raised (stack overflow)");
               Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": encode failed: " & Code (Outcome)'Image);
               Assert (State = JE.Completed, Label & ": encoder not Completed");
               Decode_Raw (Stream, Width, Height, Outcome, Info, Decoded);
               Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": decode failed: " & Code (Outcome)'Image);
               for Index in Planes'Range loop
                  for Sample in Planes (Index)'Range loop
                     if Decoded (Index) (Sample) /= Planes (Index) (Sample) then
                        Assert (False, Label & ": component" & Index'Image & " sample" & Sample'Image & " differs");
                     end if;
                  end loop;
               end loop;
               Free (Decoded);
               Free (Stream);
            end;
         end loop;
      end loop;
      Free (Planes);
      Free (CMYK);
   end Wide_Rows_On_Heap;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Every_Precision_Round_Trip'Access, "lossless_encode_precision.every_precision_round_trip");
      Register_Routine
        (T, Huffman_Streams_Decoded_By_FFmpeg'Access, "lossless_encode_precision.huffman_streams_decoded_by_ffmpeg");
      Register_Routine
        (T, Difference_32768_Without_Extra_Bits'Access,
         "lossless_encode_precision.difference_32768_without_extra_bits");
      Register_Routine
        (T, Out_Of_Range_Samples_Refused'Access, "lossless_encode_precision.out_of_range_samples_refused");
      Register_Routine (T, Wide_Rows_On_Heap'Access, "lossless_encode_precision.wide_rows_on_heap");
   end Register_Tests;
end Jpeglib_Testing.Test_Lossless_Encode_Precision;
