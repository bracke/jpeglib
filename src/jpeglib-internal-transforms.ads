with Interfaces;

with Jpeglib.Coefficients;
with Jpeglib.Internal.Quantization;

package Jpeglib.Internal.Transforms is
   pragma Preelaborate;

   type Dequantized_Coefficient is new Interfaces.Integer_32;
   type Dequantized_Block is array (Coefficient_Index) of Dequantized_Coefficient;
   subtype Sample_Value is Natural range 0 .. 4095;
   type Sample_Value_Block is array (Coefficient_Index) of Sample_Value;
   type Sample_Block is array (Coefficient_Index) of Byte;

   --  Dequantize.
   --  @param Block See package contract for this parameter.
   --  @param Table See package contract for this parameter.
   --  @return Operation result.
   function Dequantize
     (Block : Jpeglib.Coefficients.DCT_Block;
      Table : Quantization.Quantization_Table) return Dequantized_Block;

   --  Forward dc only.
   --  @param Samples See package contract for this parameter.
   --  @param Table See package contract for this parameter.
   --  @return Operation result.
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

   function Forward_DC_Only
     (Samples : Sample_Block;
      Table : Quantization.Quantization_Table) return Jpeglib.Coefficients.DCT_Block;

   --  Forward block.
   --  @param Samples See package contract for this parameter.
   --  @param Table See package contract for this parameter.
   --  @return Operation result.
   function Forward_Block
     (Samples : Sample_Block;
      Table : Quantization.Quantization_Table) return Jpeglib.Coefficients.DCT_Block;

   --  Forward dc only values.
   --  @param Samples See package contract for this parameter.
   --  @param Table See package contract for this parameter.
   --  @param Precision See package contract for this parameter.
   --  @return Operation result.
   function Forward_DC_Only_Values
     (Samples : Sample_Value_Block;
      Table : Quantization.Quantization_Table;
      Precision : Sample_Precision := 8) return Jpeglib.Coefficients.DCT_Block;

   --  Forward block values.
   --  @param Samples See package contract for this parameter.
   --  @param Table See package contract for this parameter.
   --  @param Precision See package contract for this parameter.
   --  @return Operation result.
   function Forward_Block_Values
     (Samples : Sample_Value_Block;
      Table : Quantization.Quantization_Table;
      Precision : Sample_Precision := 8) return Jpeglib.Coefficients.DCT_Block;

   --  Reconstruct block.
   --  @param Block See package contract for this parameter.
   --  @param Precision See package contract for this parameter.
   --  @return Operation result.
   function Reconstruct_Block
     (Block : Dequantized_Block;
      Precision : Sample_Precision := 8) return Sample_Block;
   --  Reconstruct dc only.
   --  @param Block See package contract for this parameter.
   --  @param Precision See package contract for this parameter.
   --  @return Operation result.
   function Reconstruct_DC_Only
     (Block : Dequantized_Block;
      Precision : Sample_Precision := 8) return Sample_Block;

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

   function Reconstruct_Block_Values
     (Block : Dequantized_Block;
      Precision : Sample_Precision := 8) return Sample_Value_Block;
   function Reconstruct_DC_Only_Values
     (Block : Dequantized_Block;
      Precision : Sample_Precision := 8) return Sample_Value_Block;
end Jpeglib.Internal.Transforms;
