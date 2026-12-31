with Ada.Unchecked_Deallocation;
with Interfaces;

with Jpeglib.Errors;
with Jpeglib.Internal.Arithmetic;
with Jpeglib.Internal.Block_Heap;
with Jpeglib.Internal.Bytes;
with Jpeglib.Internal.Decoding_Support;
with Jpeglib.Internal.Huffman;
with Jpeglib.Internal.Heap_Boxes;
with Jpeglib.Internal.Huffman_Heap;
with Jpeglib.Internal.Lossless_Heap;
with Jpeglib.Internal.Lossless_Coding;
with Jpeglib.Internal.Restarts;
with Jpeglib.Internal.Scans;
with Jpeglib.Internal.Segments;

package body Jpeglib.Internal.Decoder_Continuations is
   use type Interfaces.Integer_64;
   use type Internal.Frames.Sampling_Factor;
   use type Internal.Bit_Streams.Entropy_Byte_Kind;
   use type Internal.Bit_Streams.Entropy_Bits;
   use type Jpeglib.Coefficients.Quantized_Coefficient;

   package Coding renames Internal.Lossless_Coding;
   --  A lossless scan's statistics on the heap.
   package Bin_Boxes is new Internal.Heap_Boxes (Coding.Bin_Set);

   procedure Free is new Ada.Unchecked_Deallocation (Sample_Values, Sample_Values_Access);
   procedure Free is new Ada.Unchecked_Deallocation (Component_Plane_Array, Component_Plane_Array_Access);

   Integer_Bytes : constant Byte_Count := Byte_Count (Integer'Size / 8);

   overriding procedure Finalize (Item : in out Reconstruction) is
   begin
      if Item.Planes /= null then
         for Plane of Item.Planes.all loop
            Free (Plane.Data);
         end loop;
         Free (Item.Planes);
      end if;
   end Finalize;

   function Plane_Bytes (Item : Reconstruction) return Byte_Count is
      Total : Byte_Count := 0;
   begin
      if Item.Planes = null then
         return 0;
      end if;
      for Plane of Item.Planes.all loop
         Total := Total + Byte_Count (Plane.Width) * Byte_Count (Plane.Height) * Integer_Bytes;
      end loop;
      return Total;
   end Plane_Bytes;

   function Output_Limit (Detail : Byte_Count) return Results.Result is
     (Results.Failure
        (Errors.Make (Errors.Output_Limit_Exceeded, (Detail => Long_Long_Integer (Detail), others => <>))));

   --  The bytes the components of Frame need as samples.
   function Frame_Sample_Bytes (Frame : Frames.Frame) return Byte_Count is
      Total : Byte_Count := 0;
      Item : Frames.Frame_Component;
   begin
      for Index in Component_Index range 1 .. Component_Index (Frames.Components (Frame)) loop
         Item := Frames.Component (Frame, Index);
         Total := Total + Byte_Count (Item.Component_Width) * Byte_Count (Item.Component_Height) * Integer_Bytes;
      end loop;
      return Total;
   end Frame_Sample_Bytes;

   --  Gives Item a zeroed plane for each component of Frame, of the component's size.
   procedure Allocate (Item : in out Reconstruction; Frame : Frames.Frame) is
      Component : Frames.Frame_Component;
   begin
      Finalize (Item);
      Item.Planes := new Component_Plane_Array (1 .. Component_Index (Frames.Components (Frame)));
      for Index in Item.Planes'Range loop
         Component := Frames.Component (Frame, Index);
         Item.Planes (Index).Width := Natural (Component.Component_Width);
         Item.Planes (Index).Height := Natural (Component.Component_Height);
         Item.Planes (Index).Data :=
           new Sample_Values'(0 .. Item.Planes (Index).Width * Item.Planes (Index).Height - 1 => 0);
      end loop;
   end Allocate;

   function Sample
     (Item : Reconstruction;
      Component : Component_Index;
      Column : Natural;
      Row : Natural) return Integer is
     (Item.Planes (Component).Data (Row * Item.Planes (Component).Width + Column));

   procedure Set_Sample
     (Item : in out Reconstruction'Class;
      Component : Component_Index;
      Column : Natural;
      Row : Natural;
      Value : Integer) is
   begin
      Item.Planes (Component).Data (Row * Item.Planes (Component).Width + Column) := Value;
   end Set_Sample;

   --  Calls Visit for each block of Frame in the order the coefficient decoders store them, with the
   --  block's index (from First) and its place in its component.
   generic
      with procedure Visit
        (Block_Number : Positive;
         Component : Component_Index;
         Placement : Sampling.Block_Placement);
   procedure Visit_Blocks
     (Frame : Frames.Frame;
      Separate_Order : Boolean;
      Padded_Order : Boolean;
      First : Positive);

   procedure Visit_Blocks
     (Frame : Frames.Frame;
      Separate_Order : Boolean;
      Padded_Order : Boolean;
      First : Positive)
   is
      Block_Number : Positive := First;
      Component : Frames.Frame_Component;
   begin
      if Separate_Order then
         for Index in Component_Index range 1 .. Component_Index (Frames.Components (Frame)) loop
            Component := Frames.Component (Frame, Index);
            declare
               Block_Rows : constant Natural :=
                 (if Padded_Order then Natural (Frames.Padded_Block_Rows (Frame, Index))
                  else Natural (Component.Block_Rows));
               Block_Columns : constant Natural :=
                 (if Padded_Order then Natural (Frames.Padded_Block_Columns (Frame, Index))
                  else Natural (Component.Block_Columns));
            begin
               for Row in Natural range 0 .. Block_Rows - 1 loop
                  for Column in Natural range 0 .. Block_Columns - 1 loop
                     Visit
                       (Block_Number,
                        Index,
                        Sampling.Placement
                          (Frame,
                           Index,
                           MCU_Column (Column / Natural (Component.Horizontal_Sampling)),
                           MCU_Row (Row / Natural (Component.Vertical_Sampling)),
                           Sampling.Block_Offset (Column mod Natural (Component.Horizontal_Sampling)),
                           Sampling.Block_Offset (Row mod Natural (Component.Vertical_Sampling))));
                     Block_Number := Block_Number + 1;
                  end loop;
               end loop;
            end;
         end loop;
      else
         for MCU_R in MCU_Row range 0 .. Frames.MCU_Rows (Frame) - 1 loop
            for MCU_C in MCU_Column range 0 .. Frames.MCU_Columns (Frame) - 1 loop
               for Index in Component_Index range 1 .. Component_Index (Frames.Components (Frame)) loop
                  Component := Frames.Component (Frame, Index);
                  for V in Sampling.Block_Offset range 0 .. Sampling.Block_Offset (Component.Vertical_Sampling - 1) loop
                     for H in Sampling.Block_Offset range 0
                       .. Sampling.Block_Offset (Component.Horizontal_Sampling - 1)
                     loop
                        Visit (Block_Number, Index, Sampling.Placement (Frame, Index, MCU_C, MCU_R, H, V));
                        Block_Number := Block_Number + 1;
                     end loop;
                  end loop;
               end loop;
            end loop;
         end loop;
      end if;
   end Visit_Blocks;

   function Missing_Table
     (Frame : Frames.Frame;
      Tables : Quantization.Frame_Tables) return Results.Result
   is
      Item : Frames.Frame_Component;
   begin
      for Index in Component_Index range 1 .. Component_Index (Frames.Components (Frame)) loop
         Item := Frames.Component (Frame, Index);
         if not Quantization.Has_Component_Table (Tables, Index) then
            return
              Results.Failure
                (Errors.Make
                   (Errors.Table_Invalid_Definition,
                    (Frame_Component => Index,
                     Detail => Long_Long_Integer (Item.Quantization_Table),
                     others => <>)));
         end if;
      end loop;
      return Results.Success;
   end Missing_Table;

   function Set_From_Blocks
     (Item : in out Reconstruction;
      Frame : Frames.Frame;
      Frame_Tables : Quantization.Frame_Tables;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Separate_Order : Boolean;
      Padded_Order : Boolean;
      Available_Bytes : Byte_Count) return Results.Result
   is
      Outcome : Results.Result := Missing_Table (Frame, Frame_Tables);

      procedure Store
        (Block_Number : Positive;
         Component : Component_Index;
         Placement : Sampling.Block_Placement)
      is
         Table : constant Quantization.Quantization_Table := Quantization.Component_Table (Frame_Tables, Component);
         Samples : constant Transforms.Sample_Value_Block :=
           Transforms.Reconstruct_Block_Values
             (Transforms.Dequantize (Blocks (Block_Number), Table), Frames.Precision (Frame));
      begin
         for Y in Natural range 0 .. Natural (Placement.Visible_Height) - 1 loop
            for X in Natural range 0 .. Natural (Placement.Visible_Width) - 1 loop
               Set_Sample
                 (Item,
                  Component,
                  Natural (Placement.Column) + X,
                  Natural (Placement.Row) + Y,
                  Samples (Coefficient_Index (Y * 8 + X)));
            end loop;
         end loop;
      end Store;

      procedure Store_All is new Visit_Blocks (Store);
   begin
      if not Results.Succeeded (Outcome) then
         return Outcome;
      elsif Frame_Sample_Bytes (Frame) > Available_Bytes then
         return Output_Limit (Frame_Sample_Bytes (Frame));
      elsif Block_Count (Blocks'Length) < Frames.Total_Blocks (Frame) then
         return Output_Limit (Byte_Count (Frames.Total_Blocks (Frame)));
      end if;

      Allocate (Item, Frame);
      Store_All (Frame, Separate_Order, Padded_Order, Blocks'First);
      Outcome := Results.Success;
      return Outcome;
   exception
      when Constraint_Error =>
         --  A quantized coefficient times its table entry beyond the 32 bits of a dequantized one.
         return Results.Failure (Errors.Coefficient_Invalid_Encoding);
   end Set_From_Blocks;

   function Set_From_Lossless
     (Item : in out Reconstruction;
      Frame : Frames.Frame;
      Samples : Lossless_Sample_Array;
      Available_Bytes : Byte_Count) return Results.Result is
   begin
      if Frame_Sample_Bytes (Frame) > Available_Bytes then
         return Output_Limit (Frame_Sample_Bytes (Frame));
      end if;

      Allocate (Item, Frame);
      for Component in Item.Planes'Range loop
         for Offset in 0 .. Item.Planes (Component).Width * Item.Planes (Component).Height - 1 loop
            Item.Planes (Component).Data (Offset) := Samples (Component, Samples'First (2) + Offset);
         end loop;
      end loop;
      return Results.Success;
   end Set_From_Lossless;

   function Block_Sample_Values
     (Item : Reconstruction;
      Component : Component_Index;
      Placement : Sampling.Block_Placement) return Transforms.Sample_Value_Block
   is
      Result : Transforms.Sample_Value_Block := [others => 0];
   begin
      for Y in Natural range 0 .. Natural (Placement.Visible_Height) - 1 loop
         for X in Natural range 0 .. Natural (Placement.Visible_Width) - 1 loop
            Result (Coefficient_Index (Y * 8 + X)) :=
              Transforms.Sample_Value
                (Sample (Item, Component, Natural (Placement.Column) + X, Natural (Placement.Row) + Y));
         end loop;
      end loop;
      return Result;
   end Block_Sample_Values;

   function Block_Samples
     (Item : Reconstruction;
      Component : Component_Index;
      Placement : Sampling.Block_Placement;
      Precision : Sample_Precision) return Transforms.Sample_Block
   is
      Values : constant Transforms.Sample_Value_Block := Block_Sample_Values (Item, Component, Placement);
      Result : Transforms.Sample_Block := [others => 0];
   begin
      for Index in Coefficient_Index loop
         Result (Index) := Transforms.To_Output_Byte (Values (Index), Precision);
      end loop;
      return Result;
   end Block_Samples;

   function Reduced_Block_Samples
     (Item : Reconstruction;
      Component : Component_Index;
      Placement : Sampling.Block_Placement;
      Columns : Transforms.Reduced_Side;
      Rows : Transforms.Reduced_Side;
      Precision : Sample_Precision) return Transforms.Sample_Block
   is
      Across : constant Positive := 8 / Columns;
      Down : constant Positive := 8 / Rows;
      Result : Transforms.Sample_Block := [others => 0];
   begin
      for Y in 0 .. Rows - 1 loop
         for X in 0 .. Columns - 1 loop
            declare
               Sum : Natural := 0;
               Count : Natural := 0;
            begin
               for V in Y * Down .. Y * Down + Down - 1 loop
                  for U in X * Across .. X * Across + Across - 1 loop
                     if U < Natural (Placement.Visible_Width) and then V < Natural (Placement.Visible_Height) then
                        Sum :=
                          Sum + Sample (Item, Component, Natural (Placement.Column) + U, Natural (Placement.Row) + V);
                        Count := Count + 1;
                     end if;
                  end loop;
               end loop;
               if Count > 0 then
                  Result (Coefficient_Index (Y * 8 + X)) :=
                    Transforms.To_Output_Byte (Transforms.Sample_Value ((Sum + Count / 2) / Count), Precision);
               end if;
            end;
         end loop;
      end loop;
      return Result;
   end Reduced_Block_Samples;

   --  Doubles the columns (Horizontal) or rows of every plane by the interpolation of T.81 J.1.1.2, then
   --  keeps the first columns and rows each component of Frame has.
   procedure Upsample
     (Item : in out Reconstruction'Class;
      Frame : Frames.Frame;
      Horizontal : Boolean;
      Vertical : Boolean)
   is
   begin
      for Index in Item.Planes'Range loop
         declare
            Old : Component_Plane renames Item.Planes (Index);
            Component : constant Frames.Frame_Component := Frames.Component (Frame, Index);
            New_Width : constant Natural := Natural (Component.Component_Width);
            New_Height : constant Natural := Natural (Component.Component_Height);
            Expanded : constant Sample_Values_Access := new Sample_Values'(0 .. New_Width * New_Height - 1 => 0);

            --  The reference sample at Column, Row of the plane expanded horizontally (when Horizontal):
            --  "The left-most column of the upsampled image matches the left-most column of the lower
            --  resolution image", the samples between are Px = (Ra + Rb) / 2, "The division indicates
            --  truncation, not rounding", and "The right column ... of the lower resolution image [is]
            --  replicated to provide the values required for the right column edge".
            function Across (Column : Natural; Row : Natural) return Integer is
            begin
               if not Horizontal then
                  return Old.Data (Row * Old.Width + Column);
               elsif Column mod 2 = 0 then
                  return Old.Data (Row * Old.Width + Column / 2);
               else
                  return
                    (Old.Data (Row * Old.Width + Column / 2)
                     + Old.Data (Row * Old.Width + Natural'Min (Column / 2 + 1, Old.Width - 1))) / 2;
               end if;
            end Across;
         begin
            --  "If both horizontal and vertical expansions are signalled, they are done in sequence - first
            --  the horizontal expansion and then the vertical", the bottom line replicated likewise.
            for Row in 0 .. New_Height - 1 loop
               for Column in 0 .. New_Width - 1 loop
                  Expanded (Row * New_Width + Column) :=
                    (if not Vertical then Across (Column, Row)
                     elsif Row mod 2 = 0 then Across (Column, Row / 2)
                     else (Across (Column, Row / 2) + Across (Column, Natural'Min (Row / 2 + 1, Old.Height - 1))) / 2);
               end loop;
            end loop;

            Free (Old.Data);
            Old.Data := Expanded;
            Old.Width := New_Width;
            Old.Height := New_Height;
         end;
      end loop;
   end Upsample;

   function Decode_Continuation
     (Header : in out Internal.Decoder.Header_Result;
      Input : not null access Streams.Source'Class;
      Ending : Internal.Markers.Marker_Result;
      Decode_Limits : Limits.Limit_Set;
      Held_Bytes : Byte_Count;
      Planes : access Reconstruction'Class) return Results.Result
   is
      package Markers renames Internal.Markers;

      Base_Frame : constant Frames.Frame := Header.Frame;
      Base_Scan : constant Scans.Scan := Header.Scan;
      Base_Entropy : constant Entropy_Mode := Header.Entropy;
      Base_Restart : constant Restart_Interval := Header.Restart;
      Target : constant Frames.Frame := Internal.Decoder.Image_Frame (Header);
      First_Is_DCT : constant Boolean :=
        Frames.Mode (Base_Frame) in Baseline_DCT | Extended_Sequential_DCT | Progressive_DCT;
      Marker : Markers.Marker_Result := Ending;
      Previous : Frames.Frame := Base_Frame;
      Expand_Horizontal : Boolean := False;
      Expand_Vertical : Boolean := False;
      Have_EXP : Boolean := False;
      Final_Lossless : Boolean := False;
      Outcome : Results.Result := Results.Success;

      function Unexpected (Item : Markers.Marker_Result) return Results.Result is
        (Results.Failure
           (Errors.Make (Errors.Marker_Unexpected, (Source => Item.Source, Marker => Item.Marker, others => <>))));

      function Unsupported (Item : Markers.Marker_Result; Detail : Long_Long_Integer := 0) return Results.Result is
        (Results.Failure
           (Errors.Make
              (Errors.Unsupported_Feature,
               (Source => Item.Source, Marker => Item.Marker, Detail => Detail, others => <>))));

      function Invalid_Frame (Item : Markers.Marker_Result; Detail : Long_Long_Integer := 0) return Results.Result is
        (Results.Failure
           (Errors.Make
              (Errors.Frame_Invalid_Definition,
               (Source => Item.Source, Marker => Item.Marker, Detail => Detail, others => <>))));

      procedure Restore is
      begin
         Header.Frame := Base_Frame;
         Header.Scan := Base_Scan;
         Header.Entropy := Base_Entropy;
         Header.Restart := Base_Restart;
         Header.Saw_SOS := False;
      end Restore;

      --  Reads a table-specification or miscellaneous segment allowed before a frame or scan header
      --  (B.2.4); Handled is False for any other marker.
      function Interpret_Table (Item : Markers.Marker_Result; Handled : out Boolean) return Results.Result is
         Result : Results.Result := Results.Success;
      begin
         Handled := True;
         if Item.Marker = Markers.TEM then
            return Results.Success;
         elsif Item.Marker not in Markers.DQT | Markers.DHT | Markers.DAC | Markers.DRI
           and then not Markers.Is_APP (Item.Marker)
           and then Item.Marker /= Markers.COM
         then
            Handled := False;
            return Results.Success;
         end if;

         declare
            Segment : Segments.Segment_Reader := Segments.Open (Input, Item.Marker, Item.Source);
         begin
            Result := Segments.Status (Segment);
            if not Results.Succeeded (Result) then
               return Result;
            elsif Item.Marker = Markers.DQT then
               return Quantization.Parse_DQT (Header.Quantization_State, Segment);
            elsif Item.Marker = Markers.DHT then
               return Huffman.Parse_DHT (Header.Huffman_State, Segment);
            elsif Item.Marker = Markers.DAC then
               return Arithmetic.Parse_DAC (Header.Arithmetic_State, Segment);
            elsif Item.Marker = Markers.DRI then
               declare
                  DRI : constant Restarts.DRI_Result := Restarts.Read_DRI (Segment);
               begin
                  if Results.Succeeded (DRI.Outcome) then
                     Header.Restart := DRI.Interval;
                  end if;
                  return DRI.Outcome;
               end;
            else
               return Segments.Skip_Remaining (Segment);
            end if;
         end;
      end Interpret_Table;

      --  Reads the segments from Marker up to and including the next scan header of the current frame.
      function Read_Scan_Header return Results.Result is
         Handled : Boolean;
         Result : Results.Result;
      begin
         loop
            if not Results.Succeeded (Marker.Outcome) then
               return Marker.Outcome;
            elsif Marker.Marker = Markers.SOS then
               declare
                  Segment : Segments.Segment_Reader := Segments.Open (Input, Marker.Marker, Marker.Source);
               begin
                  Result := Segments.Status (Segment);
                  if Results.Succeeded (Result) then
                     Header.Scan :=
                       Scans.Parse_SOS
                         (Header.Frame,
                          Segment,
                          Progressive => Frames.Mode (Header.Frame) = Differential_Progressive_DCT,
                          Lossless => Frames.Mode (Header.Frame) = Differential_Lossless);
                     Result := Scans.Status (Header.Scan);
                  end if;
                  if Results.Succeeded (Result) then
                     Frames.Count_Scan (Header.Frame, Result);
                  end if;
                  Header.Saw_SOS := Results.Succeeded (Result);
                  return Result;
               end;
            elsif Marker.Marker = Markers.EOI then
               --  The frame has no scan of a component yet to be coded.
               return
                 Results.Failure
                   (Errors.Make
                      (Errors.Scan_Invalid_Definition,
                       (Source => Marker.Source, Marker => Marker.Marker, others => <>)));
            elsif Markers.Is_Reserved (Marker.Marker) then
               return Unsupported (Marker);
            end if;

            Result := Interpret_Table (Marker, Handled);
            if not Handled then
               return Unexpected (Marker);
            elsif not Results.Succeeded (Result) then
               return Result;
            end if;
            Marker := Markers.Read_Next (Input.all);
         end loop;
      end Read_Scan_Header;

      --  The EXP segment (B.3.3): Le = 3, Eh and Ev each 0 or 1, not both 0 ("The EXP segment shall be
      --  present if (and only if) expansion of the reference components is required").
      function Read_EXP return Results.Result is
         Segment : Segments.Segment_Reader := Segments.Open (Input, Marker.Marker, Marker.Source);
         Result : Results.Result := Segments.Status (Segment);
      begin
         if not Results.Succeeded (Result) then
            return Result;
         elsif Segments.Remaining (Segment) /= 1 then
            return
              Results.Failure
                (Errors.Make
                   (Errors.Segment_Invalid_Length,
                    (Source => Marker.Source,
                     Marker => Marker.Marker,
                     Detail => Long_Long_Integer (Segments.Remaining (Segment)),
                     others => <>)));
         end if;

         declare
            Value : constant Internal.Bytes.Read_Byte_Result := Segments.Read_Byte (Segment);
         begin
            Result := Value.Outcome;
            if Results.Succeeded (Result) then
               if Value.Value not in 16#01# | 16#10# | 16#11# then
                  return Invalid_Frame (Marker, Long_Long_Integer (Value.Value));
               end if;
               Expand_Horizontal := Value.Value / 16 = 1;
               Expand_Vertical := Value.Value mod 16 = 1;
            end if;
         end;
         return Result;
      end Read_EXP;

      --  Adds a difference of the current DCT frame to the reference sample: modulo 2 ** 16 (J.2.1),
      --  read as a 16-bit two's complement value and clamped to 0 .. 2 ** P - 1 (A.3.1).
      procedure Add_DCT_Difference
        (Component : Component_Index;
         Column : Natural;
         Row : Natural;
         Difference : Interfaces.Integer_64)
      is
         Max_Sample : constant Interfaces.Integer_64 := 2 ** Natural (Frames.Precision (Base_Frame)) - 1;
         Sum : Interfaces.Integer_64 :=
           (Interfaces.Integer_64 (Sample (Planes.all, Component, Column, Row)) + Difference) mod 2 ** 16;
      begin
         if Sum >= 2 ** 15 then
            Sum := Sum - 2 ** 16;
         end if;
         Set_Sample
           (Planes.all,
            Component,
            Column,
            Row,
            Integer (Interfaces.Integer_64'Max (0, Interfaces.Integer_64'Min (Sum, Max_Sample))));
      end Add_DCT_Difference;

      --  Decodes the scans of the current differential DCT frame, from its first scan's data, and adds
      --  their differences to Planes.
      function Decode_DCT_Frame return Results.Result is
         Required : constant Block_Count := Frames.Total_Blocks (Header.Frame);
         Coefficient_Bytes : constant Byte_Count := Byte_Count (Required) * 64 * 4;
         Sample_Bytes : constant Byte_Count := (if Planes = null then 0 else Plane_Bytes (Planes.all));
      begin
         if Required = 0 or else Coefficient_Bytes > Decode_Limits.Max_Coefficient_Bytes
           or else Coefficient_Bytes + Sample_Bytes + Held_Bytes > Decode_Limits.Max_Allocation_Bytes
         then
            return Output_Limit (Coefficient_Bytes);
         end if;

         declare
            Room : Block_Heap.Holder (Natural (Required));
            Blocks : Jpeglib.Coefficients.DCT_Block_Array renames Room.Data.all;
            Progressive : constant Boolean := Frames.Mode (Header.Frame) = Differential_Progressive_DCT;
            Separate_Order : constant Boolean := Progressive or else Scans.Components (Header.Scan) = 1;
            Padded_Order : constant Boolean := Progressive and then Header.Entropy = Jpeglib.Arithmetic;
            --  On the heap, set first thing in the block's statements.
            Result_Box : Internal.Decoder.Coefficient_Boxes.Holder;
            Result : Internal.Decoder.Coefficient_Result renames Result_Box.Item.all;
            Failure : Results.Result := Results.Success;

            procedure Apply
              (Block_Number : Positive;
               Component : Component_Index;
               Placement : Sampling.Block_Placement) is
            begin
               if not Results.Succeeded (Failure) then
                  return;
               elsif Planes = null then
                  if (for some Coefficient of Blocks (Block_Number) => Coefficient /= 0) then
                     Failure := Unsupported (Marker, Long_Long_Integer (Block_Number));
                  end if;
                  return;
               end if;

               declare
                  --  The tables of the component's scans, not a DQT after them (T.81 B.2.2).
                  Table : constant Quantization.Quantization_Table :=
                    Quantization.Component_Table (Result.Frame_Tables, Component);
                  Differences : constant Transforms.Difference_Block :=
                    Transforms.Reconstruct_Difference
                      (Transforms.Dequantize (Blocks (Block_Number), Table), Frames.Precision (Header.Frame));
               begin
                  for Y in Natural range 0 .. Natural (Placement.Visible_Height) - 1 loop
                     for X in Natural range 0 .. Natural (Placement.Visible_Width) - 1 loop
                        Add_DCT_Difference
                          (Component,
                           Natural (Placement.Column) + X,
                           Natural (Placement.Row) + Y,
                           Differences (Coefficient_Index (Y * 8 + X)));
                     end loop;
                  end loop;
               end;
            end Apply;

            procedure Apply_All is new Visit_Blocks (Apply);
         begin
            if Progressive then
               Result := Internal.Decoder.Decode_Progressive_Coefficients (Header, Input, Blocks);
            elsif Header.Entropy = Jpeglib.Arithmetic then
               Result := Internal.Decoder.Decode_Arithmetic_Coefficients (Header, Input, Blocks);
            else
               Result := Internal.Decoder.Decode_Baseline_Coefficients (Header, Input, Blocks);
            end if;
            if not Results.Succeeded (Result.Outcome) then
               return Result.Outcome;
            end if;

            Header.Quantization_State := Result.Header.Quantization_State;
            Header.Huffman_State := Result.Header.Huffman_State;
            Header.Arithmetic_State := Result.Header.Arithmetic_State;
            Header.Restart := Result.Header.Restart;
            Header.Frame := Result.Header.Frame;
            --  Checking that the frame changes nothing needs no quantization table.
            if Planes /= null then
               Failure := Missing_Table (Header.Frame, Result.Frame_Tables);
               if not Results.Succeeded (Failure) then
                  return Failure;
               end if;
            end if;

            Apply_All (Header.Frame, Separate_Order, Padded_Order, Blocks'First);
            if not Results.Succeeded (Failure) then
               return Failure;
            end if;
            Marker := (Outcome => Results.Success, Source => Result.Ending_Source, Marker => Result.Ending_Marker);
            return Results.Success;
         end;
      exception
         when Constraint_Error =>
            --  A quantized coefficient times its table entry beyond the 32 bits of a dequantized one.
            return Results.Failure (Errors.Coefficient_Invalid_Encoding);
      end Decode_DCT_Frame;

      --  Decodes the entropy-coded data of the current differential lossless scan and adds its
      --  differences, times 2 ** Pt, to Planes; Scan_Ending receives the marker after it.
      function Decode_Lossless_Scan (Scan_Ending : out Bit_Streams.Entropy_Read_Result) return Results.Result is
         Scan_Total_Components : constant Component_Index := Component_Index (Scans.Components (Header.Scan));
         Interleaved : constant Boolean := Scan_Total_Components > 1;
         Use_Arithmetic : constant Boolean := Header.Entropy = Jpeglib.Arithmetic;
         Point_Transform : constant Natural := Natural (Scans.Successive_Low (Header.Scan));
         Max_Sample : constant Natural := 2 ** Natural (Frames.Precision (Header.Frame)) - 1;

         subtype Scan_Slot is Component_Index range 1 .. Scan_Total_Components;
         type Natural_By_Slot is array (Scan_Slot) of Natural;

         function Frame_Of (Slot : Scan_Slot) return Frames.Frame_Component is
           (Frames.Component (Header.Frame, Scans.Component (Header.Scan, Slot).Frame_Component));

         function Horizontal (Slot : Scan_Slot) return Positive is
           (if Interleaved then Positive (Frame_Of (Slot).Horizontal_Sampling) else 1);

         function Vertical (Slot : Scan_Slot) return Positive is
           (if Interleaved then Positive (Frame_Of (Slot).Vertical_Sampling) else 1);

         --  T.81 A.2.2: a scan of one component is read in raster order over the component, one sample an
         --  MCU; an interleaved scan has ceil (X / Hmax) x ceil (Y / Vmax) MCUs (A.2.3).
         Scan_Width : constant Positive :=
           (if Interleaved
            then (Natural (Frames.Width (Header.Frame)) + Natural (Frames.Maximum_Horizontal_Sampling (Header.Frame))
                  - 1) / Natural (Frames.Maximum_Horizontal_Sampling (Header.Frame))
            else Natural (Frame_Of (1).Component_Width));
         Scan_Height : constant Positive :=
           (if Interleaved
            then (Natural (Frames.Height (Header.Frame)) + Natural (Frames.Maximum_Vertical_Sampling (Header.Frame))
                  - 1) / Natural (Frames.Maximum_Vertical_Sampling (Header.Frame))
            else Natural (Frame_Of (1).Component_Height));
         Scan_Total : constant Natural := Scan_Width * Scan_Height;

         function Widest_Row return Positive is
            Result : Positive := 1;
         begin
            for Slot in Scan_Slot loop
               Result := Positive'Max (Result, Scan_Width * Horizontal (Slot));
            end loop;
            return Result;
         end Widest_Row;

         function Tallest_MCU return Positive is
            Result : Positive := 1;
         begin
            for Slot in Scan_Slot loop
               Result := Positive'Max (Result, Vertical (Slot));
            end loop;
            return Result;
         end Tallest_MCU;

         --  The arithmetic differences of the last lines of each component, for the Da and Db conditioning of
         --  the two-dimensional model (H.1.2.3), which differential frames use too (J.1.4).
         Ring_Rows : constant Positive := (if Use_Arithmetic then Tallest_MCU + 1 else 1);
         Ring_Width : constant Positive := (if Use_Arithmetic then Widest_Row else 1);
         --  On the heap, Ring_Rows lines of Ring_Width differences a slot, line R from R * Ring_Width + 1.
         Differences_Room : Lossless_Heap.Sample_Holder (Scan_Total_Components, Ring_Rows * Ring_Width);
         Differences : Lossless_Sample_Array renames Differences_Room.Data.all;
         subtype Ring_Row is Natural range 0 .. Ring_Rows - 1;
         subtype Ring_Column is Natural range 0 .. Ring_Width - 1;
         --  The position in Differences of column Column of ring line Line.
         function At_Ring (Line : Ring_Row; Column : Ring_Column) return Positive is
           (Line * Ring_Width + Column + 1);

         Entropy : aliased Bit_Streams.Entropy_Reader (Input);
         Bits : Bit_Streams.Bit_Reader (Entropy'Access);
         Arithmetic_Decoder : Arithmetic.Decoder (Entropy'Access);
         Bins_Box : Bin_Boxes.Holder;
         Bins : Coding.Bin_Tables renames Bins_Box.Item.Tables;
         Tables_Heap : Huffman_Heap.Holder (Natural (Scan_Total_Components));
         Tables : Huffman_Heap.Compiled_Array renames Tables_Heap.Data.all;
         Restart_State : Restarts.Restart_State;
         First_Rows : Natural_By_Slot := [others => 0];
         Decoded_MCUs : Natural := 0;

         function Read_Category_Bits
           (Category : Bit_Streams.Entropy_Category) return Bit_Streams.Sign_Extend_Result
         is
            Raw : Bit_Streams.Entropy_Bits := 0;
            Bit : Bit_Streams.Bit_Result;
         begin
            for Index in 1 .. Natural (Category) loop
               Bit := Bit_Streams.Read_Bit (Bits);
               if not Results.Succeeded (Bit.Outcome) then
                  return (Outcome => Bit.Outcome, Value => 0);
               end if;
               Raw := (Raw * Bit_Streams.Entropy_Bits (2)) + Bit_Streams.Entropy_Bits (Bit.Value);
            end loop;
            return Bit_Streams.Sign_Extend (Category, Raw);
         end Read_Category_Bits;

         function Decode_Difference
           (Slot : Scan_Slot;
            Column, Row : Natural;
            Value : out Coding.Coded_Difference) return Results.Result
         is
            Scan_Component : constant Scans.Scan_Component := Scans.Component (Header.Scan, Slot);
         begin
            Value := 0;
            if Use_Arithmetic then
               declare
                  Ring : constant Positive := Vertical (Slot) + 1;
                  Decoded : constant Coding.Decode_Result :=
                    Coding.Decode_Difference
                      (Arithmetic_Decoder,
                       Bins (Scan_Component.DC_Table),
                       Da => (if Column = 0 then 0 else Differences (Slot, At_Ring (Row mod Ring, Column - 1))),
                       Db =>
                         (if Row = First_Rows (Slot) then 0
                          else Differences (Slot, At_Ring ((Row - 1) mod Ring, Column))),
                       Conditioning =>
                         Arithmetic.Value (Header.Arithmetic_State, Arithmetic.DC, Scan_Component.DC_Table));
               begin
                  if Results.Succeeded (Decoded.Outcome) then
                     Value := Decoded.Value;
                     Differences (Slot, At_Ring (Row mod Ring, Column)) := Value;
                  end if;
                  return Decoded.Outcome;
               end;
            end if;

            declare
               Symbol : constant Huffman.Decode_Result := Huffman.Decode (Tables (Slot), Bits);
               Extended : Bit_Streams.Sign_Extend_Result;
            begin
               if not Results.Succeeded (Symbol.Outcome) then
                  return Symbol.Outcome;
               elsif Symbol.Symbol > 16 then
                  return
                    Results.Failure
                      (Errors.Make
                         (Errors.Coefficient_Invalid_Encoding,
                          (Source => Symbol.Source, Detail => Long_Long_Integer (Symbol.Symbol), others => <>)));
               elsif Symbol.Symbol = 16 then
                  --  T.81 H.1.2.2, Table H.2: SSSS = 16 is the difference 32768, with no extra bits.
                  Value := Coding.Largest_Difference;
                  return Results.Success;
               end if;

               Extended := Read_Category_Bits (Bit_Streams.Entropy_Category (Symbol.Symbol));
               if Results.Succeeded (Extended.Outcome) then
                  Value := Coding.Coded_Difference (Extended.Value);
               end if;
               return Extended.Outcome;
            end;
         end Decode_Difference;

         --  Adds Value times 2 ** Pt to the reference sample, modulo 2 ** 16 (J.2.1, J.2.3.2); the sum must
         --  be a sample of P bits.
         function Add_Difference
           (Slot : Scan_Slot;
            Column, Row : Natural;
            Value : Coding.Coded_Difference) return Results.Result
         is
            Component : constant Component_Index := Scans.Component (Header.Scan, Slot).Frame_Component;
            Sum : Natural;
         begin
            if Planes = null then
               return (if Value = 0 then Results.Success else Unsupported (Marker, Long_Long_Integer (Value)));
            end if;

            Sum := (Sample (Planes.all, Component, Column, Row) + Value * 2 ** Point_Transform) mod 2 ** 16;
            if Sum > Max_Sample then
               return
                 Results.Failure
                   (Errors.Make
                      (Errors.Coefficient_Invalid_Encoding, (Detail => Long_Long_Integer (Sum), others => <>)));
            end if;
            Set_Sample (Planes.all, Component, Column, Row, Sum);
            return Results.Success;
         end Add_Difference;

         function Accept_Restart_When_Due return Results.Result is
            Restart_Marker : Bit_Streams.Entropy_Read_Result;
            Result : Results.Result;
         begin
            if Header.Restart = 0
              or else Restarts.MCUs_Until_Restart (Restart_State) /= 0
              or else Decoded_MCUs = Scan_Total
            then
               return Results.Success;
            end if;

            if not Use_Arithmetic then
               Bit_Streams.Byte_Align (Bits);
            end if;
            Restart_Marker := Bit_Streams.Read_Byte (Entropy);
            if not Results.Succeeded (Restart_Marker.Outcome) then
               return Restart_Marker.Outcome;
            elsif Restart_Marker.Kind /= Bit_Streams.Restart_Marker then
               return
                 Results.Failure
                   (Errors.Make
                      (Errors.Restart_Invalid_State,
                       (Source => Restart_Marker.Source, Marker => Restart_Marker.Marker, others => <>)));
            end if;

            Result := Restarts.Accept_Restart (Restart_State, Restart_Marker.Marker, Restart_Marker.Source);
            if Results.Succeeded (Result) then
               --  The interval is a whole number of MCU rows, so it begins the next one; the arithmetic
               --  statistics are reset (H.2.1, F.2.4.3).
               for Slot in Scan_Slot loop
                  First_Rows (Slot) := (Decoded_MCUs / Scan_Width) * Vertical (Slot);
               end loop;
               if Use_Arithmetic then
                  Arithmetic.Reset (Arithmetic_Decoder);
                  for Table of Bins loop
                     Table := Coding.Initial_Bins;
                  end loop;
               end if;
            end if;
            return Result;
         end Accept_Restart_When_Due;
      begin
         Scan_Ending := (Outcome => Results.Success, Kind => Bit_Streams.Scan_Ending_Marker, Source => 0, Value => 0,
                         Marker => Markers.EOI);

         if Point_Transform >= Natural (Frames.Precision (Header.Frame)) then
            return
              Results.Failure
                (Errors.Make
                   (Errors.Scan_Invalid_Definition, (Detail => Long_Long_Integer (Point_Transform), others => <>)));
         elsif not Coding.Restart_Allowed (Header.Restart, Scan_Width) then
            --  T.81 H.1.1 and H.2.1: the restart interval of a lossless scan is a whole number of MCU rows.
            return
              Results.Failure
                (Errors.Make
                   (Errors.Restart_Invalid_State, (Detail => Long_Long_Integer (Header.Restart), others => <>)));
         end if;

         for Slot in Scan_Slot loop
            declare
               Scan_Component : constant Scans.Scan_Component := Scans.Component (Header.Scan, Slot);
               Defined : constant Boolean :=
                 (if Use_Arithmetic
                  then Arithmetic.Has_Table (Header.Arithmetic_State, Arithmetic.DC, Scan_Component.DC_Table)
                  else Huffman.Has_Table (Header.Huffman_State, Huffman.DC, Scan_Component.DC_Table));
               Compile : Huffman.Compile_Result;
            begin
               if not Defined then
                  return
                    Results.Failure
                      (Errors.Make
                         (Errors.Table_Invalid_Definition,
                          (Frame_Component => Scan_Component.Frame_Component,
                           Detail => Long_Long_Integer (Scan_Component.DC_Table),
                           others => <>)));
               elsif not Use_Arithmetic then
                  Compile :=
                    Huffman.Compile (Huffman.Definition (Header.Huffman_State, Huffman.DC, Scan_Component.DC_Table));
                  if not Results.Succeeded (Compile.Outcome) then
                     return Compile.Outcome;
                  end if;
                  Tables (Slot) := Compile.Table;
               end if;
            end;
         end loop;

         Restarts.Configure (Restart_State, Header.Restart);
         for MCU_Row_Value in Natural range 0 .. Scan_Height - 1 loop
            for MCU_Column_Value in Natural range 0 .. Scan_Width - 1 loop
               for Slot in Scan_Slot loop
                  for V in Natural range 0 .. Vertical (Slot) - 1 loop
                     for H in Natural range 0 .. Horizontal (Slot) - 1 loop
                        declare
                           Column : constant Natural := MCU_Column_Value * Horizontal (Slot) + H;
                           Row : constant Natural := MCU_Row_Value * Vertical (Slot) + V;
                           Value : Coding.Coded_Difference;
                           Result : Results.Result := Decode_Difference (Slot, Column, Row, Value);
                        begin
                           --  The padding samples of an interleaved scan are decoded and dropped (A.2.4).
                           if Results.Succeeded (Result)
                             and then Column < Natural (Frame_Of (Slot).Component_Width)
                             and then Row < Natural (Frame_Of (Slot).Component_Height)
                           then
                              Result := Add_Difference (Slot, Column, Row, Value);
                           end if;
                           if not Results.Succeeded (Result) then
                              return Result;
                           end if;
                        end;
                     end loop;
                  end loop;
               end loop;

               Decoded_MCUs := Decoded_MCUs + 1;
               declare
                  Result : Results.Result := Restarts.Advance_MCU (Restart_State);
               begin
                  if Results.Succeeded (Result) then
                     Result := Accept_Restart_When_Due;
                  end if;
                  if not Results.Succeeded (Result) then
                     return Result;
                  end if;
               end;
            end loop;
         end loop;

         if not Use_Arithmetic then
            Bit_Streams.Byte_Align (Bits);
         end if;
         Scan_Ending := Bit_Streams.Read_Scan_Ending (Entropy);
         if Results.Succeeded (Scan_Ending.Outcome) and then Scan_Ending.Kind /= Bit_Streams.Scan_Ending_Marker then
            return
              Results.Failure
                (Errors.Make
                   (Errors.Marker_Unexpected,
                    (Source => Scan_Ending.Source, Marker => Scan_Ending.Marker, others => <>)));
         end if;
         return Scan_Ending.Outcome;
      end Decode_Lossless_Scan;

      --  Decodes every scan of the current differential lossless frame, from its first scan's data.
      function Decode_Lossless_Frame return Results.Result is
         Component_Total : constant Component_Index := Component_Index (Frames.Components (Header.Frame));
         Decoded : array (1 .. Component_Total) of Boolean := [others => False];
         Scan_Ending : Bit_Streams.Entropy_Read_Result;
         Result : Results.Result;
      begin
         loop
            for Index in Component_Index range 1 .. Component_Index (Scans.Components (Header.Scan)) loop
               declare
                  Item : constant Component_Index := Scans.Component (Header.Scan, Index).Frame_Component;
               begin
                  if Item > Component_Total or else Decoded (Item) then
                     return
                       Results.Failure
                         (Errors.Make
                            (Errors.Scan_Invalid_Definition,
                             (Frame_Component => Item, Detail => Long_Long_Integer (Item), others => <>)));
                  end if;
               end;
            end loop;

            Result := Decode_Lossless_Scan (Scan_Ending);
            if not Results.Succeeded (Result) then
               return Result;
            end if;
            for Index in Component_Index range 1 .. Component_Index (Scans.Components (Header.Scan)) loop
               Decoded (Scans.Component (Header.Scan, Index).Frame_Component) := True;
            end loop;

            Marker := (Outcome => Results.Success, Source => Scan_Ending.Source, Marker => Scan_Ending.Marker);
            exit when (for all Item of Decoded => Item);

            Result := Read_Scan_Header;
            if not Results.Succeeded (Result) then
               return Result;
            end if;
         end loop;
         return Results.Success;
      end Decode_Lossless_Frame;

      --  Reads and decodes the differential frame whose SOF marker is Marker; Marker is then the marker
      --  after its last scan.
      function Decode_Differential_Frame return Results.Result is
         Mode : constant Frame_Mode :=
           (if Marker.Marker in Markers.SOF5 | Markers.SOF13 then Differential_Sequential_DCT
            elsif Marker.Marker in Markers.SOF6 | Markers.SOF14 then Differential_Progressive_DCT
            else Differential_Lossless);
         Uses_Arithmetic : constant Boolean := Marker.Marker in Markers.SOF13 | Markers.SOF14 | Markers.SOF15;
         Frame_Marker : constant Markers.Marker_Result := Marker;
         Next_Frame : Frames.Frame;
         Result : Results.Result;
      begin
         --  Annex J: "If the non-differential frames use DCT-based processes, all differential frames except
         --  the final frame for a component shall use DCT-based processes. The final differential frame for
         --  each component may use a differential lossless process. If the non-differential frames use
         --  lossless processes, all differential frames shall use differential lossless processes." And
         --  "All frames within an image must use the same entropy coding procedure, either Huffman or
         --  arithmetic, with the exception that non-differential frames coded with the baseline process
         --  may occur in the same image with frames coded with arithmetic coding processes."
         if Final_Lossless
           or else (not First_Is_DCT and then Mode /= Differential_Lossless)
           or else (Frames.Mode (Base_Frame) /= Baseline_DCT
                    and then Uses_Arithmetic /= (Base_Entropy = Jpeglib.Arithmetic))
         then
            return Invalid_Frame (Frame_Marker);
         end if;

         declare
            Segment : Segments.Segment_Reader := Segments.Open (Input, Marker.Marker, Marker.Source);
         begin
            Result := Segments.Status (Segment);
            if not Results.Succeeded (Result) then
               return Result;
            end if;
            Next_Frame := Frames.Parse_SOF (Segment, Mode);
         end;
         Frames.Inherit_Limits (Next_Frame, Previous);
         Result := Frames.Check_Limits (Next_Frame);
         if not Results.Succeeded (Result) then
            return Result;
         elsif not Frames.Height_Defined (Next_Frame) then
            return Unsupported (Frame_Marker);
         elsif Frames.Precision (Next_Frame) /= Frames.Precision (Base_Frame)
           or else not Frames.Same_Components (Next_Frame, Base_Frame)
           or else Frames.Width (Next_Frame) > Frames.Width (Header.DHP_Frame)
           or else (Frames.Height_Defined (Header.DHP_Frame)
                    and then Frames.Height (Next_Frame) > Frames.Height (Header.DHP_Frame))
         then
            --  B.3: P is "constant for all frames", and X and Y do not exceed the DHP segment's.
            return Invalid_Frame (Frame_Marker);
         elsif (Expand_Horizontal or else Expand_Vertical) and then Planes = null then
            return Unsupported (Frame_Marker);
         elsif Expand_Vertical and then not Frames.Height_Defined (Header.DHP_Frame) then
            return Unsupported (Frame_Marker);
         end if;

         --  Each component has the reference's size, or twice it (or one less) where it is expanded.
         for Index in Component_Index range 1 .. Component_Index (Frames.Components (Next_Frame)) loop
            declare
               Old_Width : constant Natural :=
                 (if Planes = null then Natural (Frames.Component (Previous, Index).Component_Width)
                  else Planes.Planes (Index).Width);
               Old_Height : constant Natural :=
                 (if Planes = null then Natural (Frames.Component (Previous, Index).Component_Height)
                  else Planes.Planes (Index).Height);
               New_Width : constant Natural := Natural (Frames.Component (Next_Frame, Index).Component_Width);
               New_Height : constant Natural := Natural (Frames.Component (Next_Frame, Index).Component_Height);
            begin
               if (if Expand_Horizontal then New_Width not in 2 * Old_Width - 1 .. 2 * Old_Width
                   else New_Width /= Old_Width)
                 or else (if Expand_Vertical then New_Height not in 2 * Old_Height - 1 .. 2 * Old_Height
                          else New_Height /= Old_Height)
               then
                  return Invalid_Frame (Frame_Marker, Long_Long_Integer (Index));
               end if;
            end;
         end loop;

         if Expand_Horizontal or else Expand_Vertical then
            if Plane_Bytes (Planes.all) + Frame_Sample_Bytes (Next_Frame) + Held_Bytes
              > Decode_Limits.Max_Allocation_Bytes
            then
               return Output_Limit (Frame_Sample_Bytes (Next_Frame));
            end if;
            Upsample (Planes.all, Next_Frame, Expand_Horizontal, Expand_Vertical);
         end if;

         Header.Frame := Next_Frame;
         Header.Entropy := (if Uses_Arithmetic then Jpeglib.Arithmetic else Jpeglib.Huffman);
         Header.Saw_SOS := False;
         Marker := Markers.Read_Next (Input.all);
         Result := Read_Scan_Header;
         if not Results.Succeeded (Result) then
            return Result;
         end if;

         if Mode = Differential_Lossless then
            Final_Lossless := First_Is_DCT;
            Result := Decode_Lossless_Frame;
         else
            Result := Decode_DCT_Frame;
         end if;
         Previous := Header.Frame;
         return Result;
      end Decode_Differential_Frame;

      --  At EOI: the last frame completes the image the DHP segment describes.
      function Check_Complete return Results.Result is
         Expected : Frames.Frame_Component;
      begin
         if Have_EXP then
            --  "The EXP segment parameters apply only to the next frame (which shall be a differential
            --  frame)" (B.3.3).
            return Unexpected (Marker);
         elsif Frames.Width (Previous) /= Frames.Width (Header.DHP_Frame)
           or else (Frames.Height_Defined (Header.DHP_Frame)
                    and then Frames.Height (Previous) /= Frames.Height (Header.DHP_Frame))
         then
            return Invalid_Frame (Marker, Long_Long_Integer (Frames.Width (Previous)));
         end if;

         if Planes /= null then
            for Index in Planes.Planes'Range loop
               Expected := Frames.Component (Target, Index);
               if Planes.Planes (Index).Width /= Natural (Expected.Component_Width)
                 or else Planes.Planes (Index).Height /= Natural (Expected.Component_Height)
               then
                  return Invalid_Frame (Marker, Long_Long_Integer (Index));
               end if;
            end loop;
         end if;
         return Results.Success;
      end Check_Complete;

      Handled : Boolean;
   begin
      if not Header.Hierarchical then
         if Results.Succeeded (Marker.Outcome) and then Marker.Marker /= Markers.EOI then
            return Unexpected (Marker);
         end if;
         return Marker.Outcome;
      elsif Planes /= null
        and then (Planes.Planes = null
                  or else Planes.Planes'Length /= Natural (Frames.Components (Base_Frame)))
      then
         return Results.Failure (Errors.Internal_Invariant_Failed);
      end if;

      loop
         if not Results.Succeeded (Marker.Outcome) then
            Outcome := Marker.Outcome;
         elsif Marker.Marker = Markers.EOI then
            Outcome := Check_Complete;
            Restore;
            return Outcome;
         elsif Marker.Marker = Markers.EXP then
            --  "No more than one EXP marker segment shall precede a given frame" (J.1.1).
            Outcome := (if Have_EXP then Unexpected (Marker) else Read_EXP);
            Have_EXP := True;
            if Results.Succeeded (Outcome) then
               Marker := Markers.Read_Next (Input.all);
            end if;
         elsif Marker.Marker in Markers.SOF5 | Markers.SOF6 | Markers.SOF7
                              | Markers.SOF13 | Markers.SOF14 | Markers.SOF15
         then
            Outcome := Decode_Differential_Frame;
            Have_EXP := False;
            Expand_Horizontal := False;
            Expand_Vertical := False;
         elsif Markers.Is_Frame (Marker.Marker) then
            --  A second non-differential frame codes another group of components (Annex J): not
            --  implemented.
            Outcome := Unsupported (Marker);
         elsif Markers.Is_Reserved (Marker.Marker) then
            Outcome := Unsupported (Marker);
         else
            Outcome := Interpret_Table (Marker, Handled);
            if not Handled then
               Outcome := Unexpected (Marker);
            end if;
            if Results.Succeeded (Outcome) then
               Marker := Markers.Read_Next (Input.all);
            end if;
         end if;

         if not Results.Succeeded (Outcome) then
            Restore;
            return Outcome;
         end if;
      end loop;
   exception
      when Constraint_Error =>
         Restore;
         return Results.Failure (Errors.Internal_Invariant_Failed);
   end Decode_Continuation;

   function Decode_Lossless_Continuation
     (Header : in out Internal.Decoder.Header_Result;
      Input : not null access Streams.Source'Class;
      Ending : Internal.Bit_Streams.Entropy_Read_Result;
      Decode_Limits : Limits.Limit_Set;
      Held_Bytes : Byte_Count;
      Planes : access Reconstruction'Class) return Results.Result
   is
      Marker : Internal.Markers.Marker_Result :=
        (Outcome => Ending.Outcome, Source => Ending.Source, Marker => Ending.Marker);
   begin
      if not Results.Succeeded (Ending.Outcome) then
         return Ending.Outcome;
      elsif Ending.Kind /= Internal.Bit_Streams.Scan_Ending_Marker then
         return
           Results.Failure
             (Errors.Make
                (Errors.Marker_Unexpected,
                 (Source => Ending.Source, Marker => Ending.Marker, others => <>)));
      elsif Ending.Marker = Internal.Markers.DNL then
         declare
            Outcome : constant Results.Result :=
              Internal.Decoding_Support.Parse_Known_Height_DNL (Input, Ending.Source, Header.Frame);
         begin
            if not Results.Succeeded (Outcome) then
               return Outcome;
            end if;
         end;
         Marker := Internal.Markers.Read_Next (Input.all);
      end if;

      return Decode_Continuation (Header, Input, Marker, Decode_Limits, Held_Bytes, Planes);
   end Decode_Lossless_Continuation;

end Jpeglib.Internal.Decoder_Continuations;
