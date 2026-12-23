with AUnit.Assertions;
with Jpeglib.Coefficients;
with Jpeglib.Decoding;
with Jpeglib.Encoding;
with Jpeglib.Errors;
with Jpeglib.Images;
with Jpeglib.Internal.Bit_Streams;
with Jpeglib.Internal.Coefficients;
with Jpeglib.Internal.Frames;
with Jpeglib.Internal.Huffman;
with Jpeglib.Internal.Markers;
with Jpeglib.Internal.Scans;
with Jpeglib.Internal.Segments;
with Jpeglib.Internal.Writers;
with Jpeglib.Results;
with Jpeglib.Streams;
with Jpeglib_Testing.Baseline_Scan_Encoder;

package body Jpeglib_Testing.Test_Scan_Order is
   use AUnit.Assertions;
   use type Jpeglib.Byte;
   use type Jpeglib.Block_Count;
   use type Jpeglib.Coefficients.DCT_Block;
   use type Jpeglib.Coefficients.DCT_Block_Array;
   use type Jpeglib.Restart_Interval;
   use type Jpeglib.Errors.Error_Code;
   use type Jpeglib.Streams.Byte_Array;

   package JC renames Jpeglib.Coefficients;
   package JD renames Jpeglib.Decoding;
   package JE renames Jpeglib.Encoding;
   package JI renames Jpeglib.Images;
   package Frames renames Jpeglib.Internal.Frames;
   package Scans renames Jpeglib.Internal.Scans;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("sequential scan order and grouping, lossless Ah");
   end Name;

   function Image (Code : Jpeglib.Errors.Error_Code) return String renames Jpeglib.Errors.Error_Code'Image;

   function Code (Item : Jpeglib.Results.Result) return Jpeglib.Errors.Error_Code is
     (if Jpeglib.Results.Succeeded (Item) then Jpeglib.Errors.No_Error else Item.First_Error.Code);

   --  A JPEG stream.
   type Encoded (Last : Natural) is record
      Data : aliased Jpeglib.Streams.Byte_Array (1 .. Last);
   end record;

   ---------------------------------------------------------------------------------------------------------
   --  Hand-built Huffman streams
   ---------------------------------------------------------------------------------------------------------

   --  A frame component: its sampling factors.
   type Sampling is record
      H : Positive := 1;
      V : Positive := 1;
   end record;
   type Sampling_List is array (Positive range <>) of Sampling;

   --  The frame components of one scan, in frame order; 0 ends the list.
   type Scan_Members is array (1 .. 3) of Natural;
   --  The scans of a frame, in stream order.
   type Scan_Plan is array (Positive range <>) of Scan_Members;

   --  The coefficients of the image, a function of the component and the block's position in its grid; the
   --  MCU padding blocks, outside the blocks the samples reach, are zero, so every coding of the image,
   --  interleaved or not, has the same coefficients.
   function Expected_Block
     (Frame : Frames.Frame;
      Component : Jpeglib.Component_Index;
      Row : Natural;
      Column : Natural) return JC.DCT_Block
   is
      Item : constant Frames.Frame_Component := Frames.Component (Frame, Component);
      C : constant Integer := Integer (Component);
      Result : JC.DCT_Block := [others => 0];
   begin
      if Row < Natural (Item.Block_Rows) and then Column < Natural (Item.Block_Columns) then
         Result (0) := JC.Quantized_Coefficient (((C * 53 + Row * 17 + Column * 29) mod 61 - 30) * 4);
         Result (1) := JC.Quantized_Coefficient ((Row + 2 * Column + C) mod 7 - 3);
         Result (8) := JC.Quantized_Coefficient ((3 * Row + Column + 2 * C) mod 5 - 2);
         Result (9) := JC.Quantized_Coefficient ((Row * Column + C) mod 3 - 1);
      end if;
      return Result;
   end Expected_Block;

   --  The segment Bytes (its length field, then the payload) opened as Marker's.
   function Parse_Frame (Bytes : Jpeglib.Streams.Byte_Array) return Frames.Frame is
      Storage : aliased constant Jpeglib.Streams.Byte_Array := Bytes;
      Source : aliased Jpeglib.Streams.Memory_Source;
   begin
      Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
      declare
         Segment : Jpeglib.Internal.Segments.Segment_Reader :=
           Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.SOF0, 0);
      begin
         return Frames.Parse_SOF (Segment, Jpeglib.Baseline_DCT);
      end;
   end Parse_Frame;

   function Parse_Scan (Frame : Frames.Frame; Bytes : Jpeglib.Streams.Byte_Array) return Scans.Scan is
      Storage : aliased constant Jpeglib.Streams.Byte_Array := Bytes;
      Source : aliased Jpeglib.Streams.Memory_Source;
   begin
      Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
      declare
         Segment : Jpeglib.Internal.Segments.Segment_Reader :=
           Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.SOS, 0);
      begin
         return Scans.Parse_SOS (Frame, Segment);
      end;
   end Parse_Scan;

   procedure Add_Table
     (Tables : in out Jpeglib.Internal.Huffman.Huffman_State;
      Class : Jpeglib.Internal.Huffman.Huffman_Class;
      Definition : Jpeglib.Internal.Huffman.Huffman_Definition)
   is
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 512 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Outcome := Jpeglib.Internal.Writers.Write_DHT (Target, Class, 0, Definition);
      Assert (Jpeglib.Results.Succeeded (Outcome), "write DHT");
      declare
         Last : constant Natural := Natural (Jpeglib.Streams.Offset (Target));
         Segment_Bytes : aliased constant Jpeglib.Streams.Byte_Array := Storage (3 .. Last);
         Source : aliased Jpeglib.Streams.Memory_Source;
      begin
         Jpeglib.Streams.Open (Source, Segment_Bytes'Unchecked_Access);
         declare
            Segment : Jpeglib.Internal.Segments.Segment_Reader :=
              Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.DHT, 0);
         begin
            Outcome := Jpeglib.Internal.Huffman.Parse_DHT (Tables, Segment);
            Assert (Jpeglib.Results.Succeeded (Outcome), "parse DHT");
         end;
      end;
   end Add_Table;

   --  A baseline Huffman stream of Width x Height with components 1 .. Components'Length (identifiers 1, 2,
   --  3, every quantization value 2, the standard luminance tables for all of them) coding Expected_Block
   --  in the scans of Plan, with a DRI segment when Restart is not 0.
   function Build
     (Width : Positive;
      Height : Positive;
      Components : Sampling_List;
      Plan : Scan_Plan;
      Restart : Jpeglib.Restart_Interval := 0) return Encoded
   is
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 65_536 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Outcome : Jpeglib.Results.Result;
      Tables : Jpeglib.Internal.Huffman.Huffman_State;
      SOF : Jpeglib.Streams.Byte_Array (1 .. 8 + 3 * Components'Length);
      Frame : Frames.Frame;

      procedure Put (Bytes : Jpeglib.Streams.Byte_Array) is
         Written : constant Jpeglib.Streams.Destination_Result := Target.Write (Bytes);
      begin
         Assert (Written.Result.Code = Jpeglib.Errors.No_Error and then Natural (Written.Count) = Bytes'Length,
                 "write");
      end Put;
   begin
      SOF (1 .. 8) :=
        [0, Jpeglib.Byte (SOF'Length), 8,
         Jpeglib.Byte (Height / 256), Jpeglib.Byte (Height mod 256),
         Jpeglib.Byte (Width / 256), Jpeglib.Byte (Width mod 256),
         Jpeglib.Byte (Components'Length)];
      for Index in Components'Range loop
         SOF (9 + 3 * (Index - Components'First) .. 11 + 3 * (Index - Components'First)) :=
           [Jpeglib.Byte (Index - Components'First + 1),
            Jpeglib.Byte (Components (Index).H * 16 + Components (Index).V),
            0];
      end loop;
      Frame := Parse_Frame (SOF);
      Assert (Jpeglib.Results.Succeeded (Frames.Status (Frame)), "frame header");
      Add_Table (Tables, Jpeglib.Internal.Huffman.DC, Jpeglib.Internal.Huffman.Standard_Luminance_DC);
      Add_Table (Tables, Jpeglib.Internal.Huffman.AC, Jpeglib.Internal.Huffman.Standard_Luminance_AC);

      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      Put ([16#FF#, 16#D8#, 16#FF#, 16#DB#, 0, 67, 0] & [1 .. 64 => 2]);
      Put ([16#FF#, 16#C0#] & SOF);
      Outcome :=
        Jpeglib.Internal.Writers.Write_DHT
          (Target, Jpeglib.Internal.Huffman.DC, 0, Jpeglib.Internal.Huffman.Standard_Luminance_DC);
      Assert (Jpeglib.Results.Succeeded (Outcome), "DC table");
      Outcome :=
        Jpeglib.Internal.Writers.Write_DHT
          (Target, Jpeglib.Internal.Huffman.AC, 0, Jpeglib.Internal.Huffman.Standard_Luminance_AC);
      Assert (Jpeglib.Results.Succeeded (Outcome), "AC table");
      if Restart /= 0 then
         Put ([16#FF#, 16#DD#, 0, 4, Jpeglib.Byte (Restart / 256), Jpeglib.Byte (Restart mod 256)]);
      end if;

      for Members of Plan loop
         declare
            Count : constant Natural := (if Members (3) /= 0 then 3 elsif Members (2) /= 0 then 2 else 1);
            SOS : Jpeglib.Streams.Byte_Array (1 .. 6 + 2 * Count);
            Scan : Scans.Scan;
            Last : Natural := 0;
            Blocks : JC.DCT_Block_Array (1 .. Natural (Frames.Total_Blocks (Frame)));

            procedure Add (Block : JC.DCT_Block) is
            begin
               Last := Last + 1;
               Blocks (Last) := Block;
            end Add;
         begin
            SOS (1 .. 3) := [0, Jpeglib.Byte (SOS'Length), Jpeglib.Byte (Count)];
            for Index in 1 .. Count loop
               SOS (2 + 2 * Index .. 3 + 2 * Index) := [Jpeglib.Byte (Members (Index)), 0];
            end loop;
            SOS (SOS'Last - 2 .. SOS'Last) := [0, 63, 0];
            Scan := Parse_Scan (Frame, SOS);
            Assert (Jpeglib.Results.Succeeded (Scans.Status (Scan)), "scan header");

            if Count = 1 then
               declare
                  Component : constant Jpeglib.Component_Index := Jpeglib.Component_Index (Members (1));
                  Item : constant Frames.Frame_Component := Frames.Component (Frame, Component);
               begin
                  for Row in 0 .. Natural (Item.Block_Rows) - 1 loop
                     for Column in 0 .. Natural (Item.Block_Columns) - 1 loop
                        Add (Expected_Block (Frame, Component, Row, Column));
                     end loop;
                  end loop;
               end;
            else
               for MCU_R in 0 .. Natural (Frames.MCU_Rows (Frame)) - 1 loop
                  for MCU_C in 0 .. Natural (Frames.MCU_Columns (Frame)) - 1 loop
                     for Index in 1 .. Count loop
                        declare
                           Component : constant Jpeglib.Component_Index := Jpeglib.Component_Index (Members (Index));
                           Item : constant Frames.Frame_Component := Frames.Component (Frame, Component);
                        begin
                           for V in 0 .. Natural (Item.Vertical_Sampling) - 1 loop
                              for H in 0 .. Natural (Item.Horizontal_Sampling) - 1 loop
                                 Add
                                   (Expected_Block
                                      (Frame,
                                       Component,
                                       MCU_R * Natural (Item.Vertical_Sampling) + V,
                                       MCU_C * Natural (Item.Horizontal_Sampling) + H));
                              end loop;
                           end loop;
                        end;
                     end loop;
                  end loop;
               end loop;
            end if;

            Put ([16#FF#, 16#DA#] & SOS);
            declare
               Bits : Jpeglib.Internal.Bit_Streams.Bit_Writer (Target'Access);
               Result : constant Jpeglib.Internal.Coefficients.Scan_Result :=
                 Jpeglib_Testing.Baseline_Scan_Encoder.Encode_Baseline_Scan
                   (Frame, Scan, Tables, Bits, Blocks (1 .. Last), Restart);
            begin
               Assert (Jpeglib.Results.Succeeded (Result.Outcome), "scan encode: " & Image (Code (Result.Outcome)));
            end;
         end;
      end loop;
      Put ([16#FF#, 16#D9#]);

      declare
         Last : constant Natural := Natural (Jpeglib.Streams.Offset (Target));
      begin
         return (Last => Last, Data => Storage (1 .. Last));
      end;
   end Build;

   ---------------------------------------------------------------------------------------------------------
   --  Decoding
   ---------------------------------------------------------------------------------------------------------

   --  The frame of Item, from its first SOF segment, for Expected_Block.
   function Frame_Of (Item : Encoded) return Frames.Frame is
      Position : Positive := 3;
   begin
      loop
         declare
            Marker : constant Jpeglib.Byte := Item.Data (Position + 1);
            Length : constant Natural :=
              Natural (Item.Data (Position + 2)) * 256 + Natural (Item.Data (Position + 3));
         begin
            if Marker in 16#C0# .. 16#C2# then
               return Parse_Frame (Item.Data (Position + 2 .. Position + Length + 1));
            end if;
            Position := Position + Length + 2;
         end;
      end loop;
   end Frame_Of;

   --  The pixels of Item decoded to Format.
   function Pixels
     (Item : Encoded;
      Width : Positive;
      Height : Positive;
      Format : JI.Pixel_Format) return Jpeglib.Streams.Byte_Array
   is
      Data : aliased constant Jpeglib.Streams.Byte_Array := Item.Data;
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      Bytes : constant Natural := Natural (JI.Bytes_Per_Pixel (Format));
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. Width * Height * Bytes => 0];
      View : JI.Mutable_Image_View :=
        (Descriptor => (Width => Jpeglib.Image_Width (Width), Height => Jpeglib.Image_Height (Height),
                        Format => Format, Stride => Jpeglib.Row_Stride (Width * Bytes),
                        Accessible_Bytes => Jpeglib.Byte_Count (Storage'Length)),
         Storage => Storage'Unchecked_Access);
      Outcome : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Source, Data'Unchecked_Access);
      JD.Initialize (Decoder, Source'Access, (Output_Format => Format, others => <>));
      Outcome := JD.Decode_Image (Decoder, View);
      Assert (Jpeglib.Results.Succeeded (Outcome), "decode image: " & Image (Code (Outcome)));
      return Storage;
   end Pixels;

   --  The coefficients of Item from Decode_Coefficients.
   function Coefficients_Of (Item : Encoded) return JC.DCT_Block_Array is
      Data : aliased constant Jpeglib.Streams.Byte_Array := Item.Data;
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      Outcome : Jpeglib.Results.Result;
      Decoded : Jpeglib.Block_Count;
   begin
      Jpeglib.Streams.Open (Source, Data'Unchecked_Access);
      JD.Initialize (Decoder, Source'Access);
      Outcome := JD.Read_Header (Decoder);
      Assert (Jpeglib.Results.Succeeded (Outcome), "read header: " & Image (Code (Outcome)));
      declare
         --  Set to a value no decoded block has, so blocks the decoder leaves alone show.
         Blocks : JC.DCT_Block_Array (1 .. Natural (JD.Header (Decoder).Coefficient_Blocks)) :=
           [others => [others => 999]];
      begin
         Outcome := JD.Decode_Coefficients (Decoder, Blocks, Decoded);
         Assert (Jpeglib.Results.Succeeded (Outcome), "decode coefficients: " & Image (Code (Outcome)));
         return Blocks (1 .. Natural (Decoded));
      end;
   end Coefficients_Of;

   --  Checks that the coefficients of Item are Expected_Block, stored by component as its first scan says:
   --  MCU after MCU when it is interleaved, component after component when it codes one component.
   procedure Check_Coefficients (Label : String; Item : Encoded; Interleaved_First : Boolean) is
      Frame : constant Frames.Frame := Frame_Of (Item);
      Blocks : constant JC.DCT_Block_Array := Coefficients_Of (Item);
      Next : Positive := 1;

      procedure Expect (Component : Jpeglib.Component_Index; Row : Natural; Column : Natural) is
      begin
         Assert (Next <= Blocks'Last, Label & ": too few blocks");
         Assert
           (Blocks (Next) = Expected_Block (Frame, Component, Row, Column),
            Label & ": block" & Next'Image & " is not component" & Component'Image & " row" & Row'Image
            & " column" & Column'Image);
         Next := Next + 1;
      end Expect;
   begin
      if Interleaved_First then
         for MCU_R in 0 .. Natural (Frames.MCU_Rows (Frame)) - 1 loop
            for MCU_C in 0 .. Natural (Frames.MCU_Columns (Frame)) - 1 loop
               for Component in 1 .. Jpeglib.Component_Index (Frames.Components (Frame)) loop
                  declare
                     Item_Component : constant Frames.Frame_Component := Frames.Component (Frame, Component);
                  begin
                     for V in 0 .. Natural (Item_Component.Vertical_Sampling) - 1 loop
                        for H in 0 .. Natural (Item_Component.Horizontal_Sampling) - 1 loop
                           Expect
                             (Component,
                              MCU_R * Natural (Item_Component.Vertical_Sampling) + V,
                              MCU_C * Natural (Item_Component.Horizontal_Sampling) + H);
                        end loop;
                     end loop;
                  end;
               end loop;
            end loop;
         end loop;
      else
         for Component in 1 .. Jpeglib.Component_Index (Frames.Components (Frame)) loop
            for Row in 0 .. Natural (Frames.Component (Frame, Component).Block_Rows) - 1 loop
               for Column in 0 .. Natural (Frames.Component (Frame, Component).Block_Columns) - 1 loop
                  Expect (Component, Row, Column);
               end loop;
            end loop;
         end loop;
      end if;
      Assert (Next = Blocks'Last + 1, Label & ": blocks decoded" & Blocks'Length'Image & ", expected"
              & Natural'Image (Next - 1));
   end Check_Coefficients;

   ---------------------------------------------------------------------------------------------------------
   --  Huffman tests
   ---------------------------------------------------------------------------------------------------------

   Colour_Width : constant := 37;
   Colour_Height : constant := 19;
   --  Y sampled 2 x 2, so its block grid has MCU padding (5 x 3 blocks of 6 x 4); Cb and Cr 1 x 1.
   Colour : constant Sampling_List := [(2, 2), (1, 1), (1, 1)];

   --  Every scan order and grouping of three components gives the coefficients and pixels of the
   --  interleaved scan, with and without restart intervals.
   procedure Huffman_Three_Components (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      type Case_Item is record
         Label : String (1 .. 12);
         Plan : Scan_Plan (1 .. 3);
         Scans : Positive;
      end record;
      Cases : constant array (Positive range <>) of Case_Item :=
        [("[1][2][3]   ", [[1, 0, 0], [2, 0, 0], [3, 0, 0]], 3),
         ("[3][1][2]   ", [[3, 0, 0], [1, 0, 0], [2, 0, 0]], 3),
         ("[2][3][1]   ", [[2, 0, 0], [3, 0, 0], [1, 0, 0]], 3),
         ("[3][2][1]   ", [[3, 0, 0], [2, 0, 0], [1, 0, 0]], 3),
         ("[1,2][3]    ", [[1, 2, 0], [3, 0, 0], [0, 0, 0]], 2),
         ("[3][1,2]    ", [[3, 0, 0], [1, 2, 0], [0, 0, 0]], 2),
         ("[2,3][1]    ", [[2, 3, 0], [1, 0, 0], [0, 0, 0]], 2),
         ("[1][2,3]    ", [[1, 0, 0], [2, 3, 0], [0, 0, 0]], 2),
         ("[1,3][2]    ", [[1, 3, 0], [2, 0, 0], [0, 0, 0]], 2),
         ("[2][1,3]    ", [[2, 0, 0], [1, 3, 0], [0, 0, 0]], 2)];
   begin
      for Restart in Jpeglib.Restart_Interval range 0 .. 2 loop
         declare
            Reference : constant Encoded :=
              Build (Colour_Width, Colour_Height, Colour, [[1, 2, 3]], Restart);
            Expected_Pixels : constant Jpeglib.Streams.Byte_Array :=
              Pixels (Reference, Colour_Width, Colour_Height, JI.RGB_24);
         begin
            Check_Coefficients ("P-scan-order [1,2,3] restart" & Restart'Image, Reference, True);
            for Item of Cases loop
               declare
                  Label : constant String := Item.Label & " restart" & Restart'Image;
                  Stream : constant Encoded :=
                    Build (Colour_Width, Colour_Height, Colour, Item.Plan (1 .. Item.Scans), Restart);
               begin
                  Check_Coefficients (Label, Stream, Item.Plan (1) (2) /= 0);
                  Assert
                    (Pixels (Stream, Colour_Width, Colour_Height, JI.RGB_24) = Expected_Pixels,
                     Label & ": pixels differ from the interleaved scan's");
               end;
            end loop;
         end;
      end loop;
   end Huffman_Three_Components;

   --  Two components, each 1 x 1 or the first 2 x 1, coded C2 then C1 decode as C1 then C2.
   procedure Huffman_Two_Components (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Layouts : constant array (1 .. 2) of Sampling_List (1 .. 2) := [[(1, 1), (1, 1)], [(2, 1), (1, 1)]];
   begin
      for Layout of Layouts loop
         declare
            Reference : constant Encoded := Build (20, 12, Layout, [[1, 2, 0]]);
            In_Order : constant Encoded := Build (20, 12, Layout, [[1, 0, 0], [2, 0, 0]]);
            Swapped : constant Encoded := Build (20, 12, Layout, [[2, 0, 0], [1, 0, 0]]);
            Expected_Pixels : constant Jpeglib.Streams.Byte_Array := Pixels (Reference, 20, 12, JI.Gray_Alpha_16);
         begin
            Check_Coefficients ("two [1,2]", Reference, True);
            Check_Coefficients ("two [1][2]", In_Order, False);
            Check_Coefficients ("two [2][1]", Swapped, False);
            Assert (Pixels (In_Order, 20, 12, JI.Gray_Alpha_16) = Expected_Pixels, "two [1][2] pixels");
            Assert (Pixels (Swapped, 20, 12, JI.Gray_Alpha_16) = Expected_Pixels, "two [2][1] pixels");
            Assert (Coefficients_Of (In_Order) = Coefficients_Of (Swapped), "two: swapped coefficients");
         end;
      end loop;
   end Huffman_Two_Components;

   ---------------------------------------------------------------------------------------------------------
   --  Encoder-built arithmetic streams with their scans moved
   ---------------------------------------------------------------------------------------------------------

   type Order is array (Positive range <>) of Positive;

   --  Item with every run of Permutation'Length scans in a row (each an SOS segment and its entropy-coded
   --  data, restart markers included) reordered: scan Permutation (I) of the run comes I-th.
   function Reorder_Scans (Item : Encoded; Permutation : Order) return Encoded is
      type Span is record
         First : Positive := 1;
         Last : Natural := 0;
         Scan : Boolean := False;
      end record;
      Spans : array (1 .. 256) of Span;
      Total : Natural := 0;
      Position : Positive := 3;
      Output : Jpeglib.Streams.Byte_Array (1 .. Item.Last);
      Last : Natural := 2;

      procedure Put (Piece : Span) is
         Length : constant Natural := Piece.Last - Piece.First + 1;
      begin
         Output (Last + 1 .. Last + Length) := Item.Data (Piece.First .. Piece.Last);
         Last := Last + Length;
      end Put;

      Index : Positive := 1;
   begin
      Output (1 .. 2) := Item.Data (1 .. 2);
      while Position <= Item.Last loop
         Assert (Item.Data (Position) = 16#FF#, "marker expected");
         Total := Total + 1;
         Spans (Total).First := Position;
         declare
            Marker : constant Jpeglib.Byte := Item.Data (Position + 1);
         begin
            if Marker = 16#D9# then
               Spans (Total).Last := Position + 1;
               Position := Position + 2;
            else
               Position :=
                 Position + 2 + Natural (Item.Data (Position + 2)) * 256 + Natural (Item.Data (Position + 3));
               if Marker = 16#DA# then
                  Spans (Total).Scan := True;
                  while not (Item.Data (Position) = 16#FF#
                             and then Item.Data (Position + 1) /= 0
                             and then Item.Data (Position + 1) not in 16#D0# .. 16#D7#)
                  loop
                     Position := Position + 1;
                  end loop;
               end if;
               Spans (Total).Last := Position - 1;
            end if;
         end;
      end loop;

      while Index <= Total loop
         if Spans (Index).Scan
           and then Index + Permutation'Length - 1 <= Total
           and then (for all K in 0 .. Permutation'Length - 1 => Spans (Index + K).Scan)
         then
            for K of Permutation loop
               Put (Spans (Index + K - 1));
            end loop;
            Index := Index + Permutation'Length;
         else
            Put (Spans (Index));
            Index := Index + 1;
         end if;
      end loop;
      Assert (Last = Item.Last, "reordered stream length");
      Assert (Output /= Item.Data or else Permutation = [1 .. Permutation'Length => 1], "scans were moved");
      return (Last => Last, Data => Output);
   end Reorder_Scans;

   Arithmetic_Width : constant := 37;
   Arithmetic_Height : constant := 19;

   function Encode
     (Format : JI.Pixel_Format;
      Mode : JE.Encoding_Mode;
      Restart : Jpeglib.Restart_Interval := 0) return Encoded
   is
      Bytes : constant Positive := Positive (JI.Bytes_Per_Pixel (Format));
      Input : aliased Jpeglib.Streams.Byte_Array := [1 .. Arithmetic_Width * Arithmetic_Height * Bytes => 0];
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 131_072 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Coder : JE.Encoder;
      Outcome : Jpeglib.Results.Result;
   begin
      for Y in 0 .. Arithmetic_Height - 1 loop
         for X in 0 .. Arithmetic_Width - 1 loop
            for C in 0 .. Bytes - 1 loop
               Input ((Y * Arithmetic_Width + X) * Bytes + C + 1) :=
                 Jpeglib.Byte ((case C is
                                  when 0 => X * 6,
                                  when 1 => 255 - Y * 12,
                                  when others => (X * 5 + Y * 9) mod 256));
            end loop;
         end loop;
      end loop;
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      JE.Initialize
        (Coder, Target'Access,
         (Quality => 90, Mode => Mode, Subsampling => JE.Subsampling_420, Restart => Restart, others => <>));
      Outcome := JE.Encode_Image
        (Coder, (Descriptor => (Width => Arithmetic_Width, Height => Arithmetic_Height, Format => Format,
                                Stride => Jpeglib.Row_Stride (Arithmetic_Width * Bytes),
                                Accessible_Bytes => Jpeglib.Byte_Count (Input'Length)),
                 Storage => Input'Unchecked_Access));
      Assert (Jpeglib.Results.Succeeded (Outcome), "encode: " & Image (Code (Outcome)));
      declare
         Last : constant Natural := Natural (Jpeglib.Streams.Offset (Target));
      begin
         return (Last => Last, Data => Storage (1 .. Last));
      end;
   end Encode;

   --  Arithmetic sequential streams, whose encoder codes each component in its own scan, with the scans
   --  moved: the same coefficients and pixels. Three components with Y sampled 2 x 2, and grey plus alpha;
   --  with and without restarts; a hierarchical image with a differential frame.
   procedure Arithmetic_Scans_Moved (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      procedure Check
        (Label : String;
         Item : Encoded;
         Permutation : Order;
         Format : JI.Pixel_Format;
         Check_Blocks : Boolean := True)
      is
         Moved : constant Encoded := Reorder_Scans (Item, Permutation);
      begin
         if Check_Blocks then
            Assert (Coefficients_Of (Moved) = Coefficients_Of (Item), Label & ": coefficients differ");
         end if;
         Assert
           (Pixels (Moved, Arithmetic_Width, Arithmetic_Height, Format)
            = Pixels (Item, Arithmetic_Width, Arithmetic_Height, Format),
            Label & ": pixels differ");
      end Check;
   begin
      for Restart in Jpeglib.Restart_Interval range 0 .. 1 loop
         declare
            Colour_Item : constant Encoded := Encode (JI.RGB_24, JE.Arithmetic_Sequential_DCT, Restart);
            Grey_Item : constant Encoded := Encode (JI.Gray_Alpha_16, JE.Arithmetic_Sequential_DCT, Restart);
            Suffix : constant String := " restart" & Restart'Image;
         begin
            Check ("arithmetic [3][1][2]" & Suffix, Colour_Item, [3, 1, 2], JI.RGB_24);
            Check ("arithmetic [2][3][1]" & Suffix, Colour_Item, [2, 3, 1], JI.RGB_24);
            Check ("arithmetic [3][2][1]" & Suffix, Colour_Item, [3, 2, 1], JI.RGB_24);
            Check ("arithmetic grey alpha [2][1]" & Suffix, Grey_Item, [2, 1], JI.Gray_Alpha_16);
         end;
      end loop;
      Check
        ("hierarchical arithmetic [3][1][2]",
         Encode (JI.RGB_24, JE.Hierarchical_Arithmetic_Differential_Sequential_DCT),
         [3, 1, 2],
         JI.RGB_24);
   end Arithmetic_Scans_Moved;

   ---------------------------------------------------------------------------------------------------------
   --  Lossless Ah
   ---------------------------------------------------------------------------------------------------------

   --  The outcome of decoding Item to grey pixels.
   function Decode_Outcome (Item : Encoded; Format : JI.Pixel_Format) return Jpeglib.Results.Result is
      Data : aliased constant Jpeglib.Streams.Byte_Array := Item.Data;
      Source : aliased Jpeglib.Streams.Memory_Source;
      Decoder : JD.Decoder;
      Bytes : constant Natural := Natural (JI.Bytes_Per_Pixel (Format));
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. Arithmetic_Width * Arithmetic_Height * Bytes => 0];
      View : JI.Mutable_Image_View :=
        (Descriptor => (Width => Arithmetic_Width, Height => Arithmetic_Height, Format => Format,
                        Stride => Jpeglib.Row_Stride (Arithmetic_Width * Bytes),
                        Accessible_Bytes => Jpeglib.Byte_Count (Storage'Length)),
         Storage => Storage'Unchecked_Access);
   begin
      Jpeglib.Streams.Open (Source, Data'Unchecked_Access);
      JD.Initialize (Decoder, Source'Access, (Output_Format => Format, others => <>));
      return JD.Decode_Image (Decoder, View);
   end Decode_Outcome;

   --  Item with the Ah nibble of its Which-th SOS segment set to Ah.
   function With_Ah (Item : Encoded; Which : Positive; Ah : Jpeglib.Byte) return Encoded is
      Result : Encoded := Item;
      Seen : Natural := 0;
      Position : Positive := 3;
   begin
      loop
         Assert (Position < Item.Last, "SOS segment" & Which'Image & " not found");
         if Item.Data (Position) = 16#FF# and then Item.Data (Position + 1) = 16#DA# then
            Seen := Seen + 1;
            if Seen = Which then
               declare
                  Length : constant Natural :=
                    Natural (Item.Data (Position + 2)) * 256 + Natural (Item.Data (Position + 3));
                  Approximation : constant Positive := Position + 1 + Length;
               begin
                  Assert (Item.Data (Approximation) / 16 = 0, "the encoder wrote Ah = 0");
                  Result.Data (Approximation) := Ah * 16 + Item.Data (Approximation) mod 16;
                  return Result;
               end;
            end if;
         end if;
         Position := Position + 1;
      end loop;
   end With_Ah;

   --  Every SOS segment of Item has Ah = 0.
   function Every_Ah_Zero (Item : Encoded) return Boolean is
   begin
      for Position in 1 .. Item.Last - 3 loop
         if Item.Data (Position) = 16#FF# and then Item.Data (Position + 1) = 16#DA#
           and then Item.Data (Position + 1 + Natural (Item.Data (Position + 2)) * 256
                               + Natural (Item.Data (Position + 3))) / 16 /= 0
         then
            return False;
         end if;
      end loop;
      return True;
   end Every_Ah_Zero;

   --  T.81 Table B.3: Ah is 0 in a lossless scan. A lossless or differential lossless scan with Ah = 1 is
   --  refused with Scan_Invalid_Definition; the encoder writes Ah = 0, and those streams decode.
   procedure Lossless_Ah_Must_Be_Zero (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      type Case_Item is record
         Mode : JE.Encoding_Mode;
         Scan : Positive;
      end record;
      Cases : constant array (Positive range <>) of Case_Item :=
        [(JE.Lossless_Huffman, 1),
         (JE.Arithmetic_Lossless, 1),
         (JE.Hierarchical_Differential_Lossless_Huffman, 2),
         (JE.Hierarchical_Arithmetic_Differential_Lossless, 2)];
   begin
      for Item of Cases loop
         for Format in JI.Gray_8 .. JI.RGB_24 loop
            declare
               Label : constant String := JE.Encoding_Mode'Image (Item.Mode) & " " & JI.Pixel_Format'Image (Format);
               Stream : constant Encoded := Encode (Format, Item.Mode);
               Outcome : Jpeglib.Results.Result;
            begin
               Assert (Every_Ah_Zero (Stream), Label & ": the encoder wrote Ah /= 0");
               Outcome := Decode_Outcome (Stream, Format);
               Assert (Jpeglib.Results.Succeeded (Outcome), Label & ": Ah = 0 refused: " & Image (Code (Outcome)));
               Outcome := Decode_Outcome (With_Ah (Stream, Item.Scan, 1), Format);
               Assert
                 (Code (Outcome) = Jpeglib.Errors.Scan_Invalid_Definition,
                  Label & ": Ah = 1 gave " & Image (Code (Outcome)));
            end;
         end loop;
      end loop;
   end Lossless_Ah_Must_Be_Zero;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Huffman_Three_Components'Access, "scan_order.huffman_three_components");
      Register_Routine (T, Huffman_Two_Components'Access, "scan_order.huffman_two_components");
      Register_Routine (T, Arithmetic_Scans_Moved'Access, "scan_order.arithmetic_scans_moved");
      Register_Routine (T, Lossless_Ah_Must_Be_Zero'Access, "scan_order.lossless_ah_zero");
   end Register_Tests;
end Jpeglib_Testing.Test_Scan_Order;
