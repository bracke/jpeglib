with Jpeglib.Internal.Plane_Heap;
with Jpeglib.Internal.Block_Heap;
with Ada.Unchecked_Deallocation;

with Jpeglib.Internal.Bit_Streams;
with Jpeglib.Internal.Arithmetic;
with Jpeglib.Internal.Colors;
with Jpeglib.Internal.Decoder_Continuations;
with Jpeglib.Internal.Decoding_Support;
with Jpeglib.Internal.Frames;
with Jpeglib.Internal.Huffman;
with Jpeglib.Internal.Markers;
with Jpeglib.Internal.Quantization;
with Jpeglib.Internal.Restarts;
with Jpeglib.Internal.Sampling;
with Jpeglib.Internal.Scans;
with Jpeglib.Internal.Segments;
with Jpeglib.Internal.Transforms;
with Jpeglib.Internal.Upsampling;
with Jpeglib.Internal.Huffman_Heap;
with Jpeglib.Internal.Lossless_Coding;
with Jpeglib.Internal.Lossless_Heap;
with Jpeglib.Internal.Checked_Arithmetic;

package body Jpeglib.Decoding is
   use Jpeglib.Internal.Decoder_Continuations;
   use type Internal.Frames.Sampling_Factor;
   use type Internal.Sampling.Visible_Sample_Count;
   use type Streams.Byte_Array_Access;

   function Effective_Raw_Output_Precision
     (Decode_Options : Options;
      Source_Precision : Sample_Precision) return Sample_Precision is
   begin
      if Decode_Options.Raw_Precision = Preserve_Source_Precision then
         return Source_Precision;
      else
         return Decode_Options.Raw_Output_Precision;
      end if;
   end Effective_Raw_Output_Precision;

   function Raw_Bytes_Per_Sample
     (Output_Precision : Sample_Precision) return Byte_Count is
   begin
      if Output_Precision <= 8 then
         return 1;
      else
         return 2;
      end if;
   end Raw_Bytes_Per_Sample;

   function Raw_Minimum_Row_Bytes
     (Width : Natural;
      Decode_Options : Options;
      Source_Precision : Sample_Precision) return Byte_Count
   is
      Sample_Bytes : constant Byte_Count :=
        Raw_Bytes_Per_Sample
          (Effective_Raw_Output_Precision (Decode_Options, Source_Precision));
   begin
      if Byte_Count (Width) > Byte_Count'Last / Sample_Bytes then
         return Byte_Count'Last;
      end if;

      return
        Byte_Count (Width)
        * Sample_Bytes;
   end Raw_Minimum_Row_Bytes;

   function Raw_Accessible_Bytes
     (Width : Natural;
      Height : Natural;
      Stride : Row_Stride;
      Decode_Options : Options;
      Source_Precision : Sample_Precision) return Byte_Count
   is
      Row_Bytes : constant Byte_Count :=
        Raw_Minimum_Row_Bytes (Width, Decode_Options, Source_Precision);
   begin
      if Height = 0 then
         return 0;
      elsif Row_Bytes = Byte_Count'Last then
         return Byte_Count'Last;
      elsif Height > 1
        and then Stride > Row_Stride (Byte_Count'Last / Byte_Count (Height - 1))
      then
         return Byte_Count'Last;
      else
         declare
            Prefix : constant Byte_Count :=
              Byte_Count (Stride) * Byte_Count (Height - 1);
         begin
            if Prefix > Byte_Count'Last - Row_Bytes then
               return Byte_Count'Last;
            else
               return Prefix + Row_Bytes;
            end if;
         end;
      end if;
   end Raw_Accessible_Bytes;

   function Raw_Component_View_Is_Valid
     (View : Raw_Component_View;
      Expected_Width : Natural;
      Expected_Height : Natural;
      Decode_Options : Options;
      Source_Precision : Sample_Precision) return Boolean
   is
      Minimum : constant Byte_Count :=
        Raw_Accessible_Bytes
          (Expected_Width,
           Expected_Height,
           View.Stride,
           Decode_Options,
           Source_Precision);
   begin
      return View.Storage /= null
        and then View.Width = Expected_Width
        and then View.Height = Expected_Height
        and then
          View.Stride
          >= Row_Stride
               (Raw_Minimum_Row_Bytes
                  (Expected_Width,
                   Decode_Options,
                   Source_Precision))
        and then View.Accessible_Bytes >= Minimum
        and then Byte_Count (View.Storage'Length) >= Minimum;
   end Raw_Component_View_Is_Valid;

   function Raw_Sample_Offset
     (View : Raw_Component_View;
      Row : Natural;
      Column : Natural;
      Output_Precision : Sample_Precision;
      Offset : out Byte_Count) return Boolean
   is
      Sample_Bytes : constant Byte_Count :=
        Raw_Bytes_Per_Sample (Output_Precision);
   begin
      Offset := 0;

      if View.Storage = null
        or else Row >= View.Height
        or else Column >= View.Width
      then
         return False;
      end if;

      if Row > 0 then
         if View.Stride > Row_Stride (Byte_Count'Last / Byte_Count (Row)) then
            return False;
         end if;

         Offset := Byte_Count (View.Stride) * Byte_Count (Row);
      end if;

      if Column > 0 then
         if Byte_Count (Column) > Byte_Count'Last / Sample_Bytes then
            return False;
         elsif Offset > Byte_Count'Last - Byte_Count (Column) * Sample_Bytes then
            return False;
         end if;

         Offset := Offset + Byte_Count (Column) * Sample_Bytes;
      end if;

      if Offset > Byte_Count'Last - Sample_Bytes then
         return False;
      end if;

      return Offset + Sample_Bytes <= View.Accessible_Bytes
        and then Offset + Sample_Bytes <= Byte_Count (View.Storage'Length);
   end Raw_Sample_Offset;

   function Raw_Sample_Position_Is_Valid
     (View : Raw_Component_View;
      Row : Natural;
      Column : Natural;
      Output_Precision : Sample_Precision) return Boolean
   is
      Offset : Byte_Count := 0;
   begin
      return Raw_Sample_Offset (View, Row, Column, Output_Precision, Offset);
   end Raw_Sample_Position_Is_Valid;

   function Raw_Sample_Position_Is_Valid
     (View : Raw_Component_View;
      Row : Natural;
      Column : Natural;
      Decode_Options : Options;
      Source_Precision : Sample_Precision) return Boolean is
   begin
      return
        Raw_Sample_Position_Is_Valid
          (View,
           Row,
           Column,
           Effective_Raw_Output_Precision (Decode_Options, Source_Precision));
   end Raw_Sample_Position_Is_Valid;

   --  The value stored at a valid position, unchecked against Raw_Sample_Value: caller storage may hold
   --  any two-byte value.
   function Stored_Raw_Sample
     (View : Raw_Component_View;
      Offset : Byte_Count;
      Output_Precision : Sample_Precision;
      Byte_Order : Raw_Sample_Byte_Order) return Natural
   is
      First : constant Natural := View.Storage'First + Natural (Offset);
   begin
      if Raw_Bytes_Per_Sample (Output_Precision) = 1 then
         return Natural (View.Storage (First));
      elsif Byte_Order = Most_Significant_Byte_First then
         return Natural (View.Storage (First)) * 256 + Natural (View.Storage (First + 1));
      else
         return Natural (View.Storage (First + 1)) * 256 + Natural (View.Storage (First));
      end if;
   end Stored_Raw_Sample;

   function Raw_Sample_At
     (View : Raw_Component_View;
      Row : Natural;
      Column : Natural;
      Output_Precision : Sample_Precision;
      Byte_Order : Raw_Sample_Byte_Order := Most_Significant_Byte_First) return Raw_Sample_Value
   is
      Offset : Byte_Count := 0;
      Value : Natural;
   begin
      if not Raw_Sample_Offset (View, Row, Column, Output_Precision, Offset) then
         return 0;
      end if;
      Value := Stored_Raw_Sample (View, Offset, Output_Precision, Byte_Order);
      return (if Value > 2 ** Natural (Output_Precision) - 1 then 0 else Raw_Sample_Value (Value));
   end Raw_Sample_At;

   function Try_Raw_Sample_At
     (View : Raw_Component_View;
      Row : Natural;
      Column : Natural;
      Output_Precision : Sample_Precision;
      Byte_Order : Raw_Sample_Byte_Order := Most_Significant_Byte_First) return Raw_Sample_Result is
      Offset : Byte_Count := 0;
      Value : Natural;
   begin
      if not Raw_Sample_Position_Is_Valid (View, Row, Column, Output_Precision)
        or else not Raw_Sample_Offset (View, Row, Column, Output_Precision, Offset)
      then
         return
           (Outcome =>
              Results.Failure
                (Errors.Make
                   (Errors.Output_Limit_Exceeded,
                    (Detail => Long_Long_Integer (Row), others => <>))),
            Sample => 0);
      end if;

      Value := Stored_Raw_Sample (View, Offset, Output_Precision, Byte_Order);
      if Value > 2 ** Natural (Output_Precision) - 1 then
         return
           (Outcome =>
              Results.Failure
                (Errors.Make (Errors.Invalid_State, (Detail => Long_Long_Integer (Value), others => <>))),
            Sample => 0);
      end if;
      return (Outcome => Results.Success, Sample => Raw_Sample_Value (Value));
   end Try_Raw_Sample_At;

   function Try_Raw_Sample_At
     (View : Raw_Component_View;
      Row : Natural;
      Column : Natural;
      Decode_Options : Options;
      Source_Precision : Sample_Precision) return Raw_Sample_Result is
   begin
      return
        Try_Raw_Sample_At
          (View,
           Row,
           Column,
           Effective_Raw_Output_Precision (Decode_Options, Source_Precision),
           Decode_Options.Raw_Byte_Order);
   end Try_Raw_Sample_At;

   function Raw_Sample_At
     (View : Raw_Component_View;
      Row : Natural;
      Column : Natural;
      Decode_Options : Options;
      Source_Precision : Sample_Precision) return Raw_Sample_Value is
   begin
      return
        Raw_Sample_At
          (View,
           Row,
           Column,
           Effective_Raw_Output_Precision (Decode_Options, Source_Precision),
           Decode_Options.Raw_Byte_Order);
   end Raw_Sample_At;

   function Compose_Hierarchical_DCT_Continuation
     (Object : in out Decoder;
      Base_Result : Internal.Decoder.Coefficient_Result;
      Blocks : in out Jpeglib.Coefficients.DCT_Block_Array) return Results.Result
   is
      Base_Frame : constant Internal.Frames.Frame := Object.Saved_Header.Frame;
      Continuation_Header : Internal.Decoder.Header_Result := Base_Result.Header;
      Continuation_Result : Internal.Decoder.Coefficient_Result;
      Required : constant Block_Count := Internal.Frames.Total_Blocks (Base_Frame);

      --  The blocks the components' samples reach, without the MCU padding.
      function Unpadded_Blocks return Block_Count is
         Total : Block_Count := 0;
         Item : Internal.Frames.Frame_Component;
      begin
         for Index in Component_Index range 1 .. Component_Index (Internal.Frames.Components (Base_Frame)) loop
            Item := Internal.Frames.Component (Base_Frame, Index);
            Total := Total + Block_Count (Item.Block_Columns) * Block_Count (Item.Block_Rows);
         end loop;
         return Total;
      end Unpadded_Blocks;

      function Continuation_Mode return Frame_Mode is
      begin
         if Base_Result.Ending_Marker = Internal.Markers.SOF5
           or else Base_Result.Ending_Marker = Internal.Markers.SOF13
         then
            return Differential_Sequential_DCT;
         elsif Base_Result.Ending_Marker = Internal.Markers.SOF6
           or else Base_Result.Ending_Marker = Internal.Markers.SOF14
         then
            return Differential_Progressive_DCT;
         else
            return Unsupported_Frame;
         end if;
      end Continuation_Mode;

      function Continuation_Entropy return Entropy_Mode is
        (if Base_Result.Ending_Marker in Internal.Markers.SOF13 | Internal.Markers.SOF14
         then Arithmetic
         else Huffman);

      function Frame_Matches_Base return Boolean is
         Base_Component : Internal.Frames.Frame_Component;
         Diff_Component : Internal.Frames.Frame_Component;
      begin
         if Internal.Frames.Width (Continuation_Header.Frame) /= Internal.Frames.Width (Base_Frame)
           or else Internal.Frames.Height (Continuation_Header.Frame) /= Internal.Frames.Height (Base_Frame)
           or else Internal.Frames.Precision (Continuation_Header.Frame) /= Internal.Frames.Precision (Base_Frame)
           or else Internal.Frames.Components (Continuation_Header.Frame) /= Internal.Frames.Components (Base_Frame)
         then
            return False;
         end if;

         for Index in Component_Index range 1 .. Component_Index (Internal.Frames.Components (Base_Frame)) loop
            Base_Component := Internal.Frames.Component (Base_Frame, Index);
            Diff_Component := Internal.Frames.Component (Continuation_Header.Frame, Index);
            if Diff_Component.Identifier /= Base_Component.Identifier
              or else Diff_Component.Horizontal_Sampling /= Base_Component.Horizontal_Sampling
              or else Diff_Component.Vertical_Sampling /= Base_Component.Vertical_Sampling
              or else Diff_Component.Component_Width /= Base_Component.Component_Width
              or else Diff_Component.Component_Height /= Base_Component.Component_Height
            then
               return False;
            end if;
         end loop;

         return True;
      end Frame_Matches_Base;

      function Parse_Continuation_Frame return Results.Result is
         Mode : constant Frame_Mode := Continuation_Mode;
         Segment : Internal.Segments.Segment_Reader :=
           Internal.Segments.Open (Object.Input, Base_Result.Ending_Marker, Base_Result.Ending_Source);
         Outcome : Results.Result := Internal.Segments.Status (Segment);
      begin
         if Mode = Unsupported_Frame then
            return
              Results.Failure
                (Errors.Make
                   (Errors.Unsupported_Feature,
                    (Source => Base_Result.Ending_Source,
                     Marker => Base_Result.Ending_Marker,
                     others => <>)));
         elsif Results.Succeeded (Outcome) then
            declare
               Previous : constant Internal.Frames.Frame := Continuation_Header.Frame;
            begin
               Continuation_Header.Frame := Internal.Frames.Parse_SOF (Segment, Mode);
               Internal.Frames.Inherit_Limits (Continuation_Header.Frame, Previous);
            end;
            Outcome := Internal.Frames.Status (Continuation_Header.Frame);
         end if;

         if Results.Succeeded (Outcome) and then not Frame_Matches_Base then
            return
              Results.Failure
                (Errors.Make
                   (Errors.Frame_Invalid_Definition,
                    (Source => Base_Result.Ending_Source,
                     Marker => Base_Result.Ending_Marker,
                     others => <>)));
         end if;

         Continuation_Header.Entropy := Continuation_Entropy;
         Continuation_Header.Saw_SOS := False;
         return Outcome;
      end Parse_Continuation_Frame;

      function Read_Continuation_Scan return Results.Result is
         Marker : Internal.Markers.Marker_Result := Internal.Markers.Read_Next (Object.Input.all);
         DRI : Internal.Restarts.DRI_Result;
      begin
         loop
            if not Results.Succeeded (Marker.Outcome) then
               return Marker.Outcome;
            elsif Marker.Marker = Internal.Markers.EOI then
               return Results.Failure (Errors.Invalid_State);
            elsif Internal.Markers.Is_Restart (Marker.Marker)
              or else Marker.Marker = Internal.Markers.SOI
              or else Internal.Markers.Is_Frame (Marker.Marker)
            then
               return
                 Results.Failure
                   (Errors.Make
                      (Errors.Marker_Unexpected,
                       (Source => Marker.Source, Marker => Marker.Marker, others => <>)));
            elsif Marker.Marker = Internal.Markers.TEM then
               null;
            elsif Marker.Marker = Internal.Markers.DQT then
               declare
                  Segment : Internal.Segments.Segment_Reader :=
                    Internal.Segments.Open (Object.Input, Marker.Marker, Marker.Source);
                  Outcome : Results.Result := Internal.Segments.Status (Segment);
               begin
                  if Results.Succeeded (Outcome) then
                     Outcome :=
                       Internal.Quantization.Parse_DQT
                         (Continuation_Header.Quantization_State, Segment);
                  end if;
                  if not Results.Succeeded (Outcome) then
                     return Outcome;
                  end if;
               end;
            elsif Marker.Marker = Internal.Markers.DHT then
               declare
                  Segment : Internal.Segments.Segment_Reader :=
                    Internal.Segments.Open (Object.Input, Marker.Marker, Marker.Source);
                  Outcome : Results.Result := Internal.Segments.Status (Segment);
               begin
                  if Results.Succeeded (Outcome) then
                     Outcome := Internal.Huffman.Parse_DHT (Continuation_Header.Huffman_State, Segment);
                  end if;
                  if not Results.Succeeded (Outcome) then
                     return Outcome;
                  end if;
               end;
            elsif Marker.Marker = Internal.Markers.DAC then
               declare
                  Segment : Internal.Segments.Segment_Reader :=
                    Internal.Segments.Open (Object.Input, Marker.Marker, Marker.Source);
                  Outcome : Results.Result := Internal.Segments.Status (Segment);
               begin
                  if Results.Succeeded (Outcome) then
                     Outcome :=
                       Internal.Arithmetic.Parse_DAC
                         (Continuation_Header.Arithmetic_State, Segment);
                  end if;
                  if not Results.Succeeded (Outcome) then
                     return Outcome;
                  end if;
               end;
            elsif Marker.Marker = Internal.Markers.DRI then
               declare
                  Segment : Internal.Segments.Segment_Reader :=
                    Internal.Segments.Open (Object.Input, Marker.Marker, Marker.Source);
                  Outcome : Results.Result := Internal.Segments.Status (Segment);
               begin
                  if Results.Succeeded (Outcome) then
                     DRI := Internal.Restarts.Read_DRI (Segment);
                     Outcome := DRI.Outcome;
                     Continuation_Header.Restart := DRI.Interval;
                  end if;
                  if not Results.Succeeded (Outcome) then
                     return Outcome;
                  end if;
               end;
            elsif Marker.Marker = Internal.Markers.SOS then
               declare
                  Segment : Internal.Segments.Segment_Reader :=
                    Internal.Segments.Open (Object.Input, Marker.Marker, Marker.Source);
                  Outcome : Results.Result := Internal.Segments.Status (Segment);
               begin
                  if Results.Succeeded (Outcome) then
                      Continuation_Header.Scan :=
                        Internal.Scans.Parse_SOS
                          (Continuation_Header.Frame,
                           Segment,
                          Progressive =>
                            Internal.Frames.Mode (Continuation_Header.Frame)
                              in Progressive_DCT | Differential_Progressive_DCT);
                     Outcome := Internal.Scans.Status (Continuation_Header.Scan);
                     if Results.Succeeded (Outcome) then
                        Internal.Frames.Count_Scan (Continuation_Header.Frame, Outcome);
                     end if;
                  end if;
                  Continuation_Header.Saw_SOS := Results.Succeeded (Outcome);
                  return Outcome;
               end;
            elsif Internal.Markers.Is_Reserved (Marker.Marker) then
               return
                 Results.Failure
                   (Errors.Make
                      (Errors.Unsupported_Feature,
                       (Source => Marker.Source, Marker => Marker.Marker, others => <>)));
            elsif Internal.Markers.Has_Length (Marker.Marker) then
               declare
                  Segment : Internal.Segments.Segment_Reader :=
                    Internal.Segments.Open (Object.Input, Marker.Marker, Marker.Source);
                  Outcome : Results.Result := Internal.Segments.Status (Segment);
               begin
                  if Results.Succeeded (Outcome) then
                     Outcome := Internal.Segments.Skip_Remaining (Segment);
                  end if;
                  if not Results.Succeeded (Outcome) then
                     return Outcome;
                  end if;
               end;
            else
               return
                 Results.Failure
                   (Errors.Make
                      (Errors.Marker_Unexpected,
                       (Source => Marker.Source, Marker => Marker.Marker, others => <>)));
            end if;

            Marker := Internal.Markers.Read_Next (Object.Input.all);
         end loop;
      end Read_Continuation_Scan;
   begin
      if not Object.Saved_Header.Hierarchical
        or else Base_Result.Ending_Marker not in
          Internal.Markers.SOF5 | Internal.Markers.SOF6 |
          Internal.Markers.SOF13 | Internal.Markers.SOF14
      then
         return Results.Success;
      elsif Required = 0 or else Block_Count (Blocks'Length) < Required then
         return
           Results.Failure
             (Errors.Make
                (Errors.Output_Limit_Exceeded,
                 (Detail => Long_Long_Integer (Required), others => <>)));
      end if;

      declare
         Continuation_Blocks_Room : Jpeglib.Internal.Block_Heap.Holder (Natural (Required));
         Continuation_Blocks : Jpeglib.Coefficients.DCT_Block_Array renames Continuation_Blocks_Room.Data.all;
         Outcome : Results.Result := Parse_Continuation_Frame;
      begin
         if Results.Succeeded (Outcome) then
            Outcome := Read_Continuation_Scan;
         end if;

         if Results.Succeeded (Outcome) then
            if Internal.Frames.Mode (Continuation_Header.Frame) in
              Progressive_DCT | Differential_Progressive_DCT
            then
               Continuation_Result :=
                 Internal.Decoder.Decode_Progressive_Coefficients
                   (Continuation_Header, Object.Input, Continuation_Blocks);
            elsif Continuation_Header.Entropy = Arithmetic then
               Continuation_Result :=
                 Internal.Decoder.Decode_Arithmetic_Coefficients
                   (Continuation_Header, Object.Input, Continuation_Blocks);
            else
               Continuation_Result :=
                 Internal.Decoder.Decode_Baseline_Coefficients
                   (Continuation_Header, Object.Input, Continuation_Blocks);
            end if;
            Outcome := Continuation_Result.Outcome;
         end if;

         if not Results.Succeeded (Outcome) then
            return Outcome;
         elsif Continuation_Result.Blocks_Decoded /= Required
           and then Continuation_Result.Blocks_Decoded /= Unpadded_Blocks
         then
            --  Every block, of the MCUs or, with a scan per component, of
            --  the components (T.81 A.2.2), must have been decoded.
            return Results.Failure (Errors.Invalid_State);
         end if;

         for Block_Index in 1 .. Natural (Required) loop
            for Coefficient in Jpeglib.Coefficient_Index loop
               declare
                  Sum : constant Long_Long_Integer :=
                    Long_Long_Integer (Blocks (Block_Index) (Coefficient))
                    + Long_Long_Integer (Continuation_Blocks (Block_Index) (Coefficient));
               begin
                  if Sum not in
                    Long_Long_Integer (Jpeglib.Coefficients.Quantized_Coefficient'First)
                      .. Long_Long_Integer (Jpeglib.Coefficients.Quantized_Coefficient'Last)
                  then
                     return
                       Results.Failure
                         (Errors.Make
                            (Errors.Coefficient_Invalid_Encoding,
                             (Detail => Sum, others => <>)));
                  end if;

                  Blocks (Block_Index) (Coefficient) :=
                    Jpeglib.Coefficients.Quantized_Coefficient (Integer (Sum));
               end;
            end loop;
         end loop;

         Object.Saved_Header := Base_Result.Header;
         Object.Saved_Header.Saw_SOS := False;
         return Results.Success;
      end;
   end Compose_Hierarchical_DCT_Continuation;

   --  The public header of Header_Result, with Coefficient_Blocks set to Coefficient_Count.
   function To_Image_Info
     (Header_Result : Internal.Decoder.Header_Result;
      Coefficient_Count : Block_Count) return Image_Info is
   begin
      return
        (Width => Internal.Frames.Width (Header_Result.Frame),
         Height => Internal.Frames.Height (Header_Result.Frame),
         Height_Defined => Internal.Frames.Height_Defined (Header_Result.Frame),
         Precision => Internal.Frames.Precision (Header_Result.Frame),
         Mode => Internal.Frames.Mode (Header_Result.Frame),
         Entropy => Header_Result.Entropy,
         Components => Internal.Frames.Components (Header_Result.Frame),
         Progressive => Internal.Frames.Mode (Header_Result.Frame) in Progressive_DCT | Differential_Progressive_DCT,
         Hierarchical => Header_Result.Hierarchical,
         Lossless_Predictor =>
           (if Internal.Frames.Mode (Header_Result.Frame) in Lossless | Differential_Lossless
            then Lossless_Predictor_Selection (Internal.Scans.Spectral_Start (Header_Result.Scan))
            else 1),
         Lossless_Point_Transform =>
           (if Internal.Frames.Mode (Header_Result.Frame) in Lossless | Differential_Lossless
            then Internal.Scans.Successive_Low (Header_Result.Scan)
            else 0),
         Color_Model => Internal.Decoding_Support.Infer_Color_Model (Header_Result),
         Restart => Header_Result.Restart,
         Coefficient_Blocks => Coefficient_Count,
         Metadata_Segments => Header_Result.Metadata_Segments,
         Metadata_Bytes => Header_Result.Metadata_Bytes,
         Retained_Metadata_Bytes => Header_Result.Retained_Metadata_Bytes,
         ICC_Profile_Bytes => Header_Result.ICC_Profile_Bytes,
         ICC_Profile_Fragments => Header_Result.ICC_Profile_Fragments,
         ICC_Profile_Fragment_Count => Header_Result.ICC_Profile_Fragment_Count,
         Has_Exif_Orientation => Header_Result.Has_Exif_Orientation,
         Exif_Orientation => Header_Result.Exif_Orientation,
         Retained_Metadata_Summaries => Header_Result.Retained_Metadata_Summaries,
         Metadata_Summaries => Header_Result.Metadata_Summaries);
   end To_Image_Info;

   procedure Fail (Object : in out Decoder; Code : Errors.Error_Code) is
   begin
      if not Errors.Is_Fatal (Object.First_Error) then
         Object.First_Error := Errors.Make (Code);
      end if;
      Object.Current_State := Failed;
   end Fail;

   procedure Fail_With (Object : in out Decoder; Error : Errors.Error) is
   begin
      if not Errors.Is_Fatal (Object.First_Error) then
         Object.First_Error := Error;
      end if;
      Object.Current_State := Failed;
   end Fail_With;

   --  Sets Object.Header_Info from Header_Result. Coefficient_Blocks is 0 while the height is not defined,
   --  the lossless sample count for a lossless frame and the padded block count otherwise.
   --  @param Object The decoder; it fails with the outcome when the sample count cannot be formed.
   --  @param Header_Result The header to describe.
   --  @return Success, or the failure of Decoding_Support.Lossless_Sample_Count.
   function Store_Header_Info
     (Object : in out Decoder;
      Header_Result : Internal.Decoder.Header_Result) return Results.Result
   is
      Lossless_Count : Internal.Decoding_Support.Sample_Count_Result;
      Count : Block_Count := 0;
   begin
      if not Internal.Frames.Height_Defined (Header_Result.Frame) then
         Count := 0;
      elsif Internal.Frames.Mode (Header_Result.Frame) in Lossless | Differential_Lossless then
         Lossless_Count := Internal.Decoding_Support.Lossless_Sample_Count (Header_Result.Frame);
         if not Results.Succeeded (Lossless_Count.Outcome) then
            Fail_With (Object, Lossless_Count.Outcome.First_Error);
            return Results.Failure (Object.First_Error);
         end if;
         Count := Lossless_Count.Samples;
      else
         Count := Internal.Frames.Total_Blocks (Header_Result.Frame);
      end if;

      Object.Header_Info := To_Image_Info (Header_Result, Count);
      return Results.Success;
   end Store_Header_Info;

   procedure Initialize
     (Object : in out Decoder;
      Input : not null access Streams.Source'Class;
      Decode_Options : Options := (others => <>);
      Decode_Limits : Limits.Limit_Set := Limits.Default_Limits) is
   begin
      Object.Input := Input.all'Unchecked_Access;
      Object.Decode_Options := Decode_Options;
      Object.Decode_Limits := Decode_Limits;
      Object.First_Error := Errors.Make (Errors.No_Error);
      Object.Header_Info := (others => <>);
      Object.Saved_Header := (others => <>);
      Object.Current_State := Initialized;
   end Initialize;

   procedure Reset (Object : in out Decoder; Input : not null access Streams.Source'Class) is
   begin
      Object.Input := Input.all'Unchecked_Access;
      Object.First_Error := Errors.Make (Errors.No_Error);
      Object.Header_Info := (others => <>);
      Object.Saved_Header := (others => <>);
      Object.Current_State := Initialized;
   end Reset;

   function State (Object : Decoder) return Decoder_State is
   begin
      return Object.Current_State;
   end State;

   function Read_Header (Object : in out Decoder) return Results.Result is
      Header_Result : Internal.Decoder.Header_Result;
   begin
      if Object.Current_State not in Initialized | Header_Ready then
         Fail (Object, Errors.Invalid_State);
         return Results.Failure (Object.First_Error);
      end if;

      Object.Current_State := Header_Reading;
      Header_Result :=
        Internal.Decoder.Read_Header
          (Object.Input,
           Object.Decode_Options.Metadata,
           Object.Decode_Options.Selected_Metadata,
           Object.Decode_Options.Metadata_Callback,
           Object.Decode_Options.Metadata_Buffer,
           Object.Decode_Limits);

      if not Results.Succeeded (Header_Result.Outcome) then
         if not Errors.Is_Fatal (Object.First_Error) then
            Object.First_Error := Header_Result.Outcome.First_Error;
         end if;
         Object.Current_State := Failed;
         return Results.Failure (Object.First_Error);
      end if;

      declare
         Info_Outcome : constant Results.Result := Store_Header_Info (Object, Header_Result);
      begin
         if not Results.Succeeded (Info_Outcome) then
            return Info_Outcome;
         end if;
      end;
      Object.Saved_Header := Header_Result;
      Object.Current_State := Header_Ready;
      return Results.Success;
   end Read_Header;

   function Header (Object : Decoder) return Image_Info is
   begin
      return Object.Header_Info;
   end Header;

   --  The decoder's input, polling Options.Continue as it is read.
   Poll_Bytes : constant Byte_Count := 4_096;

   type Polling_Source is limited new Streams.Source with record
      Inner : Source_Access;
      Continue : Continue_Function;
      Since : Byte_Count := 0;
      Stopped : Boolean := False;
   end record;

   overriding function Read (Object : in out Polling_Source; Buffer : out Streams.Byte_Array)
                             return Streams.Source_Result;
   overriding function Offset (Object : Polling_Source) return Source_Offset;
   overriding function Skip (Object : in out Polling_Source; Count : Byte_Count) return Streams.Source_Result;

   --  Counts Amount bytes; polls each Poll_Bytes. False once stopped.
   function Go_On (Object : in out Polling_Source; Amount : Byte_Count) return Boolean is
   begin
      if not Object.Stopped then
         if Amount >= Poll_Bytes - Object.Since then
            Object.Since := 0;
            Object.Stopped := not Object.Continue.all;
         else
            Object.Since := Object.Since + Amount;
         end if;
      end if;
      return not Object.Stopped;
   end Go_On;

   overriding function Read (Object : in out Polling_Source; Buffer : out Streams.Byte_Array)
                             return Streams.Source_Result is
   begin
      if not Go_On (Object, Byte_Count (Buffer'Length)) then
         Buffer := [others => 0];
         return (Result => Errors.Make (Errors.Operation_Cancelled), Count => 0, End_Of_Input => False);
      end if;
      return Streams.Read (Object.Inner.all, Buffer);
   end Read;

   overriding function Offset (Object : Polling_Source) return Source_Offset is (Streams.Offset (Object.Inner.all));

   overriding function Skip (Object : in out Polling_Source; Count : Byte_Count) return Streams.Source_Result is
   begin
      if not Go_On (Object, Count) then
         return (Result => Errors.Make (Errors.Operation_Cancelled), Count => 0, End_Of_Input => False);
      end if;
      return Streams.Skip (Object.Inner.all, Count);
   end Skip;

   --  The outcome of a guarded decode: cancelled when Continue said so.
   function Settle (Object : in out Decoder; Outcome : Results.Result; Stopped : Boolean) return Results.Result is
   begin
      if not Stopped then
         return Outcome;
      end if;
      Object.First_Error := Errors.Make (Errors.Operation_Cancelled);
      Object.Current_State := Cancelled;
      return Results.Failure (Object.First_Error);
   end Settle;

   --  Decodes the coefficients of the frame into Blocks. For a lossless frame with Deliver set, the
   --  reconstructed samples are passed to Deliver instead, and Blocks (which may then be empty) is unused.
   --  Charged is working memory the caller already holds for this decode; the lossless samples are counted
   --  with it against Max_Allocation_Bytes.
   function Decode_Coefficients_Work
     (Object : in out Decoder;
      Blocks : in out Jpeglib.Coefficients.DCT_Block_Array;
      Blocks_Decoded : out Block_Count;
      Deliver : access procedure (Samples : Lossless_Sample_Array) := null;
      Charged : Byte_Count := 0) return Results.Result
   is
      Result : Internal.Decoder.Coefficient_Result;
      Header_Outcome : Results.Result;
      Height_Provisionally_Defined : Boolean := False;

      function Missing_DNL_Error (Marker : Marker_Code) return Errors.Error is
        (Errors.Make
           (Errors.Frame_Invalid_Definition,
            (Marker => Marker, others => <>)));

      function Define_Pending_Coefficient_Height return Results.Result is
         Frame : Internal.Frames.Frame renames Object.Saved_Header.Frame;
         Block_Total : constant Block_Count := Block_Count (Blocks'Length);
         Blocks_Per_Row : Block_Count := 0;
         Row_Count : Block_Count;
         Height : Block_Count;
         Component : Internal.Frames.Frame_Component;
      begin
         if Block_Total = 0 then
            return Results.Failure (Errors.Unsupported_Feature);
         elsif Internal.Frames.Mode (Frame) in Lossless | Differential_Lossless then
            Blocks_Per_Row :=
              Block_Count (Internal.Frames.Width (Frame))
              * Block_Count (Internal.Frames.Components (Frame));
         else
            for Index in Component_Index range 1 .. Component_Index (Internal.Frames.Components (Frame)) loop
               Component := Internal.Frames.Component (Frame, Index);
               Blocks_Per_Row :=
                 Blocks_Per_Row
                 + Block_Count (Internal.Frames.MCU_Columns (Frame))
                   * Block_Count (Component.Horizontal_Sampling)
                   * Block_Count (Component.Vertical_Sampling);
            end loop;

         end if;

         if Blocks_Per_Row = 0 or else Block_Total mod Blocks_Per_Row /= 0 then
            return Results.Failure (Errors.Unsupported_Feature);
         end if;

         Row_Count := Block_Total / Blocks_Per_Row;
         if Row_Count = 0 then
            return Results.Failure (Errors.Unsupported_Feature);
         elsif Internal.Frames.Mode (Frame) in Lossless | Differential_Lossless then
            Height := Row_Count;
         else
            Height :=
              Row_Count
              * Block_Count (Internal.Frames.Maximum_Vertical_Sampling (Frame))
              * 8;
         end if;

         if Height > Block_Count (Image_Height'Last) then
            --  The height the blocks imply is beyond any frame height, as Frames.Within_Limits reports one
            --  beyond Max_Height. No product above overflows: Blocks'Length, the image width and the MCU
            --  columns are below 2 ** 31, and at most 255 components of at most 4 x 4 blocks an MCU.
            return
              Results.Failure
                (Errors.Make (Errors.Pixel_Count_Exceeded, (Detail => Long_Long_Integer (Height), others => <>)));
         end if;

         declare
            Outcome : constant Results.Result :=
              Internal.Frames.Define_Height (Frame, Image_Height (Height));
         begin
            if Results.Succeeded (Outcome) then
               Height_Provisionally_Defined := True;
            end if;
            return Outcome;
         end;
      end Define_Pending_Coefficient_Height;

      function Decode_Lossless_Coefficients return Results.Result is
         use type Internal.Bit_Streams.Entropy_Bits;
         use type Internal.Bit_Streams.Entropy_Byte_Kind;
         Header : Internal.Decoder.Header_Result renames Object.Saved_Header;
         Sample_Count : constant Internal.Decoding_Support.Sample_Count_Result :=
           Internal.Decoding_Support.Lossless_Sample_Count (Header.Frame);
         Required : constant Block_Count := Sample_Count.Samples;
         Component_Total : constant Component_Index := Component_Index (Internal.Frames.Components (Header.Frame));
         type Component_Decoded_Array is array (Component_Index range <>) of Boolean;
         type Sample_Count_Array is array (Component_Index range 1 .. Component_Total) of Natural;

         --  The sample counts of the components and the outcome of checking them.
         type Sample_Plan is record
            Outcome : Results.Result := Results.Success;
            Counts : Sample_Count_Array := [others => 0];
            Largest : Natural := 0;
         end record;

         --  Counts the samples of each component (Component_Width x Component_Height) with checked
         --  arithmetic. A count, or a component grid padded to whole MCUs (T.81 A.2.4), that no Natural
         --  index holds fails with Integer_Overflow, as Decoding_Support.Lossless_Sample_Count reports a
         --  total beyond Block_Count; working memory (Component_Total rows of the largest count) beyond
         --  Max_Allocation_Bytes fails with Output_Limit_Exceeded, as the other decoder buffers do.
         function Plan_Samples return Sample_Plan is
            package Checked renames Internal.Checked_Arithmetic;
            Result : Sample_Plan;
            Count : Checked.Count_Result;
            Item : Internal.Frames.Frame_Component;

            function Overflow (Detail : Byte_Count) return Results.Result is
              (Results.Failure
                 (Errors.Make (Errors.Integer_Overflow, (Detail => Long_Long_Integer (Detail), others => <>))));

            --  Extent rounded up to whole MCUs of Sampling, the largest index an interleaved scan reaches.
            function Padded_Fits (Extent : Natural; Sampling : Internal.Frames.Sampling_Factor) return Boolean is
               Padded : constant Checked.Count_Result := Checked.Align_Up (Byte_Count (Extent), Byte_Count (Sampling));
            begin
               return Results.Succeeded (Padded.Outcome) and then Padded.Count <= Byte_Count (Natural'Last);
            end Padded_Fits;
         begin
            if not Results.Succeeded (Sample_Count.Outcome) then
               Result.Outcome := Sample_Count.Outcome;
               return Result;
            elsif not Padded_Fits
                        (Natural (Internal.Frames.Width (Header.Frame)),
                         Internal.Frames.Maximum_Horizontal_Sampling (Header.Frame))
              or else not Padded_Fits
                            (Natural (Internal.Frames.Height (Header.Frame)),
                             Internal.Frames.Maximum_Vertical_Sampling (Header.Frame))
            then
               Result.Outcome := Overflow (Byte_Count (Internal.Frames.Height (Header.Frame)));
               return Result;
            end if;

            for Index in Component_Index range 1 .. Component_Total loop
               Item := Internal.Frames.Component (Header.Frame, Index);
               Count := Checked.Multiply (Byte_Count (Item.Component_Width), Byte_Count (Item.Component_Height));
               if not Results.Succeeded (Count.Outcome) then
                  Result.Outcome := Count.Outcome;
                  return Result;
               elsif Count.Count > Byte_Count (Natural'Last) then
                  Result.Outcome := Overflow (Count.Count);
                  return Result;
               end if;
               Result.Counts (Index) := Natural (Count.Count);
               Result.Largest := Natural'Max (Result.Largest, Result.Counts (Index));
            end loop;

            Count :=
              Checked.Multiply
                (Byte_Count (Component_Total) * Internal.Lossless_Heap.Sample_Bytes, Byte_Count (Result.Largest));
            if Results.Succeeded (Count.Outcome) then
               Count := Checked.Add (Count.Count, Charged);
            end if;
            if not Results.Succeeded (Count.Outcome) then
               Result.Outcome := Count.Outcome;
            elsif Count.Count > Object.Decode_Limits.Max_Allocation_Bytes then
               Result.Outcome :=
                 Results.Failure
                   (Errors.Make
                      (Errors.Output_Limit_Exceeded, (Detail => Long_Long_Integer (Count.Count), others => <>)));
            end if;
            return Result;
         end Plan_Samples;

         Plan : constant Sample_Plan := Plan_Samples;

         function Component_Sample_Count (Index : Component_Index) return Natural is (Plan.Counts (Index));

         --  The reconstructed samples, on the heap: nothing is allocated unless Plan succeeded.
         Room : Internal.Lossless_Heap.Sample_Holder
           (Component_Total, (if Results.Succeeded (Plan.Outcome) then Plan.Largest else 0));
         Samples : Lossless_Sample_Array renames Room.Data.all;
         Component_Decoded : Component_Decoded_Array (1 .. Component_Total) := [others => False];
         Component : Internal.Frames.Frame_Component;
         Next_Block : Positive := Blocks'First;
         Scan_Width : Natural := 0;
         Scan_Height : Natural := 0;
         Scan_Total : Natural := 0;

         function Stored (Component_Index_Value : Component_Index; Column, Row : Natural) return Natural is
           (Samples
              (Component_Index_Value,
               Samples'First (2)
               + Row * Natural
                   (Internal.Frames.Component (Header.Frame, Component_Index_Value).Component_Width)
               + Column));

         --  Stores a reconstructed sample of the current scan, before the point transform is undone;
         --  it must fit in P - Pt bits.
         function Store_Sample
           (Component_Index_Value : Component_Index;
            Column : Natural;
            Row : Natural;
            Sample : Natural) return Results.Result
         is
            Max_Sample : constant Natural :=
              2 ** (Natural (Internal.Frames.Precision (Header.Frame))
                    - Natural (Internal.Scans.Successive_Low (Header.Scan))) - 1;
         begin
            if Sample > Max_Sample then
               return
                 Results.Failure
                   (Errors.Make
                      (Errors.Coefficient_Invalid_Encoding,
                       (Detail => Long_Long_Integer (Sample), others => <>)));
            end if;

            Samples
              (Component_Index_Value,
               Samples'First (2)
               + Row * Natural
                   (Internal.Frames.Component (Header.Frame, Component_Index_Value).Component_Width)
               + Column) := Sample;
            return Results.Success;
         end Store_Sample;

         function Incomplete_Scan_Data return Results.Result is
         begin
            for Index in Component_Index range 1 .. Component_Total loop
               if not Component_Decoded (Index) then
                  return
                    Results.Failure
                      (Errors.Make
                         (Errors.Scan_Invalid_Definition,
                          (Frame_Component => Index,
                           Detail => Long_Long_Integer (Index),
                           others => <>)));
               end if;
            end loop;

            return Results.Success;
         end Incomplete_Scan_Data;

         function All_Components_Decoded return Boolean is
         begin
            for Index in Component_Index range 1 .. Component_Total loop
               if not Component_Decoded (Index) then
                  return False;
               end if;
            end loop;

            return True;
         end All_Components_Decoded;

         --  Marks the components of the current scan decoded and multiplies their samples by
         --  2 ** Pt: "the lossless decoders shall be able to interpret the point transform parameter,
         --  and if non-zero, multiply the output of the lossless decoder by 2 ** Pt" (T.81 H.2.2).
         procedure Mark_Current_Scan_Decoded is
            Scan_Component : Internal.Scans.Scan_Component;
            Scale : constant Positive := 2 ** Natural (Internal.Scans.Successive_Low (Header.Scan));
         begin
            for Index in Component_Index range 1 .. Component_Index (Internal.Scans.Components (Header.Scan)) loop
               Scan_Component := Internal.Scans.Component (Header.Scan, Index);
               Component_Decoded (Scan_Component.Frame_Component) := True;
               if Scale > 1 then
                  for Offset in Samples'First (2) .. Samples'First (2) + Component_Sample_Count
                                  (Scan_Component.Frame_Component) - 1
                  loop
                     Samples (Scan_Component.Frame_Component, Offset) :=
                       Samples (Scan_Component.Frame_Component, Offset) * Scale;
                  end loop;
               end if;
            end loop;
         end Mark_Current_Scan_Decoded;

         function Validate_Lossless_Coefficient_Scan return Results.Result is
            Scan_Component : Internal.Scans.Scan_Component;
            Seen_In_Scan : Component_Decoded_Array (1 .. Component_Total) := [others => False];
            First_Component : Boolean := True;
            Component_Width : Natural;
            Component_Height : Natural;
         begin
            Scan_Width := 0;
            Scan_Height := 0;
            Scan_Total := 0;

            for Index in Component_Index range 1 .. Component_Index (Internal.Scans.Components (Header.Scan)) loop
               Scan_Component := Internal.Scans.Component (Header.Scan, Index);
               if Scan_Component.Frame_Component not in 1 .. Component_Total
                 or else Seen_In_Scan (Scan_Component.Frame_Component)
                 or else Component_Decoded (Scan_Component.Frame_Component)
               then
                  return
                    Results.Failure
                      (Errors.Make
                         (Errors.Scan_Invalid_Definition,
                          (Frame_Component => Scan_Component.Frame_Component,
                           Detail => Long_Long_Integer (Scan_Component.Frame_Component),
                           others => <>)));
               end if;

               Seen_In_Scan (Scan_Component.Frame_Component) := True;
               Component := Internal.Frames.Component (Header.Frame, Scan_Component.Frame_Component);
               Component_Width := Natural (Component.Component_Width);
               Component_Height := Natural (Component.Component_Height);
               if Component_Width = 0 or else Component_Height = 0
               then
                  return Results.Failure (Errors.Unsupported_Feature);
               elsif First_Component then
                  First_Component := False;
               end if;
            end loop;

            if First_Component then
               return Results.Failure (Errors.Unsupported_Feature);
            end if;

            if Internal.Scans.Components (Header.Scan) = 1 then
               --  T.81 A.2.2: a scan of one component is read in raster order over that component,
               --  one sample an MCU, whatever its sampling factors.
               Scan_Width := Component_Width;
               Scan_Height := Component_Height;
            else
               Scan_Width :=
                 (Natural (Internal.Frames.Width (Header.Frame))
                  + Natural (Internal.Frames.Maximum_Horizontal_Sampling (Header.Frame))
                  - 1)
                 / Natural (Internal.Frames.Maximum_Horizontal_Sampling (Header.Frame));
               Scan_Height :=
                 (Natural (Internal.Frames.Height (Header.Frame))
                  + Natural (Internal.Frames.Maximum_Vertical_Sampling (Header.Frame))
                  - 1)
                 / Natural (Internal.Frames.Maximum_Vertical_Sampling (Header.Frame));
            end if;
            --  No overflow: ceil (X / Hmax) x ceil (Y / Vmax) is at most the sample count of any component of
            --  the scan (T.81 A.1.1), and Plan_Samples checked those against Natural.
            Scan_Total := Scan_Width * Scan_Height;
            if Scan_Total = 0 then
               return Results.Failure (Errors.Unsupported_Feature);
            elsif Natural (Internal.Scans.Successive_Low (Header.Scan))
              >= Natural (Internal.Frames.Precision (Header.Frame))
            then
               --  The point transform must leave at least one bit of the samples (T.81 H.1.2.1 predicts
               --  the first sample by 2 ** (P - Pt - 1)).
               return
                 Results.Failure
                   (Errors.Make
                      (Errors.Scan_Invalid_Definition,
                       (Detail => Long_Long_Integer (Internal.Scans.Successive_Low (Header.Scan)), others => <>)));
            elsif not Internal.Lossless_Coding.Restart_Allowed (Header.Restart, Scan_Width) then
               --  T.81 H.1.1 and H.2.1: the restart interval of a lossless scan is a whole number of MCU rows.
               return
                 Results.Failure
                   (Errors.Make
                      (Errors.Restart_Invalid_State,
                       (Detail => Long_Long_Integer (Header.Restart), others => <>)));
            end if;

            return Results.Success;
         end Validate_Lossless_Coefficient_Scan;

         procedure Store_Blocks is
         begin
            for Index in Component_Index range 1 .. Component_Total loop
               for Offset in Natural range 0 .. Component_Sample_Count (Index) - 1 loop
                  Blocks (Next_Block) := [others => 0];
                  Blocks (Next_Block) (0) :=
                    Jpeglib.Coefficients.Quantized_Coefficient
                      (Samples (Index, Samples'First (2) + Offset));
                  Next_Block := Next_Block + 1;
               end loop;
            end loop;
         end Store_Blocks;

         function Check_Ending (Ending : Internal.Bit_Streams.Entropy_Read_Result) return Results.Result is
         begin
            if Results.Succeeded (Ending.Outcome)
              and then Height_Provisionally_Defined
              and then Ending.Marker /= Internal.Markers.DNL
            then
               return Results.Failure (Missing_DNL_Error (Ending.Marker));
            end if;

            return Decode_Hierarchical_Lossless_Continuation
              (Header, Object.Input, Ending, Room.Data);
         end Check_Ending;

         function Parse_Following_Lossless_Scan
           (Ending : Internal.Bit_Streams.Entropy_Read_Result) return Results.Result
         is
            Marker : Internal.Markers.Marker_Result :=
              (Outcome => Ending.Outcome,
               Source => Ending.Source,
               Marker => Ending.Marker);
         begin
            if not Results.Succeeded (Marker.Outcome) then
               return Marker.Outcome;
            elsif Ending.Kind /= Internal.Bit_Streams.Scan_Ending_Marker then
               return
                 Results.Failure
                   (Errors.Make
                      (Errors.Marker_Unexpected,
                       (Source => Ending.Source, Marker => Ending.Marker, others => <>)));
            end if;

            loop
               if Marker.Marker = Internal.Markers.EOI then
                  return Incomplete_Scan_Data;
               elsif Marker.Marker = Internal.Markers.DNL then
                  declare
                     Outcome : constant Results.Result :=
                       Internal.Decoding_Support.Parse_Known_Height_DNL (Object.Input, Marker.Source, Header.Frame);
                  begin
                     if not Results.Succeeded (Outcome) then
                        return Outcome;
                     end if;
                  end;
               elsif Marker.Marker = Internal.Markers.DHT then
                  declare
                     Segment : Internal.Segments.Segment_Reader :=
                       Internal.Segments.Open (Object.Input, Marker.Marker, Marker.Source);
                     Outcome : Results.Result := Internal.Segments.Status (Segment);
                  begin
                     if Results.Succeeded (Outcome) then
                        Outcome := Internal.Huffman.Parse_DHT (Header.Huffman_State, Segment);
                     end if;
                     if not Results.Succeeded (Outcome) then
                        return Outcome;
                     end if;
                  end;
               elsif Marker.Marker = Internal.Markers.DAC then
                  declare
                     Segment : Internal.Segments.Segment_Reader :=
                       Internal.Segments.Open (Object.Input, Marker.Marker, Marker.Source);
                     Outcome : Results.Result := Internal.Segments.Status (Segment);
                  begin
                     if Results.Succeeded (Outcome) then
                        Outcome := Internal.Arithmetic.Parse_DAC (Header.Arithmetic_State, Segment);
                     end if;
                     if not Results.Succeeded (Outcome) then
                        return Outcome;
                     end if;
                  end;
               elsif Marker.Marker = Internal.Markers.DRI then
                  declare
                     Segment : Internal.Segments.Segment_Reader :=
                       Internal.Segments.Open (Object.Input, Marker.Marker, Marker.Source);
                     DRI : Internal.Restarts.DRI_Result;
                     Outcome : Results.Result := Internal.Segments.Status (Segment);
                  begin
                     if Results.Succeeded (Outcome) then
                        DRI := Internal.Restarts.Read_DRI (Segment);
                        Outcome := DRI.Outcome;
                        Header.Restart := DRI.Interval;
                     end if;
                     if not Results.Succeeded (Outcome) then
                        return Outcome;
                     end if;
                  end;
               elsif Marker.Marker = Internal.Markers.TEM then
                  null;
               elsif Marker.Marker = Internal.Markers.SOS then
                  declare
                     Segment : Internal.Segments.Segment_Reader :=
                       Internal.Segments.Open (Object.Input, Marker.Marker, Marker.Source);
                     Outcome : Results.Result := Internal.Segments.Status (Segment);
                  begin
                     if Results.Succeeded (Outcome) then
                        Header.Scan :=
                          Internal.Scans.Parse_SOS
                            (Header.Frame,
                             Segment,
                             Progressive => False,
                             Lossless => True);
                        Outcome := Internal.Scans.Status (Header.Scan);
                        if Results.Succeeded (Outcome) then
                           Internal.Frames.Count_Scan (Header.Frame, Outcome);
                        end if;
                     end if;
                     return Outcome;
                  end;
               elsif Internal.Markers.Is_Reserved (Marker.Marker)
                 or else Internal.Markers.Is_Frame (Marker.Marker)
               then
                  return
                    Results.Failure
                      (Errors.Make
                         (Errors.Unsupported_Feature,
                          (Source => Marker.Source, Marker => Marker.Marker, others => <>)));
               elsif Internal.Markers.Has_Length (Marker.Marker) then
                  declare
                     Segment : Internal.Segments.Segment_Reader :=
                       Internal.Segments.Open (Object.Input, Marker.Marker, Marker.Source);
                     Outcome : Results.Result := Internal.Segments.Status (Segment);
                  begin
                     if Results.Succeeded (Outcome) then
                        Outcome := Internal.Segments.Skip_Remaining (Segment);
                     end if;
                     if not Results.Succeeded (Outcome) then
                        return Outcome;
                     end if;
                  end;
               else
                  return
                    Results.Failure
                      (Errors.Make
                         (Errors.Marker_Unexpected,
                          (Source => Marker.Source, Marker => Marker.Marker, others => <>)));
               end if;

               Marker := Internal.Markers.Read_Next (Object.Input.all);
               if not Results.Succeeded (Marker.Outcome) then
                  return Marker.Outcome;
               end if;
            end loop;
         end Parse_Following_Lossless_Scan;

         --  Decodes the entropy-coded segment of the current lossless scan (T.81 H.2). An interleaved
         --  scan (Ns > 1) is read MCU by MCU, H x V samples of each component an MCU, including the
         --  samples an encoder adds to complete the MCUs at the right and bottom edges (T.81 A.2.4),
         --  which are decoded and dropped; a scan of one component is read sample by sample in raster
         --  order, whatever its sampling factors (T.81 A.2.2). The samples are predicted as
         --  Internal.Lossless_Coding describes, and the differences are Huffman-decoded as DC
         --  differences or arithmetic-decoded with the two-dimensional model, the statistics area of
         --  each table shared by the components that use it (T.81 B.2.3).
         function Decode_Lossless_Coefficient_Scan
           (Ending : out Internal.Bit_Streams.Entropy_Read_Result) return Results.Result
         is
            package Coding renames Internal.Lossless_Coding;
            Scan_Total_Components : constant Component_Index :=
              Component_Index (Internal.Scans.Components (Header.Scan));
            Interleaved : constant Boolean := Scan_Total_Components > 1;
            Use_Arithmetic : constant Boolean := Header.Entropy = Arithmetic;
            Point_Transform : constant Natural := Natural (Internal.Scans.Successive_Low (Header.Scan));
            Initial : constant Positive :=
              Coding.Initial_Prediction (Natural (Internal.Frames.Precision (Header.Frame)), Point_Transform);
            Selection : constant Lossless_Predictor_Selection :=
              Lossless_Predictor_Selection (Internal.Scans.Spectral_Start (Header.Scan));

            subtype Scan_Slot is Component_Index range 1 .. Scan_Total_Components;
            type Natural_By_Slot is array (Scan_Slot) of Natural;

            function Frame_Of (Slot : Scan_Slot) return Internal.Frames.Frame_Component is
              (Internal.Frames.Component (Header.Frame, Internal.Scans.Component (Header.Scan, Slot).Frame_Component));

            function Horizontal (Slot : Scan_Slot) return Positive is
              (if Interleaved then Positive (Frame_Of (Slot).Horizontal_Sampling) else 1);

            function Vertical (Slot : Scan_Slot) return Positive is
              (if Interleaved then Positive (Frame_Of (Slot).Vertical_Sampling) else 1);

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

            --  The arithmetic differences of the last Tallest_MCU + 1 lines of each component, line
            --  R in row R mod (Vertical + 1), for the Da and Db conditioning (T.81 H.1.2.3.1).
            Ring_Rows : constant Positive := (if Use_Arithmetic then Tallest_MCU + 1 else 1);
            Ring_Width : constant Positive := (if Use_Arithmetic then Widest_Row else 1);
            Differences : array (Scan_Slot, 0 .. Ring_Rows - 1, 0 .. Ring_Width - 1) of Coding.Coded_Difference :=
              [others => [others => [others => 0]]];

            Entropy : aliased Internal.Bit_Streams.Entropy_Reader (Object.Input);
            Bits : Internal.Bit_Streams.Bit_Reader (Entropy'Access);
            Arithmetic_Decoder : Internal.Arithmetic.Decoder (Entropy'Access);
            Bins : array (Table_Index) of Coding.Bin_Array := [others => Coding.Initial_Bins];
            Tables_Heap : Internal.Huffman_Heap.Holder (Natural (Scan_Total_Components));
            Tables : Internal.Huffman_Heap.Compiled_Array renames Tables_Heap.Data.all;
            Restart_State : Internal.Restarts.Restart_State;
            First_Rows : Natural_By_Slot := [others => 0];
            Decoded_MCUs : Natural := 0;

            function Read_Category_Bits
              (Category : Internal.Bit_Streams.Entropy_Category) return Internal.Bit_Streams.Sign_Extend_Result
            is
               Raw : Internal.Bit_Streams.Entropy_Bits := 0;
               Bit : Internal.Bit_Streams.Bit_Result;
            begin
               for Index in 1 .. Natural (Category) loop
                  Bit := Internal.Bit_Streams.Read_Bit (Bits);
                  if not Results.Succeeded (Bit.Outcome) then
                     return (Outcome => Bit.Outcome, Value => 0);
                  end if;

                  Raw :=
                    (Raw * Internal.Bit_Streams.Entropy_Bits (2))
                    + Internal.Bit_Streams.Entropy_Bits (Bit.Value);
               end loop;

               return Internal.Bit_Streams.Sign_Extend (Category, Raw);
            end Read_Category_Bits;

            --  Decodes the next difference of the component in Slot, at Column, Row.
            function Decode_Difference
              (Slot : Scan_Slot;
               Column, Row : Natural;
               Value : out Coding.Coded_Difference) return Results.Result
            is
               Scan_Component : constant Internal.Scans.Scan_Component := Internal.Scans.Component (Header.Scan, Slot);
            begin
               Value := 0;
               if Use_Arithmetic then
                  declare
                     Ring : constant Positive := Vertical (Slot) + 1;
                     Decoded : constant Coding.Decode_Result :=
                       Coding.Decode_Difference
                         (Arithmetic_Decoder,
                          Bins (Scan_Component.DC_Table),
                          Da => (if Column = 0 then 0 else Differences (Slot, Row mod Ring, Column - 1)),
                          Db => (if Row = First_Rows (Slot) then 0 else Differences (Slot, (Row - 1) mod Ring, Column)),
                          Conditioning =>
                            Internal.Arithmetic.Value
                              (Header.Arithmetic_State, Internal.Arithmetic.DC, Scan_Component.DC_Table));
                  begin
                     if Results.Succeeded (Decoded.Outcome) then
                        Value := Decoded.Value;
                        Differences (Slot, Row mod Ring, Column) := Value;
                     end if;
                     return Decoded.Outcome;
                  end;
               end if;

               declare
                  Symbol : constant Internal.Huffman.Decode_Result := Internal.Huffman.Decode (Tables (Slot), Bits);
                  Extended : Internal.Bit_Streams.Sign_Extend_Result;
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
                     --  T.81 H.1.2.2, Table H.2: SSSS = 16 is the difference 32768; "no extra bits are
                     --  appended".
                     Value := Coding.Largest_Difference;
                     return Results.Success;
                  end if;

                  Extended := Read_Category_Bits (Internal.Bit_Streams.Entropy_Category (Symbol.Symbol));
                  if Results.Succeeded (Extended.Outcome) then
                     Value := Coding.Coded_Difference (Extended.Value);
                  end if;
                  return Extended.Outcome;
               end;
            end Decode_Difference;

            --  Reconstructs and stores the sample of the component in Slot at Column, Row.
            function Store_Decoded
              (Slot : Scan_Slot;
               Column, Row : Natural;
               Value : Coding.Coded_Difference) return Results.Result
            is
               use type Coding.Sample_Position;
               Component_Value : constant Component_Index :=
                 Internal.Scans.Component (Header.Scan, Slot).Frame_Component;
               Where : constant Coding.Sample_Position := Coding.Position (Row, Column, First_Rows (Slot));
               Prediction : constant Integer :=
                 Coding.Predict_At
                   (Selection,
                    Where,
                    Initial,
                    Ra => (if Column > 0 then Stored (Component_Value, Column - 1, Row) else 0),
                    Rb =>
                      (if Where in Coding.Line_Start | Coding.Inside
                       then Stored (Component_Value, Column, Row - 1) else 0),
                    Rc => (if Where = Coding.Inside then Stored (Component_Value, Column - 1, Row - 1) else 0));
            begin
               return Store_Sample (Component_Value, Column, Row, Coding.Reconstruct (Prediction, Value));
            end Store_Decoded;

            function Accept_Restart_When_Due return Results.Result is
               Marker : Internal.Bit_Streams.Entropy_Read_Result;
               Outcome : Results.Result;
            begin
               if Header.Restart = 0
                 or else Internal.Restarts.MCUs_Until_Restart (Restart_State) /= 0
                 or else Decoded_MCUs = Scan_Total
               then
                  return Results.Success;
               end if;

               if not Use_Arithmetic then
                  Internal.Bit_Streams.Byte_Align (Bits);
               end if;
               Marker := Internal.Bit_Streams.Read_Byte (Entropy);
               if not Results.Succeeded (Marker.Outcome) then
                  return Marker.Outcome;
               elsif Marker.Kind /= Internal.Bit_Streams.Restart_Marker then
                  return
                    Results.Failure
                      (Errors.Make
                         (Errors.Restart_Invalid_State,
                          (Source => Marker.Source, Marker => Marker.Marker, others => <>)));
               end if;

               Outcome := Internal.Restarts.Accept_Restart (Restart_State, Marker.Marker, Marker.Source);
               if Results.Succeeded (Outcome) then
                  --  T.81 H.2.1: the prediction, and the statistics of arithmetic coding, are reset. The
                  --  interval is a whole number of MCU rows, so it begins the next one.
                  for Slot in Scan_Slot loop
                     First_Rows (Slot) := (Decoded_MCUs / Scan_Width) * Vertical (Slot);
                  end loop;
                  if Use_Arithmetic then
                     Internal.Arithmetic.Reset (Arithmetic_Decoder);
                     Bins := [others => Coding.Initial_Bins];
                  end if;
               end if;
               return Outcome;
            end Accept_Restart_When_Due;
         begin
            Ending := (Outcome => Results.Success,
                       Kind => Internal.Bit_Streams.Scan_Ending_Marker,
                       Source => 0,
                       Value => 0,
                       Marker => Internal.Markers.EOI);

            for Slot in Scan_Slot loop
               declare
                  Scan_Component : constant Internal.Scans.Scan_Component :=
                    Internal.Scans.Component (Header.Scan, Slot);
                  Defined : constant Boolean :=
                    (if Use_Arithmetic
                     then Internal.Arithmetic.Has_Table
                            (Header.Arithmetic_State, Internal.Arithmetic.DC, Scan_Component.DC_Table)
                     else Internal.Huffman.Has_Table
                            (Header.Huffman_State, Internal.Huffman.DC, Scan_Component.DC_Table));
                  Compile : Internal.Huffman.Compile_Result;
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
                       Internal.Huffman.Compile
                         (Internal.Huffman.Definition
                            (Header.Huffman_State, Internal.Huffman.DC, Scan_Component.DC_Table));
                     if not Results.Succeeded (Compile.Outcome) then
                        return Compile.Outcome;
                     end if;
                     Tables (Slot) := Compile.Table;
                  end if;
               end;
            end loop;

            Internal.Restarts.Configure (Restart_State, Header.Restart);
            for MCU_Row_Value in Natural range 0 .. Scan_Height - 1 loop
               for MCU_Column_Value in Natural range 0 .. Scan_Width - 1 loop
                  for Slot in Scan_Slot loop
                     for V in Natural range 0 .. Vertical (Slot) - 1 loop
                        for H in Natural range 0 .. Horizontal (Slot) - 1 loop
                           declare
                              Column : constant Natural := MCU_Column_Value * Horizontal (Slot) + H;
                              Row : constant Natural := MCU_Row_Value * Vertical (Slot) + V;
                              Value : Coding.Coded_Difference;
                              Outcome : Results.Result := Decode_Difference (Slot, Column, Row, Value);
                           begin
                              if Results.Succeeded (Outcome)
                                and then Column < Natural (Frame_Of (Slot).Component_Width)
                                and then Row < Natural (Frame_Of (Slot).Component_Height)
                              then
                                 Outcome := Store_Decoded (Slot, Column, Row, Value);
                              end if;
                              if not Results.Succeeded (Outcome) then
                                 return Outcome;
                              end if;
                           end;
                        end loop;
                     end loop;
                  end loop;

                  Decoded_MCUs := Decoded_MCUs + 1;
                  declare
                     Outcome : Results.Result := Internal.Restarts.Advance_MCU (Restart_State);
                  begin
                     if not Results.Succeeded (Outcome) then
                        return Outcome;
                     end if;

                     Outcome := Accept_Restart_When_Due;
                     if not Results.Succeeded (Outcome) then
                        return Outcome;
                     end if;
                  end;
               end loop;
            end loop;

            if not Use_Arithmetic then
               Internal.Bit_Streams.Byte_Align (Bits);
            end if;
            Ending := Internal.Bit_Streams.Read_Byte (Entropy);
            return Ending.Outcome;
         end Decode_Lossless_Coefficient_Scan;
      begin
         if not Results.Succeeded (Plan.Outcome) then
            Fail_With (Object, Plan.Outcome.First_Error);
            return Results.Failure (Object.First_Error);
         elsif Deliver = null and then (Required = 0 or else Block_Count (Blocks'Length) < Required) then
            Fail_With
              (Object,
               Errors.Make
                 (Errors.Output_Limit_Exceeded,
                  (Detail => Long_Long_Integer (Required), others => <>)));
            return Results.Failure (Object.First_Error);
         end if;

         declare
            Outcome : Results.Result := Results.Success;
            Ending : Internal.Bit_Streams.Entropy_Read_Result;
         begin
            loop
               Outcome := Validate_Lossless_Coefficient_Scan;
               if Results.Succeeded (Outcome) then
                  Outcome := Decode_Lossless_Coefficient_Scan (Ending);
               end if;

               if Results.Succeeded (Outcome) then
                  Mark_Current_Scan_Decoded;
                  if All_Components_Decoded then
                     Outcome := Check_Ending (Ending);
                  else
                     Outcome := Parse_Following_Lossless_Scan (Ending);
                  end if;
               end if;

               exit when not Results.Succeeded (Outcome) or else All_Components_Decoded;
            end loop;

            if not Results.Succeeded (Outcome) then
               Fail_With (Object, Outcome.First_Error);
               return Results.Failure (Object.First_Error);
            end if;
         end;

         if Deliver = null then
            Store_Blocks;
         else
            Deliver (Samples);
         end if;
         Object.Saved_Header.Saw_SOS := False;
         declare
            Info_Outcome : constant Results.Result := Store_Header_Info (Object, Object.Saved_Header);
         begin
            if not Results.Succeeded (Info_Outcome) then
               return Info_Outcome;
            end if;
         end;
         Object.Current_State := Completed;
         Blocks_Decoded := Required;
         return Results.Success;
      end Decode_Lossless_Coefficients;

   begin
      Blocks_Decoded := 0;
      if Object.Current_State not in Initialized | Header_Ready then
         Fail (Object, Errors.Invalid_State);
         return Results.Failure (Object.First_Error);
      end if;

      if Object.Current_State = Initialized then
         Header_Outcome := Read_Header (Object);
         if not Results.Succeeded (Header_Outcome) then
            return Header_Outcome;
         end if;
      end if;

      if Internal.Frames.Mode (Object.Saved_Header.Frame) in Lossless | Differential_Lossless then
         if not Internal.Frames.Height_Defined (Object.Saved_Header.Frame) then
            declare
               Outcome : constant Results.Result := Define_Pending_Coefficient_Height;
            begin
               if not Results.Succeeded (Outcome) then
                  Fail_With (Object, Outcome.First_Error);
                  return Results.Failure (Object.First_Error);
               end if;
            end;
         end if;
         return Decode_Lossless_Coefficients;
      end if;

      if not Internal.Frames.Height_Defined (Object.Saved_Header.Frame) then
         declare
            Outcome : constant Results.Result := Define_Pending_Coefficient_Height;
         begin
            if not Results.Succeeded (Outcome) then
               Fail_With (Object, Outcome.First_Error);
               return Results.Failure (Object.First_Error);
            end if;
         end;
      end if;

      Object.Current_State := Decoding;
      if Internal.Frames.Mode (Object.Saved_Header.Frame) in Progressive_DCT | Differential_Progressive_DCT then
         Result := Internal.Decoder.Decode_Progressive_Coefficients (Object.Saved_Header, Object.Input, Blocks);
      elsif Object.Saved_Header.Entropy = Entropy_Mode'Val (1) then
         Result := Internal.Decoder.Decode_Arithmetic_Coefficients (Object.Saved_Header, Object.Input, Blocks);
      else
         Result := Internal.Decoder.Decode_Baseline_Coefficients (Object.Saved_Header, Object.Input, Blocks);
      end if;

      if not Results.Succeeded (Result.Outcome) then
         if not Errors.Is_Fatal (Object.First_Error) then
            Object.First_Error := Result.Outcome.First_Error;
         end if;
         Object.Current_State := Failed;
         return Results.Failure (Object.First_Error);
      elsif Height_Provisionally_Defined and then Result.Ending_Marker /= Internal.Markers.DNL then
         Fail_With (Object, Missing_DNL_Error (Result.Ending_Marker));
         return Results.Failure (Object.First_Error);
      end if;

      declare
         Continuation_Outcome : constant Results.Result :=
           Compose_Hierarchical_DCT_Continuation (Object, Result, Blocks);
      begin
         if not Results.Succeeded (Continuation_Outcome) then
            Fail_With (Object, Continuation_Outcome.First_Error);
            return Results.Failure (Object.First_Error);
         end if;
      end;

      Object.Saved_Header := Result.Header;
      Header_Outcome := Store_Header_Info (Object, Result.Header);
      if not Results.Succeeded (Header_Outcome) then
         return Header_Outcome;
      end if;
      Blocks_Decoded := Result.Blocks_Decoded;
      Object.Current_State := Completed;
      return Results.Success;
   end Decode_Coefficients_Work;

   --  Decodes the components of the frame into the raw views Components. Charged is working memory the
   --  caller already holds for this decode; a lossless decode counts it against Max_Allocation_Bytes with
   --  its own.
   function Decode_Raw_Components_Work
     (Object : in out Decoder;
      Components : in out Raw_Component_View_Array;
      Charged : Byte_Count := 0) return Results.Result
   is
      Header_Outcome : Results.Result;
      Header : Internal.Decoder.Header_Result;
      Required_Blocks : Block_Count;

      function Coefficient_Bytes (Blocks : Block_Count) return Byte_Count is
        (Byte_Count (Blocks) * 64 * 4);

      function Component_Plane_Bytes return Byte_Count is
         Result : Byte_Count := 0;
         Item : Internal.Frames.Frame_Component;
      begin
         for Component in Component_Index range 1 .. Component_Index (Internal.Frames.Components (Header.Frame)) loop
            Item := Internal.Frames.Component (Header.Frame, Component);
            Result := Result + Byte_Count (Item.Component_Width) * Byte_Count (Item.Component_Height);
         end loop;

         return Result;
      end Component_Plane_Bytes;

      function Missing_Quantization_Table return Results.Result is
         Item : Internal.Frames.Frame_Component;
      begin
         for Component in Component_Index range 1 .. Component_Index (Internal.Frames.Components (Header.Frame)) loop
            Item := Internal.Frames.Component (Header.Frame, Component);
            if not Internal.Quantization.Has_Table (Header.Quantization_State, Item.Quantization_Table) then
               return
                 Results.Failure
                   (Errors.Make
                      (Errors.Table_Invalid_Definition,
                       (Frame_Component => Component,
                        Detail => Long_Long_Integer (Item.Quantization_Table),
                        others => <>)));
            end if;
         end loop;

         return Results.Success;
      end Missing_Quantization_Table;

      function Progressive_Raw_Scope_Supported return Boolean is
      begin
         if Internal.Frames.Mode (Header.Frame) not in Progressive_DCT | Differential_Progressive_DCT then
            return True;
         end if;

         return True;
      end Progressive_Raw_Scope_Supported;

      function Effective_Raw_Precision return Sample_Precision is
      begin
         return
           Effective_Raw_Output_Precision
             (Object.Decode_Options,
              Internal.Frames.Precision (Header.Frame));
      end Effective_Raw_Precision;

      function Raw_View_Is_Valid
        (View : Raw_Component_View;
         Expected_Width : Natural;
         Expected_Height : Natural) return Boolean is
      begin
         return
           Raw_Component_View_Is_Valid
             (View,
              Expected_Width,
              Expected_Height,
              Object.Decode_Options,
              Internal.Frames.Precision (Header.Frame));
      end Raw_View_Is_Valid;

      function Raw_Output_Error (Detail : Long_Long_Integer := 0) return Errors.Error is
        (Errors.Make (Errors.Output_Limit_Exceeded, (Detail => Detail, others => <>)));

      function Converted_Raw_Sample
        (Sample : Integer;
         Source_Precision : Sample_Precision) return Integer
      is
         Source_Max : constant Integer := 2 ** Natural (Source_Precision) - 1;
         Target_Precision : constant Sample_Precision := Effective_Raw_Precision;
         Target_Max : constant Integer := 2 ** Natural (Target_Precision) - 1;
      begin
         case Object.Decode_Options.Raw_Precision is
            when Preserve_Source_Precision =>
               return Integer'Max (0, Integer'Min (Sample, Source_Max));
            when Clamp_To_Output_Precision =>
               return Integer'Max (0, Integer'Min (Sample, Target_Max));
            when Scale_To_Output_Precision | Reject_Precision_Mismatch =>
               if Source_Max = Target_Max then
                  return Integer'Max (0, Integer'Min (Sample, Target_Max));
               else
                  --  Rounded to nearest in Long_Long_Integer: at 16 bits the product exceeds Integer.
                  declare
                     Clamped : constant Long_Long_Integer :=
                       Long_Long_Integer (Integer'Max (0, Integer'Min (Sample, Source_Max)));
                  begin
                     return
                       Integer
                         ((Clamped * Long_Long_Integer (Target_Max) + Long_Long_Integer (Source_Max / 2))
                          / Long_Long_Integer (Source_Max));
                  end;
               end if;
         end case;
      end Converted_Raw_Sample;

      procedure Store_Raw_Sample
        (Target : in out Raw_Component_View;
         Row : Natural;
         Column : Natural;
         Sample : Integer)
      is
         Value : constant Integer := Converted_Raw_Sample (Sample, Internal.Frames.Precision (Header.Frame));
         Sample_Bytes : constant Positive :=
           Positive (Raw_Bytes_Per_Sample (Effective_Raw_Precision));
         Offset : Byte_Count := Byte_Count (Column) * Byte_Count (Sample_Bytes);
      begin
         if Row > 0 then
            Offset := Offset + Byte_Count (Row) * Byte_Count (Target.Stride);
         end if;

         declare
            First : constant Natural := Target.Storage'First + Natural (Offset);
         begin
            if Sample_Bytes = 1 then
               Target.Storage (First) := Byte (Value);
            else
               case Object.Decode_Options.Raw_Byte_Order is
                  when Most_Significant_Byte_First =>
                     Target.Storage (First) := Byte (Value / 256);
                     Target.Storage (First + 1) := Byte (Value mod 256);
                  when Least_Significant_Byte_First =>
                     Target.Storage (First) := Byte (Value mod 256);
                     Target.Storage (First + 1) := Byte (Value / 256);
               end case;
            end if;
         end;
      end Store_Raw_Sample;

      function Validate_Raw_Output return Results.Result is
         Item : Internal.Frames.Frame_Component;
      begin
         if Object.Decode_Options.Raw_Precision = Reject_Precision_Mismatch
           and then Internal.Frames.Precision (Header.Frame) /= Object.Decode_Options.Raw_Output_Precision
         then
            return Results.Failure (Errors.Unsupported_Feature);
         end if;

         if Components'Length < Natural (Internal.Frames.Components (Header.Frame)) then
            return Results.Failure (Raw_Output_Error (Long_Long_Integer (Internal.Frames.Components (Header.Frame))));
         end if;

         for Component in Component_Index range 1 .. Component_Index (Internal.Frames.Components (Header.Frame)) loop
            if Component not in Components'Range then
               return Results.Failure (Raw_Output_Error (Long_Long_Integer (Component)));
            end if;

            Item := Internal.Frames.Component (Header.Frame, Component);
            if not Raw_View_Is_Valid
              (Components (Component),
               Natural (Item.Component_Width),
               Natural (Item.Component_Height))
            then
               return Results.Failure (Raw_Output_Error (Long_Long_Integer (Component)));
            end if;
         end loop;

         return Results.Success;
      end Validate_Raw_Output;

      function Define_Pending_Height_From_Raw_Output return Results.Result is
         Item : Internal.Frames.Frame_Component;
      begin
         if Components'Length < Natural (Internal.Frames.Components (Header.Frame)) then
            return Results.Failure (Raw_Output_Error (Long_Long_Integer (Internal.Frames.Components (Header.Frame))));
         end if;

         for Component in Component_Index range 1 .. Component_Index (Internal.Frames.Components (Header.Frame)) loop
            if Component not in Components'Range then
               return Results.Failure (Raw_Output_Error (Long_Long_Integer (Component)));
            end if;

            Item := Internal.Frames.Component (Header.Frame, Component);
            if Item.Vertical_Sampling = Internal.Frames.Maximum_Vertical_Sampling (Header.Frame) then
               return Internal.Frames.Define_Height (Header.Frame, Image_Height (Components (Component).Height));
            end if;
         end loop;

         return Results.Failure (Errors.Unsupported_Feature);
      end Define_Pending_Height_From_Raw_Output;

      procedure Store_Block
        (Blocks : Jpeglib.Coefficients.DCT_Block_Array;
         Block_Number : in out Positive;
         Component_Index_Value : Component_Index;
         MCU_C : MCU_Column;
         MCU_R : MCU_Row;
         H : Internal.Sampling.Block_Offset;
         V : Internal.Sampling.Block_Offset)
      is
         Component : constant Internal.Frames.Frame_Component :=
           Internal.Frames.Component (Header.Frame, Component_Index_Value);
         Table : constant Internal.Quantization.Quantization_Table :=
           Internal.Quantization.Table (Header.Quantization_State, Component.Quantization_Table);
         Dequantized : constant Internal.Transforms.Dequantized_Block :=
           Internal.Transforms.Dequantize (Blocks (Block_Number), Table);
         Samples : constant Internal.Transforms.Sample_Value_Block :=
           Internal.Transforms.Reconstruct_Block_Values
             (Dequantized, Internal.Frames.Precision (Header.Frame));
         Placement : constant Internal.Sampling.Block_Placement :=
           Internal.Sampling.Placement (Header.Frame, Component_Index_Value, MCU_C, MCU_R, H, V);
         Target : Raw_Component_View renames Components (Component_Index_Value);
      begin
         if Placement.Visible_Width > 0 and then Placement.Visible_Height > 0 then
            for Y in Natural range 0 .. Natural (Placement.Visible_Height) - 1 loop
               for X in Natural range 0 .. Natural (Placement.Visible_Width) - 1 loop
                  Store_Raw_Sample
                    (Target,
                     Natural (Placement.Row) + Y,
                     Natural (Placement.Column) + X,
                     Integer (Samples (Coefficient_Index (Y * 8 + X))));
               end loop;
            end loop;
         end if;

         Block_Number := Block_Number + 1;
      end Store_Block;

      procedure Store_Separate_Component
        (Blocks : Jpeglib.Coefficients.DCT_Block_Array;
         Block_Number : in out Positive;
         Component_Index_Value : Component_Index)
      is
         Component : constant Internal.Frames.Frame_Component :=
           Internal.Frames.Component (Header.Frame, Component_Index_Value);
         Padded_Order : constant Boolean :=
           Header.Entropy = Arithmetic
           and then Internal.Frames.Mode (Header.Frame) in Progressive_DCT | Differential_Progressive_DCT;
         Block_Rows : constant Natural :=
           (if Padded_Order
            then Natural (Internal.Frames.Padded_Block_Rows (Header.Frame, Component_Index_Value))
            else Natural (Component.Block_Rows));
         Block_Columns : constant Natural :=
           (if Padded_Order
            then Natural (Internal.Frames.Padded_Block_Columns (Header.Frame, Component_Index_Value))
            else Natural (Component.Block_Columns));
      begin
         for Row in Natural range 0 .. Block_Rows - 1 loop
            for Column in Natural range 0 .. Block_Columns - 1 loop
               Store_Block
                 (Blocks,
                  Block_Number,
                  Component_Index_Value,
                  MCU_Column (Column / Natural (Component.Horizontal_Sampling)),
                  MCU_Row (Row / Natural (Component.Vertical_Sampling)),
                  Internal.Sampling.Block_Offset (Column mod Natural (Component.Horizontal_Sampling)),
                  Internal.Sampling.Block_Offset (Row mod Natural (Component.Vertical_Sampling)));
            end loop;
         end loop;
      end Store_Separate_Component;

      procedure Store_Raw_Blocks
        (Blocks : Jpeglib.Coefficients.DCT_Block_Array;
         Separate_Order : Boolean)
      is
         Block_Number : Positive := Blocks'First;
         Component : Internal.Frames.Frame_Component;
      begin
         if Separate_Order then
            for Component_Index_Value in Component_Index range
              1 .. Component_Index (Internal.Frames.Components (Header.Frame))
            loop
               Store_Separate_Component (Blocks, Block_Number, Component_Index_Value);
            end loop;
         else
            for MCU_R in MCU_Row range 0 .. Internal.Frames.MCU_Rows (Header.Frame) - 1 loop
               for MCU_C in MCU_Column range 0 .. Internal.Frames.MCU_Columns (Header.Frame) - 1 loop
                  for Component_Index_Value in Component_Index range
                    1 .. Component_Index (Internal.Frames.Components (Header.Frame))
                  loop
                     Component := Internal.Frames.Component (Header.Frame, Component_Index_Value);
                     for V in Internal.Sampling.Block_Offset range 0
                       .. Internal.Sampling.Block_Offset (Component.Vertical_Sampling - 1)
                     loop
                        for H in Internal.Sampling.Block_Offset range 0
                          .. Internal.Sampling.Block_Offset (Component.Horizontal_Sampling - 1)
                        loop
                           Store_Block (Blocks, Block_Number, Component_Index_Value, MCU_C, MCU_R, H, V);
                        end loop;
                     end loop;
                  end loop;
               end loop;
            end loop;
         end if;
      end Store_Raw_Blocks;

      --  Decodes a lossless frame straight into the raw component views: the decoder's reconstructed
      --  samples, held on the heap for the decode, are written to Components as they come out of it,
      --  without a coefficient block per sample.
      function Decode_Lossless_Raw_From_Coefficients return Results.Result is
         Blocks_Decoded : Block_Count := 0;
         No_Blocks : Jpeglib.Coefficients.DCT_Block_Array (1 .. 0);

         procedure Store_Samples (Samples : Lossless_Sample_Array) is
         begin
            for Component_Index_Value in Component_Index range
              1 .. Component_Index (Internal.Frames.Components (Header.Frame))
            loop
               declare
                  Component : constant Internal.Frames.Frame_Component :=
                    Internal.Frames.Component (Header.Frame, Component_Index_Value);
                  Width : constant Natural := Natural (Component.Component_Width);
                  Target : Raw_Component_View renames Components (Component_Index_Value);
               begin
                  for Row in Natural range 0 .. Natural (Component.Component_Height) - 1 loop
                     for Column in Natural range 0 .. Width - 1 loop
                        Store_Raw_Sample
                          (Target,
                           Row,
                           Column,
                           Samples (Component_Index_Value, Samples'First (2) + Row * Width + Column));
                     end loop;
                  end loop;
               end;
            end loop;
         end Store_Samples;

         Outcome : constant Results.Result :=
           Decode_Coefficients_Work (Object, No_Blocks, Blocks_Decoded, Store_Samples'Access, Charged);
      begin
         return Outcome;
      end Decode_Lossless_Raw_From_Coefficients;








   begin
      if Object.Current_State not in Initialized | Header_Ready then
         Fail (Object, Errors.Invalid_State);
         return Results.Failure (Object.First_Error);
      end if;

      if Object.Current_State = Initialized then
         Header_Outcome := Read_Header (Object);
         if not Results.Succeeded (Header_Outcome) then
            return Header_Outcome;
         end if;
      end if;

      Header := Object.Saved_Header;
      if not Internal.Frames.Height_Defined (Header.Frame) then
         Header_Outcome := Define_Pending_Height_From_Raw_Output;
         if not Results.Succeeded (Header_Outcome) then
            Fail_With (Object, Header_Outcome.First_Error);
            return Results.Failure (Object.First_Error);
         end if;

         Object.Saved_Header.Frame := Header.Frame;
         Header_Outcome := Store_Header_Info (Object, Object.Saved_Header);
         if not Results.Succeeded (Header_Outcome) then
            return Header_Outcome;
         end if;
      end if;

      if Internal.Frames.Mode (Header.Frame)
                not in Baseline_DCT | Extended_Sequential_DCT | Progressive_DCT |
                       Differential_Sequential_DCT | Differential_Progressive_DCT |
                       Lossless | Differential_Lossless
        or else not Progressive_Raw_Scope_Supported
      then
         Fail (Object, Errors.Unsupported_Feature);
         return Results.Failure (Object.First_Error);
      end if;

      Header_Outcome := Validate_Raw_Output;
      if not Results.Succeeded (Header_Outcome) then
         Fail_With (Object, Header_Outcome.First_Error);
         return Results.Failure (Object.First_Error);
      end if;

      if Internal.Frames.Mode (Header.Frame) in Lossless | Differential_Lossless then
         Header_Outcome := Decode_Lossless_Raw_From_Coefficients;
         if not Results.Succeeded (Header_Outcome) then
            Fail_With (Object, Header_Outcome.First_Error);
            return Results.Failure (Object.First_Error);
         end if;

         return Results.Success;
      end if;

      Header_Outcome := Missing_Quantization_Table;
      if not Results.Succeeded (Header_Outcome) then
         Fail_With (Object, Header_Outcome.First_Error);
         return Results.Failure (Object.First_Error);
      end if;

      Required_Blocks := Internal.Frames.Total_Blocks (Header.Frame);
      if Coefficient_Bytes (Required_Blocks) > Object.Decode_Limits.Max_Coefficient_Bytes
        or else Coefficient_Bytes (Required_Blocks) + Component_Plane_Bytes > Object.Decode_Limits.Max_Allocation_Bytes
      then
         Fail_With (Object, Raw_Output_Error (Long_Long_Integer (Required_Blocks)));
         return Results.Failure (Object.First_Error);
      end if;

      declare
         Blocks_Room : Jpeglib.Internal.Block_Heap.Holder (Positive (Required_Blocks));
         Blocks : Jpeglib.Coefficients.DCT_Block_Array renames Blocks_Room.Data.all;
      begin
         Object.Current_State := Decoding;
         declare
            Result : constant Internal.Decoder.Coefficient_Result :=
              (if Internal.Frames.Mode (Header.Frame) in Progressive_DCT | Differential_Progressive_DCT then
                 Internal.Decoder.Decode_Progressive_Coefficients (Header, Object.Input, Blocks)
               elsif Header.Entropy = Entropy_Mode'Val (1) then
                 Internal.Decoder.Decode_Arithmetic_Coefficients (Header, Object.Input, Blocks)
               else
                 Internal.Decoder.Decode_Baseline_Coefficients (Header, Object.Input, Blocks));
         begin
            if not Results.Succeeded (Result.Outcome) then
               Fail_With (Object, Result.Outcome.First_Error);
               return Results.Failure (Object.First_Error);
            end if;

            declare
               Continuation_Outcome : constant Results.Result :=
                 Compose_Hierarchical_DCT_Continuation (Object, Result, Blocks);
            begin
               if not Results.Succeeded (Continuation_Outcome) then
                  Fail_With (Object, Continuation_Outcome.First_Error);
                  return Results.Failure (Object.First_Error);
               end if;
            end;

            Object.Saved_Header := Result.Header;
            Header_Outcome := Store_Header_Info (Object, Result.Header);
            if not Results.Succeeded (Header_Outcome) then
               return Header_Outcome;
            end if;
         end;

         Store_Raw_Blocks
           (Blocks,
            Internal.Frames.Mode (Header.Frame) in Progressive_DCT | Differential_Progressive_DCT
            or else Internal.Scans.Components (Header.Scan) = 1);
      end;

      Object.Current_State := Completed;
      return Results.Success;
   end Decode_Raw_Components_Work;

   function Decode_Image_Work (Object : in out Decoder; Output : in out Images.Mutable_Image_View)
                               return Results.Result
   is
      --  Polls Options.Continue: once per MCU row and output row.
      function Halted return Boolean is
      begin
         if not Object.Halted and then Object.Decode_Options.Continue /= null
           and then not Object.Decode_Options.Continue.all
         then
            Object.Halted := True;
         end if;
         return Object.Halted;
      end Halted;

      Header_Outcome : Results.Result;
      Header : Internal.Decoder.Header_Result;
      Frame_Component : Internal.Frames.Frame_Component;
      Table : Internal.Quantization.Quantization_Table;
      Required_Blocks : Block_Count;
      Expected_Bytes : Byte_Count;
      Components : Component_Count;
      Header_Color_Model : Encoded_Color_Model;
      Expected_Width : Image_Width;
      Expected_Height : Image_Height;

      function Output_Error return Errors.Error is
        (Errors.Make
           (Errors.Output_Limit_Exceeded,
            (Detail =>
               Long_Long_Integer
                 (Images.Minimum_Row_Bytes (Output.Descriptor.Width, Output.Descriptor.Format)
                  * Byte_Count (Output.Descriptor.Height)),
             others => <>)));

      function Coefficient_Bytes (Blocks : Block_Count) return Byte_Count is
        (Byte_Count (Blocks) * 64 * 4);

      function Component_Plane_Bytes return Byte_Count is
         Result : Byte_Count := 0;
         Item : Internal.Frames.Frame_Component;
      begin
         for Component in Component_Index range 1 .. Component_Index (Internal.Frames.Components (Header.Frame)) loop
            Item := Internal.Frames.Component (Header.Frame, Component);
            Result := Result + Byte_Count (Item.Component_Width) * Byte_Count (Item.Component_Height);
         end loop;

         return Result;
      end Component_Plane_Bytes;

      function Missing_Quantization_Table return Results.Result is
         Item : Internal.Frames.Frame_Component;
      begin
         for Component in Component_Index range 1 .. Component_Index (Internal.Frames.Components (Header.Frame)) loop
            Item := Internal.Frames.Component (Header.Frame, Component);
            if not Internal.Quantization.Has_Table (Header.Quantization_State, Item.Quantization_Table) then
               return
                 Results.Failure
                   (Errors.Make
                      (Errors.Table_Invalid_Definition,
                       (Frame_Component => Component,
                        Detail => Long_Long_Integer (Item.Quantization_Table),
                        others => <>)));
            end if;
         end loop;

         return Results.Success;
      end Missing_Quantization_Table;

      function Upsampling_Method return Internal.Upsampling.Method is
        (case Object.Decode_Options.Upsampling is
            when Fancy_Upsampling => Internal.Upsampling.Fancy,
            when Replicate_Samples => Internal.Upsampling.Replicate);

      function Reduction_Factor return Natural is
      begin
         case Object.Decode_Options.IDCT_Scaling is
            when Full_Size => return 1;
            when Half_Size => return 2;
            when Quarter_Size => return 4;
            when Eighth_Size => return 8;
         end case;
      end Reduction_Factor;

      function Reduced_Dimension (Value : Natural) return Natural is
      begin
         return (Value + Reduction_Factor - 1) / Reduction_Factor;
      end Reduced_Dimension;

      function Emits_Reduced_Pixel (Source_X : Natural; Source_Y : Natural) return Boolean is
      begin
         return Source_X mod Reduction_Factor = 0 and then Source_Y mod Reduction_Factor = 0;
      end Emits_Reduced_Pixel;

      function Active_Orientation return Metadata.Exif_Orientation is
      begin
         if Object.Decode_Options.Apply_Exif_Orientation
           and then Header.Has_Exif_Orientation
         then
            return Header.Exif_Orientation;
         end if;
         return Metadata.Orientation_Normal;
      end Active_Orientation;

      function Swaps_Dimensions (Orientation : Metadata.Exif_Orientation) return Boolean is
      begin
         return Orientation in
           Metadata.Orientation_Transpose
           | Metadata.Orientation_Rotate_90
           | Metadata.Orientation_Transverse
           | Metadata.Orientation_Rotate_270;
      end Swaps_Dimensions;

      function Pending_Source_Height_From_Image_Output return Image_Height is
         Reduced_Output_Height : Natural;
      begin
         if Object.Decode_Options.Apply_Exif_Orientation
           and then Header.Has_Exif_Orientation
           and then Swaps_Dimensions (Header.Exif_Orientation)
         then
            Reduced_Output_Height := Natural (Output.Descriptor.Width);
         else
            Reduced_Output_Height := Natural (Output.Descriptor.Height);
         end if;

         return Image_Height (Reduced_Output_Height * Reduction_Factor);
      end Pending_Source_Height_From_Image_Output;

      procedure Map_Output_Coordinate
        (Source_X : Natural;
         Source_Y : Natural;
         Target_X : out Natural;
         Target_Y : out Natural)
      is
         Width : constant Natural := Reduced_Dimension (Natural (Internal.Frames.Width (Header.Frame)));
         Height : constant Natural := Reduced_Dimension (Natural (Internal.Frames.Height (Header.Frame)));
         Reduced_X : constant Natural := Source_X / Reduction_Factor;
         Reduced_Y : constant Natural := Source_Y / Reduction_Factor;
      begin
         case Active_Orientation is
            when Metadata.Orientation_Normal | Metadata.Orientation_Unknown =>
               Target_X := Reduced_X;
               Target_Y := Reduced_Y;
            when Metadata.Orientation_Mirror_Horizontal =>
               Target_X := Width - 1 - Reduced_X;
               Target_Y := Reduced_Y;
            when Metadata.Orientation_Rotate_180 =>
               Target_X := Width - 1 - Reduced_X;
               Target_Y := Height - 1 - Reduced_Y;
            when Metadata.Orientation_Mirror_Vertical =>
               Target_X := Reduced_X;
               Target_Y := Height - 1 - Reduced_Y;
            when Metadata.Orientation_Transpose =>
               Target_X := Reduced_Y;
               Target_Y := Reduced_X;
            when Metadata.Orientation_Rotate_90 =>
               Target_X := Height - 1 - Reduced_Y;
               Target_Y := Reduced_X;
            when Metadata.Orientation_Transverse =>
               Target_X := Height - 1 - Reduced_Y;
               Target_Y := Width - 1 - Reduced_X;
            when Metadata.Orientation_Rotate_270 =>
               Target_X := Reduced_Y;
               Target_Y := Width - 1 - Reduced_X;
         end case;
      end Map_Output_Coordinate;

      function Can_Write_Direct_Output_Rows (Width : Natural; Height : Natural) return Boolean is
        (Reduction_Factor = 1
         and then Active_Orientation in Metadata.Orientation_Normal | Metadata.Orientation_Unknown
         and then Natural (Output.Descriptor.Width) = Width
         and then Natural (Output.Descriptor.Height) = Height);

      procedure Write_Gray_Pixel
        (Source_X : Natural;
         Source_Y : Natural;
         Value : Byte) is
         Target_X : Natural;
         Target_Y : Natural;
      begin
         if Emits_Reduced_Pixel (Source_X, Source_Y) then
            Map_Output_Coordinate (Source_X, Source_Y, Target_X, Target_Y);
            Internal.Colors.Write_Gray (Output, Target_X, Target_Y, Value, Object.Decode_Options.Alpha_Fill);
         end if;
      end Write_Gray_Pixel;

      procedure Write_Gray_Alpha_Pixel
        (Source_X : Natural;
         Source_Y : Natural;
         Gray : Byte;
         Alpha : Byte) is
         Target_X : Natural;
         Target_Y : Natural;
      begin
         if Emits_Reduced_Pixel (Source_X, Source_Y) then
            Map_Output_Coordinate (Source_X, Source_Y, Target_X, Target_Y);
            Internal.Colors.Write_Gray_Alpha (Output, Target_X, Target_Y, Gray, Alpha);
         end if;
      end Write_Gray_Alpha_Pixel;


      procedure Write_YCbCr_Pixel
        (Source_X : Natural;
         Source_Y : Natural;
         Y : Byte;
         Cb : Byte;
         Cr : Byte) is
         Target_X : Natural;
         Target_Y : Natural;
      begin
         if Emits_Reduced_Pixel (Source_X, Source_Y) then
            Map_Output_Coordinate (Source_X, Source_Y, Target_X, Target_Y);
            Internal.Colors.Write_YCbCr (Output, Target_X, Target_Y, Y, Cb, Cr, Object.Decode_Options.Alpha_Fill);
         end if;
      end Write_YCbCr_Pixel;

      procedure Write_RGB_Pixel
        (Source_X : Natural;
         Source_Y : Natural;
         R : Byte;
         G : Byte;
         B : Byte) is
         Target_X : Natural;
         Target_Y : Natural;
      begin
         if Emits_Reduced_Pixel (Source_X, Source_Y) then
            Map_Output_Coordinate (Source_X, Source_Y, Target_X, Target_Y);
            Internal.Colors.Write_RGB (Output, Target_X, Target_Y, R, G, B, Object.Decode_Options.Alpha_Fill);
         end if;
      end Write_RGB_Pixel;

      procedure Write_Four_Component_Pixel
        (Source_X : Natural;
         Source_Y : Natural;
         C1 : Byte;
         C2 : Byte;
         C3 : Byte;
         C4 : Byte) is
         Target_X : Natural;
         Target_Y : Natural;
      begin
         if Emits_Reduced_Pixel (Source_X, Source_Y) then
            Map_Output_Coordinate (Source_X, Source_Y, Target_X, Target_Y);
            if Header_Color_Model = YCCK then
               Internal.Colors.Write_YCCK
                 (Output, Target_X, Target_Y, C1, C2, C3, C4, Object.Decode_Options.Alpha_Fill);
            elsif Header_Color_Model = CMYK then
               Internal.Colors.Write_CMYK
                 (Output, Target_X, Target_Y, C1, C2, C3, C4, Object.Decode_Options.Alpha_Fill);
            else
               Internal.Colors.Write_RGB (Output, Target_X, Target_Y, C1, C2, C3, C4);
            end if;
         end if;
      end Write_Four_Component_Pixel;






      procedure Write_CMYK_Pixel
        (Source_X : Natural;
         Source_Y : Natural;
         C : Byte;
         M : Byte;
         Y : Byte;
         K : Byte) is
         Target_X : Natural;
         Target_Y : Natural;
      begin
         if Emits_Reduced_Pixel (Source_X, Source_Y) then
            Map_Output_Coordinate (Source_X, Source_Y, Target_X, Target_Y);
            Internal.Colors.Write_CMYK (Output, Target_X, Target_Y, C, M, Y, K, Object.Decode_Options.Alpha_Fill);
         end if;
      end Write_CMYK_Pixel;

      procedure Write_Grayscale_Blocks (Blocks : Jpeglib.Coefficients.DCT_Block_Array) is
         Block_Number : Positive := Blocks'First;
         Dequantized : Internal.Transforms.Dequantized_Block;
         Samples : Internal.Transforms.Sample_Block;
         Placement : Internal.Sampling.Block_Placement;
      begin
         for MCU_R in MCU_Row range 0 .. Internal.Frames.MCU_Rows (Header.Frame) - 1 loop
            exit when Halted;
            for MCU_C in MCU_Column range 0 .. Internal.Frames.MCU_Columns (Header.Frame) - 1 loop
               Placement :=
                 Internal.Sampling.Placement
                   (Header.Frame, 1, MCU_C, MCU_R, Horizontal_Block => 0, Vertical_Block => 0);

               if Reduction_Factor > 1 then
                  Dequantized :=
                    Internal.Transforms.Dequantize_Low
                      (Blocks (Block_Number), Table, 8 / Reduction_Factor, 8 / Reduction_Factor);
                  --  Only the samples wanted are worked out: the block at
                  --  its reduced size, one sample to each pixel written.
                  Samples :=
                    Internal.Transforms.Reconstruct_Reduced
                      (Dequantized,
                       8 / Reduction_Factor,
                       8 / Reduction_Factor,
                       Internal.Frames.Precision (Header.Frame));
                  for Y in Natural range 0 .. Reduced_Dimension (Natural (Placement.Visible_Height)) - 1 loop
                     for X in Natural range 0 .. Reduced_Dimension (Natural (Placement.Visible_Width)) - 1 loop
                        Write_Gray_Pixel
                          (Natural (Placement.Column) + X * Reduction_Factor,
                           Natural (Placement.Row) + Y * Reduction_Factor,
                           Samples (Coefficient_Index (Y * 8 + X)));
                     end loop;
                  end loop;
               else
                  Dequantized := Internal.Transforms.Dequantize (Blocks (Block_Number), Table);
                  Samples :=
                    Internal.Transforms.Reconstruct_Block
                      (Dequantized, Internal.Frames.Precision (Header.Frame));
               end if;

               if Reduction_Factor = 1 and then Placement.Visible_Width > 0 and then Placement.Visible_Height > 0 then
                  for Y in Natural range 0 .. Natural (Placement.Visible_Height) - 1 loop
                     for X in Natural range 0 .. Natural (Placement.Visible_Width) - 1 loop
                        Write_Gray_Pixel
                          (Natural (Placement.Column) + X,
                           Natural (Placement.Row) + Y,
                           Samples (Coefficient_Index (Y * 8 + X)));
                     end loop;
                  end loop;
               end if;

               Block_Number := Block_Number + 1;
            end loop;
         end loop;
      end Write_Grayscale_Blocks;

      procedure Store_Block_In_Plane
        (Plane : in out Jpeglib.Streams.Byte_Array;
         Plane_Width : Natural;
         Placement : Internal.Sampling.Block_Placement;
         Samples : Internal.Transforms.Sample_Block) is
      begin
         if Placement.Visible_Width > 0 and then Placement.Visible_Height > 0 then
            for Y in Natural range 0 .. Natural (Placement.Visible_Height) - 1 loop
               for X in Natural range 0 .. Natural (Placement.Visible_Width) - 1 loop
                  Plane
                    (Plane'First
                     + (Natural (Placement.Row) + Y) * Plane_Width
                     + Natural (Placement.Column)
                     + X) :=
                    Samples (Coefficient_Index (Y * 8 + X));
               end loop;
            end loop;
         end if;
      end Store_Block_In_Plane;

      procedure Write_Two_Component_Blocks
        (Blocks : Jpeglib.Coefficients.DCT_Block_Array;
         C1_Plane : in out Jpeglib.Streams.Byte_Array;
         C2_Plane : in out Jpeglib.Streams.Byte_Array;
         Separate_Order : Boolean)
      is
         C1_Component : constant Internal.Frames.Frame_Component := Internal.Frames.Component (Header.Frame, 1);
         C2_Component : constant Internal.Frames.Frame_Component := Internal.Frames.Component (Header.Frame, 2);
         Component : Internal.Frames.Frame_Component;
         Dequantized : Internal.Transforms.Dequantized_Block;
         Samples : Internal.Transforms.Sample_Block;
         Placement : Internal.Sampling.Block_Placement;
         Block_Number : Positive := Blocks'First;

         procedure Store_Component_Block
           (Component_Index_Value : Component_Index;
            Target : in out Jpeglib.Streams.Byte_Array;
            Target_Width : Natural;
            MCU_C : MCU_Column;
            MCU_R : MCU_Row;
            H : Internal.Sampling.Block_Offset;
            V : Internal.Sampling.Block_Offset) is
         begin
            Component := Internal.Frames.Component (Header.Frame, Component_Index_Value);
            Table := Internal.Quantization.Table (Header.Quantization_State, Component.Quantization_Table);
            Dequantized := Internal.Transforms.Dequantize (Blocks (Block_Number), Table);
            Samples :=
              Internal.Transforms.Reconstruct_Block
                (Dequantized, Internal.Frames.Precision (Header.Frame));
            Placement :=
              Internal.Sampling.Placement
                (Header.Frame, Component_Index_Value, MCU_C, MCU_R, H, V);
            Store_Block_In_Plane (Target, Target_Width, Placement, Samples);
            Block_Number := Block_Number + 1;
         end Store_Component_Block;

         procedure Store_Separate_Component
           (Component_Index_Value : Component_Index;
            Frame_Item : Internal.Frames.Frame_Component;
            Target : in out Jpeglib.Streams.Byte_Array) is
            Padded_Order : constant Boolean :=
              Header.Entropy = Arithmetic
              and then Internal.Frames.Mode (Header.Frame) in Progressive_DCT | Differential_Progressive_DCT;
            Block_Rows : constant Natural :=
              (if Padded_Order
               then Natural (Internal.Frames.Padded_Block_Rows (Header.Frame, Component_Index_Value))
               else Natural (Frame_Item.Block_Rows));
            Block_Columns : constant Natural :=
              (if Padded_Order
               then Natural (Internal.Frames.Padded_Block_Columns (Header.Frame, Component_Index_Value))
               else Natural (Frame_Item.Block_Columns));
         begin
            for Row in Natural range 0 .. Block_Rows - 1 loop
               exit when Halted;
               for Column in Natural range 0 .. Block_Columns - 1 loop
                  Store_Component_Block
                    (Component_Index_Value,
                     Target,
                     Natural (Frame_Item.Component_Width),
                     MCU_Column (Column / Natural (Frame_Item.Horizontal_Sampling)),
                     MCU_Row (Row / Natural (Frame_Item.Vertical_Sampling)),
                     Internal.Sampling.Block_Offset (Column mod Natural (Frame_Item.Horizontal_Sampling)),
                     Internal.Sampling.Block_Offset (Row mod Natural (Frame_Item.Vertical_Sampling)));
               end loop;
            end loop;
         end Store_Separate_Component;
      begin
         if Separate_Order then
            Store_Separate_Component (1, C1_Component, C1_Plane);
            Store_Separate_Component (2, C2_Component, C2_Plane);
         else
            for MCU_R in MCU_Row range 0 .. Internal.Frames.MCU_Rows (Header.Frame) - 1 loop
               exit when Halted;
               for MCU_C in MCU_Column range 0 .. Internal.Frames.MCU_Columns (Header.Frame) - 1 loop
                  for V in Internal.Sampling.Block_Offset range 0
                    .. Internal.Sampling.Block_Offset (C1_Component.Vertical_Sampling - 1)
                  loop
                     for H in Internal.Sampling.Block_Offset range 0
                       .. Internal.Sampling.Block_Offset (C1_Component.Horizontal_Sampling - 1)
                     loop
                        Store_Component_Block
                          (1, C1_Plane, Natural (C1_Component.Component_Width), MCU_C, MCU_R, H, V);
                     end loop;
                  end loop;

                  for V in Internal.Sampling.Block_Offset range 0
                    .. Internal.Sampling.Block_Offset (C2_Component.Vertical_Sampling - 1)
                  loop
                     for H in Internal.Sampling.Block_Offset range 0
                       .. Internal.Sampling.Block_Offset (C2_Component.Horizontal_Sampling - 1)
                     loop
                        Store_Component_Block
                          (2, C2_Plane, Natural (C2_Component.Component_Width), MCU_C, MCU_R, H, V);
                     end loop;
                  end loop;
               end loop;
            end loop;
         end if;

         declare
            Width : constant Natural := Natural (Internal.Frames.Width (Header.Frame));
            Height : constant Natural := Natural (Internal.Frames.Height (Header.Frame));
            Can_Write_Direct_Rows : constant Boolean :=
              Can_Write_Direct_Output_Rows (Width, Height)
              and then Natural (C1_Component.Component_Width) = Width
              and then Natural (C1_Component.Component_Height) = Height
              and then Natural (C2_Component.Component_Width) = Width
              and then Natural (C2_Component.Component_Height) = Height;
         begin
            if Can_Write_Direct_Rows then
               for Row in Natural range 0 .. Height - 1 loop
                  exit when Halted;
                  declare
                     Row_Offset : constant Natural := Row * Width;
                     Written : Natural;
                  begin
                     Internal.Colors.Write_Gray_Alpha_Row
                       (Output, Row, C1_Plane, C2_Plane, Row_Offset, Width, Written);

                     if Written /= Width then
                        for Column in Natural range 0 .. Width - 1 loop
                           Write_Gray_Alpha_Pixel
                             (Column,
                              Row,
                              C1_Plane (C1_Plane'First + Row_Offset + Column),
                              C2_Plane (C2_Plane'First + Row_Offset + Column));
                        end loop;
                     end if;
                  end;
               end loop;
            else
               for Row in Natural range 0 .. Height - 1 loop
                  exit when Halted;
                  for Column in Natural range 0 .. Width - 1 loop
                     declare
                        C1_C : constant Natural :=
                          Natural
                            (Internal.Sampling.Component_Column_For_Image
                               (Header.Frame, 1, Internal.Sampling.Sample_Column (Column)));
                        C1_R : constant Natural :=
                          Natural
                            (Internal.Sampling.Component_Row_For_Image
                               (Header.Frame, 1, Internal.Sampling.Sample_Row (Row)));
                        C2_C : constant Natural :=
                          Natural
                            (Internal.Sampling.Component_Column_For_Image
                               (Header.Frame, 2, Internal.Sampling.Sample_Column (Column)));
                        C2_R : constant Natural :=
                          Natural
                            (Internal.Sampling.Component_Row_For_Image
                               (Header.Frame, 2, Internal.Sampling.Sample_Row (Row)));
                     begin
                        Write_Gray_Alpha_Pixel
                          (Column,
                           Row,
                           C1_Plane (C1_Plane'First + C1_R * Natural (C1_Component.Component_Width) + C1_C),
                           C2_Plane (C2_Plane'First + C2_R * Natural (C2_Component.Component_Width) + C2_C));
                     end;
                  end loop;
               end loop;
            end if;
         end;
      end Write_Two_Component_Blocks;

      procedure Write_Three_Component_Blocks
        (Blocks : Jpeglib.Coefficients.DCT_Block_Array;
         C1_Plane : in out Jpeglib.Streams.Byte_Array;
         C2_Plane : in out Jpeglib.Streams.Byte_Array;
         C3_Plane : in out Jpeglib.Streams.Byte_Array;
         Separate_Order : Boolean)
      is
         C1_Component : constant Internal.Frames.Frame_Component := Internal.Frames.Component (Header.Frame, 1);
         C2_Component : constant Internal.Frames.Frame_Component := Internal.Frames.Component (Header.Frame, 2);
         C3_Component : constant Internal.Frames.Frame_Component := Internal.Frames.Component (Header.Frame, 3);
         Width : constant Natural := Natural (Internal.Frames.Width (Header.Frame));
         Height : constant Natural := Natural (Internal.Frames.Height (Header.Frame));
         Component : Internal.Frames.Frame_Component;
         Dequantized : Internal.Transforms.Dequantized_Block;
         Samples : Internal.Transforms.Sample_Block;
         Placement : Internal.Sampling.Block_Placement;
         Block_Number : Positive := Blocks'First;
         --  Decoded at the reduced size itself, not at full size with the
         --  pixels between dropped.
         Reduced : constant Boolean := Reduction_Factor > 1;

         Most_Across : constant Positive :=
           Positive'Max
             (Positive (C1_Component.Horizontal_Sampling),
              Positive'Max
                (Positive (C2_Component.Horizontal_Sampling), Positive (C3_Component.Horizontal_Sampling)));
         Most_Down : constant Positive :=
           Positive'Max
             (Positive (C1_Component.Vertical_Sampling),
              Positive'Max (Positive (C2_Component.Vertical_Sampling), Positive (C3_Component.Vertical_Sampling)));

         --  By how much a component's own samples are reduced: a
         --  subsampled one, already that much smaller than the picture, by
         --  that much less, so its samples lie under the picture's reduced
         --  pixels one to one and nothing has to be repeated. The whole
         --  factor where the sampling does not divide it.
         function Own_Factor (Sampling : Positive; Most : Positive) return Positive is
           (if Most mod Sampling = 0 and then Reduction_Factor mod (Most / Sampling) = 0
            then Reduction_Factor / (Most / Sampling)
            else Reduction_Factor);

         function Across_Factor (Item : Internal.Frames.Frame_Component) return Positive is
           (Own_Factor (Positive (Item.Horizontal_Sampling), Most_Across));

         function Down_Factor (Item : Internal.Frames.Frame_Component) return Positive is
           (Own_Factor (Positive (Item.Vertical_Sampling), Most_Down));

         function Part (Value : Natural; Factor : Positive) return Natural is
           ((Value + Factor - 1) / Factor);

         procedure Store_Component_Block
           (Component_Index_Value : Component_Index;
            Target : in out Jpeglib.Streams.Byte_Array;
            Target_Width : Natural;
            MCU_C : MCU_Column;
            MCU_R : MCU_Row;
            H : Internal.Sampling.Block_Offset;
            V : Internal.Sampling.Block_Offset) is
         begin
            Component := Internal.Frames.Component (Header.Frame, Component_Index_Value);
            Table := Internal.Quantization.Table (Header.Quantization_State, Component.Quantization_Table);
            Placement :=
              Internal.Sampling.Placement
                (Header.Frame, Component_Index_Value, MCU_C, MCU_R, H, V);
            if Reduced then
               --  The block at its reduced size, into a plane laid out at
               --  the component's reduced width (in the same storage).
               declare
                  Across : constant Positive := Across_Factor (Component);
                  Down : constant Positive := Down_Factor (Component);
                  Reduced_Width : constant Natural := Part (Target_Width, Across);
                  First : constant Natural :=
                    Target'First
                    + (Natural (Placement.Row) / Down) * Reduced_Width
                    + Natural (Placement.Column) / Across;
               begin
                  Dequantized :=
                    Internal.Transforms.Dequantize_Low (Blocks (Block_Number), Table, 8 / Across, 8 / Down);
                  Samples :=
                    Internal.Transforms.Reconstruct_Reduced
                      (Dequantized, 8 / Across, 8 / Down, Internal.Frames.Precision (Header.Frame));
                  for Y in Natural range 0 .. Part (Natural (Placement.Visible_Height), Down) - 1 loop
                     for X in Natural range 0 .. Part (Natural (Placement.Visible_Width), Across) - 1 loop
                        Target (First + Y * Reduced_Width + X) := Samples (Coefficient_Index (Y * 8 + X));
                     end loop;
                  end loop;
               end;
            else
               Dequantized := Internal.Transforms.Dequantize (Blocks (Block_Number), Table);
               Samples :=
                 Internal.Transforms.Reconstruct_Block
                   (Dequantized, Internal.Frames.Precision (Header.Frame));
               Store_Block_In_Plane (Target, Target_Width, Placement, Samples);
            end if;
            Block_Number := Block_Number + 1;
         end Store_Component_Block;

         procedure Store_Separate_Component
           (Component_Index_Value : Component_Index;
            Frame_Item : Internal.Frames.Frame_Component;
            Target : in out Jpeglib.Streams.Byte_Array) is
            Padded_Order : constant Boolean :=
              Header.Entropy = Arithmetic
              and then Internal.Frames.Mode (Header.Frame) in Progressive_DCT | Differential_Progressive_DCT;
            Block_Rows : constant Natural :=
              (if Padded_Order
               then Natural (Internal.Frames.Padded_Block_Rows (Header.Frame, Component_Index_Value))
               else Natural (Frame_Item.Block_Rows));
            Block_Columns : constant Natural :=
              (if Padded_Order
               then Natural (Internal.Frames.Padded_Block_Columns (Header.Frame, Component_Index_Value))
               else Natural (Frame_Item.Block_Columns));
         begin
            for Row in Natural range 0 .. Block_Rows - 1 loop
               exit when Halted;
               for Column in Natural range 0 .. Block_Columns - 1 loop
                  Store_Component_Block
                    (Component_Index_Value,
                     Target,
                     Natural (Frame_Item.Component_Width),
                     MCU_Column (Column / Natural (Frame_Item.Horizontal_Sampling)),
                     MCU_Row (Row / Natural (Frame_Item.Vertical_Sampling)),
                     Internal.Sampling.Block_Offset (Column mod Natural (Frame_Item.Horizontal_Sampling)),
                     Internal.Sampling.Block_Offset (Row mod Natural (Frame_Item.Vertical_Sampling)));
               end loop;
            end loop;
         end Store_Separate_Component;

         function Can_Write_Direct_Color_Rows return Boolean is
           (Header_Color_Model in YCbCr | RGB
            and then Can_Write_Direct_Output_Rows (Width, Height)
            and then Natural (C1_Component.Component_Width) = Width
            and then Natural (C1_Component.Component_Height) = Height
            and then Natural (C2_Component.Component_Width) = Width
            and then Natural (C2_Component.Component_Height) = Height
            and then Natural (C3_Component.Component_Width) = Width
            and then Natural (C3_Component.Component_Height) = Height);
      begin
         if Separate_Order then
            Store_Separate_Component (1, C1_Component, C1_Plane);
            Store_Separate_Component (2, C2_Component, C2_Plane);
            Store_Separate_Component (3, C3_Component, C3_Plane);
         else
            for MCU_R in MCU_Row range 0 .. Internal.Frames.MCU_Rows (Header.Frame) - 1 loop
               exit when Halted;
               for MCU_C in MCU_Column range 0 .. Internal.Frames.MCU_Columns (Header.Frame) - 1 loop
                  for V in Internal.Sampling.Block_Offset range 0
                    .. Internal.Sampling.Block_Offset (C1_Component.Vertical_Sampling - 1)
                  loop
                     for H in Internal.Sampling.Block_Offset range 0
                       .. Internal.Sampling.Block_Offset (C1_Component.Horizontal_Sampling - 1)
                     loop
                        Store_Component_Block
                          (1, C1_Plane, Natural (C1_Component.Component_Width), MCU_C, MCU_R, H, V);
                     end loop;
                  end loop;

                  for V in Internal.Sampling.Block_Offset range 0
                    .. Internal.Sampling.Block_Offset (C2_Component.Vertical_Sampling - 1)
                  loop
                     for H in Internal.Sampling.Block_Offset range 0
                       .. Internal.Sampling.Block_Offset (C2_Component.Horizontal_Sampling - 1)
                     loop
                        Store_Component_Block
                          (2, C2_Plane, Natural (C2_Component.Component_Width), MCU_C, MCU_R, H, V);
                     end loop;
                  end loop;

                  for V in Internal.Sampling.Block_Offset range 0
                    .. Internal.Sampling.Block_Offset (C3_Component.Vertical_Sampling - 1)
                  loop
                     for H in Internal.Sampling.Block_Offset range 0
                       .. Internal.Sampling.Block_Offset (C3_Component.Horizontal_Sampling - 1)
                     loop
                        Store_Component_Block
                          (3, C3_Plane, Natural (C3_Component.Component_Width), MCU_C, MCU_R, H, V);
                     end loop;
                  end loop;
               end loop;
            end loop;
         end if;

         if Reduced then
            --  Each pixel written takes the sample of each reduced plane
            --  that lies under it: a subsampled component's is repeated.
            declare
               type Component_Columns is array (Natural range <>) of Natural;
               Out_Width : constant Natural := Reduced_Dimension (Width);
               Out_Height : constant Natural := Reduced_Dimension (Height);
               W1 : constant Natural :=
                 Part (Natural (C1_Component.Component_Width), Across_Factor (C1_Component));
               W2 : constant Natural :=
                 Part (Natural (C2_Component.Component_Width), Across_Factor (C2_Component));
               W3 : constant Natural :=
                 Part (Natural (C3_Component.Component_Width), Across_Factor (C3_Component));
               X1, X2, X3 : Component_Columns (0 .. Natural'Max (Out_Width, 1) - 1) := [others => 0];
               R1, R2, R3 : Natural;

               function Column_Under
                 (Which : Component_Index;
                  Column : Natural;
                  Plane_Width : Natural;
                  Item : Internal.Frames.Frame_Component) return Natural is
                 (Natural'Min
                    (Natural'Max (Plane_Width, 1) - 1,
                     Natural
                       (Internal.Sampling.Component_Column_For_Image
                          (Header.Frame, Which, Internal.Sampling.Sample_Column (Column * Reduction_Factor)))
                     / Across_Factor (Item)));

               function Row_Under
                 (Which : Component_Index; Row : Natural; Item : Internal.Frames.Frame_Component) return Natural is
                 (Natural'Min
                    (Natural'Max (Part (Natural (Item.Component_Height), Down_Factor (Item)), 1) - 1,
                     Natural
                       (Internal.Sampling.Component_Row_For_Image
                          (Header.Frame, Which, Internal.Sampling.Sample_Row (Row * Reduction_Factor)))
                     / Down_Factor (Item)));
            begin
               for Column in 0 .. Out_Width - 1 loop
                  X1 (Column) := Column_Under (1, Column, W1, C1_Component);
                  X2 (Column) := Column_Under (2, Column, W2, C2_Component);
                  X3 (Column) := Column_Under (3, Column, W3, C3_Component);
               end loop;
               for Row in 0 .. Out_Height - 1 loop
                  exit when Halted;
                  R1 := C1_Plane'First + Row_Under (1, Row, C1_Component) * W1;
                  R2 := C2_Plane'First + Row_Under (2, Row, C2_Component) * W2;
                  R3 := C3_Plane'First + Row_Under (3, Row, C3_Component) * W3;
                  for Column in 0 .. Out_Width - 1 loop
                     if Header_Color_Model = YCbCr then
                        Write_YCbCr_Pixel
                          (Column * Reduction_Factor,
                           Row * Reduction_Factor,
                           C1_Plane (R1 + X1 (Column)),
                           C2_Plane (R2 + X2 (Column)),
                           C3_Plane (R3 + X3 (Column)));
                     else
                        Write_RGB_Pixel
                          (Column * Reduction_Factor,
                           Row * Reduction_Factor,
                           C1_Plane (R1 + X1 (Column)),
                           C2_Plane (R2 + X2 (Column)),
                           C3_Plane (R3 + X3 (Column)));
                     end if;
                  end loop;
               end loop;
            end;
         elsif Can_Write_Direct_Color_Rows then
            for Row in Natural range 0 .. Height - 1 loop
               exit when Halted;
               declare
                  Row_Offset : constant Natural := Row * Width;
                  Written : Natural;
               begin
                  if Header_Color_Model = YCbCr then
                     Internal.Colors.Write_YCbCr_Row
                       (Output,
                        Row,
                        C1_Plane,
                        C2_Plane,
                        C3_Plane,
                        Row_Offset,
                        Width,
                        Object.Decode_Options.Alpha_Fill,
                        Written);
                  else
                     Internal.Colors.Write_RGB_Row
                       (Output,
                        Row,
                        C1_Plane,
                        C2_Plane,
                        C3_Plane,
                        Row_Offset,
                        Width,
                        Object.Decode_Options.Alpha_Fill,
                        Written);
                  end if;

                  if Written /= Width then
                     for Column in Natural range 0 .. Width - 1 loop
                        if Header_Color_Model = YCbCr then
                           Write_YCbCr_Pixel
                             (Column,
                              Row,
                              C1_Plane (C1_Plane'First + Row_Offset + Column),
                              C2_Plane (C2_Plane'First + Row_Offset + Column),
                              C3_Plane (C3_Plane'First + Row_Offset + Column));
                        else
                           Write_RGB_Pixel
                             (Column,
                              Row,
                              C1_Plane (C1_Plane'First + Row_Offset + Column),
                              C2_Plane (C2_Plane'First + Row_Offset + Column),
                              C3_Plane (C3_Plane'First + Row_Offset + Column));
                        end if;
                     end loop;
                  end if;
               end;
            end loop;
         else
            --  Subsampled components, or output the direct row writers do
            --  not take: upsample each component to a picture row, then
            --  convert the row or, reduced or oriented, write its pixels.
            declare
               Method : constant Internal.Upsampling.Method := Upsampling_Method;
               C1_Geometry : constant Internal.Upsampling.Component_Geometry :=
                 Internal.Upsampling.Geometry (Header.Frame, 1, Method);
               C2_Geometry : constant Internal.Upsampling.Component_Geometry :=
                 Internal.Upsampling.Geometry (Header.Frame, 2, Method);
               C3_Geometry : constant Internal.Upsampling.Component_Geometry :=
                 Internal.Upsampling.Geometry (Header.Frame, 3, Method);
               Direct : constant Boolean :=
                 Header_Color_Model in YCbCr | RGB and then Can_Write_Direct_Output_Rows (Width, Height);
               C1_Row : Jpeglib.Streams.Byte_Array (1 .. Width);
               C2_Row : Jpeglib.Streams.Byte_Array (1 .. Width);
               C3_Row : Jpeglib.Streams.Byte_Array (1 .. Width);
               Written : Natural;
            begin
               for Row in Natural range 0 .. Height - 1 loop
                  exit when Halted;
                  if Direct or else Row mod Reduction_Factor = 0 then
                     Internal.Upsampling.Upsample_Row (C1_Geometry, C1_Plane, Row, C1_Row);
                     Internal.Upsampling.Upsample_Row (C2_Geometry, C2_Plane, Row, C2_Row);
                     Internal.Upsampling.Upsample_Row (C3_Geometry, C3_Plane, Row, C3_Row);

                     Written := 0;
                     if Direct and then Header_Color_Model = YCbCr then
                        Internal.Colors.Write_YCbCr_Row
                          (Output, Row, C1_Row, C2_Row, C3_Row, 0, Width, Object.Decode_Options.Alpha_Fill, Written);
                     elsif Direct then
                        Internal.Colors.Write_RGB_Row
                          (Output, Row, C1_Row, C2_Row, C3_Row, 0, Width, Object.Decode_Options.Alpha_Fill, Written);
                     end if;

                     if Written /= Width then
                        for Column in Natural range 0 .. Width - 1 loop
                           if Header_Color_Model = YCbCr then
                              Write_YCbCr_Pixel
                                (Column,
                                 Row,
                                 C1_Row (C1_Row'First + Column),
                                 C2_Row (C2_Row'First + Column),
                                 C3_Row (C3_Row'First + Column));
                           else
                              Write_RGB_Pixel
                                (Column,
                                 Row,
                                 C1_Row (C1_Row'First + Column),
                                 C2_Row (C2_Row'First + Column),
                                 C3_Row (C3_Row'First + Column));
                           end if;
                        end loop;
                     end if;
                  end if;
               end loop;
            end;
         end if;
      end Write_Three_Component_Blocks;

      function Decode_Lossless_Image_From_Raw return Results.Result is
         Width : constant Natural := Natural (Internal.Frames.Width (Header.Frame));
         Height : constant Natural := Natural (Internal.Frames.Height (Header.Frame));
         procedure Free is new Ada.Unchecked_Deallocation
           (Jpeglib.Streams.Byte_Array,
            Jpeglib.Streams.Byte_Array_Access);
      begin
         case Components is
            when 1 =>
               declare
                  C1_Component : constant Internal.Frames.Frame_Component :=
                    Internal.Frames.Component (Header.Frame, 1);
                  C1_Width : constant Natural := Natural (C1_Component.Component_Width);
                  C1_Height : constant Natural := Natural (C1_Component.Component_Height);
                  C1_Room : Internal.Plane_Heap.Holder (C1_Width * C1_Height, 0);
                  C1 : Jpeglib.Streams.Byte_Array renames C1_Room.Data.all;
                  Raw : Raw_Component_View_Array (1 .. 1) :=
                    [1 =>
                       (Width => C1_Width,
                        Height => C1_Height,
                        Stride => Row_Stride (C1_Width),
                        Accessible_Bytes => Byte_Count (C1_Width * C1_Height),
                        Storage => Streams.Byte_Array_Access (C1_Room.Data))];
                  Outcome : constant Results.Result :=
                    Decode_Raw_Components_Work (Object, Raw, Charged => Component_Plane_Bytes);
               begin
                  if not Results.Succeeded (Outcome) then
                     return Outcome;
                  end if;

                  if Can_Write_Direct_Output_Rows (Width, Height)
                    and then C1_Width = Width
                    and then C1_Height = Height
                  then
                     for Row in Natural range 0 .. Height - 1 loop
                        exit when Halted;
                        declare
                           Written : Natural := 0;
                        begin
                           Internal.Colors.Write_Gray_Row
                             (Output,
                              Row,
                              C1,
                              Row * Width,
                              Width,
                              Alpha => Object.Decode_Options.Alpha_Fill,
                              Written => Written);
                           if Written /= Width then
                              for Column in Natural range 0 .. Width - 1 loop
                                 Write_Gray_Pixel
                                   (Column, Row, C1 (C1'First + Row * C1_Width + Column));
                              end loop;
                           end if;
                        end;
                     end loop;
                  else
                     for Row in Natural range 0 .. Height - 1 loop
                        exit when Halted;
                        for Column in Natural range 0 .. Width - 1 loop
                           declare
                              C1_C : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Column_For_Image
                                     (Header.Frame, 1, Internal.Sampling.Sample_Column (Column)));
                              C1_R : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Row_For_Image
                                     (Header.Frame, 1, Internal.Sampling.Sample_Row (Row)));
                           begin
                              Write_Gray_Pixel
                                (Column, Row, C1 (C1'First + C1_R * C1_Width + C1_C));
                           end;
                        end loop;
                     end loop;
                  end if;
               end;

            when 2 =>
               declare
                  C1_Component : constant Internal.Frames.Frame_Component :=
                    Internal.Frames.Component (Header.Frame, 1);
                  C2_Component : constant Internal.Frames.Frame_Component :=
                    Internal.Frames.Component (Header.Frame, 2);
                  C1_Width : constant Natural := Natural (C1_Component.Component_Width);
                  C1_Height : constant Natural := Natural (C1_Component.Component_Height);
                  C2_Width : constant Natural := Natural (C2_Component.Component_Width);
                  C2_Height : constant Natural := Natural (C2_Component.Component_Height);
                  C1_Room : Internal.Plane_Heap.Holder (C1_Width * C1_Height, 0);
                  C1 : Jpeglib.Streams.Byte_Array renames C1_Room.Data.all;
                  C2_Room : Internal.Plane_Heap.Holder (C2_Width * C2_Height, 0);
                  C2 : Jpeglib.Streams.Byte_Array renames C2_Room.Data.all;
                  Raw : Raw_Component_View_Array (1 .. 2) :=
                    [1 =>
                       (Width => C1_Width,
                        Height => C1_Height,
                        Stride => Row_Stride (C1_Width),
                        Accessible_Bytes => Byte_Count (C1_Width * C1_Height),
                        Storage => Streams.Byte_Array_Access (C1_Room.Data)),
                     2 =>
                       (Width => C2_Width,
                        Height => C2_Height,
                        Stride => Row_Stride (C2_Width),
                        Accessible_Bytes => Byte_Count (C2_Width * C2_Height),
                        Storage => Streams.Byte_Array_Access (C2_Room.Data))];
                  Outcome : constant Results.Result :=
                    Decode_Raw_Components_Work (Object, Raw, Charged => Component_Plane_Bytes);
               begin
                  if not Results.Succeeded (Outcome) then
                     return Outcome;
                  end if;

                  if Can_Write_Direct_Output_Rows (Width, Height)
                    and then C1_Width = Width
                    and then C1_Height = Height
                    and then C2_Width = Width
                    and then C2_Height = Height
                  then
                     for Row in Natural range 0 .. Height - 1 loop
                        exit when Halted;
                        declare
                           Written : Natural := 0;
                        begin
                           Internal.Colors.Write_Gray_Alpha_Row
                             (Output,
                              Row,
                              C1,
                              C2,
                              Row * Width,
                              Width,
                              Written);
                           if Written /= Width then
                              for Column in Natural range 0 .. Width - 1 loop
                                 Write_Gray_Alpha_Pixel
                                   (Column,
                                    Row,
                                    C1 (C1'First + Row * C1_Width + Column),
                                    C2 (C2'First + Row * C2_Width + Column));
                              end loop;
                           end if;
                        end;
                     end loop;
                  else
                     for Row in Natural range 0 .. Height - 1 loop
                        exit when Halted;
                        for Column in Natural range 0 .. Width - 1 loop
                           declare
                              C1_C : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Column_For_Image
                                     (Header.Frame, 1, Internal.Sampling.Sample_Column (Column)));
                              C1_R : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Row_For_Image
                                     (Header.Frame, 1, Internal.Sampling.Sample_Row (Row)));
                              C2_C : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Column_For_Image
                                     (Header.Frame, 2, Internal.Sampling.Sample_Column (Column)));
                              C2_R : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Row_For_Image
                                     (Header.Frame, 2, Internal.Sampling.Sample_Row (Row)));
                           begin
                              Write_Gray_Alpha_Pixel
                                (Column,
                                 Row,
                                 C1 (C1'First + C1_R * C1_Width + C1_C),
                                 C2 (C2'First + C2_R * C2_Width + C2_C));
                           end;
                        end loop;
                     end loop;
                  end if;
               end;

            when 3 =>
               declare
                  C1_Component : constant Internal.Frames.Frame_Component :=
                    Internal.Frames.Component (Header.Frame, 1);
                  C2_Component : constant Internal.Frames.Frame_Component :=
                    Internal.Frames.Component (Header.Frame, 2);
                  C3_Component : constant Internal.Frames.Frame_Component :=
                    Internal.Frames.Component (Header.Frame, 3);
                  C1_Width : constant Natural := Natural (C1_Component.Component_Width);
                  C1_Height : constant Natural := Natural (C1_Component.Component_Height);
                  C2_Width : constant Natural := Natural (C2_Component.Component_Width);
                  C2_Height : constant Natural := Natural (C2_Component.Component_Height);
                  C3_Width : constant Natural := Natural (C3_Component.Component_Width);
                  C3_Height : constant Natural := Natural (C3_Component.Component_Height);
                  C1_Room : Internal.Plane_Heap.Holder (C1_Width * C1_Height, 0);
                  C1 : Jpeglib.Streams.Byte_Array renames C1_Room.Data.all;
                  C2_Room : Internal.Plane_Heap.Holder (C2_Width * C2_Height, 0);
                  C2 : Jpeglib.Streams.Byte_Array renames C2_Room.Data.all;
                  C3_Room : Internal.Plane_Heap.Holder (C3_Width * C3_Height, 0);
                  C3 : Jpeglib.Streams.Byte_Array renames C3_Room.Data.all;
                  Raw : Raw_Component_View_Array (1 .. 3) :=
                    [1 =>
                       (Width => C1_Width,
                        Height => C1_Height,
                        Stride => Row_Stride (C1_Width),
                        Accessible_Bytes => Byte_Count (C1_Width * C1_Height),
                        Storage => Streams.Byte_Array_Access (C1_Room.Data)),
                     2 =>
                       (Width => C2_Width,
                        Height => C2_Height,
                        Stride => Row_Stride (C2_Width),
                        Accessible_Bytes => Byte_Count (C2_Width * C2_Height),
                        Storage => Streams.Byte_Array_Access (C2_Room.Data)),
                     3 =>
                       (Width => C3_Width,
                        Height => C3_Height,
                        Stride => Row_Stride (C3_Width),
                        Accessible_Bytes => Byte_Count (C3_Width * C3_Height),
                        Storage => Streams.Byte_Array_Access (C3_Room.Data))];
                  Outcome : constant Results.Result :=
                    Decode_Raw_Components_Work (Object, Raw, Charged => Component_Plane_Bytes);
               begin
                  if not Results.Succeeded (Outcome) then
                     return Outcome;
                  end if;

                  for Row in Natural range 0 .. Height - 1 loop
                     exit when Halted;
                     for Column in Natural range 0 .. Width - 1 loop
                        declare
                           C1_C : constant Natural :=
                             Natural
                               (Internal.Sampling.Component_Column_For_Image
                                  (Header.Frame, 1, Internal.Sampling.Sample_Column (Column)));
                           C1_R : constant Natural :=
                             Natural
                               (Internal.Sampling.Component_Row_For_Image
                                  (Header.Frame, 1, Internal.Sampling.Sample_Row (Row)));
                           C2_C : constant Natural :=
                             Natural
                               (Internal.Sampling.Component_Column_For_Image
                                  (Header.Frame, 2, Internal.Sampling.Sample_Column (Column)));
                           C2_R : constant Natural :=
                             Natural
                               (Internal.Sampling.Component_Row_For_Image
                                  (Header.Frame, 2, Internal.Sampling.Sample_Row (Row)));
                           C3_C : constant Natural :=
                             Natural
                               (Internal.Sampling.Component_Column_For_Image
                                  (Header.Frame, 3, Internal.Sampling.Sample_Column (Column)));
                           C3_R : constant Natural :=
                             Natural
                               (Internal.Sampling.Component_Row_For_Image
                                  (Header.Frame, 3, Internal.Sampling.Sample_Row (Row)));
                        begin
                        if Header_Color_Model = YCbCr then
                           Write_YCbCr_Pixel
                             (Column,
                              Row,
                              C1 (C1'First + C1_R * C1_Width + C1_C),
                              C2 (C2'First + C2_R * C2_Width + C2_C),
                              C3 (C3'First + C3_R * C3_Width + C3_C));
                        else
                           Write_RGB_Pixel
                             (Column,
                              Row,
                              C1 (C1'First + C1_R * C1_Width + C1_C),
                              C2 (C2'First + C2_R * C2_Width + C2_C),
                              C3 (C3'First + C3_R * C3_Width + C3_C));
                        end if;
                        end;
                     end loop;
                  end loop;
               end;

            when 4 =>
               declare
                  C1_Component : constant Internal.Frames.Frame_Component :=
                    Internal.Frames.Component (Header.Frame, 1);
                  C2_Component : constant Internal.Frames.Frame_Component :=
                    Internal.Frames.Component (Header.Frame, 2);
                  C3_Component : constant Internal.Frames.Frame_Component :=
                    Internal.Frames.Component (Header.Frame, 3);
                  C4_Component : constant Internal.Frames.Frame_Component :=
                    Internal.Frames.Component (Header.Frame, 4);
                  C1_Width : constant Natural := Natural (C1_Component.Component_Width);
                  C1_Height : constant Natural := Natural (C1_Component.Component_Height);
                  C2_Width : constant Natural := Natural (C2_Component.Component_Width);
                  C2_Height : constant Natural := Natural (C2_Component.Component_Height);
                  C3_Width : constant Natural := Natural (C3_Component.Component_Width);
                  C3_Height : constant Natural := Natural (C3_Component.Component_Height);
                  C4_Width : constant Natural := Natural (C4_Component.Component_Width);
                  C4_Height : constant Natural := Natural (C4_Component.Component_Height);
                  C1_Room : Internal.Plane_Heap.Holder (C1_Width * C1_Height, 0);
                  C1 : Jpeglib.Streams.Byte_Array renames C1_Room.Data.all;
                  C2_Room : Internal.Plane_Heap.Holder (C2_Width * C2_Height, 0);
                  C2 : Jpeglib.Streams.Byte_Array renames C2_Room.Data.all;
                  C3_Room : Internal.Plane_Heap.Holder (C3_Width * C3_Height, 0);
                  C3 : Jpeglib.Streams.Byte_Array renames C3_Room.Data.all;
                  C4_Room : Internal.Plane_Heap.Holder (C4_Width * C4_Height, 0);
                  C4 : Jpeglib.Streams.Byte_Array renames C4_Room.Data.all;
                  Raw : Raw_Component_View_Array (1 .. 4) :=
                    [1 =>
                       (Width => C1_Width,
                        Height => C1_Height,
                        Stride => Row_Stride (C1_Width),
                        Accessible_Bytes => Byte_Count (C1_Width * C1_Height),
                        Storage => Streams.Byte_Array_Access (C1_Room.Data)),
                     2 =>
                       (Width => C2_Width,
                        Height => C2_Height,
                        Stride => Row_Stride (C2_Width),
                        Accessible_Bytes => Byte_Count (C2_Width * C2_Height),
                        Storage => Streams.Byte_Array_Access (C2_Room.Data)),
                     3 =>
                       (Width => C3_Width,
                        Height => C3_Height,
                        Stride => Row_Stride (C3_Width),
                        Accessible_Bytes => Byte_Count (C3_Width * C3_Height),
                        Storage => Streams.Byte_Array_Access (C3_Room.Data)),
                     4 =>
                       (Width => C4_Width,
                        Height => C4_Height,
                        Stride => Row_Stride (C4_Width),
                        Accessible_Bytes => Byte_Count (C4_Width * C4_Height),
                        Storage => Streams.Byte_Array_Access (C4_Room.Data))];
                  Outcome : constant Results.Result :=
                    Decode_Raw_Components_Work (Object, Raw, Charged => Component_Plane_Bytes);
               begin
                  if not Results.Succeeded (Outcome) then
                     return Outcome;
                  end if;

                  if Header_Color_Model in CMYK | YCCK
                    and then Can_Write_Direct_Output_Rows (Width, Height)
                    and then C1_Width = Width
                    and then C1_Height = Height
                    and then C2_Width = Width
                    and then C2_Height = Height
                    and then C3_Width = Width
                    and then C3_Height = Height
                    and then C4_Width = Width
                    and then C4_Height = Height
                  then
                     for Row in Natural range 0 .. Height - 1 loop
                        exit when Halted;
                        declare
                           Row_Offset : constant Natural := Row * Width;
                           Written : Natural := 0;
                        begin
                           if Header_Color_Model = YCCK then
                              Internal.Colors.Write_YCCK_Row
                                (Output,
                                 Row,
                                 C1,
                                 C2,
                                 C3,
                                 C4,
                                 Row_Offset,
                                 Width,
                                 Object.Decode_Options.Alpha_Fill,
                                 Written);
                           else
                              Internal.Colors.Write_CMYK_Row
                                (Output,
                                 Row,
                                 C1,
                                 C2,
                                 C3,
                                 C4,
                                 Row_Offset,
                                 Width,
                                 Object.Decode_Options.Alpha_Fill,
                                 Written);
                           end if;

                           if Written /= Width then
                              for Column in Natural range 0 .. Width - 1 loop
                                 Write_Four_Component_Pixel
                                   (Column,
                                    Row,
                                    C1 (C1'First + Row_Offset + Column),
                                    C2 (C2'First + Row_Offset + Column),
                                    C3 (C3'First + Row_Offset + Column),
                                    C4 (C4'First + Row_Offset + Column));
                              end loop;
                           end if;
                        end;
                     end loop;
                  else
                     for Row in Natural range 0 .. Height - 1 loop
                        exit when Halted;
                        for Column in Natural range 0 .. Width - 1 loop
                           declare
                              C1_C : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Column_For_Image
                                     (Header.Frame, 1, Internal.Sampling.Sample_Column (Column)));
                              C1_R : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Row_For_Image
                                     (Header.Frame, 1, Internal.Sampling.Sample_Row (Row)));
                              C2_C : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Column_For_Image
                                     (Header.Frame, 2, Internal.Sampling.Sample_Column (Column)));
                              C2_R : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Row_For_Image
                                     (Header.Frame, 2, Internal.Sampling.Sample_Row (Row)));
                              C3_C : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Column_For_Image
                                     (Header.Frame, 3, Internal.Sampling.Sample_Column (Column)));
                              C3_R : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Row_For_Image
                                     (Header.Frame, 3, Internal.Sampling.Sample_Row (Row)));
                              C4_C : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Column_For_Image
                                     (Header.Frame, 4, Internal.Sampling.Sample_Column (Column)));
                              C4_R : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Row_For_Image
                                     (Header.Frame, 4, Internal.Sampling.Sample_Row (Row)));
                           begin
                              Write_Four_Component_Pixel
                                (Column,
                                 Row,
                                 C1 (C1'First + C1_R * C1_Width + C1_C),
                                 C2 (C2'First + C2_R * C2_Width + C2_C),
                                 C3 (C3'First + C3_R * C3_Width + C3_C),
                                 C4 (C4'First + C4_R * C4_Width + C4_C));
                           end;
                        end loop;
                     end loop;
                  end if;
               end;
            when others =>
               declare
                  Component_Total : constant Component_Index := Component_Index (Components);
                  type Plane_Access_Array is array (Component_Index range <>) of Jpeglib.Streams.Byte_Array_Access;
                  Planes : Plane_Access_Array (1 .. Component_Total) := [others => null];
                  Raw : Raw_Component_View_Array (1 .. Component_Total);
                  Outcome : Results.Result;

                  procedure Release_Planes is
                  begin
                     for Index in Planes'Range loop
                        if Planes (Index) /= null then
                           Free (Planes (Index));
                        end if;
                     end loop;
                  end Release_Planes;
               begin
                  for Index in Component_Index range 1 .. Component_Total loop
                     declare
                        Item : constant Internal.Frames.Frame_Component :=
                          Internal.Frames.Component (Header.Frame, Index);
                        Plane_Width : constant Natural := Natural (Item.Component_Width);
                        Plane_Height : constant Natural := Natural (Item.Component_Height);
                        Plane_Bytes : constant Natural := Plane_Width * Plane_Height;
                     begin
                        Planes (Index) := new Jpeglib.Streams.Byte_Array'(1 .. Plane_Bytes => 0);
                        Raw (Index) :=
                          (Width => Plane_Width,
                           Height => Plane_Height,
                           Stride => Row_Stride (Plane_Width),
                           Accessible_Bytes => Byte_Count (Plane_Bytes),
                           Storage => Planes (Index));
                     end;
                  end loop;

                  Outcome := Decode_Raw_Components_Work (Object, Raw, Charged => Component_Plane_Bytes);
                  if not Results.Succeeded (Outcome) then
                     Release_Planes;
                     return Outcome;
                  end if;

                  declare
                     C1_Component : constant Internal.Frames.Frame_Component :=
                       Internal.Frames.Component (Header.Frame, 1);
                     C2_Component : constant Internal.Frames.Frame_Component :=
                       Internal.Frames.Component (Header.Frame, 2);
                     C3_Component : constant Internal.Frames.Frame_Component :=
                       Internal.Frames.Component (Header.Frame, 3);
                     C4_Component : constant Internal.Frames.Frame_Component :=
                       Internal.Frames.Component (Header.Frame, 4);
                     C1_Width : constant Natural := Natural (C1_Component.Component_Width);
                     C2_Width : constant Natural := Natural (C2_Component.Component_Width);
                     C3_Width : constant Natural := Natural (C3_Component.Component_Width);
                     C4_Width : constant Natural := Natural (C4_Component.Component_Width);
                  begin
                     for Row in Natural range 0 .. Height - 1 loop
                        exit when Halted;
                        for Column in Natural range 0 .. Width - 1 loop
                           declare
                              C1_C : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Column_For_Image
                                     (Header.Frame, 1, Internal.Sampling.Sample_Column (Column)));
                              C1_R : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Row_For_Image
                                     (Header.Frame, 1, Internal.Sampling.Sample_Row (Row)));
                              C2_C : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Column_For_Image
                                     (Header.Frame, 2, Internal.Sampling.Sample_Column (Column)));
                              C2_R : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Row_For_Image
                                     (Header.Frame, 2, Internal.Sampling.Sample_Row (Row)));
                              C3_C : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Column_For_Image
                                     (Header.Frame, 3, Internal.Sampling.Sample_Column (Column)));
                              C3_R : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Row_For_Image
                                     (Header.Frame, 3, Internal.Sampling.Sample_Row (Row)));
                              C4_C : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Column_For_Image
                                     (Header.Frame, 4, Internal.Sampling.Sample_Column (Column)));
                              C4_R : constant Natural :=
                                Natural
                                  (Internal.Sampling.Component_Row_For_Image
                                     (Header.Frame, 4, Internal.Sampling.Sample_Row (Row)));
                           begin
                              Write_Four_Component_Pixel
                                (Column,
                                 Row,
                                 Planes (1) (Planes (1)'First + C1_R * C1_Width + C1_C),
                                 Planes (2) (Planes (2)'First + C2_R * C2_Width + C2_C),
                                 Planes (3) (Planes (3)'First + C3_R * C3_Width + C3_C),
                                 Planes (4) (Planes (4)'First + C4_R * C4_Width + C4_C));
                           end;
                        end loop;
                     end loop;
                  end;

                  Release_Planes;
               exception
                  when others =>
                     Release_Planes;
                     raise;
               end;
         end case;

         Object.Current_State := Completed;
         return Results.Success;
      end Decode_Lossless_Image_From_Raw;
   begin
      if Object.Current_State not in Initialized | Header_Ready then
         Fail (Object, Errors.Invalid_State);
         return Results.Failure (Object.First_Error);
      end if;

      if Object.Current_State = Initialized then
         Header_Outcome := Read_Header (Object);
         if not Results.Succeeded (Header_Outcome) then
            return Header_Outcome;
         end if;
      end if;

      Header := Object.Saved_Header;
      if not Internal.Frames.Height_Defined (Header.Frame) then
         Header_Outcome :=
           Internal.Frames.Define_Height
             (Header.Frame, Pending_Source_Height_From_Image_Output);
         if not Results.Succeeded (Header_Outcome) then
            Fail_With (Object, Header_Outcome.First_Error);
            return Results.Failure (Object.First_Error);
         end if;

         Object.Saved_Header.Frame := Header.Frame;
         Header_Outcome := Store_Header_Info (Object, Object.Saved_Header);
         if not Results.Succeeded (Header_Outcome) then
            return Header_Outcome;
         end if;
      end if;

      Components := Internal.Frames.Components (Header.Frame);
      Header_Color_Model := Internal.Decoding_Support.Infer_Color_Model (Header);
      --  A model the caller names overrides the inference when it has the
      --  frame's component count.
      case Object.Decode_Options.Color_Model is
         when Unknown =>
            null;
         when Grayscale =>
            if Components = 1 then
               Header_Color_Model := Grayscale;
            end if;
         when YCbCr | RGB =>
            if Components = 3 then
               Header_Color_Model := Object.Decode_Options.Color_Model;
            end if;
         when CMYK | YCCK =>
            if Components = 4 then
               Header_Color_Model := Object.Decode_Options.Color_Model;
            end if;
      end case;
      if Object.Decode_Options.Apply_Exif_Orientation
        and then Header.Has_Exif_Orientation
        and then Swaps_Dimensions (Header.Exif_Orientation)
      then
         Expected_Width := Image_Width (Reduced_Dimension (Natural (Internal.Frames.Height (Header.Frame))));
         Expected_Height := Image_Height (Reduced_Dimension (Natural (Internal.Frames.Width (Header.Frame))));
      else
         Expected_Width := Image_Width (Reduced_Dimension (Natural (Internal.Frames.Width (Header.Frame))));
         Expected_Height := Image_Height (Reduced_Dimension (Natural (Internal.Frames.Height (Header.Frame))));
      end if;

      if Internal.Frames.Mode (Header.Frame)
        not in Baseline_DCT | Extended_Sequential_DCT | Progressive_DCT |
               Differential_Sequential_DCT | Differential_Progressive_DCT |
               Lossless | Differential_Lossless
      then
         Fail (Object, Errors.Unsupported_Feature);
         return Results.Failure (Object.First_Error);
      end if;

      if not Images.Is_Valid (Output)
        or else Output.Descriptor.Width /= Expected_Width
        or else Output.Descriptor.Height /= Expected_Height
      then
         Fail_With (Object, Output_Error);
         return Results.Failure (Object.First_Error);
      end if;

      if Images."/=" (Output.Descriptor.Format, Object.Decode_Options.Output_Format) then
         Fail (Object, Errors.Invalid_State);
         return Results.Failure (Object.First_Error);
      end if;

      Expected_Bytes :=
        Images.Minimum_Row_Bytes (Output.Descriptor.Width, Output.Descriptor.Format)
        * Byte_Count (Output.Descriptor.Height);
      if Expected_Bytes > Object.Decode_Limits.Max_Output_Bytes then
         Fail_With (Object, Output_Error);
         return Results.Failure (Object.First_Error);
      end if;

      if Internal.Frames.Mode (Header.Frame) in Lossless | Differential_Lossless then
         if Component_Plane_Bytes > Object.Decode_Limits.Max_Allocation_Bytes then
            Fail_With
              (Object,
               Errors.Make
                 (Errors.Output_Limit_Exceeded,
                  (Detail => Long_Long_Integer (Component_Plane_Bytes), others => <>)));
            return Results.Failure (Object.First_Error);
         end if;

         --  Each component plane is indexed by Natural (its samples are counted in Natural).
         for Index in Component_Index range 1 .. Component_Index (Components) loop
            declare
               Item : constant Internal.Frames.Frame_Component := Internal.Frames.Component (Header.Frame, Index);
               Plane : constant Byte_Count := Byte_Count (Item.Component_Width) * Byte_Count (Item.Component_Height);
            begin
               if Plane > Byte_Count (Natural'Last) then
                  Fail_With
                    (Object,
                     Errors.Make (Errors.Integer_Overflow, (Detail => Long_Long_Integer (Plane), others => <>)));
                  return Results.Failure (Object.First_Error);
               end if;
            end;
         end loop;

         --  Decode_Image writes 8-bit formats: the samples reach its byte planes rescaled to 8 bits
         --  (Scale_To_Output_Precision), whatever raw precision policy the options give Decode_Raw_Components.
         declare
            Saved : constant Options := Object.Decode_Options;
         begin
            Object.Decode_Options.Raw_Precision := Scale_To_Output_Precision;
            Object.Decode_Options.Raw_Output_Precision := 8;
            Header_Outcome := Decode_Lossless_Image_From_Raw;
            Object.Decode_Options := Saved;
         exception
            when others =>
               Object.Decode_Options := Saved;
               raise;
         end;
         if not Results.Succeeded (Header_Outcome) then
            Fail_With (Object, Header_Outcome.First_Error);
            return Results.Failure (Object.First_Error);
         end if;

         return Results.Success;
      end if;

      Header_Outcome := Missing_Quantization_Table;
      if not Results.Succeeded (Header_Outcome) then
         Fail_With (Object, Header_Outcome.First_Error);
         return Results.Failure (Object.First_Error);
      end if;

      Required_Blocks := Internal.Frames.Total_Blocks (Header.Frame);
      if Coefficient_Bytes (Required_Blocks) > Object.Decode_Limits.Max_Coefficient_Bytes
        or else Coefficient_Bytes (Required_Blocks) + Component_Plane_Bytes > Object.Decode_Limits.Max_Allocation_Bytes
      then
         Fail_With
           (Object,
            Errors.Make
              (Errors.Output_Limit_Exceeded, (Detail => Long_Long_Integer (Required_Blocks), others => <>)));
         return Results.Failure (Object.First_Error);
      end if;

      Frame_Component := Internal.Frames.Component (Header.Frame, 1);
      Table := Internal.Quantization.Table (Header.Quantization_State, Frame_Component.Quantization_Table);
      declare
         Blocks_Room : Jpeglib.Internal.Block_Heap.Holder (Positive (Required_Blocks));
         Blocks : Jpeglib.Coefficients.DCT_Block_Array renames Blocks_Room.Data.all;
      begin
         Object.Current_State := Decoding;
         declare
            Result : constant Internal.Decoder.Coefficient_Result :=
              (if Internal.Frames.Mode (Header.Frame) in Progressive_DCT | Differential_Progressive_DCT then
                 Internal.Decoder.Decode_Progressive_Coefficients (Header, Object.Input, Blocks)
               elsif Header.Entropy = Entropy_Mode'Val (1) then
                 Internal.Decoder.Decode_Arithmetic_Coefficients (Header, Object.Input, Blocks)
               else
                 Internal.Decoder.Decode_Baseline_Coefficients (Header, Object.Input, Blocks));
         begin
            if not Results.Succeeded (Result.Outcome) then
               Fail_With (Object, Result.Outcome.First_Error);
               return Results.Failure (Object.First_Error);
            end if;

            declare
               Continuation_Outcome : constant Results.Result :=
                 Compose_Hierarchical_DCT_Continuation (Object, Result, Blocks);
            begin
               if not Results.Succeeded (Continuation_Outcome) then
                  Fail_With (Object, Continuation_Outcome.First_Error);
                  return Results.Failure (Object.First_Error);
               end if;
            end;

            Object.Saved_Header := Result.Header;
            Header_Outcome := Store_Header_Info (Object, Result.Header);
            if not Results.Succeeded (Header_Outcome) then
               return Header_Outcome;
            end if;
         end;

         if Components = 1 then
            Write_Grayscale_Blocks (Blocks);
         elsif Components = 2 then
            declare
               C1_Component : constant Internal.Frames.Frame_Component := Internal.Frames.Component (Header.Frame, 1);
               C2_Component : constant Internal.Frames.Frame_Component := Internal.Frames.Component (Header.Frame, 2);
               C1_Plane_Room : Jpeglib.Internal.Plane_Heap.Holder
                 (Natural (C1_Component.Component_Width) * Natural (C1_Component.Component_Height), 128);
               C1_Plane : Jpeglib.Streams.Byte_Array renames C1_Plane_Room.Data.all;
               C2_Plane_Room : Jpeglib.Internal.Plane_Heap.Holder
                 (Natural (C2_Component.Component_Width) * Natural (C2_Component.Component_Height), 128);
               C2_Plane : Jpeglib.Streams.Byte_Array renames C2_Plane_Room.Data.all;
            begin
               Write_Two_Component_Blocks
                 (Blocks,
                  C1_Plane,
                  C2_Plane,
                  Internal.Frames.Mode (Header.Frame) in Progressive_DCT | Differential_Progressive_DCT
                  or else Internal.Scans.Components (Header.Scan) = 1);
            end;
         elsif Components = 3 then
            declare
               Y_Component : constant Internal.Frames.Frame_Component := Internal.Frames.Component (Header.Frame, 1);
               Cb_Component : constant Internal.Frames.Frame_Component := Internal.Frames.Component (Header.Frame, 2);
               Cr_Component : constant Internal.Frames.Frame_Component := Internal.Frames.Component (Header.Frame, 3);
               Y_Plane_Room : Jpeglib.Internal.Plane_Heap.Holder
                 (Natural (Y_Component.Component_Width) * Natural (Y_Component.Component_Height), 128);
               Y_Plane : Jpeglib.Streams.Byte_Array renames Y_Plane_Room.Data.all;
               Cb_Plane_Room : Jpeglib.Internal.Plane_Heap.Holder
                 (Natural (Cb_Component.Component_Width) * Natural (Cb_Component.Component_Height), 128);
               Cb_Plane : Jpeglib.Streams.Byte_Array renames Cb_Plane_Room.Data.all;
               Cr_Plane_Room : Jpeglib.Internal.Plane_Heap.Holder
                 (Natural (Cr_Component.Component_Width) * Natural (Cr_Component.Component_Height), 128);
               Cr_Plane : Jpeglib.Streams.Byte_Array renames Cr_Plane_Room.Data.all;
            begin
               Write_Three_Component_Blocks
                 (Blocks,
                  Y_Plane,
                  Cb_Plane,
                  Cr_Plane,
                  Internal.Frames.Mode (Header.Frame) in Progressive_DCT | Differential_Progressive_DCT
                  or else Internal.Scans.Components (Header.Scan) = 1);
            end;
         else
            declare
               C_Component : constant Internal.Frames.Frame_Component := Internal.Frames.Component (Header.Frame, 1);
               M_Component : constant Internal.Frames.Frame_Component := Internal.Frames.Component (Header.Frame, 2);
               Y_Component : constant Internal.Frames.Frame_Component := Internal.Frames.Component (Header.Frame, 3);
               K_Component : constant Internal.Frames.Frame_Component := Internal.Frames.Component (Header.Frame, 4);
               Width : constant Natural := Natural (Internal.Frames.Width (Header.Frame));
               Height : constant Natural := Natural (Internal.Frames.Height (Header.Frame));
               Component : Internal.Frames.Frame_Component;
               Dequantized : Internal.Transforms.Dequantized_Block;
               Samples : Internal.Transforms.Sample_Block;
               Placement : Internal.Sampling.Block_Placement;
               Block_Number : Positive := Blocks'First;
               C_Plane_Room : Jpeglib.Internal.Plane_Heap.Holder
                 (Natural (C_Component.Component_Width) * Natural (C_Component.Component_Height), 128);
               C_Plane : Jpeglib.Streams.Byte_Array renames C_Plane_Room.Data.all;
               M_Plane_Room : Jpeglib.Internal.Plane_Heap.Holder
                 (Natural (M_Component.Component_Width) * Natural (M_Component.Component_Height), 128);
               M_Plane : Jpeglib.Streams.Byte_Array renames M_Plane_Room.Data.all;
               Y_Plane_Room : Jpeglib.Internal.Plane_Heap.Holder
                 (Natural (Y_Component.Component_Width) * Natural (Y_Component.Component_Height), 128);
               Y_Plane : Jpeglib.Streams.Byte_Array renames Y_Plane_Room.Data.all;
               K_Plane_Room : Jpeglib.Internal.Plane_Heap.Holder
                 (Natural (K_Component.Component_Width) * Natural (K_Component.Component_Height), 128);
               K_Plane : Jpeglib.Streams.Byte_Array renames K_Plane_Room.Data.all;

               procedure Store_Component_Block
                 (Component_Index_Value : Component_Index;
                  Target : in out Jpeglib.Streams.Byte_Array;
                  Target_Width : Natural;
                  MCU_C : MCU_Column;
                  MCU_R : MCU_Row;
                  H : Internal.Sampling.Block_Offset;
                  V : Internal.Sampling.Block_Offset) is
               begin
                  Component := Internal.Frames.Component (Header.Frame, Component_Index_Value);
                  Table := Internal.Quantization.Table (Header.Quantization_State, Component.Quantization_Table);
                  Dequantized := Internal.Transforms.Dequantize (Blocks (Block_Number), Table);
                  Samples :=
                    Internal.Transforms.Reconstruct_Block
                      (Dequantized, Internal.Frames.Precision (Header.Frame));
                  Placement :=
                    Internal.Sampling.Placement
                      (Header.Frame, Component_Index_Value, MCU_C, MCU_R, H, V);
                  Store_Block_In_Plane (Target, Target_Width, Placement, Samples);
                  Block_Number := Block_Number + 1;
               end Store_Component_Block;

               procedure Store_Component
                 (Component_Index_Value : Component_Index;
                  Frame_Item : Internal.Frames.Frame_Component;
                  Target : in out Jpeglib.Streams.Byte_Array;
                  MCU_C : MCU_Column;
                  MCU_R : MCU_Row) is
               begin
                  for V in Internal.Sampling.Block_Offset range 0
                    .. Internal.Sampling.Block_Offset (Frame_Item.Vertical_Sampling - 1)
                  loop
                     for H in Internal.Sampling.Block_Offset range 0
                       .. Internal.Sampling.Block_Offset (Frame_Item.Horizontal_Sampling - 1)
                     loop
                        Store_Component_Block
                          (Component_Index_Value,
                           Target,
                           Natural (Frame_Item.Component_Width),
                           MCU_C,
                           MCU_R,
                           H,
                           V);
                     end loop;
                  end loop;
               end Store_Component;

               procedure Skip_Component (Frame_Item : Internal.Frames.Frame_Component) is
               begin
                  Block_Number :=
                    Block_Number
                    + Positive
                        (Natural (Frame_Item.Horizontal_Sampling) * Natural (Frame_Item.Vertical_Sampling));
               end Skip_Component;

               procedure Store_Separate_Component
                 (Component_Index_Value : Component_Index;
                  Frame_Item : Internal.Frames.Frame_Component;
                  Target : in out Jpeglib.Streams.Byte_Array) is
                  Padded_Order : constant Boolean :=
                    Header.Entropy = Arithmetic
                    and then Internal.Frames.Mode (Header.Frame) in Progressive_DCT | Differential_Progressive_DCT;
                  Block_Rows : constant Natural :=
                    (if Padded_Order
                     then Natural (Internal.Frames.Padded_Block_Rows (Header.Frame, Component_Index_Value))
                     else Natural (Frame_Item.Block_Rows));
                  Block_Columns : constant Natural :=
                    (if Padded_Order
                     then Natural (Internal.Frames.Padded_Block_Columns (Header.Frame, Component_Index_Value))
                     else Natural (Frame_Item.Block_Columns));
               begin
                  for Row in Natural range 0 .. Block_Rows - 1 loop
                     exit when Halted;
                     for Column in Natural range 0 .. Block_Columns - 1 loop
                        Store_Component_Block
                          (Component_Index_Value,
                           Target,
                           Natural (Frame_Item.Component_Width),
                           MCU_Column (Column / Natural (Frame_Item.Horizontal_Sampling)),
                           MCU_Row (Row / Natural (Frame_Item.Vertical_Sampling)),
                           Internal.Sampling.Block_Offset (Column mod Natural (Frame_Item.Horizontal_Sampling)),
                           Internal.Sampling.Block_Offset (Row mod Natural (Frame_Item.Vertical_Sampling)));
                     end loop;
                  end loop;
               end Store_Separate_Component;

               function Can_Write_Direct_Four_Component_Rows return Boolean is
                 (Header_Color_Model in CMYK | YCCK
                  and then Can_Write_Direct_Output_Rows (Width, Height)
                  and then Natural (C_Component.Component_Width) = Width
                  and then Natural (C_Component.Component_Height) = Height
                  and then Natural (M_Component.Component_Width) = Width
                  and then Natural (M_Component.Component_Height) = Height
                  and then Natural (Y_Component.Component_Width) = Width
                  and then Natural (Y_Component.Component_Height) = Height
                  and then Natural (K_Component.Component_Width) = Width
                  and then Natural (K_Component.Component_Height) = Height);
            begin
               if Internal.Scans.Components (Header.Scan) = 1 then
                  Store_Separate_Component (1, C_Component, C_Plane);
                  Store_Separate_Component (2, M_Component, M_Plane);
                  Store_Separate_Component (3, Y_Component, Y_Plane);
                  Store_Separate_Component (4, K_Component, K_Plane);
               else
                  for MCU_R in MCU_Row range 0 .. Internal.Frames.MCU_Rows (Header.Frame) - 1 loop
                     exit when Halted;
                     for MCU_C in MCU_Column range 0 .. Internal.Frames.MCU_Columns (Header.Frame) - 1 loop
                        Store_Component (1, C_Component, C_Plane, MCU_C, MCU_R);
                        Store_Component (2, M_Component, M_Plane, MCU_C, MCU_R);
                        Store_Component (3, Y_Component, Y_Plane, MCU_C, MCU_R);
                        Store_Component (4, K_Component, K_Plane, MCU_C, MCU_R);
                        for Extra_Component in Component_Index range 5 .. Component_Index (Components) loop
                           Skip_Component (Internal.Frames.Component (Header.Frame, Extra_Component));
                        end loop;
                     end loop;
                  end loop;
               end if;

               if Can_Write_Direct_Four_Component_Rows then
                  for Row in Natural range 0 .. Height - 1 loop
                     exit when Halted;
                     declare
                        Row_Offset : constant Natural := Row * Width;
                        Written : Natural;
                     begin
                        if Header_Color_Model = YCCK then
                           Internal.Colors.Write_YCCK_Row
                             (Output,
                              Row,
                              C_Plane,
                              M_Plane,
                              Y_Plane,
                              K_Plane,
                              Row_Offset,
                              Width,
                              Object.Decode_Options.Alpha_Fill,
                              Written);
                        else
                           Internal.Colors.Write_CMYK_Row
                             (Output,
                              Row,
                              C_Plane,
                              M_Plane,
                              Y_Plane,
                              K_Plane,
                              Row_Offset,
                              Width,
                              Object.Decode_Options.Alpha_Fill,
                              Written);
                        end if;

                        if Written /= Width then
                           for Column in Natural range 0 .. Width - 1 loop
                              Write_Four_Component_Pixel
                                (Column,
                                 Row,
                                 C_Plane (C_Plane'First + Row_Offset + Column),
                                 M_Plane (M_Plane'First + Row_Offset + Column),
                                 Y_Plane (Y_Plane'First + Row_Offset + Column),
                                 K_Plane (K_Plane'First + Row_Offset + Column));
                           end loop;
                        end if;
                     end;
                  end loop;
               elsif Header_Color_Model in CMYK | YCCK and then Can_Write_Direct_Output_Rows (Width, Height) then
                  declare
                     Method : constant Internal.Upsampling.Method := Upsampling_Method;
                     C_Geometry : constant Internal.Upsampling.Component_Geometry :=
                       Internal.Upsampling.Geometry (Header.Frame, 1, Method);
                     M_Geometry : constant Internal.Upsampling.Component_Geometry :=
                       Internal.Upsampling.Geometry (Header.Frame, 2, Method);
                     Y_Geometry : constant Internal.Upsampling.Component_Geometry :=
                       Internal.Upsampling.Geometry (Header.Frame, 3, Method);
                     K_Geometry : constant Internal.Upsampling.Component_Geometry :=
                       Internal.Upsampling.Geometry (Header.Frame, 4, Method);
                     C_Row : Jpeglib.Streams.Byte_Array (1 .. Width);
                     M_Row : Jpeglib.Streams.Byte_Array (1 .. Width);
                     Y_Row : Jpeglib.Streams.Byte_Array (1 .. Width);
                     K_Row : Jpeglib.Streams.Byte_Array (1 .. Width);
                     Written : Natural;
                  begin
                     for Row in Natural range 0 .. Height - 1 loop
                        exit when Halted;
                        Internal.Upsampling.Upsample_Row (C_Geometry, C_Plane, Row, C_Row);
                        Internal.Upsampling.Upsample_Row (M_Geometry, M_Plane, Row, M_Row);
                        Internal.Upsampling.Upsample_Row (Y_Geometry, Y_Plane, Row, Y_Row);
                        Internal.Upsampling.Upsample_Row (K_Geometry, K_Plane, Row, K_Row);

                        if Header_Color_Model = YCCK then
                           Internal.Colors.Write_YCCK_Row
                             (Output,
                              Row,
                              C_Row,
                              M_Row,
                              Y_Row,
                              K_Row,
                              0,
                              Width,
                              Object.Decode_Options.Alpha_Fill,
                              Written);
                        else
                           Internal.Colors.Write_CMYK_Row
                             (Output,
                              Row,
                              C_Row,
                              M_Row,
                              Y_Row,
                              K_Row,
                              0,
                              Width,
                              Object.Decode_Options.Alpha_Fill,
                              Written);
                        end if;

                        if Written /= Width then
                           for Column in Natural range 0 .. Width - 1 loop
                              Write_Four_Component_Pixel
                                (Column,
                                 Row,
                                 C_Row (C_Row'First + Column),
                                 M_Row (M_Row'First + Column),
                                 Y_Row (Y_Row'First + Column),
                                 K_Row (K_Row'First + Column));
                           end loop;
                        end if;
                     end loop;
                  end;
               else
                  declare
                     Method : constant Internal.Upsampling.Method := Upsampling_Method;
                     C_Geometry : constant Internal.Upsampling.Component_Geometry :=
                       Internal.Upsampling.Geometry (Header.Frame, 1, Method);
                     M_Geometry : constant Internal.Upsampling.Component_Geometry :=
                       Internal.Upsampling.Geometry (Header.Frame, 2, Method);
                     Y_Geometry : constant Internal.Upsampling.Component_Geometry :=
                       Internal.Upsampling.Geometry (Header.Frame, 3, Method);
                     K_Geometry : constant Internal.Upsampling.Component_Geometry :=
                       Internal.Upsampling.Geometry (Header.Frame, 4, Method);
                     C_Row : Jpeglib.Streams.Byte_Array (1 .. Width);
                     M_Row : Jpeglib.Streams.Byte_Array (1 .. Width);
                     Y_Row : Jpeglib.Streams.Byte_Array (1 .. Width);
                     K_Row : Jpeglib.Streams.Byte_Array (1 .. Width);
                  begin
                     for Row in Natural range 0 .. Height - 1 loop
                        exit when Halted;
                        if Row mod Reduction_Factor = 0 then
                           Internal.Upsampling.Upsample_Row (C_Geometry, C_Plane, Row, C_Row);
                           Internal.Upsampling.Upsample_Row (M_Geometry, M_Plane, Row, M_Row);
                           Internal.Upsampling.Upsample_Row (Y_Geometry, Y_Plane, Row, Y_Row);
                           Internal.Upsampling.Upsample_Row (K_Geometry, K_Plane, Row, K_Row);
                           for Column in Natural range 0 .. Width - 1 loop
                              if Header_Color_Model not in CMYK | YCCK then
                                 Write_RGB_Pixel
                                   (Column,
                                    Row,
                                    C_Row (C_Row'First + Column),
                                    M_Row (M_Row'First + Column),
                                    Y_Row (Y_Row'First + Column));
                                 if Output.Descriptor.Format in Images.Gray_Alpha_16 | Images.RGBA_32 | Images.BGRA_32
                                   and then Emits_Reduced_Pixel (Column, Row)
                                 then
                                    declare
                                       Target_X : Natural;
                                       Target_Y : Natural;
                                    begin
                                       Map_Output_Coordinate (Column, Row, Target_X, Target_Y);
                                       Internal.Colors.Write_RGB
                                         (Output,
                                          Target_X,
                                          Target_Y,
                                          C_Row (C_Row'First + Column),
                                          M_Row (M_Row'First + Column),
                                          Y_Row (Y_Row'First + Column),
                                          K_Row (K_Row'First + Column));
                                    end;
                                 end if;
                              elsif Header_Color_Model = YCCK then
                                 if Emits_Reduced_Pixel (Column, Row) then
                                    declare
                                       Target_X : Natural;
                                       Target_Y : Natural;
                                    begin
                                       Map_Output_Coordinate (Column, Row, Target_X, Target_Y);
                                       Internal.Colors.Write_YCCK
                                         (Output,
                                          Target_X,
                                          Target_Y,
                                          C_Row (C_Row'First + Column),
                                          M_Row (M_Row'First + Column),
                                          Y_Row (Y_Row'First + Column),
                                          K_Row (K_Row'First + Column),
                                          Object.Decode_Options.Alpha_Fill);
                                    end;
                                 end if;
                              else
                                 Write_CMYK_Pixel
                                   (Column,
                                    Row,
                                    C_Row (C_Row'First + Column),
                                    M_Row (M_Row'First + Column),
                                    Y_Row (Y_Row'First + Column),
                                    K_Row (K_Row'First + Column));
                              end if;
                           end loop;
                        end if;
                     end loop;
                  end;
               end if;
            end;
         end if;
      end;

      Object.Current_State := Completed;
      return Results.Success;
   end Decode_Image_Work;

   --  Guarded entry points: with Options.Continue set, the input is read
   --  through a Polling_Source for the length of the call.

   function Decode_Coefficients
     (Object : in out Decoder;
      Blocks : in out Jpeglib.Coefficients.DCT_Block_Array;
      Blocks_Decoded : out Block_Count) return Results.Result
   is
      Saved : constant Source_Access := Object.Input;
   begin
      if Object.Decode_Options.Continue = null or else Saved = null then
         return Decode_Coefficients_Work (Object, Blocks, Blocks_Decoded);
      end if;
      declare
         Guard : aliased Polling_Source := (Inner => Saved, Continue => Object.Decode_Options.Continue, others => <>);
         Outcome : Results.Result;
      begin
         Object.Input := Guard'Unchecked_Access;
         Outcome := Decode_Coefficients_Work (Object, Blocks, Blocks_Decoded);
         Object.Input := Saved;
         return Settle (Object, Outcome, Guard.Stopped);
      exception
         when others =>
            Object.Input := Saved;
            raise;
      end;
   end Decode_Coefficients;

   function Decode_Raw_Components
     (Object : in out Decoder;
      Components : in out Raw_Component_View_Array) return Results.Result
   is
      Saved : constant Source_Access := Object.Input;
   begin
      if Object.Decode_Options.Continue = null or else Saved = null then
         return Decode_Raw_Components_Work (Object, Components);
      end if;
      declare
         Guard : aliased Polling_Source := (Inner => Saved, Continue => Object.Decode_Options.Continue, others => <>);
         Outcome : Results.Result;
      begin
         Object.Input := Guard'Unchecked_Access;
         Outcome := Decode_Raw_Components_Work (Object, Components);
         Object.Input := Saved;
         return Settle (Object, Outcome, Guard.Stopped);
      exception
         when others =>
            Object.Input := Saved;
            raise;
      end;
   end Decode_Raw_Components;

   function Decode_Image (Object : in out Decoder; Output : in out Images.Mutable_Image_View) return Results.Result is
      Saved : constant Source_Access := Object.Input;
   begin
      Object.Halted := False;
      if Object.Decode_Options.Continue = null or else Saved = null then
         return Decode_Image_Work (Object, Output);
      end if;
      declare
         Guard : aliased Polling_Source := (Inner => Saved, Continue => Object.Decode_Options.Continue, others => <>);
         Outcome : Results.Result;
      begin
         Object.Input := Guard'Unchecked_Access;
         Outcome := Decode_Image_Work (Object, Output);
         Object.Input := Saved;
         return Settle (Object, Outcome, Guard.Stopped or else Object.Halted);
      exception
         when others =>
            Object.Input := Saved;
            raise;
      end;
   end Decode_Image;


   function Last_Error (Object : Decoder) return Errors.Error is
   begin
      return Object.First_Error;
   end Last_Error;

   procedure Cancel (Object : in out Decoder) is
   begin
      if not Errors.Is_Fatal (Object.First_Error) then
         Object.First_Error := Errors.Make (Errors.Operation_Cancelled);
      end if;
      Object.Current_State := Cancelled;
   end Cancel;

   procedure Finalize (Object : in out Decoder) is
   begin
      Object.Input := null;
      Object.Current_State := Finalized;
   end Finalize;
end Jpeglib.Decoding;
