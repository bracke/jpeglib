package Jpeglib.Capabilities is
   pragma Pure;
   pragma SPARK_Mode (On);

   Baseline_Decode : constant Boolean := True;
   Baseline_Encode : constant Boolean := True;
   Progressive_Decode : constant Boolean := True;
   Progressive_Encode : constant Boolean := True;
   Huffman_Coding : constant Boolean := True;
   Arithmetic_Coding : constant Boolean := True;
   Twelve_Bit_DCT_Decode : constant Boolean := True;
   Twelve_Bit_DCT_Encode : constant Boolean := True;
   Twelve_Bit_DCT : constant Boolean := Twelve_Bit_DCT_Decode;
   Lossless_JPEG : constant Boolean := True;
   Hierarchical_JPEG : constant Boolean := True;
   Grayscale : constant Boolean := True;
   YCbCr : constant Boolean := True;
   RGB_JPEG : constant Boolean := True;
   CMYK : constant Boolean := True;
   YCCK : constant Boolean := True;
   Restart_Intervals : constant Boolean := True;
   Raw_Components : constant Boolean := True;
   Coefficients : constant Boolean := True;
   Reduced_IDCT : constant Boolean := True;
   Exif_Orientation : constant Boolean := True;
   ICC_Preservation : constant Boolean := True;
   Coefficient_Transforms : constant Boolean := True;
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
