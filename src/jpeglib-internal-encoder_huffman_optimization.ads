with Jpeglib.Coefficients;
with Jpeglib.Internal.Huffman;
with Jpeglib.Internal.Image_Blocks;

--  @summary
--  Huffman tables built from the symbols an encode emits (T.81 K.2).
--  @description
--  Each procedure counts the symbols the scan encoders of Encoder_Baseline_Scans or
--  Encoder_Progressive_Scans emit for the given blocks, scan by scan as they code them, and passes
--  the counts to Huffman.Optimized_Definition: DC difference categories, with one prediction per
--  component that the restart bookkeeping resets to 0 after every Restart MCUs of a scan (T.81 E.1.4,
--  F.1.1.5.1), and AC run/size symbols, ZRL and EOB in zigzag order (T.81 F.1.2.2, G.1.2.2, G.1.2.3).
--  A table therefore has a code for every symbol the encode needs. With Refine the counts follow the
--  progressions of Encoder_Progressive_Scans with refinement: DC first scans at the point transform
--  Encoder_Progressive_Scans.First_Point_Transform (True) (the DC refinement scans code raw bits and
--  use no table) and, in the AC table, the AC first scan together with every AC refinement scan.
package Jpeglib.Internal.Encoder_Huffman_Optimization is
   pragma Preelaborate;

   --  Build DC and AC Huffman tables for the scans of a single component: one sequential scan, or
   --  the progressive DC and AC scans of Encoder_Progressive_Scans.Encode_Progressive_Blocks and
   --  Encode_Progressive_Component_Blocks (non-interleaved, one block an MCU).
   --  @param Blocks The quantized blocks, natural (row-major) coefficient order, in scan order.
   --  @param Restart MCUs (here: blocks) per restart interval; 0 disables predictor resets.
   --  @param DC_Definition Receives the DC table built from the DC category counts.
   --  @param AC_Definition Receives the AC table built from the AC symbol counts.
   --  @param Refine False for sequential coding, or progressive coding without refinement (Al = 0);
   --  True for the progressive coding with refinement scans.
   --  @param Zero_Residual_Frame True to count as well a following frame of the same size whose
   --  blocks are all zero (the differential frame of a hierarchical encode): DC category 0 and EOB
   --  once a block.
   procedure Optimized_Definitions_For_Blocks
     (Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval;
      DC_Definition : out Huffman.Huffman_Definition;
      AC_Definition : out Huffman.Huffman_Definition;
      Refine : Boolean := False;
      Zero_Residual_Frame : Boolean := False);

   --  Build Huffman tables for one interleaved sequential Y, Cb, Cr scan: one DC and one AC table for
   --  luma, and one DC and one AC table shared by Cb and Cr. MCUs are visited row by row; each MCU
   --  counts Chroma_Vertical_Factor * Chroma_Horizontal_Factor luma blocks, then one Cb and one Cr
   --  block. Each component keeps its own DC prediction, all reset after every Restart MCUs.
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
   --  @param Zero_Residual_Frame True to count as well a following frame of the same layout whose
   --  blocks are all zero: DC category 0 and EOB once a block.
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
      Chroma_AC_Definition : out Huffman.Huffman_Definition;
      Zero_Residual_Frame : Boolean := False);

   --  Build Huffman tables for the scans of Encoder_Progressive_Scans.Encode_Progressive_YCbCr_Blocks:
   --  the interleaved DC first scan over every MCU (as Optimized_Definitions_For_YCbCr_Blocks counts
   --  DC, at the scan's point transform), and the non-interleaved AC scans of each component, which
   --  cover only the blocks the component's samples reach (T.81 A.2.2), not the MCU padding.
   --  @param Y_Blocks The luma blocks, row-major with Y_Block_Columns blocks per row.
   --  @param Cb_Blocks The Cb blocks, row-major with C_Block_Columns blocks per row.
   --  @param Cr_Blocks The Cr blocks, row-major with C_Block_Columns blocks per row.
   --  @param Y_Block_Columns Luma blocks per block row, MCU padding included.
   --  @param C_Block_Columns Chroma blocks per block row, MCU padding included.
   --  @param Y_Component_Block_Columns Luma blocks per row of the non-interleaved scans.
   --  @param Y_Component_Block_Rows Luma block rows of the non-interleaved scans.
   --  @param Chroma_Component_Block_Columns Chroma blocks per row of the non-interleaved scans.
   --  @param Chroma_Component_Block_Rows Chroma block rows of the non-interleaved scans.
   --  @param MCU_Columns MCUs per MCU row.
   --  @param MCU_Rows MCU rows.
   --  @param Layout The chroma subsampling factors, which give the luma blocks per MCU.
   --  @param Restart MCUs per restart interval; 0 disables predictor resets.
   --  @param Refine Whether the progression has refinement scans.
   --  @param Luma_DC_Definition Receives the luma DC table.
   --  @param Luma_AC_Definition Receives the luma AC table.
   --  @param Chroma_DC_Definition Receives the DC table for Cb and Cr together.
   --  @param Chroma_AC_Definition Receives the AC table for Cb and Cr together.
   procedure Optimized_Definitions_For_Progressive_YCbCr_Blocks
     (Y_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Cb_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Cr_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Y_Block_Columns : Positive;
      C_Block_Columns : Positive;
      Y_Component_Block_Columns : Positive;
      Y_Component_Block_Rows : Positive;
      Chroma_Component_Block_Columns : Positive;
      Chroma_Component_Block_Rows : Positive;
      MCU_Columns : Positive;
      MCU_Rows : Positive;
      Layout : Image_Blocks.Subsampling_Layout;
      Restart : Restart_Interval;
      Refine : Boolean;
      Luma_DC_Definition : out Huffman.Huffman_Definition;
      Luma_AC_Definition : out Huffman.Huffman_Definition;
      Chroma_DC_Definition : out Huffman.Huffman_Definition;
      Chroma_AC_Definition : out Huffman.Huffman_Definition);

   --  Build one DC table and one AC table shared by all four components of an unsubsampled
   --  four-component image: for one interleaved sequential scan (each MCU one block of each of C, M,
   --  Y and K at the same row-major position) or for the four non-interleaved progressive component
   --  progressions of Encoder_Progressive_Scans.Encode_Progressive_Component_Blocks, which restart
   --  after the same blocks. Each component keeps its own DC prediction, all reset after every
   --  Restart MCUs.
   --  @param C_Blocks The first component's blocks, row-major.
   --  @param M_Blocks The second component's blocks, row-major.
   --  @param Y_Blocks The third component's blocks, row-major.
   --  @param K_Blocks The fourth component's blocks, row-major.
   --  @param Block_Columns Blocks (and MCUs) per row.
   --  @param Block_Rows Block (and MCU) rows.
   --  @param Restart MCUs per restart interval; 0 disables predictor resets.
   --  @param DC_Definition Receives the DC table for all four components.
   --  @param AC_Definition Receives the AC table for all four components.
   --  @param Refine False for sequential coding or progressive coding without refinement; True for
   --  the progressive coding with refinement scans.
   --  @param Zero_Residual_Frame True to count as well a following frame of the same layout whose
   --  blocks are all zero: DC category 0 and EOB once a block of each component.
   procedure Optimized_Definitions_For_CMYK_Blocks
     (C_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      M_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Y_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      K_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Block_Columns : Positive;
      Block_Rows : Positive;
      Restart : Restart_Interval;
      DC_Definition : out Huffman.Huffman_Definition;
      AC_Definition : out Huffman.Huffman_Definition;
      Refine : Boolean := False;
      Zero_Residual_Frame : Boolean := False);

   --  Build one DC table and one AC table shared by the grey and the alpha component of a Gray_Alpha_16
   --  image, both sampled 1x1: for the interleaved sequential scan of
   --  Encoder_Baseline_Scans.Encode_Gray_Alpha_Blocks (each MCU one grey and one alpha block at the same
   --  position, T.81 A.2.3) or for the non-interleaved progressive scans of each component (one block an
   --  MCU, A.2.2), which restart after the same blocks. Each component keeps its own DC prediction, both
   --  reset after every Restart MCUs (E.1.4, F.1.1.5.1). One shared pair keeps the single DC and AC table
   --  the frame headers declare for both components.
   --  @param Gray_Blocks The grey component's blocks, in scan order.
   --  @param Alpha_Blocks The alpha component's blocks, in scan order; as many as Gray_Blocks.
   --  @param Restart MCUs per restart interval; 0 disables predictor resets.
   --  @param DC_Definition Receives the DC table for both components.
   --  @param AC_Definition Receives the AC table for both components.
   --  @param Refine False for sequential coding or progressive coding without refinement; True for
   --  the progressive coding with refinement scans.
   --  @param Zero_Residual_Frame True to count as well a following frame of the same layout whose
   --  blocks are all zero: DC category 0 and EOB once a block of each component.
   procedure Optimized_Definitions_For_Gray_Alpha_Blocks
     (Gray_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Alpha_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval;
      DC_Definition : out Huffman.Huffman_Definition;
      AC_Definition : out Huffman.Huffman_Definition;
      Refine : Boolean := False;
      Zero_Residual_Frame : Boolean := False)
     with Pre => Gray_Blocks'Length = Alpha_Blocks'Length;
end Jpeglib.Internal.Encoder_Huffman_Optimization;
