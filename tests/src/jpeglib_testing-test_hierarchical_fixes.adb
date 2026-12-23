with AUnit.Assertions;
with Jpeglib.Decoding;
with Jpeglib.Encoding;
with Jpeglib.Errors;
with Jpeglib.Images;
with Jpeglib.Results;
with Jpeglib.Streams;

package body Jpeglib_Testing.Test_Hierarchical_Fixes is
   use AUnit.Assertions;
   use type Jpeglib.Byte;
   use type Jpeglib.Streams.Byte_Array;
   use type Jpeglib.Errors.Error_Code;
   use type Jpeglib.Images.Pixel_Format;

   package JD renames Jpeglib.Decoding;
   package JE renames Jpeglib.Encoding;
   package Img renames Jpeglib.Images;

   subtype Bytes is Jpeglib.Streams.Byte_Array;
   type Integer_List is array (Positive range <>) of Integer;
   type Format_List is array (Positive range <>) of Img.Pixel_Format;
   type Script_List is array (Positive range <>) of JE.Progressive_Script;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("hierarchical coding fixes");
   end Name;

   function Code (Item : Jpeglib.Results.Result) return Jpeglib.Errors.Error_Code is
     (if Jpeglib.Results.Succeeded (Item) then Jpeglib.Errors.No_Error else Item.First_Error.Code);

   ---------------------------------------------------------------------------------------------------
   --  Stream building.

   SOI : constant Bytes := [16#FF#, 16#D8#];
   EOI : constant Bytes := [16#FF#, 16#D9#];

   --  A marker segment: 0xFF, Marker, the two-byte length (payload plus 2), then Payload (T.81 B.1.1.4).
   function Segment (Marker : Jpeglib.Byte; Payload : Bytes) return Bytes is
     ([16#FF#, Marker, Jpeglib.Byte ((Payload'Length + 2) / 256), Jpeglib.Byte ((Payload'Length + 2) mod 256)]
      & Payload);

   --  Frame-header parameters (T.81 B.2.2): P, Y, X, Nf, then the component triples Ci, Hi Vi, Tqi.
   function Frame (Height, Width : Natural; Components : Bytes) return Bytes is
     ([8, Jpeglib.Byte (Height / 256), Jpeglib.Byte (Height mod 256), Jpeglib.Byte (Width / 256),
       Jpeglib.Byte (Width mod 256), Jpeglib.Byte (Components'Length / 3)]
      & Components);

   Gray : constant Bytes := [1, 16#11#, 0];

   function DHP (Height, Width : Natural; Components : Bytes := Gray) return Bytes is
     (Segment (16#DE#, Frame (Height, Width, Components)));

   function SOF (Marker : Jpeglib.Byte; Height, Width : Natural; Components : Bytes := Gray) return Bytes is
     (Segment (Marker, Frame (Height, Width, Components)));

   --  An EXP segment (T.81 B.3.3) with Eh and Ev.
   function EXP (Horizontal, Vertical : Boolean) return Bytes is
     (Segment (16#DF#, [Jpeglib.Byte ((if Horizontal then 16 else 0) + (if Vertical then 1 else 0))]));

   --  A one-component scan header of component 1, table 0, with Ss, Se, Ah and Al.
   function SOS (Ss, Se : Natural; Ah_Al : Jpeglib.Byte := 0; Component : Jpeglib.Byte := 1) return Bytes is
     (Segment (16#DA#, [1, Component, 16#00#, Jpeglib.Byte (Ss), Jpeglib.Byte (Se), Ah_Al]));

   --  The luminance DC table of T.81 Table K.3 (categories 0 .. 11) as DC table 0.
   DHT_DC : constant Bytes :=
     Segment (16#C4#, [16#00#, 0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
   --  AC table 0 with the single symbol 16#00# (EOB, or EOB0 in a progressive scan) coded "0".
   DHT_AC : constant Bytes := Segment (16#C4#, [16#10#, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 16#00#]);

   --  DQT of table 0 with every entry Step.
   function DQT (Step : Jpeglib.Byte) return Bytes is (Segment (16#DB#, [0] & [1 .. 64 => Step]));

   --  Entropy-coded data written bit by bit, most significant bit first, with a zero byte stuffed after
   --  every 16#FF# (T.81 F.1.2.3) and the last byte padded with 1 bits (F.1.2.3).
   type Bit_Packer is record
      Data : Bytes (1 .. 1_024) := [others => 0];
      Last : Natural := 0;
      Value : Natural := 0;
      Count : Natural := 0;
   end record;

   procedure Put_Bit (Item : in out Bit_Packer; Bit : Natural) is
   begin
      Item.Value := Item.Value * 2 + Bit;
      Item.Count := Item.Count + 1;
      if Item.Count = 8 then
         Item.Last := Item.Last + 1;
         Item.Data (Item.Last) := Jpeglib.Byte (Item.Value);
         if Item.Value = 16#FF# then
            Item.Last := Item.Last + 1;
            Item.Data (Item.Last) := 0;
         end if;
         Item.Value := 0;
         Item.Count := 0;
      end if;
   end Put_Bit;

   procedure Put (Item : in out Bit_Packer; Value : Natural; Length : Natural) is
   begin
      for Position in reverse 0 .. Length - 1 loop
         Put_Bit (Item, Value / 2 ** Position mod 2);
      end loop;
   end Put;

   function Finish (Item : in out Bit_Packer) return Bytes is
   begin
      while Item.Count /= 0 loop
         Put_Bit (Item, 1);
      end loop;
      return Result : constant Bytes := Item.Data (1 .. Item.Last) do
         Item.Last := 0;
      end return;
   end Finish;

   --  A difference coded as in T.81 F.1.2.1 (and H.1.2.2 for lossless): the category SSSS with the
   --  Table K.3 code, then SSSS additional bits, D itself when positive, D + 2 ** SSSS - 1 when negative.
   procedure Difference (Item : in out Bit_Packer; D : Integer) is
      type Code_Table is array (0 .. 11) of Natural;
      Codes : constant Code_Table := [2#00#, 2#010#, 2#011#, 2#100#, 2#101#, 2#110#, 2#1110#, 2#11110#,
                                      2#111110#, 2#1111110#, 2#11111110#, 2#111111110#];
      Lengths : constant Code_Table := [2, 3, 3, 3, 3, 3, 4, 5, 6, 7, 8, 9];
      Category : Natural := 0;
   begin
      while 2 ** Category <= abs D loop
         Category := Category + 1;
      end loop;
      Put (Item, Codes (Category), Lengths (Category));
      if Category > 0 then
         Put (Item, (if D > 0 then D else D + 2 ** Category - 1), Category);
      end if;
   end Difference;

   --  The entropy-coded data of a lossless scan of Differences, in the order given.
   function Lossless_Data (Differences : Integer_List) return Bytes is
      Packer : Bit_Packer;
   begin
      for D of Differences loop
         Difference (Packer, D);
      end loop;
      return Finish (Packer);
   end Lossless_Data;

   --  The entropy-coded data of sequential DCT blocks of DC differences only, each followed by EOB.
   function DC_Only_Data (Differences : Integer_List) return Bytes is
      Packer : Bit_Packer;
   begin
      for D of Differences loop
         Difference (Packer, D);
         Put (Packer, 0, 1);
      end loop;
      return Finish (Packer);
   end DC_Only_Data;

   ---------------------------------------------------------------------------------------------------
   --  Decoding.

   procedure Decode_Gray
     (Data : Bytes;
      Width, Height : Positive;
      Outcome : out Jpeglib.Results.Result;
      Pixels : out Bytes)
   is
      Input : aliased constant Bytes := Data;
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      Storage : aliased Bytes := [1 .. Width * Height => 0];
      View : Img.Mutable_Image_View :=
        (Descriptor =>
           (Width => Jpeglib.Image_Width (Width), Height => Jpeglib.Image_Height (Height), Format => Img.Gray_8,
            Stride => Jpeglib.Row_Stride (Width), Accessible_Bytes => Jpeglib.Byte_Count (Storage'Length)),
         Storage => Storage'Unchecked_Access);
   begin
      Jpeglib.Streams.Open (Source, Input'Unchecked_Access);
      JD.Initialize (Decoder, Source'Access, (Output_Format => Img.Gray_8, others => <>));
      Outcome := JD.Decode_Image (Decoder, View);
      Pixels := Storage;
   end Decode_Gray;

   function Gray_Code (Data : Bytes; Width, Height : Positive) return Jpeglib.Errors.Error_Code is
      Outcome : Jpeglib.Results.Result;
      Pixels : Bytes (1 .. Width * Height);
   begin
      Decode_Gray (Data, Width, Height, Outcome, Pixels);
      return Code (Outcome);
   end Gray_Code;

   procedure Check_Gray (Data : Bytes; Width, Height : Positive; Expected : Bytes; Label : String) is
      Outcome : Jpeglib.Results.Result;
      Pixels : Bytes (1 .. Width * Height);
   begin
      Decode_Gray (Data, Width, Height, Outcome, Pixels);
      Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": decode failed: " & Code (Outcome)'Image);
      Assert (Pixels = Expected, Label & ": samples differ from those computed from T.81");
   end Check_Gray;

   --  Decodes the components of Data, of Widths (I) x Heights (I) samples, one after the other.
   procedure Decode_Raw
     (Data : Bytes;
      Widths, Heights : Bytes;
      Outcome : out Jpeglib.Results.Result;
      Planes : out Bytes)
   is
      Input : aliased constant Bytes := Data;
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

   ---------------------------------------------------------------------------------------------------
   --  Lossless hierarchical streams.

   --  A 4 x 2 reference coded by SOF3 with predictor 1 (T.81 H.1.2.1: the first sample of the first line
   --  predicted by 2 ** (P - 1) = 128, the rest of that line by Ra, the first sample of later lines by
   --  Rb): rows 10 20 30 40 and 50 60 70 81.
   Reference_4x2 : constant Bytes :=
     SOF (16#C3#, 2, 4) & DHT_DC & SOS (1, 0) & Lossless_Data ([-118, 10, 10, 10, 40, 10, 10, 11]);

   --  T.81 J.1.1.2: "Px = (Ra + Rb) / 2 ... The division indicates truncation, not rounding. The left-most
   --  column of the upsampled image matches the left-most column of the lower resolution image. The top
   --  line ... matches the top line ... The right column and the bottom line of the lower resolution image
   --  are replicated"; horizontal expansion first, then vertical (B.3.3). The 4 x 2 reference expands to
   --     10 15 20 25 30 35 40 40
   --     30 35 40 45 50 55 60 60
   --     50 55 60 65 70 75 81 81   ((70 + 81) / 2 = 75, truncated)
   --     50 55 60 65 70 75 81 81
   --  and the differences x - 2 y are added to it modulo 2 ** 16 (J.2.1).
   procedure Lossless_EXP_Upsampling (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Differences : constant Integer_List :=
        [0, 1, 2, 3, 4, 5, 6, 7,
         -2, -1, 0, 1, 2, 3, 4, 5,
         -4, -3, -2, -1, 0, 1, 2, 3,
         -6, -5, -4, -3, -2, -1, 0, 1];
      Expected : constant Bytes :=
        [10, 16, 22, 28, 34, 40, 46, 47,
         28, 34, 40, 46, 52, 58, 64, 65,
         46, 52, 58, 64, 70, 76, 83, 84,
         44, 50, 56, 62, 68, 74, 81, 82];
      Stream : constant Bytes :=
        SOI & DHP (4, 8) & Reference_4x2 & EXP (True, True) & SOF (16#C7#, 4, 8) & SOS (0, 0)
        & Lossless_Data (Differences) & EOI;
   begin
      Check_Gray (Stream, 8, 4, Expected, "EXP Eh = Ev = 1 lossless");
   end Lossless_EXP_Upsampling;

   --  T.81 J.2.3.2: "The difference is decoded directly - without prediction. If the point transformation
   --  parameter in the scan header is not zero, the point transform, defined in Annex A, shall be applied
   --  to the differential output": with Al = 1 the differences 1 -1 2 0 / 3 -2 0 1 add 2, -2, 4, 0 / 6,
   --  -4, 0, 2. A sum outside 0 .. 2 ** P - 1 (10 - 12) is not a sample: the stream is refused.
   procedure Lossless_Point_Transform (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      function Stream (Differences : Integer_List) return Bytes is
        (SOI & DHP (2, 4) & Reference_4x2 & SOF (16#C7#, 2, 4) & SOS (0, 0, 16#01#) & Lossless_Data (Differences)
         & EOI);
   begin
      Check_Gray (Stream ([1, -1, 2, 0, 3, -2, 0, 1]), 4, 2, [12, 18, 34, 40, 56, 56, 70, 83], "Pt = 1 lossless");
      Assert
        (Gray_Code (Stream ([-6, 0, 0, 0, 0, 0, 0, 0]), 4, 2) = Jpeglib.Errors.Coefficient_Invalid_Encoding,
         "a reconstructed sample outside 0 .. 255 must be refused");
   end Lossless_Point_Transform;

   --  Three frames, each refining the previous output: SOF3 of 2 x 1 (100 50), EXP Eh = Ev = 1 and SOF7
   --  of 4 x 2, then EXP Eh = 1 and SOF7 of 8 x 2.
   --     upsampled 100 75 50 50 on both lines, + 1 .. 8:   101 77 53 54 / 105 81 57 58
   --     upsampled 101 89 77 65 53 53 54 54 / 105 93 81 69 57 57 58 58, + 1 each.
   procedure Lossless_Frame_Chain (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Stream : constant Bytes :=
        SOI & DHP (2, 8) & DHT_DC & SOF (16#C3#, 1, 2) & SOS (1, 0) & Lossless_Data ([-28, -50])
        & EXP (True, True) & SOF (16#C7#, 2, 4) & SOS (0, 0) & Lossless_Data ([1, 2, 3, 4, 5, 6, 7, 8])
        & EXP (True, False) & SOF (16#C7#, 2, 8) & SOS (0, 0) & Lossless_Data ([1 .. 16 => 1]) & EOI;
   begin
      Check_Gray
        (Stream, 8, 2, [102, 90, 78, 66, 54, 54, 55, 55, 106, 94, 82, 70, 58, 58, 59, 59], "three lossless frames");
   end Lossless_Frame_Chain;

   --  A 3 x 2 image of two components, the first with H = 2 (3 x 2 samples), the second with H = 1 (2 x 2,
   --  T.81 A.1.1: ceil (3 x 1 / 2)). The SOF3 frame codes 128 everywhere (12 zero differences: two MCUs a
   --  line, each two samples of the first component and one of the second, the last MCU's second sample of
   --  the first component a padding sample, A.2.4). The differential frame then codes:
   --   - two scans, the second component first (1 2 / 3 4), each in raster order (A.2.2);
   --   - or one interleaved scan, MCU by MCU, whose padding samples (coded as 1) are dropped.
   procedure Lossless_Separate_Scans_And_Padding (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Components : constant Bytes := [1, 16#21#, 0, 2, 16#11#, 0];
      Both : constant Bytes := Segment (16#DA#, [2, 1, 16#00#, 2, 16#00#, 0, 0, 0]);
      Base : constant Bytes :=
        SOI & DHP (2, 3, Components) & DHT_DC & SOF (16#C3#, 2, 3, Components)
        & Segment (16#DA#, [2, 1, 16#00#, 2, 16#00#, 1, 0, 0]) & Lossless_Data ([1 .. 12 => 0])
        & SOF (16#C7#, 2, 3, Components);
      Separated : constant Bytes :=
        Base & SOS (0, 0, Component => 2) & Lossless_Data ([1, 2, 3, 4])
        & SOS (0, 0, Component => 1) & Lossless_Data ([5, 6, 7, 8, 9, 10]) & EOI;
      Interleaved : constant Bytes :=
        Base & Both & Lossless_Data ([5, 6, 1, 7, 1, 2, 8, 9, 3, 10, 1, 4]) & EOI;
      Expected : constant Bytes := [133, 134, 135, 136, 137, 138, 129, 130, 131, 132];
      Outcome : Jpeglib.Results.Result;
      Planes : Bytes (Expected'Range);
   begin
      Decode_Raw (Separated, [3, 2], [2, 2], Outcome, Planes);
      Assert (Jpeglib.Results.Succeeded (Outcome), "separate differential scans: " & Code (Outcome)'Image);
      Assert (Planes = Expected, "separate differential scans of a sampled component out of raster order");
      Decode_Raw (Interleaved, [3, 2], [2, 2], Outcome, Planes);
      Assert (Jpeglib.Results.Succeeded (Outcome), "interleaved differential scan: " & Code (Outcome)'Image);
      Assert (Planes = Expected, "interleaved differential scan: padding samples not dropped");
   end Lossless_Separate_Scans_And_Padding;

   --  T.81 H.1.1 (which J.2.2 keeps for differential frames): "the restart interval shall be an integer
   --  multiple of the number of MCU in an MCU-row". A 4 x 2 frame with DRI 4 restarts after the first
   --  line; one with DRI 3, coded with its restart markers after 3 and 6 samples, is refused.
   procedure Lossless_Restart_Whole_Rows (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      function Stream (Interval : Jpeglib.Byte; Data : Bytes) return Bytes is
        (SOI & DHP (2, 4) & DHT_DC & SOF (16#C3#, 2, 4) & SOS (1, 0) & Lossless_Data ([1 .. 8 => 0])
         & Segment (16#DD#, [0, Interval]) & SOF (16#C7#, 2, 4) & SOS (0, 0) & Data & EOI);
      Whole_Rows : constant Bytes := Lossless_Data ([1, 2, 3, 4]) & [16#FF#, 16#D0#] & Lossless_Data ([5, 6, 7, 8]);
      Part_Rows : constant Bytes :=
        Lossless_Data ([1, 2, 3]) & [16#FF#, 16#D0#] & Lossless_Data ([4, 5, 6]) & [16#FF#, 16#D1#]
        & Lossless_Data ([7, 8]);
      Got : constant Jpeglib.Errors.Error_Code := Gray_Code (Stream (3, Part_Rows), 4, 2);
   begin
      Check_Gray
        (Stream (4, Whole_Rows), 4, 2, [129, 130, 131, 132, 133, 134, 135, 136], "DRI 4 differential lossless");
      Assert
        (Got = Jpeglib.Errors.Restart_Invalid_State,
         "a differential lossless restart interval of 3 on 4-sample lines must be refused, got " & Got'Image);
   end Lossless_Restart_Whole_Rows;

   --  T.81 J.1.3.2: "The prediction selection parameter in the scan header shall be set to zero"; Table
   --  H.1: selection value 0 "shall only be used for differential coding in the hierarchical mode".
   procedure Lossless_Scan_Header_Ss (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Predicting : constant Bytes :=
        SOI & DHP (2, 4) & Reference_4x2 & SOF (16#C7#, 2, 4) & SOS (1, 0) & Lossless_Data ([1 .. 8 => 0]) & EOI;
      Not_Predicting : constant Bytes :=
        SOI & SOF (16#C3#, 1, 1) & DHT_DC & SOS (0, 0) & Lossless_Data ([0]) & EOI;
   begin
      Assert
        (Gray_Code (Predicting, 4, 2) = Jpeglib.Errors.Scan_Invalid_Definition,
         "a differential lossless scan with Ss = 1 must be refused");
      Assert
        (Gray_Code (Not_Predicting, 1, 1) = Jpeglib.Errors.Scan_Invalid_Definition,
         "a non-differential lossless scan with Ss = 0 must be refused");
   end Lossless_Scan_Header_Ss;

   --  The sequence rules: "The DHP segment ... shall precede the first frame" and its Tq are 0 (B.3.2);
   --  the first frame is non-differential (J.1); EXP precedes a differential frame header only, at most
   --  once, and only when expansion is required (B.3.3, J.1.1).
   procedure Hierarchical_Sequence_Rules (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Tail : constant Bytes := SOF (16#C7#, 2, 4) & SOS (0, 0) & Lossless_Data ([1 .. 8 => 0]) & EOI;

      procedure Expect
        (Data : Bytes;
         Expected : Jpeglib.Errors.Error_Code;
         Label : String;
         Width : Positive := 4)
      is
         Got : constant Jpeglib.Errors.Error_Code := Gray_Code (Data, Width, 2);
      begin
         Assert (Got = Expected, Label & ": expected " & Expected'Image & ", got " & Got'Image);
      end Expect;
   begin
      Expect (SOI & DHP (2, 4) & DHT_DC & Tail, Jpeglib.Errors.Frame_Invalid_Definition, "differential first frame");
      Expect
        (SOI & Segment (16#DE#, Frame (2, 4, [1, 16#11#, 1])) & Reference_4x2 & EOI,
         Jpeglib.Errors.Frame_Invalid_Definition, "DHP Tq = 1");
      Expect
        (SOI & DHP (2, 4) & EXP (True, False) & Reference_4x2 & Tail, Jpeglib.Errors.Marker_Unexpected,
         "EXP before the first frame");
      Expect
        (SOI & Reference_4x2 & EXP (True, False) & EOI, Jpeglib.Errors.Marker_Unexpected,
         "EXP in a non-hierarchical image");
      Expect
        (SOI & DHP (2, 4) & Reference_4x2 & EXP (False, False) & Tail, Jpeglib.Errors.Frame_Invalid_Definition,
         "EXP with Eh = Ev = 0");
      Expect
        (SOI & DHP (2, 8) & Reference_4x2 & EXP (True, False) & EXP (True, False) & SOF (16#C7#, 2, 8)
         & SOS (0, 0) & Lossless_Data ([1 .. 16 => 0]) & EOI,
         Jpeglib.Errors.Marker_Unexpected, "two EXP before a frame", Width => 8);
      Expect
        (SOI & DHP (2, 8) & Reference_4x2 & EXP (True, False) & SOF (16#C7#, 2, 8) & EXP (True, False) & SOS (0, 0)
         & Lossless_Data ([1 .. 16 => 0]) & EOI,
         Jpeglib.Errors.Marker_Unexpected, "EXP before a scan header", Width => 8);
   end Hierarchical_Sequence_Rules;

   ---------------------------------------------------------------------------------------------------
   --  DCT hierarchical streams. Every quantization step is 8, so a block of DC coefficient q alone is
   --  q * 8 / 8 = q above the level shift 128 (A.3.3, the IDCT of F (0, 0) being F (0, 0) / 8); in a
   --  differential frame "the IDCT of the differential output is calculated without the level shift" and
   --  "the DC coefficient of the DCT is decoded directly - without prediction" (J.2.3.1).

   --  A 16 x 8 reference of two flat blocks, 136 (q = 8) and 121 (q = 8 - 15 = -7, predicted), EXP Eh = 1
   --  and a SOF5 frame of 32 x 8 whose blocks code DC 1, 0, -2, 3 directly. Upsampled, columns 0 .. 14 are
   --  136, column 15 is (136 + 121) / 2 = 128 (truncated, J.1.1.2) and columns 16 .. 31 are 121, so the
   --  result is 137 (0 .. 7), 136 (8 .. 14), 128 (15), 119 (16 .. 23), 124 (24 .. 31). A third frame, after
   --  a DQT of step 16 between the frames, codes DC -1, 0, 0, 1 (-2, 0, 0, +2): 135, 136, 128, 119, 126.
   procedure DCT_EXP_And_Frames (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Two_Frames : constant Bytes :=
        SOI & DHP (8, 32) & DQT (8) & DHT_DC & DHT_AC & SOF (16#C0#, 8, 16) & SOS (0, 63) & DC_Only_Data ([8, -15])
        & EXP (True, False) & SOF (16#C5#, 8, 32) & SOS (0, 63) & DC_Only_Data ([1, 0, -2, 3]);
      function Row (A, B, C, D, E : Jpeglib.Byte) return Bytes is
        ([1 .. 8 => A] & [1 .. 7 => B] & [1 => C] & [1 .. 8 => D] & [1 .. 8 => E]);
      function Rows (Line : Bytes) return Bytes is
        (Line & Line & Line & Line & Line & Line & Line & Line);
   begin
      Check_Gray (Two_Frames & EOI, 32, 8, Rows (Row (137, 136, 128, 119, 124)), "EXP Eh = 1 SOF5");
      Check_Gray
        (Two_Frames & DQT (16) & SOF (16#C5#, 8, 32) & SOS (0, 63) & DC_Only_Data ([-1, 0, 0, 1]) & EOI, 32, 8,
         Rows (Row (135, 136, 128, 119, 126)), "SOF5 after SOF5");
   end DCT_EXP_And_Frames;

   --  Several scans in a differential frame. Sequential (SOF5): two components of 8 x 8, the reference
   --  coding 136 and 120 (q = 8, -8) in one interleaved scan, the differential frame coding the first
   --  component (q = -1) then the second (q = 2) in two scans: 135 and 122. Progressive (SOF2 then SOF6):
   --  a reference of 136 in a DC and an AC scan, then a differential frame of a DC first scan with Al = 1
   --  (3 >> 1 = 1, G.1.2.1), a DC refinement scan (bit 1, G.1.2.1) and an AC scan: 136 + 3 = 139.
   procedure DCT_Several_Scans (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Components : constant Bytes := [1, 16#11#, 0, 2, 16#11#, 0];
      Sequential : constant Bytes :=
        SOI & DHP (8, 8, Components) & DQT (8) & DHT_DC & DHT_AC & SOF (16#C0#, 8, 8, Components)
        & Segment (16#DA#, [2, 1, 16#00#, 2, 16#00#, 0, 63, 0]) & DC_Only_Data ([8, -8])
        & SOF (16#C5#, 8, 8, Components) & SOS (0, 63, Component => 1) & DC_Only_Data ([-1])
        & SOS (0, 63, Component => 2) & DC_Only_Data ([2]) & EOI;
      Refinement : Bit_Packer;
      End_Of_Band : Bit_Packer;
      DC_First : Bit_Packer;
      Outcome : Jpeglib.Results.Result;
      Planes : Bytes (1 .. 128);
   begin
      Decode_Raw (Sequential, [8, 8], [8, 8], Outcome, Planes);
      Assert (Jpeglib.Results.Succeeded (Outcome), "two-scan SOF5: " & Code (Outcome)'Image);
      Assert (Planes = [1 .. 64 => 135] & [1 .. 64 => 122], "two-scan SOF5 samples");

      Difference (DC_First, 1);
      Put (Refinement, 1, 1);
      Put (End_Of_Band, 0, 1);
      declare
         Refinement_Data : constant Bytes := Finish (Refinement);
         End_Of_Band_Data : constant Bytes := Finish (End_Of_Band);
         DC_First_Data : constant Bytes := Finish (DC_First);
         Progressive : constant Bytes :=
           SOI & DHP (8, 8) & DQT (8) & DHT_DC & DHT_AC & SOF (16#C2#, 8, 8) & SOS (0, 0) & Lossless_Data ([8])
           & SOS (1, 63) & End_Of_Band_Data
           & SOF (16#C6#, 8, 8) & SOS (0, 0, 16#01#) & DC_First_Data & SOS (0, 0, 16#10#) & Refinement_Data
           & SOS (1, 63) & End_Of_Band_Data & EOI;
      begin
         Check_Gray (Progressive, 8, 8, [1 .. 64 => 139], "SOF6 of three scans");
      end;
   end DCT_Several_Scans;

   ---------------------------------------------------------------------------------------------------
   --  Encoder.

   type Encoded (Last : Natural) is record
      Outcome : Jpeglib.Results.Result;
      Data : Bytes (1 .. Last);
   end record;

   function Encode (Options : JE.Options; Format : Img.Pixel_Format; Input : Bytes) return Encoded is
      Pixel : constant Natural := Natural (Img.Bytes_Per_Pixel (Format));
      Source : aliased constant Bytes := Input;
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
              (Width => 16, Height => 8, Format => Format, Stride => Jpeglib.Row_Stride (16 * Pixel),
               Accessible_Bytes => Jpeglib.Byte_Count (Source'Length)),
            Storage => Source'Unchecked_Access));
      declare
         Last : constant Natural :=
           (if Jpeglib.Results.Succeeded (Outcome) then Natural (Jpeglib.Streams.Offset (Target)) else 0);
      begin
         return (Last => Last, Outcome => Outcome, Data => Storage (1 .. Last));
      end;
   end Encode;

   --  The marker codes of Data's segments in order, the entropy-coded data and RSTm skipped.
   function Marker_Codes (Data : Bytes) return Bytes is
      Result : Bytes (1 .. Data'Length) := [others => 0];
      Count : Natural := 0;
      Position : Positive := Data'First;
   begin
      while Position < Data'Last loop
         if Data (Position) = 16#FF# and then Data (Position + 1) not in 16#00# | 16#D0# .. 16#D7# | 16#FF# then
            Count := Count + 1;
            Result (Count) := Data (Position + 1);
            if Data (Position + 1) in 16#D8# | 16#D9# then
               Position := Position + 2;
            else
               Position := Position + 2 + Natural (Data (Position + 2)) * 256 + Natural (Data (Position + 3));
            end if;
         else
            Position := Position + 1;
         end if;
      end loop;
      return Result (1 .. Count);
   end Marker_Codes;

   function Position (Codes : Bytes; Marker : Jpeglib.Byte) return Natural is
   begin
      for Index in Codes'Range loop
         if Codes (Index) = Marker then
            return Index;
         end if;
      end loop;
      return 0;
   end Position;

   function Decoded (Item : Encoded; Format : Img.Pixel_Format; Label : String) return Bytes is
      Pixel : constant Natural := Natural (Img.Bytes_Per_Pixel (Format));
      Input : aliased constant Bytes := Item.Data;
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      Storage : aliased Bytes := [1 .. 16 * 8 * Pixel => 0];
      View : Img.Mutable_Image_View :=
        (Descriptor =>
           (Width => 16, Height => 8, Format => Format, Stride => Jpeglib.Row_Stride (16 * Pixel),
            Accessible_Bytes => Jpeglib.Byte_Count (Storage'Length)),
         Storage => Storage'Unchecked_Access);
      Outcome : Jpeglib.Results.Result;
   begin
      Assert (Jpeglib.Results.Succeeded (Item.Outcome), Label & ": encode failed: " & Code (Item.Outcome)'Image);
      Jpeglib.Streams.Open (Source, Input'Unchecked_Access);
      JD.Initialize (Decoder, Source'Access, (Output_Format => Format, others => <>));
      Outcome := JD.Decode_Image (Decoder, View);
      Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": decode failed: " & Code (Outcome)'Image);
      return Storage;
   end Decoded;

   --  Two flat 8 x 8 blocks, 200 and 50 grey or red and blue, so that no DC difference is zero.
   Gray_Picture : constant Bytes := [for Index in 1 .. 128 => (if (Index - 1) mod 16 < 8 then 200 else 50)];
   Colour_Picture : constant Bytes :=
     [for Index in 1 .. 384 =>
        (if ((Index - 1) / 3) mod 16 < 8 then (if (Index - 1) mod 3 = 0 then 255 else 0)
         else (if (Index - 1) mod 3 = 2 then 255 else 0))];
   --  The same two blocks with a grey and an alpha channel, and with four CMYK channels, every channel
   --  differing between the blocks.
   Gray_Alpha_Values : constant array (0 .. 1, 0 .. 1) of Jpeglib.Byte := [[200, 220], [50, 30]];
   Gray_Alpha_Picture : constant Bytes :=
     [for Index in 1 .. 256 => Gray_Alpha_Values (((Index - 1) / 2) mod 16 / 8, (Index - 1) mod 2)];
   CMYK_Values : constant array (0 .. 1, 0 .. 3) of Jpeglib.Byte := [[200, 40, 120, 220], [50, 190, 30, 60]];
   CMYK_Picture : constant Bytes :=
     [for Index in 1 .. 512 => CMYK_Values (((Index - 1) / 4) mod 16 / 8, (Index - 1) mod 4)];

   function Picture (Format : Img.Pixel_Format) return Bytes is
     (case Format is
        when Img.Gray_8 => Gray_Picture,
        when Img.Gray_Alpha_16 => Gray_Alpha_Picture,
        when Img.CMYK_32 => CMYK_Picture,
        when others => Colour_Picture);

   --  T.81 J.1: in the hierarchical progressive process the differential frames are progressive (SOF6,
   --  SOF14). A differential mode with a progressive script writes DHP, the progressive frame, then a
   --  differential progressive frame of zero coefficients, and decodes to the samples of the plain
   --  progressive encode.
   procedure Encoder_Differential_Progressive (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      type Mode_List is array (Positive range <>) of JE.Encoding_Mode;
      Modes : constant Mode_List :=
        [JE.Differential_Sequential_DCT, JE.Arithmetic_Differential_Sequential_DCT,
         JE.Hierarchical_Differential_Sequential_DCT, JE.Hierarchical_Arithmetic_Differential_Sequential_DCT];
   begin
      for Mode of Modes loop
         for Format of Format_List'[Img.Gray_8, Img.RGB_24] loop
            declare
               Arithmetic : constant Boolean :=
                 Mode in JE.Arithmetic_Differential_Sequential_DCT
                       | JE.Hierarchical_Arithmetic_Differential_Sequential_DCT;
               Label : constant String := Mode'Image & " " & Format'Image;
               Input : constant Bytes := (if Format = Img.Gray_8 then Gray_Picture else Colour_Picture);
               Options : constant JE.Options :=
                 (Mode => Mode, Progressive => JE.Balanced_Progressive, Subsampling => JE.Subsampling_444,
                  others => <>);
               Plain : constant Encoded :=
                 Encode
                   ((Options with delta
                       Mode => (if Arithmetic then JE.Arithmetic_Sequential_DCT else JE.Sequential_DCT)),
                    Format, Input);
               Item : constant Encoded := Encode (Options, Format, Input);
               Codes : constant Bytes := Marker_Codes (Item.Data);
               First : constant Jpeglib.Byte := (if Arithmetic then 16#CA# else 16#C2#);
               Second : constant Jpeglib.Byte := (if Arithmetic then 16#CE# else 16#C6#);
            begin
               Assert
                 (Jpeglib.Results.Succeeded (Item.Outcome), Label & ": encode failed: " & Code (Item.Outcome)'Image);
               Assert (Position (Codes, 16#DE#) > 0, Label & ": no DHP");
               Assert
                 (Position (Codes, First) > Position (Codes, 16#DE#), Label & ": no progressive frame after DHP");
               Assert
                 (Position (Codes, Second) > Position (Codes, First), Label & ": no differential progressive frame");
               Assert
                 (Decoded (Item, Format, Label) = Decoded (Plain, Format, Label & " plain"),
                  Label & ": differs from the plain progressive encode");
            end;
         end loop;
      end loop;
   end Encoder_Differential_Progressive;

   --  The zero-residual differential frame codes every DC difference as 0, so Optimize_Huffman must give
   --  category 0 a code even when no DC difference of the first frame is zero.
   procedure Encoder_Optimized_Zero_Residual (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      type Mode_List is array (Positive range <>) of JE.Encoding_Mode;
      Modes : constant Mode_List :=
        [JE.Differential_Sequential_DCT, JE.Hierarchical_Sequential_DCT, JE.Hierarchical_Differential_Sequential_DCT];
   begin
      for Mode of Modes loop
         for Script of Script_List'[JE.No_Progressive, JE.Balanced_Progressive] loop
            for Format of Format_List'[Img.Gray_8, Img.RGB_24, Img.Gray_Alpha_16, Img.CMYK_32] loop
               declare
                  Label : constant String := Mode'Image & " " & Script'Image & " " & Format'Image & " optimized";
                  Input : constant Bytes := Picture (Format);
                  Options : constant JE.Options :=
                    (Mode => Mode, Progressive => Script, Subsampling => JE.Subsampling_444,
                     Optimize_Huffman => True, others => <>);
                  Plain : constant Encoded :=
                    Encode ((Options with delta Mode => JE.Sequential_DCT, Optimize_Huffman => False), Format, Input);
                  Optimized : constant Encoded := Encode (Options, Format, Input);
               begin
                  Assert
                    (Decoded (Optimized, Format, Label) = Decoded (Plain, Format, Label & " plain"),
                     Label & ": differs from the plain encode");
               end;
            end loop;
         end loop;
      end loop;
   end Encoder_Optimized_Zero_Residual;

   --  The differential lossless frame's scan header has Ss = 0 (J.1.3.2) in every differential mode.
   procedure Encoder_Differential_Lossless_Ss (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      type Mode_List is array (Positive range <>) of JE.Encoding_Mode;
      Modes : constant Mode_List :=
        [JE.Differential_Lossless_Huffman, JE.Arithmetic_Differential_Lossless,
         JE.Hierarchical_Differential_Lossless_Huffman, JE.Hierarchical_Arithmetic_Differential_Lossless];
   begin
      for Mode of Modes loop
         declare
            Item : constant Encoded := Encode ((Mode => Mode, others => <>), Img.Gray_8, Gray_Picture);
            Label : constant String := Mode'Image;
            Frame_Seen : Boolean := False;
            Checked : Boolean := False;
            Index : Positive := Item.Data'First;
         begin
            Assert (Jpeglib.Results.Succeeded (Item.Outcome), Label & ": encode failed: " & Code (Item.Outcome)'Image);
            while Index < Item.Data'Last - 6 loop
               if Item.Data (Index) = 16#FF# and then Item.Data (Index + 1) in 16#C7# | 16#CF# then
                  Frame_Seen := True;
               elsif Frame_Seen and then Item.Data (Index) = 16#FF# and then Item.Data (Index + 1) = 16#DA# then
                  --  SOS: Ls (2), Ns, then Ns pairs, then Ss.
                  Assert (Item.Data (Index + 5 + 2 * Natural (Item.Data (Index + 4))) = 0, Label & ": Ss is not 0");
                  Checked := True;
               end if;
               Index := Index + 1;
            end loop;
            Assert (Checked, Label & ": no differential lossless scan");
            Assert (Decoded (Item, Img.Gray_8, Label) = Gray_Picture, Label & ": samples differ");
         end;
      end loop;
   end Encoder_Differential_Lossless_Ss;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Lossless_EXP_Upsampling'Access, "hierarchical_fix.lossless_exp_upsampling");
      Register_Routine (T, Lossless_Point_Transform'Access, "hierarchical_fix.lossless_point_transform");
      Register_Routine (T, Lossless_Frame_Chain'Access, "hierarchical_fix.lossless_frame_chain");
      Register_Routine
        (T, Lossless_Separate_Scans_And_Padding'Access, "hierarchical_fix.lossless_separate_scans_and_padding");
      Register_Routine (T, Lossless_Restart_Whole_Rows'Access, "hierarchical_fix.lossless_restart_whole_rows");
      Register_Routine (T, Lossless_Scan_Header_Ss'Access, "hierarchical_fix.lossless_scan_header_ss");
      Register_Routine (T, Hierarchical_Sequence_Rules'Access, "hierarchical_fix.sequence_rules");
      Register_Routine (T, DCT_EXP_And_Frames'Access, "hierarchical_fix.dct_exp_and_frames");
      Register_Routine (T, DCT_Several_Scans'Access, "hierarchical_fix.dct_several_scans");
      Register_Routine
        (T, Encoder_Differential_Progressive'Access, "hierarchical_fix.encoder_differential_progressive");
      Register_Routine
        (T, Encoder_Optimized_Zero_Residual'Access, "hierarchical_fix.encoder_optimized_zero_residual");
      Register_Routine
        (T, Encoder_Differential_Lossless_Ss'Access, "hierarchical_fix.encoder_differential_lossless_ss");
   end Register_Tests;
end Jpeglib_Testing.Test_Hierarchical_Fixes;
