with Jpeglib.Limits;
with Jpeglib.Metadata;
with Jpeglib.Results;
with Jpeglib.Streams;

--  @summary
--  Writing a JPEG stream from quantised DCT coefficient blocks, without pixels.
--  @description
--  Each function writes a complete JPEG stream to Output: SOI, the application header (a JFIF APP0
--  segment for grayscale and YCbCr, an Adobe APP14 segment with transform 0 for CMYK and transform 2
--  for YCCK, as libjpeg writes them), the caller's metadata segments, DQT, DHT, SOF, a DRI segment when
--  Restart is not 0, the scans and EOI. The coefficients come from the caller, for example blocks a
--  decoder produced and Jpeglib.Coefficients.Transform_Image transformed, and are written as given:
--  nothing is decoded, dequantised or requantised. Quality only chooses the quantisation tables
--  recorded in the DQT segments (the T.81 Annex K tables with IJG quality scaling, values clamped to
--  1 .. 255; 50 leaves them unchanged), so the blocks must have been quantised with those tables for
--  the stream to decode to the intended picture.
--
--  Blocks holds the components' block grids one after another, in component order, each in
--  row-major block order (see Jpeglib.Coefficients). T.81 F.1.2.1 and F.1.2.2 limit DC difference
--  categories to 0 .. 11 and AC categories to 1 .. 10 for 8-bit samples, and to 0 .. 15 and 1 .. 14
--  for 12-bit samples, so every DC coefficient must lie in -1_024 .. 1_023 (8-bit) or
--  -16_384 .. 16_383 (12-bit), which keeps each DC difference within its categories, and every AC
--  coefficient in -1_023 .. 1_023 (8-bit) or -16_383 .. 16_383 (12-bit). With the standard Annex K
--  Huffman tables a 12-bit DC difference needing more than 11 bits, or an AC coefficient needing
--  more than 10, has no code and fails with Huffman_Invalid_Definition; Optimize_Huffman builds
--  tables from the symbols the blocks use instead.
--
--  Width, Height, Blocks, Layouts, the coefficient ranges, Encoded_Metadata and Encode_Limits are
--  checked before anything is written; a failure after that may leave a partial stream in Output.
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
   --  @param Encoded_Metadata Segments written in order after the application header segment. A null
   --  payload fails with Internal_Invariant_Failed, a marker without a length field with
   --  Marker_Unexpected and a payload over 65_533 bytes with Segment_Invalid_Length; more than
   --  Encode_Limits.Max_Metadata_Segments segments, a payload over Max_Metadata_Segment_Bytes or payloads
   --  over Max_Metadata_Bytes in all fail with Metadata_Limit_Exceeded before anything is written.
   --  @param Encode_Limits Checked before writing: Max_Width, Max_Height, Max_Pixels (Width x Height),
   --  Max_Coefficient_Bytes (128 bytes a block) and the metadata limits. Max_Output_Bytes bounds the
   --  stream written: a write that would pass it fails with Output_Limit_Exceeded. The other limits are
   --  not used.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds its limit or 65_535;
   --  Frame_Invalid_Definition also when Blocks has the wrong number of blocks; Output_Limit_Exceeded
   --  when Max_Pixels or Max_Coefficient_Bytes is exceeded, the stream would pass Max_Output_Bytes, or
   --  Output accepts fewer bytes than written; Metadata_Limit_Exceeded when a metadata limit is
   --  exceeded; Coefficient_Invalid_Encoding when a coefficient lies outside the range the precision
   --  allows (see the package description); Huffman_Invalid_Definition when a value has no Huffman
   --  code; Marker_Unexpected or Segment_Invalid_Length for a bad metadata segment; the failure
   --  Output's Write reports; or Internal_Invariant_Failed for a null metadata payload or an unexpected
   --  Constraint_Error.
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
   --  @param Encoded_Metadata Segments written in order after the application header segment. A null
   --  payload fails with Internal_Invariant_Failed, a marker without a length field with
   --  Marker_Unexpected and a payload over 65_533 bytes with Segment_Invalid_Length; more than
   --  Encode_Limits.Max_Metadata_Segments segments, a payload over Max_Metadata_Segment_Bytes or payloads
   --  over Max_Metadata_Bytes in all fail with Metadata_Limit_Exceeded before anything is written.
   --  @param Encode_Limits Checked before writing: Max_Width, Max_Height, Max_Pixels (Width x Height),
   --  Max_Coefficient_Bytes (128 bytes a block) and the metadata limits. Max_Output_Bytes bounds the
   --  stream written: a write that would pass it fails with Output_Limit_Exceeded. The other limits are
   --  not used.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds its limit or 65_535;
   --  Frame_Invalid_Definition also when Blocks has the wrong number of blocks; Output_Limit_Exceeded
   --  when Max_Pixels or Max_Coefficient_Bytes is exceeded, the stream would pass Max_Output_Bytes, or
   --  Output accepts fewer bytes than written; Metadata_Limit_Exceeded when a metadata limit is
   --  exceeded; Coefficient_Invalid_Encoding when a coefficient lies outside the range the precision
   --  allows (see the package description); Huffman_Invalid_Definition when a value has no Huffman
   --  code; Marker_Unexpected or Segment_Invalid_Length for a bad metadata segment; the failure
   --  Output's Write reports; or Internal_Invariant_Failed for a null metadata payload or an unexpected
   --  Constraint_Error.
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
   --  @param Encoded_Metadata Segments written in order after the application header segment. A null
   --  payload fails with Internal_Invariant_Failed, a marker without a length field with
   --  Marker_Unexpected and a payload over 65_533 bytes with Segment_Invalid_Length; more than
   --  Encode_Limits.Max_Metadata_Segments segments, a payload over Max_Metadata_Segment_Bytes or payloads
   --  over Max_Metadata_Bytes in all fail with Metadata_Limit_Exceeded before anything is written.
   --  @param Encode_Limits Checked before writing: Max_Width, Max_Height, Max_Pixels (Width x Height),
   --  Max_Coefficient_Bytes (128 bytes a block) and the metadata limits. Max_Output_Bytes bounds the
   --  stream written: a write that would pass it fails with Output_Limit_Exceeded. The other limits are
   --  not used.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds its limit or 65_535;
   --  Frame_Invalid_Definition also when Blocks has the wrong number of blocks; Output_Limit_Exceeded
   --  when Max_Pixels or Max_Coefficient_Bytes is exceeded, the stream would pass Max_Output_Bytes, or
   --  Output accepts fewer bytes than written; Metadata_Limit_Exceeded when a metadata limit is
   --  exceeded; Coefficient_Invalid_Encoding when a coefficient lies outside the range the precision
   --  allows (see the package description); Huffman_Invalid_Definition when a value has no Huffman
   --  code; Marker_Unexpected or Segment_Invalid_Length for a bad metadata segment; the failure
   --  Output's Write reports; or Internal_Invariant_Failed for a null metadata payload or an unexpected
   --  Constraint_Error.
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
   --  the image's MCU grid for Width and Height (T.81 A.2.4): ceil (Width / (8 x H)) by
   --  ceil (Height / (8 x V)) blocks, H and V Y's sampling factors.
   --  @param Restart MCUs between restart markers; 0 writes no DRI segment and no restart markers.
   --  @param Quality 1 .. 100; chooses the luminance and chrominance quantisation tables written to DQT.
   --  The blocks are not requantised.
   --  @param Optimize_Huffman True to write luminance and chrominance Huffman tables built from the
   --  blocks' symbol counts instead of the Annex K tables.
   --  @param Encoded_Metadata Segments written in order after the application header segment. A null
   --  payload fails with Internal_Invariant_Failed, a marker without a length field with
   --  Marker_Unexpected and a payload over 65_533 bytes with Segment_Invalid_Length; more than
   --  Encode_Limits.Max_Metadata_Segments segments, a payload over Max_Metadata_Segment_Bytes or payloads
   --  over Max_Metadata_Bytes in all fail with Metadata_Limit_Exceeded before anything is written.
   --  @param Encode_Limits Checked before writing: Max_Width, Max_Height, Max_Pixels (Width x Height),
   --  Max_Coefficient_Bytes (128 bytes a block) and the metadata limits. Max_Output_Bytes bounds the
   --  stream written: a write that would pass it fails with Output_Limit_Exceeded. The other limits are
   --  not used.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds its limit or 65_535, or
   --  Layouts breaks the rules above, or Blocks does not hold Total_Block_Count (Layouts) blocks;
   --  Output_Limit_Exceeded when Max_Pixels or Max_Coefficient_Bytes is exceeded, the stream would pass
   --  Max_Output_Bytes, or Output accepts fewer bytes than written; Metadata_Limit_Exceeded when a
   --  metadata limit is exceeded; Coefficient_Invalid_Encoding when a coefficient lies outside the
   --  range the precision allows (see the package description); Huffman_Invalid_Definition when a
   --  value has no Huffman code; Marker_Unexpected or Segment_Invalid_Length for a bad metadata
   --  segment; the failure Output's Write reports; or Internal_Invariant_Failed for a null metadata
   --  payload or an unexpected Constraint_Error.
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
   --  the image's MCU grid for Width and Height (T.81 A.2.4): ceil (Width / (8 x H)) by
   --  ceil (Height / (8 x V)) blocks, H and V Y's sampling factors.
   --  @param Restart MCUs between restart markers; 0 writes no DRI segment and no restart markers.
   --  @param Quality 1 .. 100; chooses the luminance and chrominance quantisation tables written to DQT.
   --  The blocks are not requantised.
   --  @param Optimize_Huffman True to write luminance and chrominance Huffman tables built from the
   --  blocks' symbol counts instead of the Annex K tables, which lack codes for the larger 12-bit values.
   --  @param Encoded_Metadata Segments written in order after the application header segment. A null
   --  payload fails with Internal_Invariant_Failed, a marker without a length field with
   --  Marker_Unexpected and a payload over 65_533 bytes with Segment_Invalid_Length; more than
   --  Encode_Limits.Max_Metadata_Segments segments, a payload over Max_Metadata_Segment_Bytes or payloads
   --  over Max_Metadata_Bytes in all fail with Metadata_Limit_Exceeded before anything is written.
   --  @param Encode_Limits Checked before writing: Max_Width, Max_Height, Max_Pixels (Width x Height),
   --  Max_Coefficient_Bytes (128 bytes a block) and the metadata limits. Max_Output_Bytes bounds the
   --  stream written: a write that would pass it fails with Output_Limit_Exceeded. The other limits are
   --  not used.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds its limit or 65_535, or
   --  Layouts breaks the rules above, or Blocks does not hold Total_Block_Count (Layouts) blocks;
   --  Output_Limit_Exceeded when Max_Pixels or Max_Coefficient_Bytes is exceeded, the stream would pass
   --  Max_Output_Bytes, or Output accepts fewer bytes than written; Metadata_Limit_Exceeded when a
   --  metadata limit is exceeded; Coefficient_Invalid_Encoding when a coefficient lies outside the
   --  range the precision allows (see the package description); Huffman_Invalid_Definition when a
   --  value has no Huffman code; Marker_Unexpected or Segment_Invalid_Length for a bad metadata
   --  segment; the failure Output's Write reports; or Internal_Invariant_Failed for a null metadata
   --  payload or an unexpected Constraint_Error.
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
   --  use quantisation table 0 and the luminance Huffman tables; an Adobe APP14 segment with transform 0
   --  follows SOI so that decoders treat the components as CMYK.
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
   --  @param Encoded_Metadata Segments written in order after the application header segment. A null
   --  payload fails with Internal_Invariant_Failed, a marker without a length field with
   --  Marker_Unexpected and a payload over 65_533 bytes with Segment_Invalid_Length; more than
   --  Encode_Limits.Max_Metadata_Segments segments, a payload over Max_Metadata_Segment_Bytes or payloads
   --  over Max_Metadata_Bytes in all fail with Metadata_Limit_Exceeded before anything is written.
   --  @param Encode_Limits Checked before writing: Max_Width, Max_Height, Max_Pixels (Width x Height),
   --  Max_Coefficient_Bytes (128 bytes a block) and the metadata limits. Max_Output_Bytes bounds the
   --  stream written: a write that would pass it fails with Output_Limit_Exceeded. The other limits are
   --  not used.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds its limit or 65_535;
   --  Frame_Invalid_Definition also when Blocks has the wrong number of blocks; Output_Limit_Exceeded
   --  when Max_Pixels or Max_Coefficient_Bytes is exceeded, the stream would pass Max_Output_Bytes, or
   --  Output accepts fewer bytes than written; Metadata_Limit_Exceeded when a metadata limit is
   --  exceeded; Coefficient_Invalid_Encoding when a coefficient lies outside the range the precision
   --  allows (see the package description); Huffman_Invalid_Definition when a value has no Huffman
   --  code; Marker_Unexpected or Segment_Invalid_Length for a bad metadata segment; the failure
   --  Output's Write reports; or Internal_Invariant_Failed for a null metadata payload or an unexpected
   --  Constraint_Error.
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
   --  blocks: as Encode_CMYK_Twelve_Bit, with an Adobe APP14 segment (transform 2) after SOI so that
   --  decoders treat the components as YCCK. The blocks must already hold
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
   --  @param Encoded_Metadata Segments written in order after the application header segment. A null
   --  payload fails with Internal_Invariant_Failed, a marker without a length field with
   --  Marker_Unexpected and a payload over 65_533 bytes with Segment_Invalid_Length; more than
   --  Encode_Limits.Max_Metadata_Segments segments, a payload over Max_Metadata_Segment_Bytes or payloads
   --  over Max_Metadata_Bytes in all fail with Metadata_Limit_Exceeded before anything is written.
   --  @param Encode_Limits Checked before writing: Max_Width, Max_Height, Max_Pixels (Width x Height),
   --  Max_Coefficient_Bytes (128 bytes a block) and the metadata limits. Max_Output_Bytes bounds the
   --  stream written: a write that would pass it fails with Output_Limit_Exceeded. The other limits are
   --  not used.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds its limit or 65_535;
   --  Frame_Invalid_Definition also when Blocks has the wrong number of blocks; Output_Limit_Exceeded
   --  when Max_Pixels or Max_Coefficient_Bytes is exceeded, the stream would pass Max_Output_Bytes, or
   --  Output accepts fewer bytes than written; Metadata_Limit_Exceeded when a metadata limit is
   --  exceeded; Coefficient_Invalid_Encoding when a coefficient lies outside the range the precision
   --  allows (see the package description); Huffman_Invalid_Definition when a value has no Huffman
   --  code; Marker_Unexpected or Segment_Invalid_Length for a bad metadata segment; the failure
   --  Output's Write reports; or Internal_Invariant_Failed for a null metadata payload or an unexpected
   --  Constraint_Error.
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
    --  grid must be the image's MCU grid for Width and Height (T.81 A.2.4): ceil (Width / (8 x H)) by
    --  ceil (Height / (8 x V)) blocks, H and V Y's sampling factors. Each AC scan and each DC
    --  refinement scan codes only the blocks a component's samples reach (T.81 A.2.2), not the MCU
    --  padding of the grids.
   --  @param Restart MCUs of the DC scan, or blocks of an AC scan, between restart markers within each
   --  scan; 0 writes no DRI segment and no restart markers.
   --  @param Quality 1 .. 100; chooses the luminance and chrominance quantisation tables written to DQT.
   --  The blocks are not requantised.
   --  @param Refine False for the four scans at full precision. True to add successive approximation:
   --  those scans first drop the two low bits (Al = 2), then two passes (Al = 1, then 0) each write a DC
   --  refinement scan and an AC refinement scan per component, sixteen scans in all.
   --  @param Optimize_Huffman True to write luminance and chrominance Huffman tables built from the
   --  blocks' symbol counts instead of the Annex K tables, refinement scans included.
   --  @param Encoded_Metadata Segments written in order after the application header segment. A null
   --  payload fails with Internal_Invariant_Failed, a marker without a length field with
   --  Marker_Unexpected and a payload over 65_533 bytes with Segment_Invalid_Length; more than
   --  Encode_Limits.Max_Metadata_Segments segments, a payload over Max_Metadata_Segment_Bytes or payloads
   --  over Max_Metadata_Bytes in all fail with Metadata_Limit_Exceeded before anything is written.
   --  @param Encode_Limits Checked before writing: Max_Width, Max_Height, Max_Pixels (Width x Height),
   --  Max_Coefficient_Bytes (128 bytes a block) and the metadata limits. Max_Output_Bytes bounds the
   --  stream written: a write that would pass it fails with Output_Limit_Exceeded. The other limits are
   --  not used.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds its limit or 65_535, or
   --  Layouts breaks the rules above, or Blocks does not hold Total_Block_Count (Layouts) blocks;
   --  Output_Limit_Exceeded when Max_Pixels or Max_Coefficient_Bytes is exceeded, the stream would pass
   --  Max_Output_Bytes, or Output accepts fewer bytes than written; Metadata_Limit_Exceeded when a
   --  metadata limit is exceeded; Coefficient_Invalid_Encoding when a coefficient lies outside the
   --  range the precision allows (see the package description); Huffman_Invalid_Definition when a
   --  value has no Huffman code; Marker_Unexpected or Segment_Invalid_Length for a bad metadata
   --  segment; the failure Output's Write reports; or Internal_Invariant_Failed for a null metadata
   --  payload or an unexpected Constraint_Error.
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
