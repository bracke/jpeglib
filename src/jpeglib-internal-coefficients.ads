with Interfaces;
with Jpeglib.Coefficients;
with Jpeglib.Internal.Arithmetic;
with Jpeglib.Internal.Bit_Streams;
with Jpeglib.Internal.Frames;
with Jpeglib.Internal.Huffman;
with Jpeglib.Internal.Progressive;
with Jpeglib.Internal.Scans;
with Jpeglib.Results;

--  @summary
--  Huffman and arithmetic entropy coding of JPEG DCT coefficient blocks and scans (ITU-T T.81 F, G).
package Jpeglib.Internal.Coefficients is
   pragma Preelaborate;

   --  The DC prediction of a component: the previous block's (point-transformed) DC value, 0 at the start
   --  of a scan and after each restart.
   type DC_Predictor is new Interfaces.Integer_32;
   --  One DC prediction per component of a scan or frame.
   type Predictor_Array is array (Component_Index) of DC_Predictor;
   --  Blocks still covered by the current end-of-band run of a progressive AC scan.
   type EOB_Run_Count is range 0 .. 65_535;

   --  One decoded block.
   --  @field Outcome Success, or why the block could not be decoded.
   --  @field Block The quantized coefficients in natural order; not meaningful on failure.
   type Block_Result is record
      Outcome : Results.Result := Results.Success;
      Block : Jpeglib.Coefficients.DCT_Block := [others => 0];
   end record;

   --  Decodes one Huffman-coded block of a sequential scan (T.81 F.2.2).
   --  @param Bits The scan's bit reader.
   --  @param DC_Table The component's DC table.
   --  @param AC_Table The component's AC table.
   --  @param Predictor The component's DC prediction, updated.
   --  @return The block in natural order, or the failure (a read failure or Coefficient_Invalid_Encoding).
   function Decode_Baseline_Block
     (Bits : in out Bit_Streams.Bit_Reader;
      DC_Table : Huffman.Compiled_Huffman;
      AC_Table : Huffman.Compiled_Huffman;
      Predictor : in out DC_Predictor) return Block_Result;

   --  Decodes the DC coefficient of a block in a first DC scan.
   --  @param Bits The scan's bit reader.
   --  @param DC_Table The component's DC table.
   --  @param Predictor The component's DC prediction, in point-transformed units; updated.
   --  @param Al The point transform: the DC value is multiplied by 2 ** Al.
   --  @param Block The block; only its DC coefficient is written.
   --  @return Success, the bit reader's read failure, or Coefficient_Invalid_Encoding for a code the block cannot hold.
   function Decode_Progressive_DC_First
     (Bits : in out Bit_Streams.Bit_Reader;
      DC_Table : Huffman.Compiled_Huffman;
      Predictor : in out DC_Predictor;
      Al : Successive_Approximation_Value;
      Block : in out Jpeglib.Coefficients.DCT_Block) return Results.Result;

   --  Decodes one DC refinement bit of a block.
   --  @param Bits The scan's bit reader.
   --  @param Al The point transform: the bit refines bit Al.
   --  @param Block The block; a set bit adds 2 ** Al to its DC coefficient if that bit is clear.
   --  @return Success, the bit reader's read failure, or Coefficient_Invalid_Encoding for a code the block cannot hold.
   function Decode_Progressive_DC_Refine
     (Bits : in out Bit_Streams.Bit_Reader;
      Al : Successive_Approximation_Value;
      Block : in out Jpeglib.Coefficients.DCT_Block) return Results.Result;

   --  Decodes the band Ss .. Se of a block in a first AC scan, or counts the block off a pending end-of-band run.
   --  @param Bits The scan's bit reader.
   --  @param AC_Table The component's AC table.
   --  @param Ss The first coefficient of the band, in zigzag order (1 .. Se).
   --  @param Se The last coefficient of the band.
   --  @param Al The point transform: values are multiplied by 2 ** Al.
   --  @param Block The block, updated in its band.
   --  @param EOB_Run Blocks still covered by an end-of-band run, updated.
   --  @return Success, the bit reader's read failure, or Coefficient_Invalid_Encoding for a code the block cannot hold.
   function Decode_Progressive_AC_First
     (Bits : in out Bit_Streams.Bit_Reader;
      AC_Table : Huffman.Compiled_Huffman;
      Ss : Spectral_Selection_Index;
      Se : Spectral_Selection_Index;
      Al : Successive_Approximation_Value;
      Block : in out Jpeglib.Coefficients.DCT_Block;
      EOB_Run : in out EOB_Run_Count) return Results.Result;

   --  Decodes the band Ss .. Se of a block in a refining AC scan, as libjpeg's
   --  decode_mcu_AC_refine.
   --  @param Bits The scan's bit reader.
   --  @param AC_Table The component's AC table.
   --  @param Ss The first coefficient of the band, in zigzag order (1 .. Se).
   --  @param Se The last coefficient of the band.
   --  @param Al The point transform: refinements are of bit Al.
   --  @param Block The block, updated in its band.
   --  @param EOB_Run Blocks still covered by an end-of-band run, updated.
   --  @return Success, the bit reader's read failure, or Coefficient_Invalid_Encoding for a code the block cannot hold.
   function Decode_Progressive_AC_Refine
     (Bits : in out Bit_Streams.Bit_Reader;
      AC_Table : Huffman.Compiled_Huffman;
      Ss : Spectral_Selection_Index;
      Se : Spectral_Selection_Index;
      Al : Successive_Approximation_Value;
      Block : in out Jpeglib.Coefficients.DCT_Block;
      EOB_Run : in out EOB_Run_Count) return Results.Result;

   --  Huffman-codes one block of a sequential scan.
   --  @param Bits The bit writer.
   --  @param DC_Table The component's DC table.
   --  @param AC_Table The component's AC table.
   --  @param Predictor The component's DC prediction; the block's DC value once it is coded.
   --  @param Block The quantized coefficients in natural order.
   --  @return Success, Coefficient_Invalid_Encoding for a value that cannot be coded, or a write failure.
   function Encode_Baseline_Block
     (Bits : in out Bit_Streams.Bit_Writer;
      DC_Table : Huffman.Compiled_Huffman;
      AC_Table : Huffman.Compiled_Huffman;
      Predictor : in out DC_Predictor;
      Block : Jpeglib.Coefficients.DCT_Block) return Results.Result;

   --  Huffman-codes one lossless prediction difference, as a DC difference is coded; 32768 is category 16
   --  without extra bits (T.81 Table H.2).
   --  @param Bits The bit writer.
   --  @param DC_Table The component's table.
   --  @param Difference The prediction difference.
   --  @return Success, Coefficient_Invalid_Encoding for a value that cannot be coded, or a write failure.
   function Encode_Lossless_Difference
     (Bits : in out Bit_Streams.Bit_Writer;
      DC_Table : Huffman.Compiled_Huffman;
      Difference : Interfaces.Integer_32) return Results.Result;

   --  Codes the point-transformed DC coefficient of a block in a first DC scan.
   --  @param Bits The bit writer.
   --  @param DC_Table The component's DC table.
   --  @param Predictor The component's point-transformed DC prediction; updated once the block is coded.
   --  @param Block The coefficients; only the DC coefficient is used.
   --  @param Al The point transform.
   --  @return Success, Coefficient_Invalid_Encoding for a value that cannot be coded, or a write failure.
   function Encode_Progressive_DC_First_Block
     (Bits : in out Bit_Streams.Bit_Writer;
      DC_Table : Huffman.Compiled_Huffman;
      Predictor : in out DC_Predictor;
      Block : Jpeglib.Coefficients.DCT_Block;
      Al : Successive_Approximation_Value := 0) return Results.Result;

   --  Writes the DC refinement bit of a block: bit Al of its DC coefficient.
   --  @param Bits The bit writer.
   --  @param Block The coefficients; only the DC coefficient is used.
   --  @param Al The point transform of this scan.
   --  @return Success, or a write failure.
   function Encode_Progressive_DC_Refine_Block
     (Bits : in out Bit_Streams.Bit_Writer;
      Block : Jpeglib.Coefficients.DCT_Block;
      Al : Successive_Approximation_Value := 0) return Results.Result;

   --  Codes coefficients 1 .. 63 of a block in a first AC scan, ending with EOB if trailing ones are zero;
   --  no end-of-band run spans blocks.
   --  @param Bits The bit writer.
   --  @param AC_Table The component's AC table.
   --  @param Block The coefficients in natural order, before the point transform.
   --  @param Al The point transform: coefficients are divided by 2 ** Al.
   --  @return Success, Coefficient_Invalid_Encoding for a value that cannot be coded, or a write failure.
   function Encode_Progressive_AC_First_Block
     (Bits : in out Bit_Streams.Bit_Writer;
      AC_Table : Huffman.Compiled_Huffman;
      Block : Jpeglib.Coefficients.DCT_Block;
      Al : Successive_Approximation_Value := 0) return Results.Result;

   --  Codes the band Ss .. Se of a block in a refining AC scan: correction bits for coefficients already
   --  significant, sign bits for newly significant ones; no end-of-band run spans blocks.
   --  @param Bits The bit writer.
   --  @param AC_Table The component's AC table.
   --  @param Block The coefficients in natural order, before the point transform.
   --  @param Ss The first coefficient of the band, in zigzag order.
   --  @param Se The last coefficient of the band.
   --  @param Al The point transform of this scan.
   --  @return Success, Coefficient_Invalid_Encoding for a value that cannot be coded, or a write failure.
   function Encode_Progressive_AC_Refine_Block
     (Bits : in out Bit_Streams.Bit_Writer;
      AC_Table : Huffman.Compiled_Huffman;
      Block : Jpeglib.Coefficients.DCT_Block;
      Ss : Spectral_Selection_Index := 1;
      Se : Spectral_Selection_Index := 63;
      Al : Successive_Approximation_Value := 0) return Results.Result;

   --  The coefficient blocks of a scan or frame.
   subtype Block_Array is Jpeglib.Coefficients.DCT_Block_Array;

   --  Where a sequential scan decoder stores the blocks it decodes. A sequential frame may code its
   --  components in any order and grouping of scans, each component in exactly one scan (T.81 B.2.3,
   --  A.2); Component_Order and MCU_Order place every block by its component and position, so the
   --  frame's blocks do not depend on that order.
   --  @enum Scan_Order Each block after the previous one, in the order the scan codes them.
   --  @enum Component_Order Component after component in frame order, each over the blocks its samples
   --  reach (Block_Columns x Block_Rows) row by row; the MCU padding blocks an interleaved scan codes
   --  (T.81 A.2.4) are decoded and dropped.
   --  @enum MCU_Order MCU after MCU over the frame's MCUs, each MCU holding its components in frame order
   --  and each component's Hi x Vi blocks row by row; a scan of one component fills the blocks its samples
   --  reach and sets the component's MCU padding blocks to zero.
   type Block_Layout is (Scan_Order, Component_Order, MCU_Order);

   --  The result of coding a whole scan.
   --  @field Outcome Success, or the first failure.
   --  @field Blocks_Decoded Blocks decoded or encoded; on failure, at most the blocks completed before it.
   type Scan_Result is record
      Outcome : Results.Result := Results.Success;
      Blocks_Decoded : Block_Count := 0;
   end record;

   --  Decodes a whole Huffman-coded sequential scan into Blocks, from Blocks'First, with predictors from zero.
   --  @param Frame The frame.
   --  @param Scan The scan header.
   --  @param Tables The Huffman tables defined.
   --  @param Entropy The scan's entropy-coded data, read up to the marker that ends it.
   --  @param Blocks The blocks, written in decoding order (MCU order for an interleaved scan).
   --  @param Restart The restart interval in MCUs; 0 for none.
   --  @return The outcome and the blocks decoded: a failed frame or scan status, a missing table, a read failure,
   --  Coefficient_Invalid_Encoding or Restart_Invalid_State.
   function Decode_Baseline_Scan
     (Frame : Frames.Frame;
      Scan : Scans.Scan;
      Tables : Huffman.Huffman_State;
      Entropy : not null access Bit_Streams.Entropy_Reader;
      Blocks : in out Block_Array;
      Restart : Restart_Interval := 0) return Scan_Result;

   --  Decodes a Huffman-coded sequential scan, continuing from Next_Block and Predictors.
   --  @param Frame The frame.
   --  @param Scan The scan header.
   --  @param Tables The Huffman tables defined.
   --  @param Entropy The scan's entropy-coded data, read up to the marker that ends it.
   --  @param Blocks The blocks, written as Layout places them.
   --  @param Next_Block With Scan_Order, the index in Blocks of the next block to write, advanced past each
   --  block decoded; otherwise advanced, when the scan succeeds, by the blocks Layout holds for the scan's
   --  components.
   --  @param Predictors The DC predictions of the components, updated; reset to 0 at each restart.
   --  @param Restart The restart interval in MCUs; 0 for none.
   --  @param Layout Where the blocks go; Component_Order and MCU_Order index Blocks from Blocks'First.
   --  @return The outcome and the blocks decoded: a failed frame or scan status, a missing table, a read failure,
   --  Coefficient_Invalid_Encoding or Restart_Invalid_State.
   function Decode_Baseline_Scan
     (Frame : Frames.Frame;
      Scan : Scans.Scan;
      Tables : Huffman.Huffman_State;
      Entropy : not null access Bit_Streams.Entropy_Reader;
      Blocks : in out Block_Array;
      Next_Block : in out Natural;
      Predictors : in out Predictor_Array;
      Restart : Restart_Interval := 0;
      Layout : Block_Layout := Scan_Order) return Scan_Result;

   --  Decodes an arithmetic-coded sequential scan whose every block holds only a DC coefficient, sharing one
   --  set of DC and AC statistics; the statistics, contexts and predictors start afresh at every restart.
   --  @param Frame The frame.
   --  @param Scan The scan header.
   --  @param Tables The arithmetic conditioning tables defined.
   --  @param Entropy The scan's entropy-coded data, read up to the marker that ends it.
   --  @param Blocks The blocks, written in decoding order (MCU order for an interleaved scan).
   --  @param Next_Block Index in Blocks of the next block to write, advanced past each block decoded.
   --  @param Predictors The DC predictions of the components, updated; reset to 0 at each restart.
   --  @param DC_Bins The DC statistics, shared by the scan's components; updated.
   --  @param AC_Bins The AC statistics; only bin 0 is used; updated.
   --  @param DC_Contexts The DC contexts of the components, updated.
   --  @param Restart The restart interval in MCUs; 0 for none.
   --  @return The outcome and the blocks decoded: a failed frame or scan status, a missing table, a read failure,
   --  Coefficient_Invalid_Encoding or Restart_Invalid_State.
   function Decode_Arithmetic_DC_EOB_Scan
     (Frame : Frames.Frame;
      Scan : Scans.Scan;
      Tables : Arithmetic.Arithmetic_State;
      Entropy : not null access Bit_Streams.Entropy_Reader;
      Blocks : in out Block_Array;
      Next_Block : in out Natural;
      Predictors : in out Predictor_Array;
      DC_Bins : in out Arithmetic.Probability_Bin_Array;
      AC_Bins : in out Arithmetic.Probability_Bin_Array;
      DC_Contexts : in out Arithmetic.DC_Context_Array;
     Restart : Restart_Interval := 0) return Scan_Result
     with Pre => DC_Bins'First <= 0 and then DC_Bins'Last >= 48
                 and then AC_Bins'First <= 0 and then AC_Bins'Last >= 0;

   --  Decode an arithmetic-coded sequential scan, as libjpeg's decode_mcu:
   --  each DC and AC table keeps its own statistics, which start afresh
   --  with the scan and at every restart, and tables no DAC segment defined
   --  take the default conditioning.
   --  @param Frame The frame.
   --  @param Scan The scan header.
   --  @param Tables The arithmetic conditioning tables defined.
   --  @param Entropy The scan's entropy-coded data, read up to the marker that ends it.
   --  @param Blocks The blocks, written as Layout places them.
   --  @param Next_Block With Scan_Order, the index in Blocks of the next block to write, advanced past each
   --  block decoded; otherwise advanced, when the scan succeeds, by the blocks Layout holds for the scan's
   --  components.
   --  @param Predictors The DC predictions of the components, updated; reset to 0 at each restart.
   --  @param Restart The restart interval in MCUs; 0 for none.
   --  @param Layout Where the blocks go; Component_Order and MCU_Order index Blocks from Blocks'First.
   --  @return The outcome and the blocks decoded: a failed frame or scan status, a missing table, a read failure,
   --  Coefficient_Invalid_Encoding or Restart_Invalid_State.
   function Decode_Arithmetic_Sequential_Scan
     (Frame : Frames.Frame;
      Scan : Scans.Scan;
      Tables : Arithmetic.Arithmetic_State;
      Entropy : not null access Bit_Streams.Entropy_Reader;
      Blocks : in out Block_Array;
      Next_Block : in out Natural;
      Predictors : in out Predictor_Array;
      Restart : Restart_Interval := 0;
      Layout : Block_Layout := Scan_Order) return Scan_Result;

   --  Decode an arithmetic-coded progressive scan, as libjpeg's
   --  decode_mcu_DC_first, _DC_refine, _AC_first and _AC_refine: the
   --  statistics of the scan's tables start afresh with the scan and at
   --  every restart, a DC first scan starts its predictors at zero, and
   --  tables no DAC segment defined take the default conditioning.
   --  @param Frame The frame.
   --  @param Scan The scan header.
   --  @param Tables The arithmetic conditioning tables defined.
   --  @param Entropy The scan's entropy-coded data, read up to the marker that ends it.
   --  @param Blocks The blocks of every component, component after component, each in row-major order over its
   --  padded (whole-MCU) block grid; updated.
   --  @param Predictors The DC predictions of the components, used by DC scans.
   --  @param Restart The restart interval in MCUs; 0 for none.
   --  @return The outcome and the blocks decoded: a failed frame or scan status, a missing table, a read failure,
   --  Coefficient_Invalid_Encoding or Restart_Invalid_State.
   function Decode_Arithmetic_Progressive_Scan
     (Frame : Frames.Frame;
      Scan : Scans.Scan;
      Tables : Arithmetic.Arithmetic_State;
      Entropy : not null access Bit_Streams.Entropy_Reader;
      Blocks : in out Block_Array;
      Predictors : in out Predictor_Array;
      Restart : Restart_Interval := 0) return Scan_Result;

   --  Decodes one Huffman-coded progressive scan into the component-ordered Blocks, without checking it
   --  against the scans before it.
   --  @param Frame The frame.
   --  @param Scan The scan header.
   --  @param Tables The Huffman tables defined.
   --  @param Entropy The scan's entropy-coded data, read up to the marker that ends it.
   --  @param Blocks The blocks of every component, component after component in row-major order; updated.
   --  @param Restart The restart interval in MCUs; 0 for none.
   --  @return The outcome and the blocks decoded: a failed frame or scan status, a missing table, a read failure,
   --  Coefficient_Invalid_Encoding or Restart_Invalid_State.
   function Decode_Progressive_Scan
     (Frame : Frames.Frame;
      Scan : Scans.Scan;
      Tables : Huffman.Huffman_State;
      Entropy : not null access Bit_Streams.Entropy_Reader;
      Blocks : in out Block_Array;
      Restart : Restart_Interval := 0) return Scan_Result;

   --  Checks a progressive scan against the scans before it, then decodes it.
   --  @param Frame The frame.
   --  @param Scan The scan header.
   --  @param Tables The Huffman tables defined.
   --  @param Entropy The scan's entropy-coded data, read up to the marker that ends it.
   --  @param Blocks The blocks of every component, component after component in row-major order; updated.
   --  @param State The progression so far; updated only when the scan decodes successfully.
   --  @param Restart The restart interval in MCUs; 0 for none.
   --  @return The outcome and the blocks decoded: the progression check's failure, or as for the other
   --  Decode_Progressive_Scan.
   function Decode_Progressive_Scan
     (Frame : Frames.Frame;
      Scan : Scans.Scan;
      Tables : Huffman.Huffman_State;
      Entropy : not null access Bit_Streams.Entropy_Reader;
      Blocks : in out Block_Array;
      State : in out Progressive.Scan_State;
      Restart : Restart_Interval := 0) return Scan_Result;

   --  Huffman-codes a sequential scan from Blocks, writing restart markers every Restart MCUs.
   --  @param Frame The frame.
   --  @param Scan The scan header.
   --  @param Tables The Huffman tables defined.
   --  @param Bits The bit writer, flushed to a byte boundary at the end.
   --  @param Blocks The blocks, in the order the scan codes them.
   --  @param Restart The restart interval in MCUs; 0 for none.
   --  @return The outcome and the blocks encoded: a failed frame or scan status, a missing table,
   --  Coefficient_Invalid_Encoding or a write failure.
   function Encode_Baseline_Scan
     (Frame : Frames.Frame;
      Scan : Scans.Scan;
      Tables : Huffman.Huffman_State;
      Bits : in out Bit_Streams.Bit_Writer;
      Blocks : Block_Array;
      Restart : Restart_Interval := 0) return Scan_Result;
end Jpeglib.Internal.Coefficients;
