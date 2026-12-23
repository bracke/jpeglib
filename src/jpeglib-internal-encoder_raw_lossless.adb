with Jpeglib.Errors;
with Jpeglib.Internal.Arithmetic;
with Jpeglib.Internal.Encoder_Headers;
with Jpeglib.Internal.Encoder_Lossless_Scans;
with Jpeglib.Internal.Huffman;
with Jpeglib.Internal.Lossless_Coding;
with Jpeglib.Internal.Markers;
with Jpeglib.Internal.Writers;

package body Jpeglib.Internal.Encoder_Raw_Lossless is

   package body Sample_Streams is
      function Encode_Stream
        (Output : in out Streams.Destination'Class;
         Width : Image_Width;
         Height : Image_Height;
         Components : Component_Index;
         Precision : Sample_Precision;
         Use_Arithmetic : Boolean;
         Restart : Restart_Interval;
         Predictor : Lossless_Predictor_Selection;
         Point_Transform : Lossless_Point_Transform_Value;
         Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result
      is
         package Scans is new Encoder_Lossless_Scans.Sample_Scans (Sample);

         Frequencies : Huffman.Symbol_Frequencies := [others => 0];
         DC_Definition : Huffman.Huffman_Definition;
         Outcome : Results.Result;
      begin
         if Width > 65_535 or else Height > 65_535 or else Components > 4 then
            return Results.Failure (Errors.Frame_Invalid_Definition);
         elsif Natural (Point_Transform) >= Natural (Precision) then
            --  T.81 A.4: the point transform leaves at least one bit of every sample.
            return Results.Failure (Errors.Scan_Invalid_Definition);
         elsif not Lossless_Coding.Restart_Allowed (Restart, Positive (Width)) then
            return
              Results.Failure
                (Errors.Make (Errors.Restart_Invalid_State, (Detail => Long_Long_Integer (Restart), others => <>)));
         end if;

         if not Use_Arithmetic then
            --  First pass: the categories the scan codes, for a table that has a code for each of them.
            Outcome :=
              Scans.Encode_Sample_Scan
                (Output, Width, Height, Components, Precision, False, DC_Definition, Restart, Predictor,
                 Point_Transform, Count_Only => True, Frequencies => Frequencies);
            if not Results.Succeeded (Outcome) then
               return Outcome;
            end if;
            DC_Definition := Huffman.Optimized_Definition (Frequencies);
         end if;

         Outcome :=
           Encoder_Headers.Write_SOI_Header_And_Metadata
             (Output, Encoder_Headers.No_Application_Header, Encoded_Metadata);
         if not Results.Succeeded (Outcome) then
            return Outcome;
         end if;

         Outcome :=
           (if Use_Arithmetic
            then Writers.Write_DAC (Output, Arithmetic.DC, Index => 0, Conditioning => 16#A5#)
            else Writers.Write_DHT (Output, Huffman.DC, 0, DC_Definition));
         if not Results.Succeeded (Outcome) then
            return Outcome;
         end if;

         Outcome := Writers.Write_SOF_Lossless (Output, Width, Height, Components, Precision, Use_Arithmetic);
         if not Results.Succeeded (Outcome) then
            return Outcome;
         end if;

         if Restart /= 0 then
            Outcome := Writers.Write_DRI (Output, Restart);
            if not Results.Succeeded (Outcome) then
               return Outcome;
            end if;
         end if;

         Outcome := Writers.Write_SOS_Lossless (Output, Components, Precision, Predictor, Point_Transform);
         if not Results.Succeeded (Outcome) then
            return Outcome;
         end if;

         Outcome :=
           Scans.Encode_Sample_Scan
             (Output, Width, Height, Components, Precision, Use_Arithmetic, DC_Definition, Restart, Predictor,
              Point_Transform, Count_Only => False, Frequencies => Frequencies);
         if not Results.Succeeded (Outcome) then
            return Outcome;
         end if;

         return Writers.Write_Marker (Output, Markers.EOI);
      exception
         when Constraint_Error =>
            return Results.Failure (Errors.Internal_Invariant_Failed);
      end Encode_Stream;
   end Sample_Streams;

end Jpeglib.Internal.Encoder_Raw_Lossless;
