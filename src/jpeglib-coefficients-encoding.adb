with Jpeglib.Errors;
with Jpeglib.Internal.Baseline_Encoder;

package body Jpeglib.Coefficients.Encoding is
   use type Streams.Const_Byte_Array_Access;

   function Required_Blocks
     (Width : Image_Width;
      Height : Image_Height) return Block_Count
   is
      Block_Columns : constant Natural := (Natural (Width) + 7) / 8;
      Block_Rows : constant Natural := (Natural (Height) + 7) / 8;
   begin
      return Block_Count (Block_Columns * Block_Rows);
   end Required_Blocks;

   --  T.81 F.1.2.1 and F.1.2.2 (Tables F.1 and F.2): with 8-bit samples DC differences have categories
   --  0 .. 11 and AC coefficients 1 .. 10; with 12-bit samples 0 .. 15 and 1 .. 14. A DC value in
   --  -2 ** (C - 1) .. 2 ** (C - 1) - 1, C the largest DC category, keeps every difference from any
   --  predictor (the previous DC value of the component, or 0) within category C, and covers every value
   --  the forward DCT of P-bit samples gives; an AC value must be within 2 ** A - 1, A the largest AC
   --  category.
   function Coefficients_Fit_Precision
     (Blocks : DCT_Block_Array;
      Precision : Sample_Precision) return Boolean
   is
      DC_Limit : constant Quantized_Coefficient := (if Precision = 12 then 2 ** 14 else 2 ** 10);
      AC_Limit : constant Quantized_Coefficient := (if Precision = 12 then 2 ** 14 - 1 else 2 ** 10 - 1);
   begin
      for Block of Blocks loop
         if Block (0) not in -DC_Limit .. DC_Limit - 1 then
            return False;
         end if;

         for Index in Coefficient_Index range 1 .. 63 loop
            if Block (Index) not in -AC_Limit .. AC_Limit then
               return False;
            end if;
         end loop;
      end loop;

      return True;
   end Coefficients_Fit_Precision;

   --  A destination that passes writes on to Target until Limit bytes have been written in all, and
   --  fails any write that would go past Limit with Output_Limit_Exceeded, writing none of it.
   type Bounded_Destination (Target : not null access Streams.Destination'Class) is
     limited new Streams.Destination with record
      Limit : Byte_Count := 0;
      Written : Byte_Count := 0;
   end record;

   overriding function Write
     (Object : in out Bounded_Destination;
      Buffer : Streams.Byte_Array) return Streams.Destination_Result;

   overriding function Offset (Object : Bounded_Destination) return Destination_Offset;

   overriding function Flush (Object : in out Bounded_Destination) return Errors.Error;

   overriding function Write
     (Object : in out Bounded_Destination;
      Buffer : Streams.Byte_Array) return Streams.Destination_Result
   is
      Outcome : Streams.Destination_Result;
   begin
      if Object.Written > Object.Limit or else Byte_Count (Buffer'Length) > Object.Limit - Object.Written then
         return
           (Result =>
              Errors.Make
                (Errors.Output_Limit_Exceeded,
                 (Destination => Streams.Offset (Object.Target.all),
                  Detail => Long_Long_Integer (Object.Limit),
                  others => <>)),
            Count => 0);
      end if;

      Outcome := Streams.Write (Object.Target.all, Buffer);
      Object.Written := Object.Written + Outcome.Count;
      return Outcome;
   end Write;

   overriding function Offset (Object : Bounded_Destination) return Destination_Offset is
     (Streams.Offset (Object.Target.all));

   overriding function Flush (Object : in out Bounded_Destination) return Errors.Error is
     (Streams.Flush (Object.Target.all));

   function Validate_Metadata
     (Encoded_Metadata : Metadata.Encode_Segment_Array;
      Encode_Limits : Limits.Limit_Set) return Results.Result
   is
      Total : Byte_Count := 0;
      Length : Byte_Count;
   begin
      if Encoded_Metadata'Length > Encode_Limits.Max_Metadata_Segments then
         return
           Results.Failure
             (Errors.Make
                (Errors.Metadata_Limit_Exceeded,
                 (Detail => Long_Long_Integer (Encoded_Metadata'Length), others => <>)));
      end if;

      for Segment of Encoded_Metadata loop
         if Segment.Payload = null then
            return Results.Failure (Errors.Internal_Invariant_Failed);
         end if;

         Length := Byte_Count (Segment.Payload'Length);
         if Length > Encode_Limits.Max_Metadata_Segment_Bytes
           or else Total > Encode_Limits.Max_Metadata_Bytes
           or else Length > Encode_Limits.Max_Metadata_Bytes - Total
         then
            return
              Results.Failure
                (Errors.Make
                   (Errors.Metadata_Limit_Exceeded,
                    (Marker => Segment.Marker, Detail => Long_Long_Integer (Length), others => <>)));
         end if;

         Total := Total + Length;
      end loop;

      return Results.Success;
   end Validate_Metadata;

   function Validate_Encode_Limits
     (Width : Image_Width;
      Height : Image_Height;
      Blocks : DCT_Block_Array;
      Encoded_Metadata : Metadata.Encode_Segment_Array;
      Encode_Limits : Limits.Limit_Set) return Results.Result
   is
      Coefficient_Bytes : Byte_Count;
   begin
      if Width > Encode_Limits.Max_Width or else Height > Encode_Limits.Max_Height then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif Pixel_Count (Width) * Pixel_Count (Height) > Encode_Limits.Max_Pixels then
         return Results.Failure (Errors.Output_Limit_Exceeded);
      end if;

      Coefficient_Bytes := Byte_Count (Blocks'Length) * 64 * 2;
      if Coefficient_Bytes > Encode_Limits.Max_Coefficient_Bytes then
         return Results.Failure (Errors.Output_Limit_Exceeded);
      end if;

      return Validate_Metadata (Encoded_Metadata, Encode_Limits);
   exception
      when Constraint_Error =>
         return Results.Failure (Errors.Output_Limit_Exceeded);
   end Validate_Encode_Limits;

   function Encode_Grayscale_Baseline
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Blocks : DCT_Block_Array;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Optimize_Huffman : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments;
      Encode_Limits : Limits.Limit_Set := Limits.Default_Limits) return Results.Result
   is
      Bounded : Bounded_Destination (Output'Access);
      Limit_Outcome : constant Results.Result :=
        Validate_Encode_Limits (Width, Height, Blocks, Encoded_Metadata, Encode_Limits);
   begin
      if not Results.Succeeded (Limit_Outcome) then
         return Limit_Outcome;
      elsif Width > 65_535 or else Height > 65_535 then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif Block_Count (Blocks'Length) /= Required_Blocks (Width, Height) then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif not Coefficients_Fit_Precision (Blocks, 8) then
         return Results.Failure (Errors.Coefficient_Invalid_Encoding);
      end if;

      Bounded.Limit := Encode_Limits.Max_Output_Bytes;
      return Jpeglib.Internal.Baseline_Encoder.Encode_Grayscale_Coefficients
        (Output => Bounded,
         Width => Width,
         Height => Height,
         Blocks => Blocks,
         Restart => Restart,
         Quality => Quality,
         Optimize_Huffman => Optimize_Huffman,
         Encoded_Metadata => Encoded_Metadata);
   exception
      when Constraint_Error =>
         return Results.Failure (Errors.Internal_Invariant_Failed);
   end Encode_Grayscale_Baseline;

   function Encode_Grayscale_Twelve_Bit
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Blocks : DCT_Block_Array;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Optimize_Huffman : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments;
      Encode_Limits : Limits.Limit_Set := Limits.Default_Limits) return Results.Result
   is
      Bounded : Bounded_Destination (Output'Access);
      Limit_Outcome : constant Results.Result :=
        Validate_Encode_Limits (Width, Height, Blocks, Encoded_Metadata, Encode_Limits);
   begin
      if not Results.Succeeded (Limit_Outcome) then
         return Limit_Outcome;
      elsif Width > 65_535 or else Height > 65_535 then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif Block_Count (Blocks'Length) /= Required_Blocks (Width, Height) then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif not Coefficients_Fit_Precision (Blocks, 12) then
         return Results.Failure (Errors.Coefficient_Invalid_Encoding);
      end if;

      Bounded.Limit := Encode_Limits.Max_Output_Bytes;
      return Jpeglib.Internal.Baseline_Encoder.Encode_Grayscale_Coefficients
        (Output => Bounded,
         Width => Width,
         Height => Height,
         Blocks => Blocks,
         Restart => Restart,
         Quality => Quality,
         Optimize_Huffman => Optimize_Huffman,
         Precision => 12,
         Encoded_Metadata => Encoded_Metadata);
   exception
      when Constraint_Error =>
         return Results.Failure (Errors.Internal_Invariant_Failed);
   end Encode_Grayscale_Twelve_Bit;

   function Encode_Grayscale_Progressive
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Blocks : DCT_Block_Array;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Refine : Boolean := False;
      Optimize_Huffman : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments;
      Encode_Limits : Limits.Limit_Set := Limits.Default_Limits) return Results.Result
   is
      Bounded : Bounded_Destination (Output'Access);
      Limit_Outcome : constant Results.Result :=
        Validate_Encode_Limits (Width, Height, Blocks, Encoded_Metadata, Encode_Limits);
   begin
      if not Results.Succeeded (Limit_Outcome) then
         return Limit_Outcome;
      elsif Width > 65_535 or else Height > 65_535 then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif Block_Count (Blocks'Length) /= Required_Blocks (Width, Height) then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif not Coefficients_Fit_Precision (Blocks, 8) then
         return Results.Failure (Errors.Coefficient_Invalid_Encoding);
      end if;

      Bounded.Limit := Encode_Limits.Max_Output_Bytes;
      return Jpeglib.Internal.Baseline_Encoder.Encode_Progressive_Grayscale_Coefficients
        (Output => Bounded,
         Width => Width,
         Height => Height,
         Blocks => Blocks,
         Restart => Restart,
         Quality => Quality,
         Refine => Refine,
         Optimize_Huffman => Optimize_Huffman,
         Encoded_Metadata => Encoded_Metadata);
   exception
      when Constraint_Error =>
         return Results.Failure (Errors.Internal_Invariant_Failed);
   end Encode_Grayscale_Progressive;

   function Encode_YCbCr_Baseline
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Blocks : DCT_Block_Array;
      Layouts : Component_Block_Layout_Array;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Optimize_Huffman : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments;
      Encode_Limits : Limits.Limit_Set := Limits.Default_Limits) return Results.Result
   is
      Bounded : Bounded_Destination (Output'Access);
      Limit_Outcome : constant Results.Result :=
        Validate_Encode_Limits (Width, Height, Blocks, Encoded_Metadata, Encode_Limits);
   begin
      if not Results.Succeeded (Limit_Outcome) then
         return Limit_Outcome;
      elsif Width > 65_535 or else Height > 65_535 then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif Layouts'Length /= 3 or else Layouts'First /= 1 then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif Total_Block_Count (Layouts) /= Block_Count (Blocks'Length) then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif not Coefficients_Fit_Precision (Blocks, 8) then
         return Results.Failure (Errors.Coefficient_Invalid_Encoding);
      end if;

      Bounded.Limit := Encode_Limits.Max_Output_Bytes;
      return Jpeglib.Internal.Baseline_Encoder.Encode_YCbCr_Coefficients
        (Output => Bounded,
         Width => Width,
         Height => Height,
         Blocks => Blocks,
         Layouts => Layouts,
         Restart => Restart,
         Quality => Quality,
         Optimize_Huffman => Optimize_Huffman,
         Encoded_Metadata => Encoded_Metadata);
   exception
      when Constraint_Error =>
         return Results.Failure (Errors.Internal_Invariant_Failed);
   end Encode_YCbCr_Baseline;

   function Encode_YCbCr_Twelve_Bit
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Blocks : DCT_Block_Array;
      Layouts : Component_Block_Layout_Array;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Optimize_Huffman : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments;
      Encode_Limits : Limits.Limit_Set := Limits.Default_Limits) return Results.Result
   is
      Bounded : Bounded_Destination (Output'Access);
      Limit_Outcome : constant Results.Result :=
        Validate_Encode_Limits (Width, Height, Blocks, Encoded_Metadata, Encode_Limits);
   begin
      if not Results.Succeeded (Limit_Outcome) then
         return Limit_Outcome;
      elsif Width > 65_535 or else Height > 65_535 then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif Layouts'Length /= 3 or else Layouts'First /= 1 then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif Total_Block_Count (Layouts) /= Block_Count (Blocks'Length) then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif not Coefficients_Fit_Precision (Blocks, 12) then
         return Results.Failure (Errors.Coefficient_Invalid_Encoding);
      end if;

      Bounded.Limit := Encode_Limits.Max_Output_Bytes;
      return Jpeglib.Internal.Baseline_Encoder.Encode_YCbCr_Coefficients
        (Output => Bounded,
         Width => Width,
         Height => Height,
         Blocks => Blocks,
         Layouts => Layouts,
         Restart => Restart,
         Quality => Quality,
         Optimize_Huffman => Optimize_Huffman,
         Precision => 12,
         Encoded_Metadata => Encoded_Metadata);
   exception
      when Constraint_Error =>
         return Results.Failure (Errors.Internal_Invariant_Failed);
   end Encode_YCbCr_Twelve_Bit;

   function Encode_CMYK_Twelve_Bit
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Blocks : DCT_Block_Array;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Optimize_Huffman : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments;
      Encode_Limits : Limits.Limit_Set := Limits.Default_Limits) return Results.Result
   is
      Bounded : Bounded_Destination (Output'Access);
      Limit_Outcome : constant Results.Result :=
        Validate_Encode_Limits (Width, Height, Blocks, Encoded_Metadata, Encode_Limits);
      Component_Blocks : constant Block_Count := Required_Blocks (Width, Height);
   begin
      if not Results.Succeeded (Limit_Outcome) then
         return Limit_Outcome;
      elsif Width > 65_535 or else Height > 65_535 then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif Block_Count (Blocks'Length) /= Component_Blocks * 4 then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif not Coefficients_Fit_Precision (Blocks, 12) then
         return Results.Failure (Errors.Coefficient_Invalid_Encoding);
      end if;

      Bounded.Limit := Encode_Limits.Max_Output_Bytes;
      return Jpeglib.Internal.Baseline_Encoder.Encode_CMYK_Coefficients
        (Output => Bounded,
         Width => Width,
         Height => Height,
         Blocks => Blocks,
         Restart => Restart,
         Quality => Quality,
         Optimize_Huffman => Optimize_Huffman,
         Precision => 12,
         Encoded_Metadata => Encoded_Metadata);
   exception
      when Constraint_Error =>
         return Results.Failure (Errors.Internal_Invariant_Failed);
   end Encode_CMYK_Twelve_Bit;

   function Encode_YCCK_Twelve_Bit
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Blocks : DCT_Block_Array;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Optimize_Huffman : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments;
      Encode_Limits : Limits.Limit_Set := Limits.Default_Limits) return Results.Result
   is
      Bounded : Bounded_Destination (Output'Access);
      Limit_Outcome : constant Results.Result :=
        Validate_Encode_Limits (Width, Height, Blocks, Encoded_Metadata, Encode_Limits);
      Component_Blocks : constant Block_Count := Required_Blocks (Width, Height);
   begin
      if not Results.Succeeded (Limit_Outcome) then
         return Limit_Outcome;
      elsif Width > 65_535 or else Height > 65_535 then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif Block_Count (Blocks'Length) /= Component_Blocks * 4 then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif not Coefficients_Fit_Precision (Blocks, 12) then
         return Results.Failure (Errors.Coefficient_Invalid_Encoding);
      end if;

      Bounded.Limit := Encode_Limits.Max_Output_Bytes;
      return Jpeglib.Internal.Baseline_Encoder.Encode_CMYK_Coefficients
        (Output => Bounded,
         Width => Width,
         Height => Height,
         Blocks => Blocks,
         Restart => Restart,
         Quality => Quality,
         Optimize_Huffman => Optimize_Huffman,
         Precision => 12,
         Adobe_YCCK => True,
         Encoded_Metadata => Encoded_Metadata);
   exception
      when Constraint_Error =>
         return Results.Failure (Errors.Internal_Invariant_Failed);
   end Encode_YCCK_Twelve_Bit;

   function Encode_YCbCr_Progressive
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Blocks : DCT_Block_Array;
      Layouts : Component_Block_Layout_Array;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Refine : Boolean := False;
      Optimize_Huffman : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments;
      Encode_Limits : Limits.Limit_Set := Limits.Default_Limits) return Results.Result
   is
      Bounded : Bounded_Destination (Output'Access);
      Limit_Outcome : constant Results.Result :=
        Validate_Encode_Limits (Width, Height, Blocks, Encoded_Metadata, Encode_Limits);
   begin
      if not Results.Succeeded (Limit_Outcome) then
         return Limit_Outcome;
      elsif Width > 65_535 or else Height > 65_535 then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif Layouts'Length /= 3 or else Layouts'First /= 1 then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif Total_Block_Count (Layouts) /= Block_Count (Blocks'Length) then
         return Results.Failure (Errors.Frame_Invalid_Definition);
      elsif not Coefficients_Fit_Precision (Blocks, 8) then
         return Results.Failure (Errors.Coefficient_Invalid_Encoding);
      end if;

      Bounded.Limit := Encode_Limits.Max_Output_Bytes;
      return Jpeglib.Internal.Baseline_Encoder.Encode_Progressive_YCbCr_Coefficients
        (Output => Bounded,
         Width => Width,
         Height => Height,
         Blocks => Blocks,
         Layouts => Layouts,
         Restart => Restart,
         Quality => Quality,
         Refine => Refine,
         Optimize_Huffman => Optimize_Huffman,
         Encoded_Metadata => Encoded_Metadata);
   exception
      when Constraint_Error =>
         return Results.Failure (Errors.Internal_Invariant_Failed);
   end Encode_YCbCr_Progressive;

end Jpeglib.Coefficients.Encoding;
