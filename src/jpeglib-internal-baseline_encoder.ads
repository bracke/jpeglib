with Jpeglib.Coefficients;
with Jpeglib.Images;
with Jpeglib.Internal.Image_Blocks;
with Jpeglib.Metadata;
with Jpeglib.Results;
with Jpeglib.Streams;

--  @summary
--  Whole-stream JPEG encoders: each function writes one complete interchange stream for an image or for
--  quantized coefficient blocks to a destination.
--  @description
--  Every function writes, in order, SOI, the application header, the caller's metadata segments, the
--  quantization, Huffman or arithmetic conditioning tables, any DHP segment, the frame header, any DRI
--  segment, the scans and EOI. The application header is a JFIF APP0 segment for one-component and
--  YCbCr streams (JFIF allows one or three YCbCr components), an Adobe APP14 segment with transform 0
--  for RGB and CMYK and transform 2 for YCCK, and none for two-component streams.
--
--  A differential frame occurs only in a hierarchical process, after DHP and a non-differential frame
--  (T.81 Annex J, B.3). So Differential implies Hierarchical: the first frame is always
--  non-differential, and a hierarchical sequential or lossless stream ends with a same-geometry
--  differential frame of zero residuals. A progressive function given Differential writes after the
--  progressive frame a same-geometry differential progressive frame (SOF6 or SOF14, J.1) with the same
--  progression and every coefficient zero; a Hierarchical progressive stream without Differential has
--  the one progressive frame. Before that frame a Huffman function with optimized tables codes the zero
--  frame's symbols too (DC category 0, EOB), or writes the Annex K tables again. DHP has the
--  frame-header syntax (B.3.2). Writing starts before all scans are coded, so after a failure Output
--  may hold a partial stream; nothing is rolled back.
--
--  DCT functions quantize with the T.81 Annex K tables scaled by an IJG quality (one table for gray and
--  CMYK components, a second, chrominance, table for Cb and Cr). Huffman coding uses the Annex K tables
--  unless Optimize_Huffman builds tables from the coded symbols' statistics.
--
--  Common failures, which any function below may return in addition to those its own @return names:
--  the destination's write failure (for example Destination_Write_Failed), or Output_Limit_Exceeded when
--  the destination accepts fewer bytes than offered; Frame_Invalid_Definition when the width or height
--  exceeds 65_535 or the precision is not legal for the frame (T.81 Table B.2: 8 or 12 for DCT);
--  Scan_Invalid_Definition when a scan header breaks T.81 B.2.3, G.1.1.1 or Table H.1; Marker_Unexpected for a metadata
--  segment whose marker has no length field and Segment_Invalid_Length for one whose payload is too long for a segment;
--  Coefficient_Invalid_Encoding or Huffman_Invalid_Definition when the entropy coder cannot code a value or symbol; and
--  Internal_Invariant_Failed for a null metadata payload or a Constraint_Error caught in the body.
package Jpeglib.Internal.Baseline_Encoder is
   pragma Preelaborate;

   --  Encodes a Gray_8 image as a one-component sequential Huffman DCT stream (SOF0), with one scan.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; must be a valid Gray_8 view.
   --  @param Restart The restart interval in MCUs (blocks) written in a DRI segment; 0 writes no DRI.
   --  @param Quality The IJG quality, 1 .. 100, scaling the Annex K luminance table used and written in DQT.
   --  @param Optimize_Huffman True to replace the Annex K luminance DC and AC tables with tables built from
   --  the statistics of the quantized blocks, and of the zero-residual frame a hierarchical encode adds.
   --  @param Differential True has the effect of Hierarchical (see the package description); the
   --  differential frame is the zero-residual frame Hierarchical appends.
   --  @param Hierarchical True, or Differential, writes DHP before the frame and
   --  appends a second, SOF5, frame whose scan codes all-zero residual blocks with the same tables.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition for an invalid view or a format other than Gray_8;
   --  Output_Limit_Exceeded when the block count exceeds Positive'Last; or a common failure (see the
   --  package description).
   function Encode_Gray_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Optimize_Huffman : Boolean := False;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Writes already quantized grayscale coefficient blocks as a one-component sequential Huffman DCT
   --  stream (SOF0, or SOF1 when Precision is 12) with one scan; the blocks are not transformed or
   --  requantized.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Width The image width in samples, written in the frame header.
   --  @param Height The image height in samples, written in the frame header.
   --  @param Blocks Exactly ceiling (Width / 8) * ceiling (Height / 8) blocks in raster order, quantized
   --  with the table Quality selects.
   --  @param Restart The restart interval in MCUs (blocks) written in a DRI segment; 0 writes no DRI.
   --  @param Quality The IJG quality, 1 .. 100, selecting the scaled Annex K luminance table written in DQT.
   --  @param Optimize_Huffman True to replace the Annex K luminance DC and AC tables with tables built from
   --  the statistics of Blocks.
   --  @param Precision The sample precision written in the frame header, 8 (SOF0) or 12 (SOF1); T.81
   --  Table B.2 allows no other precision for DCT.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition, before anything is written, when Blocks'Length differs
   --  from the required count or Precision is not 8 or 12; or a common failure (see the package description).
   function Encode_Grayscale_Coefficients
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Optimize_Huffman : Boolean := False;
      Precision : Sample_Precision := 8;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Writes already quantized grayscale coefficient blocks as a one-component progressive Huffman DCT
   --  stream (SOF2): a DC first scan and an AC (1 .. 63) first scan, followed by refinement scans when
   --  Refine is True.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Width The image width in samples, written in the frame header.
   --  @param Height The image height in samples, written in the frame header.
   --  @param Blocks Exactly ceiling (Width / 8) * ceiling (Height / 8) blocks in raster order, quantized
   --  with the table Quality selects.
   --  @param Restart The restart interval in MCUs (blocks) written in a DRI segment; 0 writes no DRI.
   --  @param Quality The IJG quality, 1 .. 100, selecting the scaled Annex K luminance table written in DQT.
   --  @param Refine True codes the first scans with point transform 2 and adds DC and AC successive
   --  approximation refinement scans for bits 1 and 0; False codes the two first scans at full precision.
   --  @param Optimize_Huffman True to replace the Annex K luminance tables with tables built from the
   --  symbols the progressive scans code, refinement scans included.
   --  @param Precision The sample precision written in the SOF2 frame header, 8 or 12 (T.81 Table B.2).
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition, before anything is written, when Blocks'Length differs
   --  from the required count or Precision is not 8 or 12; or a common failure (see the package description).
   function Encode_Progressive_Grayscale_Coefficients
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Refine : Boolean := False;
      Optimize_Huffman : Boolean := False;
      Precision : Sample_Precision := 8;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Writes already quantized Y, Cb and Cr coefficient blocks as a three-component sequential Huffman DCT
   --  stream (SOF0, or SOF1 when Precision is 12) with one interleaved scan; the luma sampling factors are
   --  derived from the ratio of the luma and chroma block grids.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Width The image width in samples, written in the frame header (not checked against Layouts).
   --  @param Height The image height in samples, written in the frame header (not checked against Layouts).
   --  @param Blocks All Y blocks, then all Cb blocks, then all Cr blocks, each component in raster order of
   --  its grid in Layouts; the total must equal the sum of the three grids.
   --  @param Layouts The block grids of Y, Cb and Cr, indexed 1 .. 3; Cb and Cr must be equal and non-empty,
   --  and Y's grid must be 1, 2 or 4 times as wide and 1 or 2 times as high as theirs.
   --  @param Restart The restart interval in MCUs written in a DRI segment; 0 writes no DRI.
   --  @param Quality The IJG quality, 1 .. 100, selecting the scaled Annex K luminance and chrominance
   --  tables written in DQT.
   --  @param Optimize_Huffman True to replace the four Annex K tables (luma and chroma, DC and AC) with tables
   --  built from the statistics of Blocks.
   --  @param Precision The sample precision written in the frame header, 8 (SOF0) or 12 (SOF1); T.81
   --  Table B.2 allows no other precision for DCT.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition, before anything is written, when Layouts is not 1 .. 3,
   --  Blocks is empty, the grids break the rules above, the chroma grid is not the MCU grid
   --  ceiling (Width / (8 H)) by ceiling (Height / (8 V)) (T.81 A.2.4), Blocks'Length differs from the
   --  grids' total, or Precision is not 8 or 12; or a common failure (see the package
   --  description).
   function Encode_YCbCr_Coefficients
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Layouts : Jpeglib.Coefficients.Component_Block_Layout_Array;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Optimize_Huffman : Boolean := False;
      Precision : Sample_Precision := 8;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Writes already quantized four-component coefficient blocks as a sequential Huffman DCT stream
   --  (SOF0, or SOF1 when Precision is 12) with one interleaved scan of components 'C', 'M', 'Y' and 'K',
   --  all sampled 1x1 and sharing one quantization table and one DC/AC Huffman table pair.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Width The image width in samples, written in the frame header.
   --  @param Height The image height in samples, written in the frame header.
   --  @param Blocks Four planes of ceiling (Width / 8) * ceiling (Height / 8) blocks each, in component
   --  order, each plane in raster order, quantized with the table Quality selects.
   --  @param Restart The restart interval in MCUs written in a DRI segment; 0 writes no DRI.
   --  @param Quality The IJG quality, 1 .. 100, selecting the scaled Annex K luminance table written in DQT.
   --  @param Optimize_Huffman True to replace the shared Annex K luminance DC and AC tables with tables built
   --  from the statistics of all four planes.
   --  @param Precision The sample precision written in the frame header, 8 (SOF0) or 12 (SOF1); T.81
   --  Table B.2 allows no other precision for DCT.
   --  @param Adobe_YCCK True writes the Adobe APP14 segment with transform 2 (YCCK); False with
   --  transform 0 (CMYK).
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition, before anything is written, when Blocks is empty, its
   --  length differs from four planes, or Precision is not 8 or 12; or a common failure (see the package description).
   function Encode_CMYK_Coefficients
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Optimize_Huffman : Boolean := False;
      Precision : Sample_Precision := 8;
      Adobe_YCCK : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Writes already quantized Y, Cb and Cr coefficient blocks as a three-component progressive Huffman DCT
   --  stream (SOF2); the luma sampling factors are derived from the ratio of the luma and chroma block grids.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Width The image width in samples, written in the frame header (not checked against Layouts).
   --  @param Height The image height in samples, written in the frame header (not checked against Layouts).
   --  @param Blocks All Y blocks, then all Cb blocks, then all Cr blocks, each component in raster order of
   --  its grid in Layouts; the total must equal the sum of the three grids.
   --  @param Layouts The block grids of Y, Cb and Cr, indexed 1 .. 3; Cb and Cr must be equal and non-empty,
   --  and Y's grid must be 1, 2 or 4 times as wide and 1 or 2 times as high as theirs. The interleaved DC
   --  scan codes every block of the grids; each non-interleaved scan codes only the ceiling (x / 8) by
   --  ceiling (y / 8) blocks the component's x by y samples reach (T.81 A.2.2), so the grids must
   --  cover them, else Frame_Invalid_Definition.
   --  @param Restart The restart interval in MCUs written in a DRI segment; 0 writes no DRI.
   --  @param Quality The IJG quality, 1 .. 100, selecting the scaled Annex K luminance and chrominance
   --  tables written in DQT.
   --  @param Refine True codes the first scans with point transform 2 and adds successive approximation
   --  refinement scans for bits 1 and 0; False codes the first scans at full precision.
   --  @param Optimize_Huffman True to replace the four Annex K tables with tables built from the symbols
   --  the progressive scans code, refinement scans included.
   --  @param Precision The sample precision written in the SOF2 frame header, 8 or 12 (T.81 Table B.2).
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition, before anything is written, when Layouts is not 1 .. 3,
   --  Blocks is empty, the grids break the rules above, the chroma grid is not the MCU grid
   --  ceiling (Width / (8 H)) by ceiling (Height / (8 V)) (T.81 A.2.4), Blocks'Length differs from the
   --  grids' total, or Precision is not 8 or 12; or a common failure (see the package
   --  description).
   function Encode_Progressive_YCbCr_Coefficients
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Layouts : Jpeglib.Coefficients.Component_Block_Layout_Array;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Refine : Boolean := False;
      Optimize_Huffman : Boolean := False;
      Precision : Sample_Precision := 8;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Writes already quantized four-component coefficient blocks as a progressive Huffman DCT stream (SOF2)
   --  of components 'C', 'M', 'Y' and 'K', coding each component's scans in turn with one shared
   --  quantization table and one DC/AC Huffman table pair.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Width The image width in samples, written in the frame header.
   --  @param Height The image height in samples, written in the frame header.
   --  @param Blocks Four planes of ceiling (Width / 8) * ceiling (Height / 8) blocks each, in component
   --  order, each plane in raster order, quantized with the table Quality selects.
   --  @param Restart The restart interval in MCUs (blocks) written in a DRI segment; 0 writes no DRI.
   --  @param Quality The IJG quality, 1 .. 100, selecting the scaled Annex K luminance table written in DQT.
   --  @param Refine True codes each component's first scans with point transform 2 and adds successive
   --  approximation refinement scans for bits 1 and 0; False codes the first scans at full precision.
   --  @param Optimize_Huffman True to replace the shared Annex K tables with tables built from the
   --  symbols the progressive scans of all four planes code, refinement scans included.
   --  @param Precision The sample precision written in the SOF2 frame header, 8 or 12 (T.81 Table B.2).
   --  @param Adobe_YCCK True writes the Adobe APP14 segment with transform 2 (YCCK); False with
   --  transform 0 (CMYK).
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition, before anything is written, when Blocks is empty, its
   --  length differs from four planes, or Precision is not 8 or 12; or a common failure (see the package description).
   function Encode_Progressive_CMYK_Coefficients
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Refine : Boolean := False;
      Optimize_Huffman : Boolean := False;
      Precision : Sample_Precision := 8;
      Adobe_YCCK : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Encodes a Gray_Alpha_16 image as a two-component (gray, alpha) sequential Huffman DCT stream (SOF0) with one
   --  interleaved scan; both components are sampled 1x1 and share the Annex K luminance quantization and Huffman
   --  tables.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; must be a valid Gray_Alpha_16 view.
   --  @param Restart The restart interval in MCUs written in a DRI segment; 0 writes no DRI. An MCU of the
   --  interleaved scan is one gray and one alpha block, each component with its own DC prediction.
   --  @param Quality The IJG quality, 1 .. 100, scaling the Annex K luminance table used for both components
   --  and written in DQT.
   --  @param Optimize_Huffman True to replace the shared Annex K luminance DC and AC tables with one DC and
   --  one AC table built from the symbols both components code, and those of the zero-residual frame a
   --  hierarchical encode adds; both components still share table 0.
   --  @param Differential True has the effect of Hierarchical (see the package description); the
   --  differential frame is the zero-residual frame Hierarchical appends.
   --  @param Hierarchical True, or Differential, writes DHP before the frame and
   --  appends a second, SOF5, frame whose scan codes all-zero residual blocks.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition for an invalid view or a format other than Gray_Alpha_16;
   --  Output_Limit_Exceeded when the block count exceeds Positive'Last / 2 or the pixel count exceeds
   --  Positive'Last; or a common failure (see the package description).
   function Encode_Gray_Alpha_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Optimize_Huffman : Boolean := False;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Encodes a Gray_8 image as a one-component sequential arithmetic DCT stream (SOF9) with one scan.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; must be a valid Gray_8 view.
   --  @param Restart The restart interval in MCUs (blocks) written in a DRI segment; 0 writes no DRI.
   --  @param Quality The IJG quality, 1 .. 100, scaling the Annex K luminance table used and written in DQT.
   --  @param Differential True has the effect of Hierarchical (see the package description); the
   --  differential frame is the zero-residual frame Hierarchical appends.
   --  @param Hierarchical True, or Differential, writes DHP before the frame and
   --  appends a second, SOF13, frame whose scan codes all-zero residual blocks.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition for an invalid view or a format other than Gray_8;
   --  Output_Limit_Exceeded when the block count exceeds Positive'Last; Unsupported_Feature, before anything
   --  is written, when a quantized coefficient is outside -32_767 .. 32_767; or a common failure (see the
   --  package description).
   function Encode_Arithmetic_Gray_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Encodes a Gray_Alpha_16 image as a two-component sequential arithmetic DCT stream (SOF9) with one non-interleaved
   --  scan per component, gray first.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; must be a valid Gray_Alpha_16 view.
   --  @param Restart The restart interval in MCUs (blocks) written in a DRI segment; 0 writes no DRI.
   --  @param Quality The IJG quality, 1 .. 100, scaling the Annex K luminance table used for both components
   --  and written in DQT.
   --  @param Differential True has the effect of Hierarchical (see the package description); the
   --  differential frame is the zero-residual frame Hierarchical appends.
   --  @param Hierarchical True, or Differential, writes DHP before the frame and
   --  appends a second, SOF13, frame whose two scans code all-zero residual blocks.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition for an invalid view or a format other than Gray_Alpha_16;
   --  Output_Limit_Exceeded when the block or pixel count exceeds Positive'Last; Unsupported_Feature, before
   --  anything is written, when a quantized coefficient is outside -32_767 .. 32_767; or a common failure
   --  (see the package description).
   function Encode_Arithmetic_Gray_Alpha_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Encodes a Gray_8 image as a one-component progressive arithmetic DCT stream (SOF10): a DC first scan and an AC (1
   --  .. 63) first scan, followed by refinement scans when Refine is True.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; must be a valid Gray_8 view.
   --  @param Restart The restart interval in MCUs (blocks) written in a DRI segment; 0 writes no DRI.
   --  @param Quality The IJG quality, 1 .. 100, scaling the Annex K luminance table used and written in DQT.
   --  @param Refine True codes the first scans with point transform 2 and adds DC and AC refinement scans
   --  for bits 1 and 0; False codes the two first scans at full precision.
   --  @param Differential True writes DHP and, after the progressive frame, a differential progressive
   --  frame of zero coefficients with the same progression (see the package description).
   --  @param Hierarchical True writes a DHP segment before the frame; no further frame is written.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition for an invalid view or a format other than Gray_8;
   --  Output_Limit_Exceeded when the block count exceeds Positive'Last; or a common failure (see the
   --  package description).
   function Encode_Arithmetic_Progressive_Gray_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Refine : Boolean := False;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Encodes a Gray_Alpha_16 image as a two-component progressive arithmetic DCT stream (SOF10) with non-interleaved
   --  scans of the gray and alpha components.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; must be a valid Gray_Alpha_16 view.
   --  @param Restart The restart interval in MCUs (blocks) written in a DRI segment; 0 writes no DRI.
   --  @param Quality The IJG quality, 1 .. 100, scaling the Annex K luminance table used for both components
   --  and written in DQT.
   --  @param Refine True codes the first scans with a point transform and adds successive approximation
   --  refinement scans; False codes the first scans at full precision.
   --  @param Differential True writes DHP and, after the progressive frame, a differential progressive
   --  frame of zero coefficients with the same progression (see the package description).
   --  @param Hierarchical True writes a DHP segment before the frame; no further frame is written.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition for an invalid view or a format other than Gray_Alpha_16;
   --  Output_Limit_Exceeded when the block or pixel count exceeds Positive'Last; Unsupported_Feature when a
   --  quantized coefficient is outside -32_767 .. 32_767; or a common failure (see the package description).
   function Encode_Arithmetic_Progressive_Gray_Alpha_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Refine : Boolean := False;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Encodes an image as a three-component Y, Cb, Cr sequential arithmetic DCT stream (SOF9) with one non-interleaved
   --  scan per component; the image is converted to YCbCr and the chroma planes are subsampled as Layout says.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; any valid view, converted to YCbCr.
   --  @param Layout The chroma subsampling; Y is written with sampling factors equal to its factors and Cb
   --  and Cr with 1x1.
   --  @param Restart The restart interval in MCUs (blocks) of each scan, written in a DRI segment; 0 writes
   --  no DRI.
   --  @param Quality The IJG quality, 1 .. 100, scaling the Annex K luminance (Y) and chrominance (Cb, Cr)
   --  tables used and written in DQT.
   --  @param Differential True has the effect of Hierarchical (see the package description); the
   --  differential frame is the zero-residual frame Hierarchical appends.
   --  @param Hierarchical True, or Differential, writes DHP before the frame and
   --  appends a second, SOF13, frame whose three scans code all-zero residual blocks.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition for an invalid view; Output_Limit_Exceeded when a plane's
   --  sample or block count exceeds Positive'Last; Unsupported_Feature, before anything is written, when a
   --  quantized coefficient is outside -32_767 .. 32_767; or a common failure (see the package
   --  description).
   function Encode_Arithmetic_YCbCr_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Layout : Image_Blocks.Subsampling_Layout := Image_Blocks.Subsampling_444;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Encodes an image as a four-component sequential arithmetic DCT stream (SOF9) with one non-interleaved scan for
   --  each of the components 'C', 'M', 'Y' and 'K', all sharing one quantization table.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; CMYK_32 and YCCK_32 samples are coded as they are, other formats are converted
   --  to C, M, Y = 255 - R, G, B with K = 0.
   --  @param Restart The restart interval in MCUs (blocks) of each scan, written in a DRI segment; 0 writes
   --  no DRI.
   --  @param Quality The IJG quality, 1 .. 100, scaling the Annex K luminance table used and written in DQT.
   --  @param Differential True has the effect of Hierarchical (see the package description); the
   --  differential frame is the zero-residual frame Hierarchical appends.
   --  @param Hierarchical True, or Differential, writes DHP before the frame and
   --  appends a second, SOF13, frame whose four scans code all-zero residual blocks.
   --  @param YCCK True writes the Adobe APP14 segment with transform 2 (the samples are YCCK); False with
   --  transform 0 (CMYK). The samples themselves are not converted.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Output_Limit_Exceeded when a plane's sample or block count exceeds Positive'Last;
   --  Unsupported_Feature, before anything is written, when a quantized coefficient is outside
   --  -32_767 .. 32_767; or a common failure (see the package description).
   function Encode_Arithmetic_CMYK_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      YCCK : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Encodes an image as a three-component Y, Cb, Cr progressive arithmetic DCT stream (SOF10); the image is converted
   --  to YCbCr and the chroma planes are subsampled as Layout says.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; any valid view, converted to YCbCr.
   --  @param Layout The chroma subsampling; Y is written with sampling factors equal to its factors and Cb
   --  and Cr with 1x1.
   --  @param Restart The restart interval in MCUs written in a DRI segment; 0 writes no DRI.
   --  @param Quality The IJG quality, 1 .. 100, scaling the Annex K luminance (Y) and chrominance (Cb, Cr)
   --  tables used and written in DQT.
   --  @param Refine True codes the first scans with a point transform and adds successive approximation
   --  refinement scans; False codes the first scans at full precision.
   --  @param Differential True writes DHP and, after the progressive frame, a differential progressive
   --  frame of zero coefficients with the same progression (see the package description).
   --  @param Hierarchical True writes a DHP segment before the frame; no further frame is written.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition for an invalid view; Output_Limit_Exceeded when a plane's
   --  sample or block count exceeds Positive'Last; Unsupported_Feature when a quantized coefficient is
   --  outside -32_767 .. 32_767; or a common failure (see the package description).
   function Encode_Arithmetic_Progressive_YCbCr_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Layout : Image_Blocks.Subsampling_Layout := Image_Blocks.Subsampling_420;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Refine : Boolean := False;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Encodes an image as a four-component progressive arithmetic DCT stream (SOF10) of components 'C', 'M', 'Y' and
   --  'K', coding each component's scans in turn with one shared quantization table.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; CMYK_32 and YCCK_32 samples are coded as they are, other formats are converted
   --  to C, M, Y = 255 - R, G, B with K = 0.
   --  @param Restart The restart interval in MCUs (blocks) of each scan, written in a DRI segment; 0 writes
   --  no DRI.
   --  @param Quality The IJG quality, 1 .. 100, scaling the Annex K luminance table used and written in DQT.
   --  @param Refine True codes each component's first scans with point transform 2 and adds DC and AC
   --  refinement scans for bits 1 and 0; False codes the first scans at full precision.
   --  @param Differential True writes DHP and, after the progressive frame, a differential progressive
   --  frame of zero coefficients with the same progression (see the package description).
   --  @param Hierarchical True writes a DHP segment before the frame; no further frame is written.
   --  @param YCCK True writes the Adobe APP14 segment with transform 2 (the samples are YCCK); False with
   --  transform 0 (CMYK). The samples themselves are not converted.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Output_Limit_Exceeded when a plane's sample or block count exceeds Positive'Last;
   --  Unsupported_Feature, before anything is written, when a quantized coefficient is outside
   --  -32_767 .. 32_767; or a common failure (see the package description).
   function Encode_Arithmetic_Progressive_CMYK_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Refine : Boolean := False;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      YCCK : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Encodes a Gray_8 image as a one-component lossless Huffman stream (SOF3)
   --  with one scan, using the Annex K luminance DC table for the prediction differences.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image, read as Gray_8 samples; the format is not checked here (the caller dispatches
   --  on it).
   --  @param Restart The restart interval in MCUs (samples) written in a DRI segment; 0 writes no DRI.
   --  @param Predictor The T.81 Table H.1 predictor, 1 .. 7, written in the SOS segment; the first row,
   --  the first column and the first sample after a restart use the H.1.2.1 rules.
   --  @param Point_Transform The point transform Pt, 0 .. 7, written in the SOS segment; samples are divided
   --  by 2 ** Pt before prediction.
   --  @param Differential True has the effect of Hierarchical (see the package description); the
   --  differential frame is the zero-residual frame Hierarchical appends.
   --  @param Hierarchical True, or Differential, writes DHP before the frame and
   --  appends a second, SOF7, frame whose scan codes all-zero residuals.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success, or a common failure (see the package description).
   function Encode_Lossless_Gray_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Predictor : Lossless_Predictor_Selection := 1;
      Point_Transform : Lossless_Point_Transform_Value := 0;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result;

   --  Encodes a Gray_Alpha_16 image as a two-component (gray, alpha) lossless Huffman stream (SOF3) with one
   --  interleaved scan, using the Annex K luminance DC table.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image, read as Gray_Alpha_16 samples; the format is not checked here (the caller
   --  dispatches on it).
   --  @param Restart The restart interval in MCUs (pixels) written in a DRI segment; 0 writes no DRI.
   --  @param Predictor The T.81 Table H.1 predictor, 1 .. 7, written in the SOS segment and used for both
   --  components.
   --  @param Point_Transform The point transform Pt, 0 .. 7, written in the SOS segment; samples are divided
   --  by 2 ** Pt before prediction.
   --  @param Differential True has the effect of Hierarchical (see the package description); the
   --  differential frame is the zero-residual frame Hierarchical appends.
   --  @param Hierarchical True, or Differential, writes DHP before the frame and
   --  appends a second, SOF7, frame whose scan codes all-zero residuals.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success, or a common failure (see the package description).
   function Encode_Lossless_Gray_Alpha_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Predictor : Lossless_Predictor_Selection := 1;
      Point_Transform : Lossless_Point_Transform_Value := 0;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result;

   --  Encodes a Gray_8 image as a one-component lossless arithmetic stream (SOF11) with one scan, after a DAC segment
   --  for DC conditioning table 0 (L = 5, U = 10).
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image, read as Gray_8 samples; the format is not checked here (the caller dispatches
   --  on it).
   --  @param Restart The restart interval in MCUs (samples) written in a DRI segment; 0 writes no DRI.
   --  @param Predictor The T.81 Table H.1 predictor, 1 .. 7, written in the SOS segment.
   --  @param Point_Transform The point transform Pt, 0 .. 7, written in the SOS segment; samples are divided
   --  by 2 ** Pt before prediction.
   --  @param Differential True has the effect of Hierarchical (see the package description); the
   --  differential frame is the zero-residual frame Hierarchical appends.
   --  @param Hierarchical True, or Differential, writes DHP before the frame and
   --  appends a second, SOF15, frame whose scan codes all-zero residuals.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success, or a common failure (see the package description).
   function Encode_Arithmetic_Lossless_Gray_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Predictor : Lossless_Predictor_Selection := 1;
      Point_Transform : Lossless_Point_Transform_Value := 0;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result;

   --  Encodes a Gray_Alpha_16 image as a two-component lossless arithmetic stream (SOF11) with one interleaved scan,
   --  after a DAC segment for DC conditioning table 0 (L = 5, U = 10).
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image, read as Gray_Alpha_16 samples; the format is not checked here (the caller
   --  dispatches on it).
   --  @param Restart The restart interval in MCUs (pixels) written in a DRI segment; 0 writes no DRI.
   --  @param Predictor The T.81 Table H.1 predictor, 1 .. 7, written in the SOS segment.
   --  @param Point_Transform The point transform Pt, 0 .. 7, written in the SOS segment; samples are divided
   --  by 2 ** Pt before prediction.
   --  @param Differential True has the effect of Hierarchical (see the package description); the
   --  differential frame is the zero-residual frame Hierarchical appends.
   --  @param Hierarchical True, or Differential, writes DHP before the frame and
   --  appends a second, SOF15, frame whose scan codes all-zero residuals.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success, or a common failure (see the package description).
   function Encode_Arithmetic_Lossless_Gray_Alpha_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Predictor : Lossless_Predictor_Selection := 1;
      Point_Transform : Lossless_Point_Transform_Value := 0;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result;

   --  Encodes an image as a three-component 'R', 'G', 'B' lossless arithmetic stream (SOF11) with one interleaved scan
   --  of untransformed RGB samples, after a DAC segment for DC conditioning table 0 (L = 5, U = 10).
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; its pixels are read as R, G, B samples (gray replicated, alpha dropped, CMYK
   --  and YCCK converted).
   --  @param Restart The restart interval in MCUs (pixels) written in a DRI segment; 0 writes no DRI.
   --  @param Predictor The T.81 Table H.1 predictor, 1 .. 7, written in the SOS segment.
   --  @param Point_Transform The point transform Pt, 0 .. 7, written in the SOS segment; samples are divided
   --  by 2 ** Pt before prediction.
   --  @param Differential True has the effect of Hierarchical (see the package description); the
   --  differential frame is the zero-residual frame Hierarchical appends.
   --  @param Hierarchical True, or Differential, writes DHP before the frame and
   --  appends a second, SOF15, frame whose scan codes all-zero residuals.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success, or a common failure (see the package description).
   function Encode_Arithmetic_Lossless_RGB_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Predictor : Lossless_Predictor_Selection := 1;
      Point_Transform : Lossless_Point_Transform_Value := 0;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result;

   --  Encodes an image as a four-component lossless arithmetic stream (SOF11)
   --  with one interleaved scan, after a DAC segment for DC conditioning table 0 (L = 5, U = 10).
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; CMYK_32 and YCCK_32 samples are coded as they are, other formats are converted
   --  to C, M, Y = 255 - R, G, B with K = 0.
   --  @param Restart The restart interval in MCUs (pixels) written in a DRI segment; 0 writes no DRI.
   --  @param Predictor The T.81 Table H.1 predictor, 1 .. 7, written in the SOS segment.
   --  @param Point_Transform The point transform Pt, 0 .. 7, written in the SOS segment; samples are divided
   --  by 2 ** Pt before prediction.
   --  @param Differential True has the effect of Hierarchical (see the package description); the
   --  differential frame is the zero-residual frame Hierarchical appends.
   --  @param Hierarchical True, or Differential, writes DHP before the frame and
   --  appends a second, SOF15, frame whose scan codes all-zero residuals.
   --  @param YCCK True writes the Adobe APP14 segment with transform 2 (the samples are YCCK); False with
   --  transform 0 (CMYK). The samples themselves are not converted.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success, or a common failure (see the package description).
   function Encode_Arithmetic_Lossless_CMYK_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Predictor : Lossless_Predictor_Selection := 1;
      Point_Transform : Lossless_Point_Transform_Value := 0;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      YCCK : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result;

   --  Encodes an image as a three-component 'R', 'G', 'B' lossless Huffman stream (SOF3) with one interleaved scan of
   --  untransformed RGB samples, using the Annex K luminance DC table.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; its pixels are read as R, G, B samples (gray replicated, alpha dropped, CMYK
   --  and YCCK converted).
   --  @param Restart The restart interval in MCUs (pixels) written in a DRI segment; 0 writes no DRI.
   --  @param Predictor The T.81 Table H.1 predictor, 1 .. 7, written in the SOS segment.
   --  @param Point_Transform The point transform Pt, 0 .. 7, written in the SOS segment; samples are divided
   --  by 2 ** Pt before prediction.
   --  @param Differential True has the effect of Hierarchical (see the package description); the
   --  differential frame is the zero-residual frame Hierarchical appends.
   --  @param Hierarchical True, or Differential, writes DHP before the frame and
   --  appends a second, SOF7, frame whose scan codes all-zero residuals.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success, or a common failure (see the package description).
   function Encode_Lossless_RGB_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Predictor : Lossless_Predictor_Selection := 1;
      Point_Transform : Lossless_Point_Transform_Value := 0;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result;

   --  Encodes an image as a four-component lossless Huffman stream (SOF3) with
   --  one interleaved scan, using the Annex K luminance DC table.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; CMYK_32 and YCCK_32 samples are coded as they are, other formats are converted
   --  to C, M, Y = 255 - R, G, B with K = 0.
   --  @param Restart The restart interval in MCUs (pixels) written in a DRI segment; 0 writes no DRI.
   --  @param Predictor The T.81 Table H.1 predictor, 1 .. 7, written in the SOS segment.
   --  @param Point_Transform The point transform Pt, 0 .. 7, written in the SOS segment; samples are divided
   --  by 2 ** Pt before prediction.
   --  @param Differential True has the effect of Hierarchical (see the package description); the
   --  differential frame is the zero-residual frame Hierarchical appends.
   --  @param Hierarchical True, or Differential, writes DHP before the frame and
   --  appends a second, SOF7, frame whose scan codes all-zero residuals.
   --  @param YCCK True writes the Adobe APP14 segment with transform 2 (the samples are YCCK); False with
   --  transform 0 (CMYK). The samples themselves are not converted.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success, or a common failure (see the package description).
   function Encode_Lossless_CMYK_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Predictor : Lossless_Predictor_Selection := 1;
      Point_Transform : Lossless_Point_Transform_Value := 0;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      YCCK : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result;

   --  Encodes a Gray_8 image as a one-component progressive Huffman DCT stream (SOF2): a DC first scan and an AC (1 ..
   --  63) first scan, followed by refinement scans when Refine is True.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; must be a valid Gray_8 view.
   --  @param Restart The restart interval in MCUs (blocks) written in a DRI segment; 0 writes no DRI.
   --  @param Quality The IJG quality, 1 .. 100, scaling the Annex K luminance table used and written in DQT.
   --  @param Refine True codes the first scans with point transform 2 and adds DC and AC refinement scans
   --  for bits 1 and 0; False codes the two first scans at full precision.
   --  @param Optimize_Huffman True to replace the Annex K luminance tables with tables built from the
   --  symbols the progressive scans code, refinement scans included.
   --  @param Differential True writes DHP and, after the progressive frame, a differential progressive
   --  frame of zero coefficients with the same progression (see the package description).
   --  @param Hierarchical True writes a DHP segment before the frame; no further frame is written.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition for an invalid view or a format other than Gray_8;
   --  Output_Limit_Exceeded when the block count exceeds Positive'Last; or a common failure (see the
   --  package description).
   function Encode_Progressive_Gray_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Refine : Boolean := False;
      Optimize_Huffman : Boolean := False;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Encodes a Gray_Alpha_16 image as a two-component progressive Huffman DCT stream (SOF2) with non-interleaved
   --  scans: DC and AC first scans of gray then alpha, followed, when Refine is True, by DC and AC refinement scans of
   --  both components for bits 1 and 0.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; must be a valid Gray_Alpha_16 view.
   --  @param Restart The restart interval in MCUs (blocks) of each scan, written in a DRI segment; 0 writes
   --  no DRI.
   --  @param Quality The IJG quality, 1 .. 100, scaling the Annex K luminance table used for both components
   --  and written in DQT.
   --  @param Refine True codes the first scans with point transform 2 and adds the refinement scans; False
   --  codes the first scans at full precision.
   --  @param Optimize_Huffman True to replace the shared Annex K luminance DC and AC tables with one DC and
   --  one AC table built from the symbols the scans of both components code, refinement scans included.
   --  @param Differential True writes DHP and, after the progressive frame, a differential progressive
   --  frame of zero coefficients with the same progression (see the package description).
   --  @param Hierarchical True writes a DHP segment before the frame; no further frame is written.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition for an invalid view or a format other than Gray_Alpha_16;
   --  Output_Limit_Exceeded when the block or pixel count exceeds Positive'Last; or a common failure (see
   --  the package description).
   function Encode_Progressive_Gray_Alpha_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Refine : Boolean := False;
      Optimize_Huffman : Boolean := False;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Encodes an image as a three-component Y, Cb, Cr sequential Huffman DCT stream (SOF0) with one interleaved scan;
   --  the image is converted to YCbCr and the chroma planes are subsampled as Layout says.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; any valid view, converted to YCbCr.
   --  @param Layout The chroma subsampling; Y is written with sampling factors equal to its factors and Cb
   --  and Cr with 1x1.
   --  @param Restart The restart interval in MCUs written in a DRI segment; 0 writes no DRI.
   --  @param Quality The IJG quality, 1 .. 100, scaling the Annex K luminance (Y) and chrominance (Cb, Cr)
   --  tables used and written in DQT.
   --  @param Optimize_Huffman True to replace the four Annex K tables (luma and chroma, DC and AC) with tables
   --  built from the statistics of the quantized blocks, and of the zero-residual frame a hierarchical
   --  encode adds.
   --  @param Differential True has the effect of Hierarchical (see the package description); the
   --  differential frame is the zero-residual frame Hierarchical appends.
   --  @param Hierarchical True, or Differential, writes DHP before the frame and
   --  appends a second, SOF5, frame whose interleaved scan codes all-zero residual blocks.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition for an invalid view; Output_Limit_Exceeded when a plane's
   --  sample or block count exceeds Positive'Last; or a common failure (see the package description).
   function Encode_YCbCr_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Layout : Image_Blocks.Subsampling_Layout := Image_Blocks.Subsampling_420;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Optimize_Huffman : Boolean := False;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Encodes an image as a four-component sequential Huffman DCT stream (SOF0)
   --  with one interleaved scan of components 'C', 'M', 'Y' and 'K', sharing one quantization table and the
   --  Annex K luminance Huffman tables.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; CMYK_32 and YCCK_32 samples are coded as they are, other formats are converted
   --  to C, M, Y = 255 - R, G, B with K = 0.
   --  @param Restart The restart interval in MCUs written in a DRI segment; 0 writes no DRI.
   --  @param Quality The IJG quality, 1 .. 100, scaling the Annex K luminance table used and written in DQT.
   --  @param Optimize_Huffman True to replace the shared Annex K luminance DC and AC tables with one DC and
   --  one AC table built from the symbols the four components code, and those of the zero-residual frame
   --  a hierarchical encode adds; all components still share table 0.
   --  @param Differential True has the effect of Hierarchical (see the package description); the
   --  differential frame is the zero-residual frame Hierarchical appends.
   --  @param Hierarchical True, or Differential, writes DHP before the frame and
   --  appends a second, SOF5, frame whose interleaved scan codes all-zero residual blocks.
   --  @param YCCK True writes the Adobe APP14 segment with transform 2 (the samples are YCCK); False with
   --  transform 0 (CMYK). The samples themselves are not converted.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Output_Limit_Exceeded when a plane's sample or block count exceeds Positive'Last; or
   --  a common failure (see the package description).
   function Encode_CMYK_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Optimize_Huffman : Boolean := False;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      YCCK : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Encodes an image as a three-component Y, Cb, Cr progressive Huffman DCT stream (SOF2); the image is converted to
   --  YCbCr and the chroma planes are subsampled as Layout says.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; any valid view, converted to YCbCr.
   --  @param Layout The chroma subsampling; Y is written with sampling factors equal to its factors and Cb
   --  and Cr with 1x1.
   --  @param Restart The restart interval in MCUs written in a DRI segment; 0 writes no DRI.
   --  @param Quality The IJG quality, 1 .. 100, scaling the Annex K luminance (Y) and chrominance (Cb, Cr)
   --  tables used and written in DQT.
   --  @param Refine True codes the first scans with point transform 2 and adds successive approximation
   --  refinement scans for bits 1 and 0; False codes the first scans at full precision.
   --  @param Optimize_Huffman True to replace the four Annex K tables with tables built from the symbols
   --  the progressive scans code, refinement scans included.
   --  @param Differential True writes DHP and, after the progressive frame, a differential progressive
   --  frame of zero coefficients with the same progression (see the package description).
   --  @param Hierarchical True writes a DHP segment before the frame; no further frame is written.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Frame_Invalid_Definition for an invalid view; Output_Limit_Exceeded when a plane's
   --  sample or block count exceeds Positive'Last; or a common failure (see the package description).
   function Encode_Progressive_YCbCr_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Layout : Image_Blocks.Subsampling_Layout := Image_Blocks.Subsampling_420;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Refine : Boolean := False;
      Optimize_Huffman : Boolean := False;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;

   --  Encodes an image as a four-component progressive Huffman DCT stream (SOF2)
   --  of components 'C', 'M', 'Y' and 'K', coding each component's scans in turn with one shared
   --  quantization table and the Annex K luminance Huffman tables.
   --  @param Output The destination; receives the stream, or a partial one after a failure.
   --  @param Input The image; CMYK_32 and YCCK_32 samples are coded as they are, other formats are converted
   --  to C, M, Y = 255 - R, G, B with K = 0.
   --  @param Restart The restart interval in MCUs (blocks) of each scan, written in a DRI segment; 0 writes
   --  no DRI.
   --  @param Quality The IJG quality, 1 .. 100, scaling the Annex K luminance table used and written in DQT.
   --  @param Refine True codes each component's first scans with point transform 2 and adds DC and AC
   --  refinement scans for bits 1 and 0; False codes the first scans at full precision.
   --  @param Optimize_Huffman True to replace the shared Annex K luminance DC and AC tables with one DC and
   --  one AC table built from the symbols the scans of the four components code, refinement scans included.
   --  @param Differential True writes DHP and, after the progressive frame, a differential progressive
   --  frame of zero coefficients with the same progression (see the package description).
   --  @param Hierarchical True writes a DHP segment before the frame; no further frame is written.
   --  @param YCCK True writes the Adobe APP14 segment with transform 2 (the samples are YCCK); False with
   --  transform 0 (CMYK). The samples themselves are not converted.
   --  @param Encoded_Metadata Segments written in order right after SOI and the application header; each
   --  payload must be non-null.
   --  @return Success; Output_Limit_Exceeded when a plane's sample or block count exceeds Positive'Last; or
   --  a common failure (see the package description).
   function Encode_Progressive_CMYK_Image
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval := 0;
      Quality : Positive := 75;
      Refine : Boolean := False;
      Optimize_Huffman : Boolean := False;
      Differential : Boolean := False;
      Hierarchical : Boolean := False;
      YCCK : Boolean := False;
      Encoded_Metadata : Metadata.Encode_Segment_Array := Metadata.No_Encode_Segments) return Results.Result
     with Pre => Quality <= 100;
end Jpeglib.Internal.Baseline_Encoder;
