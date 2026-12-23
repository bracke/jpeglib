--  @summary
--  Compile-time flags stating which features this build of the library implements.
package Jpeglib.Capabilities is
   pragma Pure;
   pragma SPARK_Mode (On);

   --  Baseline sequential DCT decoding.
   Baseline_Decode : constant Boolean := True;
   --  Baseline sequential DCT encoding.
   Baseline_Encode : constant Boolean := True;
   --  Progressive DCT decoding.
   Progressive_Decode : constant Boolean := True;
   --  Progressive DCT encoding (Encoding.Options.Progressive).
   Progressive_Encode : constant Boolean := True;
   --  Huffman entropy coding.
   Huffman_Coding : constant Boolean := True;
   --  Arithmetic entropy coding.
   Arithmetic_Coding : constant Boolean := True;
   --  Decoding of 12-bit DCT frames.
   Twelve_Bit_DCT_Decode : constant Boolean := True;
   --  Encoding of 12-bit DCT frames (the Encode_Raw_*_Twelve_Bit functions).
   Twelve_Bit_DCT_Encode : constant Boolean := True;
   --  Same as Twelve_Bit_DCT_Decode.
   Twelve_Bit_DCT : constant Boolean := Twelve_Bit_DCT_Decode;
   --  Lossless JPEG decoding and encoding.
   Lossless_JPEG : constant Boolean := True;
   --  Hierarchical JPEG decoding and encoding.
   Hierarchical_JPEG : constant Boolean := True;
   --  Greyscale images.
   Grayscale : constant Boolean := True;
   --  YCbCr images.
   YCbCr : constant Boolean := True;
   --  Images whose three components are coded as RGB.
   RGB_JPEG : constant Boolean := True;
   --  CMYK images.
   CMYK : constant Boolean := True;
   --  YCCK images.
   YCCK : constant Boolean := True;
   --  Restart intervals and markers.
   Restart_Intervals : constant Boolean := True;
   --  Decoding of raw component samples (Decoding.Decode_Raw_Components).
   Raw_Components : constant Boolean := True;
   --  Decoding of quantised DCT coefficients (Decoding.Decode_Coefficients).
   Coefficients : constant Boolean := True;
   --  Reduced-size decoding (Decoding.Options.IDCT_Scaling).
   Reduced_IDCT : constant Boolean := True;
   --  Applying the Exif orientation on decode (Decoding.Options.Apply_Exif_Orientation).
   Exif_Orientation : constant Boolean := True;
   --  Retaining the ICC profile from APP2 segments on decode.
   ICC_Preservation : constant Boolean := True;
   --  Lossless coefficient transforms (Jpeglib.Coefficients.Transform_Image).
   Coefficient_Transforms : constant Boolean := True;
   --  Compiler-vectorised colour conversion and sampling row kernels.
   SIMD_Acceleration : constant Boolean := True;
   --  JPEG 2000 Part 1 decoding through Jpeglib.JPEG2000.
   JPEG2000_Decode : constant Boolean := True;
   --  JPEG 2000 resolution reduction (JPEG2000.Options.Reduce,
   --  Read_Reduced_Header): the highest resolution levels discarded unread.
   JPEG2000_Resolution_Reduction : constant Boolean := True;
   --  The JPX file format (ISO/IEC 15444-2 Annex M) for the first
   --  codestream: colr selection, jpch/jplh, opct, fragment tables in the
   --  file.
   JPX_First_Codestream : constant Boolean := True;
   --  JPEG 2000 tile-by-tile output (JPEG2000.Decode_Tiles) and the exact
   --  working-memory need of a decode (JPEG2000.Working_Bytes_Needed).
   JPEG2000_Tile_Output : constant Boolean := True;
   --  JBIG2 page decoding, Jpeglib.JBIG2.
   JBIG2_Decode : constant Boolean := True;
   --  The extended generic region template of T.88 Amendment 2 (EXTTEMPLATE,
   --  twelve adaptive pixels), without TPGDON.
   JBIG2_Extended_Template : constant Boolean := True;
end Jpeglib.Capabilities;
