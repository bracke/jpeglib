with Jpeglib.Coefficients;
with Jpeglib.Internal.Huffman;
with Jpeglib.Internal.Image_Blocks;

package Jpeglib.Internal.Encoder_Huffman_Optimization is
   pragma Preelaborate;

   --  Build optimized baseline DC and AC Huffman tables for a single-component scan by counting the
   --  symbols a sequential Huffman encoding of Blocks would emit (DC difference categories; AC
   --  run/size symbols, ZRL and EOB over the zigzag order) and passing the counts to
   --  Huffman.Optimized_Definition. The DC predictor starts at 0 and is reset to 0 when the restart
   --  bookkeeping reports the end of an interval.
   --  @param Blocks The quantized blocks, natural (row-major) coefficient order, in scan order.
   --  @param Restart MCUs (here: blocks) per restart interval; 0 disables predictor resets.
   --  @param DC_Definition Receives the DC table built from the DC category counts.
   --  @param AC_Definition Receives the AC table built from the AC symbol counts.
   procedure Optimized_Definitions_For_Blocks
     (Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval;
      DC_Definition : out Huffman.Huffman_Definition;
      AC_Definition : out Huffman.Huffman_Definition);

   --  Build optimized baseline Huffman tables for an interleaved Y, Cb, Cr scan: one DC and one AC
   --  table for luma, and one DC and one AC table shared by Cb and Cr. MCUs are visited row by row;
   --  each MCU counts Chroma_Vertical_Factor * Chroma_Horizontal_Factor luma blocks, then one Cb and
   --  one Cr block. Each component keeps its own DC predictor, reset to 0 when the restart
   --  bookkeeping reports the end of an interval.
   --  @param Y_Blocks The luma blocks, row-major with Y_Block_Columns blocks per row.
   --  @param Cb_Blocks The Cb blocks, row-major with C_Block_Columns blocks per row.
   --  @param Cr_Blocks The Cr blocks, row-major with C_Block_Columns blocks per row.
   --  @param Y_Block_Columns Luma blocks per block row.
   --  @param C_Block_Columns Chroma blocks per block row.
   --  @param MCU_Columns MCUs per MCU row.
   --  @param MCU_Rows MCU rows.
   --  @param Layout The chroma subsampling factors, which give the luma blocks per MCU.
   --  @param Restart MCUs per restart interval; 0 disables predictor resets.
   --  @param Luma_DC_Definition Receives the luma DC table.
   --  @param Luma_AC_Definition Receives the luma AC table.
   --  @param Chroma_DC_Definition Receives the DC table for Cb and Cr together.
   --  @param Chroma_AC_Definition Receives the AC table for Cb and Cr together.
   procedure Optimized_Definitions_For_YCbCr_Blocks
     (Y_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Cb_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Cr_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Y_Block_Columns : Positive;
      C_Block_Columns : Positive;
      MCU_Columns : Positive;
      MCU_Rows : Positive;
      Layout : Image_Blocks.Subsampling_Layout;
      Restart : Restart_Interval;
      Luma_DC_Definition : out Huffman.Huffman_Definition;
      Luma_AC_Definition : out Huffman.Huffman_Definition;
      Chroma_DC_Definition : out Huffman.Huffman_Definition;
      Chroma_AC_Definition : out Huffman.Huffman_Definition);

   --  Build one optimized baseline DC table and one AC table shared by all four components of an
   --  interleaved, unsubsampled four-component scan. Each MCU is one block of each of C, M, Y and K,
   --  at the same row-major position; each component keeps its own DC predictor, reset to 0 when the
   --  restart bookkeeping reports the end of an interval.
   --  @param C_Blocks The first component's blocks, row-major.
   --  @param M_Blocks The second component's blocks, row-major.
   --  @param Y_Blocks The third component's blocks, row-major.
   --  @param K_Blocks The fourth component's blocks, row-major.
   --  @param Block_Columns Blocks (and MCUs) per row.
   --  @param Block_Rows Block (and MCU) rows.
   --  @param Restart MCUs per restart interval; 0 disables predictor resets.
   --  @param DC_Definition Receives the DC table for all four components.
   --  @param AC_Definition Receives the AC table for all four components.
   procedure Optimized_Definitions_For_CMYK_Blocks
     (C_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      M_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Y_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      K_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Block_Columns : Positive;
      Block_Rows : Positive;
      Restart : Restart_Interval;
      DC_Definition : out Huffman.Huffman_Definition;
      AC_Definition : out Huffman.Huffman_Definition);
end Jpeglib.Internal.Encoder_Huffman_Optimization;
