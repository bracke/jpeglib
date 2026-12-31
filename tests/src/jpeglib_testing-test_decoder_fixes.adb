with AUnit.Assertions;
with Jpeglib.Decoding;
with Jpeglib.Encoding;
with Jpeglib.Errors;
with Jpeglib.Images;
with Jpeglib.Internal.Decoder;
with Jpeglib.Internal.Decoding_Support;
with Jpeglib.Internal.Frames;
with Jpeglib.Results;
with Jpeglib.Streams;

package body Jpeglib_Testing.Test_Decoder_Fixes is
   use AUnit.Assertions;
   use type Jpeglib.Byte;
   use type Jpeglib.Block_Count;
   use type Jpeglib.Encoded_Color_Model;
   use type Jpeglib.Errors.Error_Code;
   use type Jpeglib.Streams.Byte_Array;

   package JD renames Jpeglib.Decoding;
   package JE renames Jpeglib.Encoding;
   package JI renames Jpeglib.Images;

   Width  : constant := 32;
   Height : constant := 16;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("decoder colour model inference and lossless sample count");
   end Name;

   type Encoded (Last : Natural) is record
      Data : aliased Jpeglib.Streams.Byte_Array (1 .. Last);
   end record;

   type Identifier_List is array (Positive range <>) of Jpeglib.Byte;

   --  What Rewrite does with the JFIF APP0 segment.
   type JFIF_Choice is (Keep_JFIF, Drop_JFIF, Short_JFIF);

   No_Adobe : constant Integer := -1;

   function Image (Code : Jpeglib.Errors.Error_Code) return String renames Jpeglib.Errors.Error_Code'Image;

   function Code (Item : Jpeglib.Results.Result) return Jpeglib.Errors.Error_Code is
     (if Jpeglib.Results.Succeeded (Item) then Jpeglib.Errors.No_Error else Item.First_Error.Code);

   --  A sequential DCT picture of Width x Height with distinct colours in every pixel, from Format input.
   function Encode (Format : JI.Pixel_Format) return Encoded is
      Bytes   : constant Positive := Positive (JI.Bytes_Per_Pixel (Format));
      Input   : aliased Jpeglib.Streams.Byte_Array := [1 .. Width * Height * Bytes => 0];
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 65_536 => 0];
      Target  : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Coder   : JE.Encoder;
      Outcome : Jpeglib.Results.Result;
   begin
      for Y in 0 .. Height - 1 loop
         for X in 0 .. Width - 1 loop
            for C in 0 .. Bytes - 1 loop
               Input ((Y * Width + X) * Bytes + C + 1) :=
                 Jpeglib.Byte ((case C is
                                  when 0 => X * 8,
                                  when 1 => 255 - Y * 16,
                                  when 2 => (X * 5 + Y * 9) mod 256,
                                  when others => 40 + X * 3));
            end loop;
         end loop;
      end loop;
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      JE.Initialize (Coder, Target'Access, (Quality => 95, Subsampling => JE.Subsampling_444, others => <>));
      Outcome := JE.Encode_Image
        (Coder, (Descriptor => (Width => Width, Height => Height, Format => Format,
                                Stride => Jpeglib.Row_Stride (Width * Bytes),
                                Accessible_Bytes => Jpeglib.Byte_Count (Input'Length)),
                 Storage => Input'Unchecked_Access));
      Assert (Jpeglib.Results.Succeeded (Outcome), "encode: " & Image (Code (Outcome)));
      declare
         Last : constant Natural := Natural (Jpeglib.Streams.Offset (Target));
      begin
         return (Last => Last, Data => Storage (1 .. Last));
      end;
   end Encode;

   --  Item with its JFIF APP0 kept, dropped or replaced by one too short to count, every APP14 segment
   --  replaced by an Adobe APP14 with transform Adobe (none for No_Adobe), and the frame's component
   --  identifiers, in the SOF and the single SOS, replaced by Ids in frame order.
   function Rewrite
     (Item  : Encoded;
      JFIF  : JFIF_Choice;
      Adobe : Integer;
      Ids   : Identifier_List) return Encoded
   is
      Output    : Jpeglib.Streams.Byte_Array (1 .. Item.Last + 64) := [others => 0];
      Last      : Natural := 0;
      Position  : Positive := 3;
      Original  : Identifier_List (Ids'Range) := [others => 0];
      Scans     : Natural := 0;

      procedure Put (Value : Jpeglib.Byte) is
      begin
         Last := Last + 1;
         Output (Last) := Value;
      end Put;

      procedure Put (Values : Jpeglib.Streams.Byte_Array) is
      begin
         for Value of Values loop
            Put (Value);
         end loop;
      end Put;

      function Mapped (Value : Jpeglib.Byte) return Jpeglib.Byte is
      begin
         for Index in Original'Range loop
            if Original (Index) = Value then
               return Ids (Index);
            end if;
         end loop;
         Assert (False, "scan names a component the frame does not have");
         return Value;
      end Mapped;
   begin
      Assert (Item.Data (1 .. 2) = [16#FF#, 16#D8#], "stream starts with SOI");
      Put ([16#FF#, 16#D8#]);
      if JFIF = Short_JFIF then
         Put ([16#FF#, 16#E0#, 0, 7, 16#4A#, 16#46#, 16#49#, 16#46#, 0]);
      end if;
      if Adobe /= No_Adobe then
         Put ([16#FF#, 16#EE#, 0, 14, 16#41#, 16#64#, 16#6F#, 16#62#, 16#65#, 0, 100, 0, 0, 0, 0,
               Jpeglib.Byte (Adobe)]);
      end if;

      loop
         Assert (Item.Data (Position) = 16#FF#, "marker expected");
         declare
            Marker  : constant Jpeglib.Byte := Item.Data (Position + 1);
            Length  : constant Natural :=
              Natural (Item.Data (Position + 2)) * 256 + Natural (Item.Data (Position + 3));
            Segment : Jpeglib.Streams.Byte_Array (1 .. Length + 2) := Item.Data (Position .. Position + Length + 1);
         begin
            if Marker in 16#C0# .. 16#CF# and then Marker not in 16#C4# | 16#C8# | 16#CC# then
               Assert (Natural (Segment (10)) = Ids'Length, "frame component count");
               for Index in Ids'Range loop
                  Original (Index) := Segment (11 + (Index - Ids'First) * 3);
                  Segment (11 + (Index - Ids'First) * 3) := Ids (Index);
               end loop;
               Put (Segment);
            elsif Marker = 16#DA# then
               for Index in 1 .. Natural (Segment (5)) loop
                  Segment (6 + (Index - 1) * 2) := Mapped (Segment (6 + (Index - 1) * 2));
               end loop;
               Put (Segment);
               Put (Item.Data (Position + Length + 2 .. Item.Last));
               exit;
            elsif not (Marker = 16#E0# and then JFIF /= Keep_JFIF) and then Marker /= 16#EE# then
               Put (Segment);
            end if;
            Position := Position + Length + 2;
         end;
      end loop;

      for Index in 1 .. Item.Last - 1 loop
         if Item.Data (Index) = 16#FF# and then Item.Data (Index + 1) = 16#DA# then
            Scans := Scans + 1;
         end if;
      end loop;
      Assert (Scans = 1, "Rewrite handles one scan only");
      return (Last => Last, Data => Output (1 .. Last));
   end Rewrite;

   --  Item decoded to Format, with Model forced when it is not Unknown.
   procedure Decode
     (Item   : Encoded;
      Format : JI.Pixel_Format;
      Model  : Jpeglib.Encoded_Color_Model;
      Found  : out Jpeglib.Encoded_Color_Model;
      Pixels : out Jpeglib.Streams.Byte_Array)
   is
      Data    : aliased constant Jpeglib.Streams.Byte_Array := Item.Data;
      Source  : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      Bytes   : constant Natural := Natural (JI.Bytes_Per_Pixel (Format));
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. Width * Height * Bytes => 0];
      View    : JI.Mutable_Image_View :=
        (Descriptor => (Width => Width, Height => Height, Format => Format,
                        Stride => Jpeglib.Row_Stride (Width * Bytes),
                        Accessible_Bytes => Jpeglib.Byte_Count (Width * Height * Bytes)),
         Storage => Storage'Unchecked_Access);
      Outcome : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Source, Data'Unchecked_Access);
      JD.Initialize (Decoder, Source'Access, (Color_Model => Model, Output_Format => Format, others => <>));
      Outcome := JD.Read_Header (Decoder);
      Assert (Jpeglib.Results.Succeeded (Outcome), "read header: " & Image (Code (Outcome)));
      Found := JD.Header (Decoder).Color_Model;
      Outcome := JD.Decode_Image (Decoder, View);
      Assert (Jpeglib.Results.Succeeded (Outcome), "decode: " & Image (Code (Outcome)));
      Pixels := Storage;
   end Decode;

   Three_Bytes : constant := Width * Height * 3;
   Four_Bytes  : constant := Width * Height * 4;

   --  Checks that Item decodes with colour model Expected to the pixels Expected_Pixels.
   procedure Check
     (Label           : String;
      Item            : Encoded;
      Format          : JI.Pixel_Format;
      Expected        : Jpeglib.Encoded_Color_Model;
      Expected_Pixels : Jpeglib.Streams.Byte_Array)
   is
      Found  : Jpeglib.Encoded_Color_Model;
      Pixels : Jpeglib.Streams.Byte_Array (Expected_Pixels'Range);
   begin
      Decode (Item, Format, Jpeglib.Unknown, Found, Pixels);
      Assert (Found = Expected,
              Label & ": colour model " & Jpeglib.Encoded_Color_Model'Image (Found) & ", expected "
              & Jpeglib.Encoded_Color_Model'Image (Expected));
      Assert (Pixels = Expected_Pixels, Label & ": pixels differ from the " &
              Jpeglib.Encoded_Color_Model'Image (Expected) & " reference");
   end Check;

   --  The pixels of the YCbCr-coded picture Item converted (as YCbCr) and unconverted (as RGB).
   procedure Three_Component_References
     (Item      : Encoded;
      Converted : out Jpeglib.Streams.Byte_Array;
      Raw       : out Jpeglib.Streams.Byte_Array)
   is
      Found : Jpeglib.Encoded_Color_Model;
   begin
      Decode (Item, JI.RGB_24, Jpeglib.Unknown, Found, Converted);
      Assert (Found = Jpeglib.YCbCr, "reference is YCbCr");
      Decode (Item, JI.RGB_24, Jpeglib.RGB, Found, Raw);
      Assert (Converted /= Raw, "converted and raw references differ");
   end Three_Component_References;

   --  Three components numbered 0, 1, 2 (neither 1, 2, 3 nor 'R', 'G', 'B') are YCbCr unless an Adobe APP14
   --  segment with transform 0 and no JFIF APP0 says RGB.
   procedure Three_Components_Numbered_From_Zero (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Item      : constant Encoded := Encode (JI.RGB_24);
      Converted : Jpeglib.Streams.Byte_Array (1 .. Three_Bytes);
      Raw       : Jpeglib.Streams.Byte_Array (1 .. Three_Bytes);
      Zero_Ids  : constant Identifier_List := [0, 1, 2];
   begin
      Three_Component_References (Item, Converted, Raw);
      Check ("ids 0,1,2, no markers", Rewrite (Item, Drop_JFIF, No_Adobe, Zero_Ids), JI.RGB_24, Jpeglib.YCbCr,
             Converted);
      Check ("ids 0,1,2, JFIF", Rewrite (Item, Keep_JFIF, No_Adobe, Zero_Ids), JI.RGB_24, Jpeglib.YCbCr,
             Converted);
      Check ("ids 0,1,2, JFIF and Adobe transform 0", Rewrite (Item, Keep_JFIF, 0, Zero_Ids), JI.RGB_24,
             Jpeglib.YCbCr, Converted);
      Check ("ids 0,1,2, Adobe transform 1", Rewrite (Item, Drop_JFIF, 1, Zero_Ids), JI.RGB_24, Jpeglib.YCbCr,
             Converted);
      Check ("ids 0,1,2, Adobe transform 0", Rewrite (Item, Drop_JFIF, 0, Zero_Ids), JI.RGB_24, Jpeglib.RGB, Raw);
      Check ("ids 0,1,2, short JFIF and Adobe transform 0", Rewrite (Item, Short_JFIF, 0, Zero_Ids), JI.RGB_24,
             Jpeglib.RGB, Raw);
   end Three_Components_Numbered_From_Zero;

   --  Identifiers 1, 2, 3 and 'R', 'G', 'B' decide before any marker: files that carry JFIF APP0 with
   --  'R', 'G', 'B' stay RGB, and 1, 2, 3 stay YCbCr under Adobe transform 0.
   procedure Identifiers_Decide_Before_Markers (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Item      : constant Encoded := Encode (JI.RGB_24);
      Converted : Jpeglib.Streams.Byte_Array (1 .. Three_Bytes);
      Raw       : Jpeglib.Streams.Byte_Array (1 .. Three_Bytes);
      RGB_Ids   : constant Identifier_List := [16#52#, 16#47#, 16#42#];
      One_Ids   : constant Identifier_List := [1, 2, 3];
   begin
      Three_Component_References (Item, Converted, Raw);
      Check ("ids R,G,B, JFIF", Rewrite (Item, Keep_JFIF, No_Adobe, RGB_Ids), JI.RGB_24, Jpeglib.RGB, Raw);
      Check ("ids R,G,B, Adobe transform 1", Rewrite (Item, Drop_JFIF, 1, RGB_Ids), JI.RGB_24, Jpeglib.RGB, Raw);
      Check ("ids R,G,B, no markers", Rewrite (Item, Drop_JFIF, No_Adobe, RGB_Ids), JI.RGB_24, Jpeglib.RGB, Raw);
      Check ("ids 1,2,3, Adobe transform 0", Rewrite (Item, Drop_JFIF, 0, One_Ids), JI.RGB_24, Jpeglib.YCbCr,
             Converted);
      --  Identifiers that name no model leave the decision to the markers.
      Check ("ids A,B,C, Adobe transform 0", Rewrite (Item, Drop_JFIF, 0, [16#41#, 16#42#, 16#43#]), JI.RGB_24,
             Jpeglib.RGB, Raw);
   end Identifiers_Decide_Before_Markers;

   --  Four components are CMYK without an Adobe APP14 segment or with transform 0, and YCCK with any other
   --  transform, whatever their identifiers.
   procedure Four_Components_Follow_Adobe_Transform (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Item     : constant Encoded := Encode (JI.CMYK_32);
      Found    : Jpeglib.Encoded_Color_Model;
      As_CMYK  : Jpeglib.Streams.Byte_Array (1 .. Four_Bytes);
      As_YCCK  : Jpeglib.Streams.Byte_Array (1 .. Four_Bytes);
      Ids      : constant Identifier_List := [1, 2, 3, 4];
   begin
      Decode (Item, JI.CMYK_32, Jpeglib.CMYK, Found, As_CMYK);
      Decode (Item, JI.CMYK_32, Jpeglib.YCCK, Found, As_YCCK);
      Assert (As_CMYK /= As_YCCK, "CMYK and YCCK references differ");
      Check ("ids 1,2,3,4, no Adobe", Rewrite (Item, Keep_JFIF, No_Adobe, Ids), JI.CMYK_32, Jpeglib.CMYK, As_CMYK);
      Check ("ids 1,2,3,4, Adobe transform 0", Rewrite (Item, Drop_JFIF, 0, Ids), JI.CMYK_32, Jpeglib.CMYK,
             As_CMYK);
      Check ("ids 1,2,3,4, Adobe transform 2", Rewrite (Item, Drop_JFIF, 2, Ids), JI.CMYK_32, Jpeglib.YCCK,
             As_YCCK);
      Check ("ids 1,2,3,4, Adobe transform 1", Rewrite (Item, Drop_JFIF, 1, Ids), JI.CMYK_32, Jpeglib.YCCK,
             As_YCCK);
      Check ("ids C,M,Y,K, Adobe transform 2",
             Rewrite (Item, Drop_JFIF, 2, [16#43#, 16#4D#, 16#59#, 16#4B#]), JI.CMYK_32, Jpeglib.YCCK, As_YCCK);
   end Four_Components_Follow_Adobe_Transform;

   --  The header of a lossless stream: SOF3 with Lines (0 for a DNL-defined height) and Columns, then a DHT
   --  and an SOS for the first component. The frame has one grey component, or three when Three, the first
   --  sampled 2 x 1.
   function Lossless_Header (Lines, Columns : Natural; Three : Boolean) return Jpeglib.Streams.Byte_Array is
      Components : constant Jpeglib.Streams.Byte_Array :=
        (if Three then [1, 16#21#, 0, 2, 16#11#, 0, 3, 16#11#, 0] else [1, 16#11#, 0]);
   begin
      return
        [16#FF#, 16#D8#,
         16#FF#, 16#C3#, 0, Jpeglib.Byte (8 + Components'Length), 8,
         Jpeglib.Byte (Lines / 256), Jpeglib.Byte (Lines mod 256),
         Jpeglib.Byte (Columns / 256), Jpeglib.Byte (Columns mod 256),
         Jpeglib.Byte (Components'Length / 3)]
        & Components
        & [16#FF#, 16#C4#, 0, 20, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
           16#FF#, 16#DA#, 0, 8, 1, 1, 0, 1, 0, 0];
   end Lossless_Header;

   function Read (Data : Jpeglib.Streams.Byte_Array) return Jpeglib.Internal.Decoder.Header_Result is
      Storage : aliased constant Jpeglib.Streams.Byte_Array := Data;
      Source  : aliased Jpeglib.Streams.Memory_Source;
   begin
      Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
      return Jpeglib.Internal.Decoder.Read_Header (Source'Access);
   end Read;

   --  The lossless sample count fails, instead of counting one row per component, while the height is not
   --  defined, and counts Component_Width x Component_Height over the components once it is.
   procedure Lossless_Sample_Count_Needs_Height (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Pending : Jpeglib.Internal.Decoder.Header_Result := Read (Lossless_Header (0, 15, Three => True));
      Defined : constant Jpeglib.Internal.Decoder.Header_Result := Read (Lossless_Header (5, 15, Three => True));
      Grey    : constant Jpeglib.Internal.Decoder.Header_Result := Read (Lossless_Header (4, 16, Three => False));
      Count   : Jpeglib.Internal.Decoding_Support.Sample_Count_Result;
      Outcome : Jpeglib.Results.Result;
   begin
      Assert (Jpeglib.Results.Succeeded (Pending.Outcome), "pending header: " & Image (Code (Pending.Outcome)));
      Assert (not Jpeglib.Internal.Frames.Height_Defined (Pending.Frame), "height pending");
      Count := Jpeglib.Internal.Decoding_Support.Lossless_Sample_Count (Pending.Frame);
      Assert (Code (Count.Outcome) = Jpeglib.Errors.Internal_Invariant_Failed,
              "pending height: " & Image (Code (Count.Outcome)) & Count.Samples'Image);
      Assert (Count.Samples = 0, "no count on failure");

      Outcome := Jpeglib.Internal.Frames.Define_Height (Pending.Frame, 5);
      Assert (Jpeglib.Results.Succeeded (Outcome), "define height");
      Count := Jpeglib.Internal.Decoding_Support.Lossless_Sample_Count (Pending.Frame);
      Assert (Jpeglib.Results.Succeeded (Count.Outcome) and then Count.Samples = 15 * 5 + 8 * 5 + 8 * 5,
              "count after DNL height:" & Count.Samples'Image);

      Assert (Jpeglib.Results.Succeeded (Defined.Outcome), "defined header: " & Image (Code (Defined.Outcome)));
      Count := Jpeglib.Internal.Decoding_Support.Lossless_Sample_Count (Defined.Frame);
      Assert (Jpeglib.Results.Succeeded (Count.Outcome) and then Count.Samples = 155,
              "three-component count:" & Count.Samples'Image);

      Assert (Jpeglib.Results.Succeeded (Grey.Outcome), "grey header: " & Image (Code (Grey.Outcome)));
      Count := Jpeglib.Internal.Decoding_Support.Lossless_Sample_Count (Grey.Frame);
      Assert (Jpeglib.Results.Succeeded (Count.Outcome) and then Count.Samples = 64,
              "grey count:" & Count.Samples'Image);
   end Lossless_Sample_Count_Needs_Height;

   --  Data between the last MCU and EOI, stuffed FFs included, as some scanners leave it, changes nothing;
   --  without a marker after it the picture is still refused.
   procedure Data_After_Last_MCU_Is_Passed_Over (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Plain   : constant Encoded := Encode (JI.RGB_24);
      Surplus : constant Jpeglib.Streams.Byte_Array (1 .. 303) :=
        [1 => 16#FF#, 2 => 16#00#, 3 => 16#14#, others => 16#51#];
      Padded  : constant Encoded :=
        (Last => Plain.Last + Surplus'Length,
         Data => Plain.Data (1 .. Plain.Last - 2) & Surplus & Plain.Data (Plain.Last - 1 .. Plain.Last));
      Cut     : constant Encoded := (Last => Padded.Last - 2, Data => Padded.Data (1 .. Padded.Last - 2));
      Found   : Jpeglib.Encoded_Color_Model;
      Pixels  : Jpeglib.Streams.Byte_Array (1 .. Three_Bytes);
   begin
      Assert (Plain.Data (Plain.Last - 1 .. Plain.Last) = [16#FF#, 16#D9#], "the stream ends with EOI");
      Decode (Plain, JI.RGB_24, Jpeglib.Unknown, Found, Pixels);
      Check ("padded scan", Padded, JI.RGB_24, Jpeglib.YCbCr, Pixels);
      declare
         Data    : aliased constant Jpeglib.Streams.Byte_Array := Cut.Data;
         Source  : aliased Jpeglib.Streams.Memory_Source;
         Decoder : JD.Decoder;
         Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. Three_Bytes => 0];
         View    : JI.Mutable_Image_View :=
           (Descriptor => (Width => Width, Height => Height, Format => JI.RGB_24,
                           Stride => Jpeglib.Row_Stride (Width * 3), Accessible_Bytes => Three_Bytes),
            Storage => Storage'Unchecked_Access);
      begin
         Jpeglib.Streams.Open (Source, Data'Unchecked_Access);
         JD.Initialize (Decoder, Source'Access, (Output_Format => JI.RGB_24, others => <>));
         Assert (not Jpeglib.Results.Succeeded (JD.Decode_Image (Decoder, View)), "no marker ends the scan");
      end;
   end Data_After_Last_MCU_Is_Passed_Over;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Three_Components_Numbered_From_Zero'Access, "decoder_fix.color_model_ids_from_zero");
      Register_Routine (T, Identifiers_Decide_Before_Markers'Access, "decoder_fix.color_model_ids_first");
      Register_Routine (T, Four_Components_Follow_Adobe_Transform'Access, "decoder_fix.color_model_four_components");
      Register_Routine (T, Lossless_Sample_Count_Needs_Height'Access, "decoder_fix.lossless_sample_count");
      Register_Routine (T, Data_After_Last_MCU_Is_Passed_Over'Access, "decoder_fix.data_after_last_mcu");
   end Register_Tests;
end Jpeglib_Testing.Test_Decoder_Fixes;
