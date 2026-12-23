with Jpeglib.Limits;
with Jpeglib.Metadata;
with Jpeglib.Results;
with Jpeglib.Streams;

--  @summary
--  Writing a JPEG stream from quantised DCT coefficient blocks, without pixels.
--  @description
--  Each function writes a complete JPEG stream to Output: SOI, a JFIF APP0 segment, the caller's
--  metadata segments, DQT, DHT, SOF, a DRI segment when Restart is not 0, the scans and EOI. The
--  coefficients come from the caller, for example blocks a decoder produced and
--  Jpeglib.Coefficients.Transform_Image transformed, and are written as given: nothing is decoded,
--  dequantised or requantised. Quality only chooses the quantisation tables recorded in the DQT
--  segments (the T.81 Annex K tables with IJG quality scaling, values clamped to 1 .. 255; 50 leaves
--  them unchanged), so the blocks must have been quantised with those tables for the stream to
--  decode to the intended picture.
--
--  Blocks holds the components' block grids one after another, in component order, each in
--  row-major block order (see Jpeglib.Coefficients). Every coefficient must lie in
--  -32_767 .. 32_767. With the standard Annex K Huffman tables a DC difference needing more than
--  11 bits, or an AC coefficient needing more than 10, has no code and fails with
--  Huffman_Invalid_Definition; Optimize_Huffman builds tables from the symbols the blocks use
--  instead.
--
--  Width, Height, Blocks, Layouts and Encode_Limits are checked before anything is written; a
--  failure after that may leave a partial stream in Output.
package Jpeglib.Coefficients.Encoding is
   pragma Preelaborate;

   --  Write a baseline (SOF0, 8-bit) single-component grayscale JPEG from its coefficient blocks,
   --  in one sequential Huffman scan.
   --  @param Output Receives the JPEG stream; may hold a partial stream on failure.
   --  @param Width Picture width in pixels, written to SOF0; at most 65_535 and Encode_Limits.Max_Width.
   --  @param Height Picture height in pixels, written to SOF0; at most 65_535 and Encode_Limits.Max_Height.
   --  @param Blocks Exactly ceil (Width / 8) x ceil (Height / 8) blocks, ceil (Width / 8) a row, in row-major
   --  order.
   --  @param Restart Blocks (MCUs) between restart markers; 0 writes no DRI segment and no restart markers.
   --  @param Quality 1 .. 100; chooses the luminance quantisation table written to DQT. The blocks are not
   --  requantised.
   --  @param Optimize_Huffman True to write DC and AC Huffman tables built from the blocks' symbol counts
   --  instead of the Annex K luminance tables.
   --  @param Encoded_Metadata Segments written in order after the JFIF APP0 segment. A null payload fails
   --  with Internal_Invariant_Failed, a marker without a length field with Marker_Unexpected and a payload
   --  over 65_533 bytes with Segment_Invalid_Length.
   --  @param Encode_Limits Checked before writing: Max_Width, Max_Height, Max_Pixels (Width x Height) and
   --  Max_Coefficient_Bytes (128 bytes a block). Max_Output_Bytes is only required to be at least 4; it
   --  does not bound the stream written. The other limits are not used.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds its limit or 65_535;
   --  Output_Limit_Exceeded when Max_Pixels or Max_Coefficient_Bytes is exceeded, Max_Output_Bytes is
   --  below 4, Blocks has the wrong number of blocks, or Output accepts fewer bytes than written;
   --  Coefficient_Invalid_Encoding when a coefficient lies outside -32_767 .. 32_767;
   --  Huffman_Invalid_Definition when a value has no Huffman code; Marker_Unexpected or
   --  Segment_Invalid_Length for a bad metadata segment; the failure Output's Write reports; or
   --  Internal_Invariant_Failed for a null metadata payload or an unexpected Constraint_Error.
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
     with Pre => Quality <= 100;

   --  Write an extended sequential (SOF1, 12-bit) single-component grayscale JPEG from its coefficient
   --  blocks, in one sequential Huffman scan. As Encode_Grayscale_Baseline but for the frame header;
   --  the DQT tables are the same 8-bit tables.
   --  @param Output Receives the JPEG stream; may hold a partial stream on failure.
   --  @param Width Picture width in pixels, written to SOF1; at most 65_535 and Encode_Limits.Max_Width.
   --  @param Height Picture height in pixels, written to SOF1; at most 65_535 and Encode_Limits.Max_Height.
   --  @param Blocks Exactly ceil (Width / 8) x ceil (Height / 8) blocks, ceil (Width / 8) a row, in row-major
   --  order.
   --  @param Restart Blocks (MCUs) between restart markers; 0 writes no DRI segment and no restart markers.
   --  @param Quality 1 .. 100; chooses the luminance quantisation table written to DQT. The blocks are not
   --  requantised.
   --  @param Optimize_Huffman True to write DC and AC Huffman tables built from the blocks' symbol counts
   --  instead of the Annex K luminance tables, which lack codes for the larger 12-bit values.
   --  @param Encoded_Metadata Segments written in order after the JFIF APP0 segment. A null payload fails
   --  with Internal_Invariant_Failed, a marker without a length field with Marker_Unexpected and a payload
   --  over 65_533 bytes with Segment_Invalid_Length.
   --  @param Encode_Limits Checked before writing: Max_Width, Max_Height, Max_Pixels (Width x Height) and
   --  Max_Coefficient_Bytes (128 bytes a block). Max_Output_Bytes is only required to be at least 4; it
   --  does not bound the stream written. The other limits are not used.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds its limit or 65_535;
   --  Output_Limit_Exceeded when Max_Pixels or Max_Coefficient_Bytes is exceeded, Max_Output_Bytes is
   --  below 4, Blocks has the wrong number of blocks, or Output accepts fewer bytes than written;
   --  Coefficient_Invalid_Encoding when a coefficient lies outside -32_767 .. 32_767;
   --  Huffman_Invalid_Definition when a value has no Huffman code; Marker_Unexpected or
   --  Segment_Invalid_Length for a bad metadata segment; the failure Output's Write reports; or
   --  Internal_Invariant_Failed for a null metadata payload or an unexpected Constraint_Error.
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
     with Pre => Quality <= 100;

   --  Write a progressive (SOF2, 8-bit) single-component grayscale JPEG from its coefficient blocks,
   --  using Huffman coding and spectral selection: a DC scan, then an AC scan of coefficients 1 .. 63.
   --  @param Output Receives the JPEG stream; may hold a partial stream on failure.
   --  @param Width Picture width in pixels, written to SOF2; at most 65_535 and Encode_Limits.Max_Width.
   --  @param Height Picture height in pixels, written to SOF2; at most 65_535 and Encode_Limits.Max_Height.
   --  @param Blocks Exactly ceil (Width / 8) x ceil (Height / 8) blocks, ceil (Width / 8) a row, in row-major
   --  order.
   --  @param Restart Blocks between restart markers within each scan; 0 writes no DRI segment and no
   --  restart markers.
   --  @param Quality 1 .. 100; chooses the luminance quantisation table written to DQT. The blocks are not
   --  requantised.
   --  @param Refine False for the two scans at full precision. True to add successive approximation: the
   --  DC and AC scans first drop the two low bits (Al = 2), then two DC and AC refinement passes (Al = 1,
   --  then 0) restore them, six scans in all.
   --  @param Optimize_Huffman True to write DC and AC Huffman tables built from the blocks' symbol counts
   --  instead of the Annex K luminance tables, refinement scans included.
   --  @param Encoded_Metadata Segments written in order after the JFIF APP0 segment. A null payload fails
   --  with Internal_Invariant_Failed, a marker without a length field with Marker_Unexpected and a payload
   --  over 65_533 bytes with Segment_Invalid_Length.
   --  @param Encode_Limits Checked before writing: Max_Width, Max_Height, Max_Pixels (Width x Height) and
   --  Max_Coefficient_Bytes (128 bytes a block). Max_Output_Bytes is only required to be at least 4; it
   --  does not bound the stream written. The other limits are not used.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds its limit or 65_535;
   --  Output_Limit_Exceeded when Max_Pixels or Max_Coefficient_Bytes is exceeded, Max_Output_Bytes is
   --  below 4, Blocks has the wrong number of blocks, or Output accepts fewer bytes than written;
   --  Coefficient_Invalid_Encoding when a coefficient lies outside -32_767 .. 32_767;
   --  Huffman_Invalid_Definition when a value has no Huffman code; Marker_Unexpected or
   --  Segment_Invalid_Length for a bad metadata segment; the failure Output's Write reports; or
   --  Internal_Invariant_Failed for a null metadata payload or an unexpected Constraint_Error.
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
     with Pre => Quality <= 100;

   --  Write a baseline (SOF0, 8-bit) three-component YCbCr JPEG from its coefficient blocks, in one
   --  interleaved sequential Huffman scan. Y uses quantisation and Huffman tables 0, Cb and Cr tables 1.
   --  @param Output Receives the JPEG stream; may hold a partial stream on failure.
   --  @param Width Picture width in pixels, written to SOF0; at most 65_535 and Encode_Limits.Max_Width.
   --  @param Height Picture height in pixels, written to SOF0; at most 65_535 and Encode_Limits.Max_Height.
   --  @param Blocks The Y, Cb and Cr grids that Layouts describes, in that order; exactly
   --  Total_Block_Count (Layouts) blocks.
   --  @param Layouts The Y, Cb and Cr block grids, indexed 1 .. 3. Cb and Cr must be equal and non-empty,
   --  and Y's grid 1, 2 or 4 times as wide and 1 or 2 times as tall as theirs; those ratios become Y's
   --  sampling factors, chroma being 1 x 1. Each chroma block is one MCU, so the chroma grid must be
   --  the image's MCU grid for Width and Height; that is not checked.
   --  @param Restart MCUs between restart markers; 0 writes no DRI segment and no restart markers.
   --  @param Quality 1 .. 100; chooses the luminance and chrominance quantisation tables written to DQT.
   --  The blocks are not requantised.
   --  @param Optimize_Huffman True to write luminance and chrominance Huffman tables built from the
   --  blocks' symbol counts instead of the Annex K tables.
   --  @param Encoded_Metadata Segments written in order after the JFIF APP0 segment. A null payload fails
   --  with Internal_Invariant_Failed, a marker without a length field with Marker_Unexpected and a payload
   --  over 65_533 bytes with Segment_Invalid_Length.
   --  @param Encode_Limits Checked before writing: Max_Width, Max_Height, Max_Pixels (Width x Height) and
   --  Max_Coefficient_Bytes (128 bytes a block). Max_Output_Bytes is only required to be at least 4; it
   --  does not bound the stream written. The other limits are not used.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds its limit or 65_535, or
   --  Layouts breaks the rules above; Output_Limit_Exceeded when Max_Pixels or Max_Coefficient_Bytes is
   --  exceeded, Max_Output_Bytes is below 4, Blocks does not hold Total_Block_Count (Layouts) blocks, or
   --  Output accepts fewer bytes than written; Coefficient_Invalid_Encoding when a coefficient lies
   --  outside -32_767 .. 32_767; Huffman_Invalid_Definition when a value has no Huffman code;
   --  Marker_Unexpected or Segment_Invalid_Length for a bad metadata segment; the failure Output's
   --  Write reports; or Internal_Invariant_Failed for a null metadata payload or an unexpected
   --  Constraint_Error.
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
     with Pre => Quality <= 100;

   --  Write an extended sequential (SOF1, 12-bit) three-component YCbCr JPEG from its coefficient
   --  blocks, in one interleaved sequential Huffman scan. As Encode_YCbCr_Baseline but for the frame
   --  header; the DQT tables are the same 8-bit tables.
   --  @param Output Receives the JPEG stream; may hold a partial stream on failure.
   --  @param Width Picture width in pixels, written to SOF1; at most 65_535 and Encode_Limits.Max_Width.
   --  @param Height Picture height in pixels, written to SOF1; at most 65_535 and Encode_Limits.Max_Height.
   --  @param Blocks The Y, Cb and Cr grids that Layouts describes, in that order; exactly
   --  Total_Block_Count (Layouts) blocks.
   --  @param Layouts The Y, Cb and Cr block grids, indexed 1 .. 3. Cb and Cr must be equal and non-empty,
   --  and Y's grid 1, 2 or 4 times as wide and 1 or 2 times as tall as theirs; those ratios become Y's
   --  sampling factors, chroma being 1 x 1. Each chroma block is one MCU, so the chroma grid must be
   --  the image's MCU grid for Width and Height; that is not checked.
   --  @param Restart MCUs between restart markers; 0 writes no DRI segment and no restart markers.
   --  @param Quality 1 .. 100; chooses the luminance and chrominance quantisation tables written to DQT.
   --  The blocks are not requantised.
   --  @param Optimize_Huffman True to write luminance and chrominance Huffman tables built from the
   --  blocks' symbol counts instead of the Annex K tables, which lack codes for the larger 12-bit values.
   --  @param Encoded_Metadata Segments written in order after the JFIF APP0 segment. A null payload fails
   --  with Internal_Invariant_Failed, a marker without a length field with Marker_Unexpected and a payload
   --  over 65_533 bytes with Segment_Invalid_Length.
   --  @param Encode_Limits Checked before writing: Max_Width, Max_Height, Max_Pixels (Width x Height) and
   --  Max_Coefficient_Bytes (128 bytes a block). Max_Output_Bytes is only required to be at least 4; it
   --  does not bound the stream written. The other limits are not used.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds its limit or 65_535, or
   --  Layouts breaks the rules above; Output_Limit_Exceeded when Max_Pixels or Max_Coefficient_Bytes is
   --  exceeded, Max_Output_Bytes is below 4, Blocks does not hold Total_Block_Count (Layouts) blocks, or
   --  Output accepts fewer bytes than written; Coefficient_Invalid_Encoding when a coefficient lies
   --  outside -32_767 .. 32_767; Huffman_Invalid_Definition when a value has no Huffman code;
   --  Marker_Unexpected or Segment_Invalid_Length for a bad metadata segment; the failure Output's
   --  Write reports; or Internal_Invariant_Failed for a null metadata payload or an unexpected
   --  Constraint_Error.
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
     with Pre => Quality <= 100;

   --  Write an extended sequential (SOF1, 12-bit) four-component CMYK JPEG from its coefficient
   --  blocks, in one interleaved sequential Huffman scan with no subsampling. All four components
   --  use quantisation table 0 and the luminance Huffman tables; no Adobe APP14 segment is written.
   --  @param Output Receives the JPEG stream; may hold a partial stream on failure.
   --  @param Width Picture width in pixels, written to SOF1; at most 65_535 and Encode_Limits.Max_Width.
   --  @param Height Picture height in pixels, written to SOF1; at most 65_535 and Encode_Limits.Max_Height.
   --  @param Blocks The C, M, Y and K grids in that order, each ceil (Width / 8) x ceil (Height / 8)
   --  blocks in row-major order; exactly four times that many blocks.
   --  @param Restart MCUs (one block of each component) between restart markers; 0 writes no DRI segment
   --  and no restart markers.
   --  @param Quality 1 .. 100; chooses the luminance quantisation table written to DQT. The blocks are not
   --  requantised.
   --  @param Optimize_Huffman True to write one DC and one AC Huffman table built from all four
   --  components' symbol counts instead of the Annex K luminance tables.
   --  @param Encoded_Metadata Segments written in order after the JFIF APP0 segment. A null payload fails
   --  with Internal_Invariant_Failed, a marker without a length field with Marker_Unexpected and a payload
   --  over 65_533 bytes with Segment_Invalid_Length.
   --  @param Encode_Limits Checked before writing: Max_Width, Max_Height, Max_Pixels (Width x Height) and
   --  Max_Coefficient_Bytes (128 bytes a block). Max_Output_Bytes is only required to be at least 4; it
   --  does not bound the stream written. The other limits are not used.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds its limit or 65_535;
   --  Output_Limit_Exceeded when Max_Pixels or Max_Coefficient_Bytes is exceeded, Max_Output_Bytes is
   --  below 4, Blocks has the wrong number of blocks, or Output accepts fewer bytes than written;
   --  Coefficient_Invalid_Encoding when a coefficient lies outside -32_767 .. 32_767;
   --  Huffman_Invalid_Definition when a value has no Huffman code; Marker_Unexpected or
   --  Segment_Invalid_Length for a bad metadata segment; the failure Output's Write reports; or
   --  Internal_Invariant_Failed for a null metadata payload or an unexpected Constraint_Error.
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
     with Pre => Quality <= 100;

   --  Write an extended sequential (SOF1, 12-bit) four-component YCCK JPEG from its coefficient
   --  blocks: as Encode_CMYK_Twelve_Bit, with an Adobe APP14 segment (transform 2) after the
   --  metadata segments so that decoders treat the components as YCCK. The blocks must already hold
   --  the YCCK components; nothing is converted.
   --  @param Output Receives the JPEG stream; may hold a partial stream on failure.
   --  @param Width Picture width in pixels, written to SOF1; at most 65_535 and Encode_Limits.Max_Width.
   --  @param Height Picture height in pixels, written to SOF1; at most 65_535 and Encode_Limits.Max_Height.
   --  @param Blocks The Y, Cb, Cr and K grids in that order, each ceil (Width / 8) x ceil (Height / 8)
   --  blocks in row-major order; exactly four times that many blocks.
   --  @param Restart MCUs (one block of each component) between restart markers; 0 writes no DRI segment
   --  and no restart markers.
   --  @param Quality 1 .. 100; chooses the luminance quantisation table written to DQT. The blocks are not
   --  requantised.
   --  @param Optimize_Huffman True to write one DC and one AC Huffman table built from all four
   --  components' symbol counts instead of the Annex K luminance tables.
   --  @param Encoded_Metadata Segments written in order after the JFIF APP0 segment. A null payload fails
   --  with Internal_Invariant_Failed, a marker without a length field with Marker_Unexpected and a payload
   --  over 65_533 bytes with Segment_Invalid_Length.
   --  @param Encode_Limits Checked before writing: Max_Width, Max_Height, Max_Pixels (Width x Height) and
   --  Max_Coefficient_Bytes (128 bytes a block). Max_Output_Bytes is only required to be at least 4; it
   --  does not bound the stream written. The other limits are not used.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds its limit or 65_535;
   --  Output_Limit_Exceeded when Max_Pixels or Max_Coefficient_Bytes is exceeded, Max_Output_Bytes is
   --  below 4, Blocks has the wrong number of blocks, or Output accepts fewer bytes than written;
   --  Coefficient_Invalid_Encoding when a coefficient lies outside -32_767 .. 32_767;
   --  Huffman_Invalid_Definition when a value has no Huffman code; Marker_Unexpected or
   --  Segment_Invalid_Length for a bad metadata segment; the failure Output's Write reports; or
   --  Internal_Invariant_Failed for a null metadata payload or an unexpected Constraint_Error.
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
     with Pre => Quality <= 100;

   --  Write a progressive (SOF2, 8-bit) three-component YCbCr JPEG from its coefficient blocks, using
   --  Huffman coding and spectral selection: one interleaved DC scan of all three components, then one
   --  AC scan (coefficients 1 .. 63) of each component. Y uses quantisation and Huffman tables 0, Cb and
   --  Cr tables 1. The AC scans code every block of each grid in Layouts.
   --  @param Output Receives the JPEG stream; may hold a partial stream on failure.
   --  @param Width Picture width in pixels, written to SOF2; at most 65_535 and Encode_Limits.Max_Width.
   --  @param Height Picture height in pixels, written to SOF2; at most 65_535 and Encode_Limits.Max_Height.
   --  @param Blocks The Y, Cb and Cr grids that Layouts describes, in that order; exactly
   --  Total_Block_Count (Layouts) blocks.
   --  @param Layouts The Y, Cb and Cr block grids, indexed 1 .. 3. Cb and Cr must be equal and non-empty,
   --  and Y's grid 1, 2 or 4 times as wide and 1 or 2 times as tall as theirs; those ratios become Y's
   --  sampling factors, chroma being 1 x 1. Each chroma block is one MCU of the DC scan, so the chroma
   --  grid must be the image's MCU grid for Width and Height; that is not checked. Each AC scan and
   --  each DC refinement scan codes only the blocks a component's samples reach (T.81 A.2.2), not the
   --  MCU padding of the grids; grids too small for Width and Height fail with Frame_Invalid_Definition.
   --  @param Restart MCUs of the DC scan, or blocks of an AC scan, between restart markers within each
   --  scan; 0 writes no DRI segment and no restart markers.
   --  @param Quality 1 .. 100; chooses the luminance and chrominance quantisation tables written to DQT.
   --  The blocks are not requantised.
   --  @param Refine False for the four scans at full precision. True to add successive approximation:
   --  those scans first drop the two low bits (Al = 2), then two passes (Al = 1, then 0) each write a DC
   --  refinement scan and an AC refinement scan per component, sixteen scans in all.
   --  @param Optimize_Huffman True to write luminance and chrominance Huffman tables built from the
   --  blocks' symbol counts instead of the Annex K tables, refinement scans included.
   --  @param Encoded_Metadata Segments written in order after the JFIF APP0 segment. A null payload fails
   --  with Internal_Invariant_Failed, a marker without a length field with Marker_Unexpected and a payload
   --  over 65_533 bytes with Segment_Invalid_Length.
   --  @param Encode_Limits Checked before writing: Max_Width, Max_Height, Max_Pixels (Width x Height) and
   --  Max_Coefficient_Bytes (128 bytes a block). Max_Output_Bytes is only required to be at least 4; it
   --  does not bound the stream written. The other limits are not used.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds its limit or 65_535, or
   --  Layouts breaks the rules above; Output_Limit_Exceeded when Max_Pixels or Max_Coefficient_Bytes is
   --  exceeded, Max_Output_Bytes is below 4, Blocks does not hold Total_Block_Count (Layouts) blocks, or
   --  Output accepts fewer bytes than written; Coefficient_Invalid_Encoding when a coefficient lies
   --  outside -32_767 .. 32_767; Huffman_Invalid_Definition when a value has no Huffman code;
   --  Marker_Unexpected or Segment_Invalid_Length for a bad metadata segment; the failure Output's
   --  Write reports; or Internal_Invariant_Failed for a null metadata payload or an unexpected
   --  Constraint_Error.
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
     with Pre => Quality <= 100;
end Jpeglib.Coefficients.Encoding;
