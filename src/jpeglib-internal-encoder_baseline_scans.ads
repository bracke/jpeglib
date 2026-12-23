with Jpeglib.Coefficients;
with Jpeglib.Internal.Huffman;
with Jpeglib.Internal.Image_Blocks;
with Jpeglib.Results;
with Jpeglib.Streams;

--  @summary
--  The entropy-coded data of sequential Huffman DCT scans (baseline and extended sequential).
--  @description
--  Each function compiles the Huffman definitions it is given, then writes the entropy-coded
--  segment of one scan to Output: every block's DC difference and AC run/size symbols
--  (T.81 F.1.2), with byte stuffing, and RSTn markers every Restart MCUs, resetting the DC
--  predictors after each. The last byte is padded with 1 bits. The caller writes the SOS header
--  before and the next marker after. The blocks are coded as given, in natural coefficient order.
package Jpeglib.Internal.Encoder_Baseline_Scans is
   pragma Preelaborate;

   --  Write a non-interleaved sequential scan of one component: each block is one MCU, coded in
   --  array order.
   --  @param Output Receives the entropy-coded segment.
   --  @param DC_Definition The DC Huffman table; must compile and have a code for every DC difference
   --  category the blocks need.
   --  @param AC_Definition The AC Huffman table; must compile and have a code for every run/size symbol,
   --  ZRL (16#F0#) and EOB (0) the blocks need.
   --  @param Blocks The component's blocks in scan order (row-major).
   --  @param Restart Blocks between restart markers; 0 for none. No marker follows the last block.
   --  @return Success; Huffman_Invalid_Definition when a definition does not compile or lacks a needed
   --  code; Coefficient_Invalid_Encoding when a DC difference or coefficient needs more than 16 bits;
   --  Restart_Invalid_State when the restart bookkeeping breaks; or the write failure (the failure
   --  Output reports, or Output_Limit_Exceeded for a short write).
   function Encode_Blocks
     (Output : in out Streams.Destination'Class;
      DC_Definition : Huffman.Huffman_Definition;
      AC_Definition : Huffman.Huffman_Definition;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval) return Results.Result;

   --  Write an interleaved sequential scan of Y, Cb and Cr. Each MCU holds the Layout's
   --  Chroma_Horizontal_Factor x Chroma_Vertical_Factor Y blocks, row by row, then one Cb and one Cr
   --  block; Y uses the luma tables and Cb and Cr the chroma tables.
   --  @param Output Receives the entropy-coded segment.
   --  @param Luma_DC_Definition The DC Huffman table for Y.
   --  @param Luma_AC_Definition The AC Huffman table for Y.
   --  @param Chroma_DC_Definition The DC Huffman table for Cb and Cr.
   --  @param Chroma_AC_Definition The AC Huffman table for Cb and Cr.
   --  @param Y_Blocks The Y blocks in row-major order, Y_Block_Columns a row, covering every MCU.
   --  @param Cb_Blocks The Cb blocks in row-major order, C_Block_Columns a row, one an MCU.
   --  @param Cr_Blocks The Cr blocks, laid out as Cb_Blocks.
   --  @param Y_Block_Columns Y blocks a row of Y_Blocks; at least MCU_Columns x Chroma_Horizontal_Factor.
   --  @param C_Block_Columns Blocks a row of Cb_Blocks and of Cr_Blocks; at least MCU_Columns.
   --  @param MCU_Columns MCUs a row.
   --  @param MCU_Rows MCU rows.
   --  @param Layout Y's sampling factors relative to the chroma components: 1, 2 or 4 across, 1 or 2 down.
   --  @param Restart MCUs between restart markers; 0 for none. No marker follows the last MCU.
   --  @return Success; Huffman_Invalid_Definition when a definition does not compile or lacks a needed
   --  code; Coefficient_Invalid_Encoding when a DC difference or coefficient needs more than 16 bits;
   --  Restart_Invalid_State when the restart bookkeeping breaks; or the write failure (the failure
   --  Output reports, or Output_Limit_Exceeded for a short write). A block index outside an array
   --  raises Constraint_Error.
   function Encode_YCbCr_Blocks
     (Output : in out Streams.Destination'Class;
      Luma_DC_Definition : Huffman.Huffman_Definition;
      Luma_AC_Definition : Huffman.Huffman_Definition;
      Chroma_DC_Definition : Huffman.Huffman_Definition;
      Chroma_AC_Definition : Huffman.Huffman_Definition;
      Y_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Cb_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Cr_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Y_Block_Columns : Positive;
      C_Block_Columns : Positive;
      MCU_Columns : Positive;
      MCU_Rows : Positive;
      Layout : Image_Blocks.Subsampling_Layout;
      Restart : Restart_Interval) return Results.Result;

   --  Write an interleaved sequential scan of four unsubsampled components: each MCU is one block of
   --  C, M, Y and K, in that order, all coded with the same pair of Huffman tables.
   --  @param Output Receives the entropy-coded segment.
   --  @param DC_Definition The DC Huffman table for all four components.
   --  @param AC_Definition The AC Huffman table for all four components.
   --  @param C_Blocks The first component's blocks in row-major order, Block_Columns a row.
   --  @param M_Blocks The second component's blocks, laid out as C_Blocks.
   --  @param Y_Blocks The third component's blocks, laid out as C_Blocks.
   --  @param K_Blocks The fourth component's blocks, laid out as C_Blocks.
   --  @param Block_Columns Blocks (MCUs) a row of each component.
   --  @param Block_Rows Block (MCU) rows of each component.
   --  @param Restart MCUs between restart markers; 0 for none. No marker follows the last MCU.
   --  @return Success; Huffman_Invalid_Definition when a definition does not compile or lacks a needed
   --  code; Coefficient_Invalid_Encoding when a DC difference or coefficient needs more than 16 bits;
   --  Restart_Invalid_State when the restart bookkeeping breaks; or the write failure (the failure
   --  Output reports, or Output_Limit_Exceeded for a short write). A block index outside an array
   --  raises Constraint_Error.
   function Encode_CMYK_Blocks
     (Output : in out Streams.Destination'Class;
      DC_Definition : Huffman.Huffman_Definition;
      AC_Definition : Huffman.Huffman_Definition;
      C_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      M_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Y_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      K_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Block_Columns : Positive;
      Block_Rows : Positive;
      Restart : Restart_Interval) return Results.Result;

   --  Write an interleaved sequential scan of two unsubsampled components, grey and alpha: each MCU
   --  is the grey block then the alpha block at the same position (T.81 A.2.3), both coded with the
   --  same pair of Huffman tables. Each component has its own DC prediction (T.81 F.1.2.1.1); both
   --  are reset to 0 after every Restart MCUs, an MCU being the two blocks (T.81 E.1.4).
   --  @param Output Receives the entropy-coded segment.
   --  @param DC_Definition The DC Huffman table for both components.
   --  @param AC_Definition The AC Huffman table for both components.
   --  @param Gray_Blocks The first component's blocks in scan (row-major) order.
   --  @param Alpha_Blocks The second component's blocks, as many as Gray_Blocks and in the same order.
   --  @param Restart MCUs between restart markers; 0 for none. No marker follows the last MCU.
   --  @return Success; Internal_Invariant_Failed when the two arrays differ in length; otherwise as
   --  Encode_CMYK_Blocks.
   function Encode_Gray_Alpha_Blocks
     (Output : in out Streams.Destination'Class;
      DC_Definition : Huffman.Huffman_Definition;
      AC_Definition : Huffman.Huffman_Definition;
      Gray_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Alpha_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval) return Results.Result;
end Jpeglib.Internal.Encoder_Baseline_Scans;
