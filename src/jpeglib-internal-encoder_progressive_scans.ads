with Jpeglib.Coefficients;
with Jpeglib.Internal.Huffman;
with Jpeglib.Internal.Image_Blocks;
with Jpeglib.Results;
with Jpeglib.Streams;

--  @summary
--  The scans of progressive Huffman DCT frames (T.81 G.1.2).
--  @description
--  The progressions written here use spectral selection with an optional fixed successive
--  approximation: a DC scan (Ss = Se = 0) and an AC scan of coefficients 1 .. 63, either at full
--  precision (Al = 0) or, when refining, first with the two low bits dropped (Al = 2) and then two
--  DC and AC refinement passes (Ah = Al + 1, Al = 1, then 0). AC scans code each block on its own,
--  ending it with EOB; no EOB runs span blocks. Restart markers follow every Restart MCUs of a scan
--  (one block an MCU in a non-interleaved scan) and reset the DC predictors; the last byte of each
--  scan is padded with 1 bits. Encode_Progressive_Component_Scan and
--  Encode_Progressive_Component_Grid write only the entropy-coded data, after the caller's SOS
--  header; the other functions write the SOS headers too. The blocks are coded as given, in natural
--  coefficient order. Errors: Huffman_Invalid_Definition when a definition does not compile or lacks a code
--  the data needs; Coefficient_Invalid_Encoding when a value needs more than 16 bits;
--  Restart_Invalid_State when the restart bookkeeping breaks; or the write failure (the failure
--  Output reports, or Output_Limit_Exceeded for a short write).
package Jpeglib.Internal.Encoder_Progressive_Scans is
   pragma Preelaborate;

   --  The point transform Al of the first DC and AC scans: 2 when the progression refines (two
   --  refinement passes follow, at Al = 1 and then 0), 0 when it does not.
   --  @param Refine Whether the progression has refinement scans.
   --  @return The first scans' Al.
   function First_Point_Transform (Refine : Boolean) return Successive_Approximation_Value is
     (if Refine then 2 else 0);

   --  Write all scans, SOS headers included, of a single-component progressive frame: DC and AC 1 .. 63
   --  scans, followed when Refine is True by the two refinement passes. Every SOS names component 1 and
   --  Huffman tables 0.
   --  @param Output Receives the SOS segments and their entropy-coded data.
   --  @param DC_Definition The DC Huffman table, used by the DC first scan.
   --  @param AC_Definition The AC Huffman table, used by the AC first and refinement scans.
   --  @param Blocks The component's blocks in scan order (row-major).
   --  @param Restart Blocks between restart markers within each scan; 0 for none.
   --  @param Refine False for two scans at Al = 0; True for the first scans at Al = 2 and four
   --  refinement scans after them.
   --  @return Success, or the first failure (see the package description) of a header or a scan.
   function Encode_Progressive_Blocks
     (Output : in out Streams.Destination'Class;
      DC_Definition : Huffman.Huffman_Definition;
      AC_Definition : Huffman.Huffman_Definition;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval;
      Refine : Boolean) return Results.Result;

   --  Write the entropy-coded data of one non-interleaved progressive scan of one component, coding
   --  the blocks in array order: DC first, DC refinement, AC first or AC refinement (1 .. 63)
   --  according to DC_Scan and Refinement.
   --  @param Output Receives the entropy-coded segment.
   --  @param Definition The scan's Huffman table: DC for a DC first scan, AC for AC scans. A DC
   --  refinement scan writes raw bits and ignores it; every other scan, AC refinement included, returns
   --  the failure to compile it before writing anything.
   --  @param Blocks The component's blocks in scan order (row-major), one an MCU.
   --  @param Restart Blocks between restart markers; 0 for none. No marker follows the last block.
   --  @param DC_Scan True for a DC scan, False for an AC scan of coefficients 1 .. 63.
   --  @param Refinement True for a refinement scan (Ah = Al + 1), False for a first scan.
   --  @param Al The point transform: the bit position a refinement scan sends, or the number of low bits
   --  a first scan drops.
   --  @return Success, or a failure listed in the package description.
   function Encode_Progressive_Component_Scan
     (Output : in out Streams.Destination'Class;
      Definition : Huffman.Huffman_Definition;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval;
      DC_Scan : Boolean;
      Refinement : Boolean;
      Al : Successive_Approximation_Value) return Results.Result;

   --  Write the SOS header of a non-interleaved progressive scan of Component (Ss .. Se 0 .. 0 for DC,
   --  1 .. 63 for AC; Ah = Al + 1 when refining, else 0), then its data as
   --  Encode_Progressive_Component_Scan does.
   --  @param Output Receives the SOS segment and the entropy-coded segment.
   --  @param Definition The scan's Huffman table, as for Encode_Progressive_Component_Scan.
   --  @param Component The component identifier written to the SOS header.
   --  @param Blocks The component's blocks in scan order (row-major), one an MCU.
   --  @param Restart Blocks between restart markers; 0 for none.
   --  @param DC_Scan True for a DC scan, False for an AC scan of coefficients 1 .. 63.
   --  @param Refinement True for a refinement scan, False for a first scan.
   --  @param Al The point transform, written to the SOS header and used for the data.
   --  @param DC_Table The DC table selector written to the SOS header.
   --  @param AC_Table The AC table selector written to the SOS header.
   --  @return Success, the SOS write failure, or a failure of Encode_Progressive_Component_Scan.
   function Encode_Progressive_Component_Scan_With_Header
     (Output : in out Streams.Destination'Class;
      Definition : Huffman.Huffman_Definition;
      Component : Component_Identifier;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval;
      DC_Scan : Boolean;
      Refinement : Boolean;
      Al : Successive_Approximation_Value;
      DC_Table : Huffman_Table_Index := 0;
      AC_Table : Huffman_Table_Index := 0) return Results.Result;

   --  Write all non-interleaved scans, SOS headers included, of one component of a progressive frame:
   --  a DC scan and an AC 1 .. 63 scan, followed when Refine is True by a DC and an AC refinement scan
   --  at Al = 1 and again at Al = 0.
   --  @param Output Receives the SOS segments and their entropy-coded data.
   --  @param DC_Definition The DC Huffman table, used by the DC first scan.
   --  @param AC_Definition The AC Huffman table, used by the AC scans.
   --  @param Component The component identifier written to each SOS header.
   --  @param Blocks The component's blocks in scan order (row-major), one an MCU.
   --  @param Restart Blocks between restart markers within each scan; 0 for none.
   --  @param Refine False for two scans at Al = 0; True for the first scans at Al = 2 and four
   --  refinement scans after them.
   --  @param DC_Table The DC table selector written to each SOS header.
   --  @param AC_Table The AC table selector written to each SOS header.
   --  @return Success, or the first failure of a scan (see Encode_Progressive_Component_Scan_With_Header).
   function Encode_Progressive_Component_Blocks
     (Output : in out Streams.Destination'Class;
      DC_Definition : Huffman.Huffman_Definition;
      AC_Definition : Huffman.Huffman_Definition;
      Component : Component_Identifier;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval;
      Refine : Boolean;
      DC_Table : Huffman_Table_Index := 0;
      AC_Table : Huffman_Table_Index := 0) return Results.Result;

   --  Write the entropy-coded data of one non-interleaved progressive scan over the top-left
   --  Block_Columns x Block_Rows blocks of a component grid that is Source_Block_Columns blocks wide,
   --  in row-major order, skipping the grid's other blocks (such as MCU padding).
   --  @param Output Receives the entropy-coded segment.
   --  @param Definition The scan's Huffman table, as for Encode_Progressive_Component_Scan.
   --  @param Blocks The component's whole block grid in row-major order.
   --  @param Block_Columns Blocks a row to code; at most Source_Block_Columns, otherwise
   --  Internal_Invariant_Failed.
   --  @param Block_Rows Block rows to code.
   --  @param Source_Block_Columns Blocks a row of Blocks.
   --  @param Restart Blocks between restart markers; 0 for none. No marker follows the last block.
   --  @param DC_Scan True for a DC scan, False for an AC scan of coefficients 1 .. 63.
   --  @param Refinement True for a refinement scan, False for a first scan.
   --  @param Al The point transform, as for Encode_Progressive_Component_Scan.
   --  @return Success; Output_Limit_Exceeded when Block_Columns x Block_Rows exceeds Positive'Last;
   --  Internal_Invariant_Failed when a block lies past the end of Blocks or on an unexpected
   --  Constraint_Error; or a failure listed in the package description.
   function Encode_Progressive_Component_Grid
     (Output : in out Streams.Destination'Class;
      Definition : Huffman.Huffman_Definition;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Block_Columns : Positive;
      Block_Rows : Positive;
      Source_Block_Columns : Positive;
      Restart : Restart_Interval;
      DC_Scan : Boolean;
      Refinement : Boolean;
      Al : Successive_Approximation_Value) return Results.Result;

   --  Write all scans, SOS headers included, of a three-component YCbCr progressive frame: one
   --  interleaved DC first scan of Y, Cb and Cr (MCUs as in a sequential interleaved scan), then an AC
   --  first scan of each component; when Refine is True, then at Al = 1 and again at Al = 0 a DC
   --  refinement scan of each component followed by an AC refinement scan of each. Y uses table
   --  selectors 0 and Cb and Cr selectors 1; component identifiers are 1, 2 and 3.
   --  @param Output Receives the SOS segments and their entropy-coded data.
   --  @param Luma_DC_Definition The DC Huffman table for Y in the DC first scan.
   --  @param Luma_AC_Definition The AC Huffman table for Y.
   --  @param Chroma_DC_Definition The DC Huffman table for Cb and Cr in the DC first scan.
   --  @param Chroma_AC_Definition The AC Huffman table for Cb and Cr.
   --  @param Y_Blocks The Y grid in row-major order, Y_Block_Columns a row, covering every MCU.
   --  @param Cb_Blocks The Cb grid in row-major order, C_Block_Columns a row, one block an MCU.
   --  @param Cr_Blocks The Cr grid, laid out as Cb_Blocks.
   --  @param Y_Block_Columns Blocks a row of Y_Blocks.
   --  @param C_Block_Columns Blocks a row of Cb_Blocks and of Cr_Blocks.
   --  @param Y_Component_Block_Columns Y blocks a row that the non-interleaved Y scans code (those the
   --  component's samples reach, T.81 A.2.2).
   --  @param Y_Component_Block_Rows Y block rows that the non-interleaved Y scans code.
   --  @param Chroma_Component_Block_Columns Cb and Cr blocks a row that their non-interleaved scans code.
   --  @param Chroma_Component_Block_Rows Cb and Cr block rows that their non-interleaved scans code.
   --  @param MCU_Columns MCUs a row of the interleaved DC scan.
   --  @param MCU_Rows MCU rows of the interleaved DC scan.
   --  @param Layout Y's sampling factors relative to the chroma components: 1, 2 or 4 across, 1 or 2 down.
   --  @param Restart MCUs (DC first scan) or blocks (other scans) between restart markers within each
   --  scan; 0 for none.
   --  @param Refine False for four scans at Al = 0; True for those scans at Al = 2 and twelve refinement
   --  scans after them.
   --  @return Success, or the first failure (see the package description and
   --  Encode_Progressive_Component_Grid) of a header or a scan. A block index outside an array in the
   --  DC first scan raises Constraint_Error.
   function Encode_Progressive_YCbCr_Blocks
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
      Y_Component_Block_Columns : Positive;
      Y_Component_Block_Rows : Positive;
      Chroma_Component_Block_Columns : Positive;
      Chroma_Component_Block_Rows : Positive;
      MCU_Columns : Positive;
      MCU_Rows : Positive;
      Layout : Image_Blocks.Subsampling_Layout;
      Restart : Restart_Interval;
      Refine : Boolean) return Results.Result;
end Jpeglib.Internal.Encoder_Progressive_Scans;
