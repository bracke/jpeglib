with Jpeglib.Errors;
with Jpeglib.Internal.Checked_Arithmetic;
with Jpeglib.Internal.Bytes;
with Jpeglib.Internal.Markers;
with Jpeglib.Internal.Segments;

package body Jpeglib.Internal.Decoding_Support is
   function Parse_Known_Height_DNL
     (Input : not null access Streams.Source'Class;
      Marker_Source : Source_Offset;
      Frame : Frames.Frame) return Results.Result
   is
      Segment : Segments.Segment_Reader := Segments.Open (Input, Markers.DNL, Marker_Source);
      Outcome : constant Results.Result := Segments.Status (Segment);
      High : Bytes.Read_Byte_Result;
      Low : Bytes.Read_Byte_Result;
      Lines : Natural;
   begin
      if not Results.Succeeded (Outcome) then
         return Outcome;
      elsif Segments.Descriptor (Segment).Payload_Length /= 2 then
         return
           Results.Failure
             (Errors.Make
                (Errors.Segment_Invalid_Length,
                 (Source => Segments.Descriptor (Segment).Length_Source,
                  Marker => Markers.DNL,
                  Detail => Long_Long_Integer (Segments.Descriptor (Segment).Declared_Length),
                  others => <>)));
      end if;

      High := Segments.Read_Byte (Segment);
      if not Results.Succeeded (High.Outcome) then
         return High.Outcome;
      end if;

      Low := Segments.Read_Byte (Segment);
      if not Results.Succeeded (Low.Outcome) then
         return Low.Outcome;
      end if;

      Lines := Natural (High.Value) * 256 + Natural (Low.Value);
      if Lines /= Natural (Frames.Height (Frame)) then
         return
           Results.Failure
             (Errors.Make
                (Errors.Frame_Invalid_Definition,
                 (Source => High.Source,
                  Marker => Markers.DNL,
                  Detail => Long_Long_Integer (Lines),
                  others => <>)));
      end if;

      return Results.Success;
   end Parse_Known_Height_DNL;

   function Infer_Color_Model (Header_Result : Decoder.Header_Result) return Encoded_Color_Model is
      Frame : Frames.Frame renames Header_Result.Frame;

      function Identifier (Index : Component_Index) return Component_Identifier is
        (Frames.Component (Frame, Index).Identifier);

      function Named (Index : Component_Index; Letter : Character) return Boolean is
        (Identifier (Index) = Component_Identifier (Character'Pos (Letter)));
   begin
      case Frames.Components (Frame) is
         when 1 =>
            return Grayscale;
         when 3 =>
            if Identifier (1) = 1 and then Identifier (2) = 2 and then Identifier (3) = 3 then
               return YCbCr;
            elsif Named (1, 'R') and then Named (2, 'G') and then Named (3, 'B') then
               return RGB;
            elsif Header_Result.Has_JFIF_APP0 then
               return YCbCr;
            elsif Header_Result.Has_Adobe_APP14_Transform then
               return (if Header_Result.Adobe_APP14_Transform = 0 then RGB else YCbCr);
            else
               return YCbCr;
            end if;
         when 4 =>
            if Header_Result.Has_Adobe_APP14_Transform and then Header_Result.Adobe_APP14_Transform /= 0 then
               return YCCK;
            else
               return CMYK;
            end if;
         when others =>
            return Unknown;
      end case;
   end Infer_Color_Model;

   function Lossless_Sample_Count (Frame : Frames.Frame) return Sample_Count_Result is
      Total : Checked_Arithmetic.Count_Result := (Outcome => Results.Success, Count => 0);
      Product : Checked_Arithmetic.Count_Result;
      Component : Frames.Frame_Component;
   begin
      if not Frames.Height_Defined (Frame) then
         return (Outcome => Results.Failure (Errors.Internal_Invariant_Failed), Samples => 0);
      end if;

      for Index in Component_Index range 1 .. Component_Index (Frames.Components (Frame)) loop
         Component := Frames.Component (Frame, Index);
         Product :=
           Checked_Arithmetic.Multiply
             (Byte_Count (Component.Component_Width), Byte_Count (Component.Component_Height));
         if not Results.Succeeded (Product.Outcome) then
            return (Outcome => Product.Outcome, Samples => 0);
         end if;

         Total := Checked_Arithmetic.Add (Total.Count, Product.Count);
         if not Results.Succeeded (Total.Outcome) then
            return (Outcome => Total.Outcome, Samples => 0);
         end if;
      end loop;

      return (Outcome => Results.Success, Samples => Block_Count (Total.Count));
   end Lossless_Sample_Count;
end Jpeglib.Internal.Decoding_Support;
