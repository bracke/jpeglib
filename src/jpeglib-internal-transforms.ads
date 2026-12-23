with Interfaces;

with Jpeglib.Coefficients;
with Jpeglib.Internal.Quantization;

--  @summary
--  Dequantization and the 8 x 8 forward and inverse DCT of baseline and extended JPEG (ITU-T T.81 A.3).
--  @description
--  Blocks are in natural (row-major) order: coefficient or sample (X, Y) is at index Y * 8 + X.
--  Samples are level-shifted by 2 ** (Precision - 1) around the transform.
package Jpeglib.Internal.Transforms is
   pragma Preelaborate;

   --  A quantized coefficient multiplied by its quantization table entry.
   type Dequantized_Coefficient is new Interfaces.Integer_32;
   --  A block of dequantized coefficients in natural order.
   type Dequantized_Block is array (Coefficient_Index) of Dequantized_Coefficient;
   --  A sample at its native precision (up to 12 bits).
   subtype Sample_Value is Natural range 0 .. 4095;
   --  A block of native-precision samples in natural order.
   type Sample_Value_Block is array (Coefficient_Index) of Sample_Value;
   --  A block of 8-bit samples in natural order.
   type Sample_Block is array (Coefficient_Index) of Byte;
   --  A block of two's complement differences in natural order, as the inverse DCT of a differential
   --  frame gives them (T.81 J.2.3.1).
   type Difference_Block is array (Coefficient_Index) of Interfaces.Integer_64;

   --  Multiplies each coefficient by its quantization table entry.
   --  @param Block The quantized coefficients.
   --  @param Table The component's quantization table.
   --  @return The dequantized coefficients.
   function Dequantize
     (Block : Jpeglib.Coefficients.DCT_Block;
      Table : Quantization.Quantization_Table) return Dequantized_Block;

   --  Dequantize's lowest Columns x Rows frequencies, all a reduced
   --  transform of that size reads; the others are left zero.
   --
   --  @param Block The quantized coefficients.
   --  @param Table The component's quantization table.
   --  @param Columns The frequencies wanted across.
   --  @param Rows The frequencies wanted down.
   --  @return The dequantized low frequencies.
   function Dequantize_Low
     (Block : Jpeglib.Coefficients.DCT_Block;
      Table : Quantization.Quantization_Table;
      Columns : Positive;
      Rows : Positive) return Dequantized_Block
   with Pre => Columns <= 8 and then Rows <= 8;

   --  Forward transform of an 8-bit block keeping only the DC term: the level-shifted sample sum,
   --  divided by 8 and quantized with rounding.
   --  @param Samples The 8-bit samples.
   --  @param Table The component's quantization table; only entry 0 is used.
   --  @return The quantized block, with every AC coefficient zero.
   function Forward_DC_Only
     (Samples : Sample_Block;
      Table : Quantization.Quantization_Table) return Jpeglib.Coefficients.DCT_Block;

   --  Full forward DCT of an 8-bit block, quantized with rounding.
   --  @param Samples The 8-bit samples.
   --  @param Table The component's quantization table.
   --  @return The quantized coefficients.
   function Forward_Block
     (Samples : Sample_Block;
      Table : Quantization.Quantization_Table) return Jpeglib.Coefficients.DCT_Block;

   --  Forward_DC_Only for native-precision samples.
   --  @param Samples The samples, in 0 .. 2 ** Precision - 1.
   --  @param Table The component's quantization table; only entry 0 is used.
   --  @param Precision The sample precision in bits, which sets the level shift.
   --  @return The quantized block, with every AC coefficient zero.
   function Forward_DC_Only_Values
     (Samples : Sample_Value_Block;
      Table : Quantization.Quantization_Table;
      Precision : Sample_Precision := 8) return Jpeglib.Coefficients.DCT_Block;

   --  Forward_Block for native-precision samples.
   --  @param Samples The samples, in 0 .. 2 ** Precision - 1.
   --  @param Table The component's quantization table.
   --  @param Precision The sample precision in bits, which sets the level shift.
   --  @return The quantized coefficients.
   function Forward_Block_Values
     (Samples : Sample_Value_Block;
      Table : Quantization.Quantization_Table;
      Precision : Sample_Precision := 8) return Jpeglib.Coefficients.DCT_Block;

   --  Full inverse DCT of a block, as 8-bit output samples.
   --  @param Block The dequantized coefficients.
   --  @param Precision The frame's sample precision.
   --  @return The samples clamped to 0 .. 2 ** Precision - 1 and, above 8 bits, scaled to 0 .. 255.
   function Reconstruct_Block
     (Block : Dequantized_Block;
      Precision : Sample_Precision := 8) return Sample_Block;
   --  Inverse DCT of a block whose AC coefficients are all zero, as 8-bit output samples.
   --  @param Block The dequantized coefficients; only the DC term is used.
   --  @param Precision The frame's sample precision.
   --  @return 64 equal samples, clamped and scaled as by Reconstruct_Block.
   function Reconstruct_DC_Only
     (Block : Dequantized_Block;
      Precision : Sample_Precision := 8) return Sample_Block;

   --  A reduced block side, in samples.
   subtype Reduced_Side is Positive range 1 .. 8
   with Static_Predicate => Reduced_Side in 1 | 2 | 4 | 8;

   --  The block at a reduced size: the inverse transform of its lowest
   --  Columns x Rows frequencies alone, which is the block averaged down to
   --  that many samples and costs a fraction of the whole transform.
   --
   --  @param Block The dequantized coefficients.
   --  @param Columns The samples wanted across: 8, 4, 2 or 1.
   --  @param Rows The samples wanted down: 8, 4, 2 or 1.
   --  @param Precision The frame's sample precision.
   --  @return The samples in the top left Columns x Rows of the block
   --  (sample (X, Y) at Y * 8 + X); the others are zero.
   function Reconstruct_Reduced
     (Block : Dequantized_Block;
      Columns : Reduced_Side;
      Rows : Reduced_Side;
      Precision : Sample_Precision := 8) return Sample_Block;

   --  Full inverse DCT of a block at native precision.
   --  @param Block The dequantized coefficients.
   --  @param Precision The frame's sample precision.
   --  @return The samples clamped to 0 .. 2 ** Precision - 1.
   function Reconstruct_Block_Values
     (Block : Dequantized_Block;
      Precision : Sample_Precision := 8) return Sample_Value_Block;
   --  Full inverse DCT of a block of a differential frame: "the IDCT of the differential output is
   --  calculated without the level shift" (T.81 J.2.3.1), and without clamping.
   --  @param Block The dequantized coefficients.
   --  @param Precision The frame's sample precision; it selects the intermediate scaling, as for
   --  Reconstruct_Block_Values.
   --  @return The differences, rounded to integers.
   function Reconstruct_Difference
     (Block : Dequantized_Block;
      Precision : Sample_Precision := 8) return Difference_Block;

   --  A native-precision sample as an 8-bit output sample, as Reconstruct_Block gives it.
   --  @param Value The sample, in 0 .. 2 ** Precision - 1.
   --  @param Precision The frame's sample precision.
   --  @return Value above 8 bits scaled to 0 .. 255, rounded; values above 2 ** Precision - 1 give 255.
   function To_Output_Byte
     (Value : Sample_Value;
      Precision : Sample_Precision := 8) return Byte;

   --  Inverse DCT of a block whose AC coefficients are all zero, at native precision.
   --  @param Block The dequantized coefficients; only the DC term is used.
   --  @param Precision The frame's sample precision.
   --  @return 64 equal samples, clamped to 0 .. 2 ** Precision - 1.
   function Reconstruct_DC_Only_Values
     (Block : Dequantized_Block;
      Precision : Sample_Precision := 8) return Sample_Value_Block;
end Jpeglib.Internal.Transforms;
