with Ada.Unchecked_Conversion;

package body Jpeglib.Internal.Transforms is
   use type Interfaces.Integer_64;

   subtype Wide_Coefficient is Interfaces.Integer_64;
   Scale : constant Wide_Coefficient := 16_384;
   IDCT_Divisor : constant Wide_Coefficient := 4 * Scale * Scale;

   type Weight_Table is array (Coefficient_Index range 0 .. 7, Coefficient_Index range 0 .. 7) of Wide_Coefficient;

   --  Round (C(u) * cos ((2x + 1) * u * pi / 16)) * 2**14.
   Weights : constant Weight_Table :=
     [[11_585, 11_585, 11_585, 11_585, 11_585, 11_585, 11_585, 11_585],
      [16_069, 13_623, 9_102, 3_196, -3_196, -9_102, -13_623, -16_069],
      [15_137, 6_270, -6_270, -15_137, -15_137, -6_270, 6_270, 15_137],
      [13_623, -3_196, -16_069, -9_102, 9_102, 16_069, 3_196, -13_623],
      [11_585, -11_585, -11_585, 11_585, 11_585, -11_585, -11_585, 11_585],
      [9_102, -16_069, 3_196, 13_623, -13_623, -3_196, 16_069, -9_102],
      [6_270, -15_137, 15_137, -6_270, -6_270, 15_137, -15_137, 6_270],
      [3_196, -9_102, 13_623, -16_069, 16_069, -13_623, 9_102, -3_196]];

   function Scale_To_Output_Byte
     (Value : Dequantized_Coefficient;
      Precision : Sample_Precision) return Byte
   is
      Max_Sample : constant Dequantized_Coefficient := Dequantized_Coefficient (2 ** Natural (Precision) - 1);
      Scaled : Dequantized_Coefficient;
   begin
      if Value < 0 then
         return 0;
      elsif Value > Max_Sample then
         return Byte'Last;
      elsif Precision = 8 then
         return Byte (Value);
      else
         Scaled := (Value * Dequantized_Coefficient (Byte'Last) + Max_Sample / 2) / Max_Sample;
         return Byte (Scaled);
      end if;
   end Scale_To_Output_Byte;

   function Clamp_To_Sample_Value
     (Value : Dequantized_Coefficient;
      Precision : Sample_Precision) return Sample_Value
   is
      Max_Sample : constant Dequantized_Coefficient := Dequantized_Coefficient (2 ** Natural (Precision) - 1);
   begin
      if Value < 0 then
         return 0;
      elsif Value > Max_Sample then
         return Sample_Value (Max_Sample);
      else
         return Sample_Value (Value);
      end if;
   end Clamp_To_Sample_Value;

   function To_Unsigned is new Ada.Unchecked_Conversion (Wide_Coefficient, Interfaces.Unsigned_64);
   function To_Signed is new Ada.Unchecked_Conversion (Interfaces.Unsigned_64, Wide_Coefficient);

   --  Value + 2 ** (Bits - 1) shifted right arithmetically by Bits, that is
   --  floor ((Value + 2 ** (Bits - 1)) / 2 ** Bits): libjpeg's DESCALE.
   function Descale (Value : Wide_Coefficient; Bits : Natural) return Wide_Coefficient is
     (To_Signed (Interfaces.Shift_Right_Arithmetic (To_Unsigned (Value + 2 ** (Bits - 1)), Bits)))
   with Inline, Pre => Bits in 1 .. 32 and then abs Value < 2 ** 62;

   --  The DC-only inverse transform: floor ((Value + 4) / 8), the value
   --  libjpeg's integer IDCT gives a block with no AC coefficient.
   function Rounded_Divide_By_8 (Value : Dequantized_Coefficient) return Dequantized_Coefficient is
     (Dequantized_Coefficient
        (Descale (Wide_Coefficient (Value) * 2 ** 2, 5)));

   function Rounded_Divide
     (Value : Wide_Coefficient;
      Divisor : Wide_Coefficient) return Wide_Coefficient is
   begin
      if Value >= 0 then
         return (Value + Divisor / 2) / Divisor;
      else
         return (Value - Divisor / 2) / Divisor;
      end if;
   end Rounded_Divide;

   function Dequantize
     (Block : Jpeglib.Coefficients.DCT_Block;
      Table : Quantization.Quantization_Table) return Dequantized_Block
   is
      Result : Dequantized_Block := [others => 0];
   begin
      for Index in Coefficient_Index loop
         Result (Index) :=
           Dequantized_Coefficient (Block (Index))
           * Dequantized_Coefficient (Table (Index));
      end loop;

      return Result;
   end Dequantize;

   function Dequantize_Low
     (Block : Jpeglib.Coefficients.DCT_Block;
      Table : Quantization.Quantization_Table;
      Columns : Positive;
      Rows : Positive) return Dequantized_Block
   is
      Result : Dequantized_Block := [others => 0];
      Index : Coefficient_Index;
   begin
      for V in 0 .. Rows - 1 loop
         for U in 0 .. Columns - 1 loop
            Index := Coefficient_Index (V * 8 + U);
            Result (Index) := Dequantized_Coefficient (Block (Index)) * Dequantized_Coefficient (Table (Index));
         end loop;
      end loop;
      return Result;
   end Dequantize_Low;

   function Rounded_Divide_By_Quantization
     (Value : Wide_Coefficient;
      Divisor : Wide_Coefficient) return Wide_Coefficient is
   begin
      if Value >= 0 then
         return (Value + Divisor / 2) / Divisor;
      else
         return (Value - Divisor / 2) / Divisor;
      end if;
   end Rounded_Divide_By_Quantization;

   function Forward_DC_Only
     (Samples : Sample_Block;
      Table : Quantization.Quantization_Table) return Jpeglib.Coefficients.DCT_Block
   is
      Sum : Wide_Coefficient := 0;
      Quantized : Wide_Coefficient;
      Divisor : constant Wide_Coefficient := 8 * Wide_Coefficient (Table (0));
   begin
      for Item of Samples loop
         Sum := Sum + Wide_Coefficient (Item) - 128;
      end loop;

      Quantized := Rounded_Divide_By_Quantization (Sum, Divisor);
      return [0 => Jpeglib.Coefficients.Quantized_Coefficient (Quantized), others => 0];
   end Forward_DC_Only;

   function Forward_Block
     (Samples : Sample_Block;
      Table : Quantization.Quantization_Table) return Jpeglib.Coefficients.DCT_Block
   is
      Result : Jpeglib.Coefficients.DCT_Block := [others => 0];
      Sum : Wide_Coefficient;
      Dequantized : Wide_Coefficient;
      Quantized : Wide_Coefficient;
      Coefficient : Coefficient_Index;
   begin
      for V in Coefficient_Index range 0 .. 7 loop
         for U in Coefficient_Index range 0 .. 7 loop
            Sum := 0;
            for Y in Coefficient_Index range 0 .. 7 loop
               for X in Coefficient_Index range 0 .. 7 loop
                  Sum :=
                    Sum
                    + (Wide_Coefficient (Samples (Coefficient_Index (Natural (Y) * 8 + Natural (X)))) - 128)
                      * Weights (U, X)
                      * Weights (V, Y);
               end loop;
            end loop;

            Coefficient := Coefficient_Index (Natural (V) * 8 + Natural (U));
            Dequantized := Rounded_Divide (Sum, IDCT_Divisor);
            Quantized :=
              Rounded_Divide_By_Quantization
                (Dequantized, Wide_Coefficient (Table (Coefficient)));
            Result (Coefficient) := Jpeglib.Coefficients.Quantized_Coefficient (Quantized);
         end loop;
      end loop;

      return Result;
   end Forward_Block;

   function Forward_DC_Only_Values
     (Samples : Sample_Value_Block;
      Table : Quantization.Quantization_Table;
      Precision : Sample_Precision := 8) return Jpeglib.Coefficients.DCT_Block
   is
      Sum : Wide_Coefficient := 0;
      Quantized : Wide_Coefficient;
      Divisor : constant Wide_Coefficient := 8 * Wide_Coefficient (Table (0));
      Level_Shift : constant Wide_Coefficient := 2 ** (Natural (Precision) - 1);
   begin
      for Item of Samples loop
         Sum := Sum + Wide_Coefficient (Item) - Level_Shift;
      end loop;

      Quantized := Rounded_Divide_By_Quantization (Sum, Divisor);
      return [0 => Jpeglib.Coefficients.Quantized_Coefficient (Quantized), others => 0];
   end Forward_DC_Only_Values;

   function Forward_Block_Values
     (Samples : Sample_Value_Block;
      Table : Quantization.Quantization_Table;
      Precision : Sample_Precision := 8) return Jpeglib.Coefficients.DCT_Block
   is
      Result : Jpeglib.Coefficients.DCT_Block := [others => 0];
      Sum : Wide_Coefficient;
      Dequantized : Wide_Coefficient;
      Quantized : Wide_Coefficient;
      Coefficient : Coefficient_Index;
      Level_Shift : constant Wide_Coefficient := 2 ** (Natural (Precision) - 1);
   begin
      for V in Coefficient_Index range 0 .. 7 loop
         for U in Coefficient_Index range 0 .. 7 loop
            Sum := 0;
            for Y in Coefficient_Index range 0 .. 7 loop
               for X in Coefficient_Index range 0 .. 7 loop
                  Sum :=
                    Sum
                    + (Wide_Coefficient (Samples (Coefficient_Index (Natural (Y) * 8 + Natural (X)))) - Level_Shift)
                      * Weights (U, X)
                      * Weights (V, Y);
               end loop;
            end loop;

            Coefficient := Coefficient_Index (Natural (V) * 8 + Natural (U));
            Dequantized := Rounded_Divide (Sum, IDCT_Divisor);
            Quantized :=
              Rounded_Divide_By_Quantization
                (Dequantized, Wide_Coefficient (Table (Coefficient)));
            Result (Coefficient) := Jpeglib.Coefficients.Quantized_Coefficient (Quantized);
         end loop;
      end loop;

      return Result;
   end Forward_Block_Values;

   --  The inverse DCT is libjpeg's accurate integer method (jidctint.c,
   --  "islow"): a separable LLM transform with 13-bit fixed-point constants,
   --  columns first into a work block scaled up by 2**Pass1_Bits, then rows.
   --  It is libjpeg's default, so decoded samples match libjpeg's byte for
   --  byte. The arithmetic is 64-bit, so no coefficient a stream can hold
   --  overflows it.
   Const_Bits : constant := 13;

   Fix_0_298631336 : constant Wide_Coefficient := 2_446;
   Fix_0_390180644 : constant Wide_Coefficient := 3_196;
   Fix_0_541196100 : constant Wide_Coefficient := 4_433;
   Fix_0_765366865 : constant Wide_Coefficient := 6_270;
   Fix_0_899976223 : constant Wide_Coefficient := 7_373;
   Fix_1_175875602 : constant Wide_Coefficient := 9_633;
   Fix_1_501321110 : constant Wide_Coefficient := 12_299;
   Fix_1_847759065 : constant Wide_Coefficient := 15_137;
   Fix_1_961570560 : constant Wide_Coefficient := 16_069;
   Fix_2_053119869 : constant Wide_Coefficient := 16_819;
   Fix_2_562915447 : constant Wide_Coefficient := 20_995;
   Fix_3_072711026 : constant Wide_Coefficient := 25_172;

   type Work_Block is array (Coefficient_Index) of Wide_Coefficient;

   --  One 8-point LLM inverse transform over the values at First, First +
   --  Step, ..., First + 7 * Step of Input, its eight results left in
   --  Output at the same positions, descaled by Shift bits.
   procedure Inverse_8
     (Input : Work_Block;
      Output : in out Work_Block;
      First : Coefficient_Index;
      Step : Natural;
      Shift : Natural)
   with Inline
   is
      function At_Position (K : Natural) return Coefficient_Index is
        (Coefficient_Index (Natural (First) + K * Step));

      Z1, Z2, Z3, Z4, Z5 : Wide_Coefficient;
      Tmp0, Tmp1, Tmp2, Tmp3 : Wide_Coefficient;
      Tmp10, Tmp11, Tmp12, Tmp13 : Wide_Coefficient;
   begin
      --  Even part.
      Z2 := Input (At_Position (2));
      Z3 := Input (At_Position (6));
      Z1 := (Z2 + Z3) * Fix_0_541196100;
      Tmp2 := Z1 - Z3 * Fix_1_847759065;
      Tmp3 := Z1 + Z2 * Fix_0_765366865;

      Z2 := Input (At_Position (0));
      Z3 := Input (At_Position (4));
      Tmp0 := (Z2 + Z3) * 2 ** Const_Bits;
      Tmp1 := (Z2 - Z3) * 2 ** Const_Bits;

      Tmp10 := Tmp0 + Tmp3;
      Tmp13 := Tmp0 - Tmp3;
      Tmp11 := Tmp1 + Tmp2;
      Tmp12 := Tmp1 - Tmp2;

      --  Odd part.
      Tmp0 := Input (At_Position (7));
      Tmp1 := Input (At_Position (5));
      Tmp2 := Input (At_Position (3));
      Tmp3 := Input (At_Position (1));

      Z1 := Tmp0 + Tmp3;
      Z2 := Tmp1 + Tmp2;
      Z3 := Tmp0 + Tmp2;
      Z4 := Tmp1 + Tmp3;
      Z5 := (Z3 + Z4) * Fix_1_175875602;

      Tmp0 := Tmp0 * Fix_0_298631336;
      Tmp1 := Tmp1 * Fix_2_053119869;
      Tmp2 := Tmp2 * Fix_3_072711026;
      Tmp3 := Tmp3 * Fix_1_501321110;
      Z1 := Z1 * (-Fix_0_899976223);
      Z2 := Z2 * (-Fix_2_562915447);
      Z3 := Z3 * (-Fix_1_961570560) + Z5;
      Z4 := Z4 * (-Fix_0_390180644) + Z5;

      Tmp0 := Tmp0 + Z1 + Z3;
      Tmp1 := Tmp1 + Z2 + Z4;
      Tmp2 := Tmp2 + Z2 + Z3;
      Tmp3 := Tmp3 + Z1 + Z4;

      Output (At_Position (0)) := Descale (Tmp10 + Tmp3, Shift);
      Output (At_Position (7)) := Descale (Tmp10 - Tmp3, Shift);
      Output (At_Position (1)) := Descale (Tmp11 + Tmp2, Shift);
      Output (At_Position (6)) := Descale (Tmp11 - Tmp2, Shift);
      Output (At_Position (2)) := Descale (Tmp12 + Tmp1, Shift);
      Output (At_Position (5)) := Descale (Tmp12 - Tmp1, Shift);
      Output (At_Position (3)) := Descale (Tmp13 + Tmp0, Shift);
      Output (At_Position (4)) := Descale (Tmp13 - Tmp0, Shift);
   end Inverse_8;

   --  The inverse DCT of a block without level shift or clamping (T.81 A.3.3), as libjpeg's integer
   --  transform computes it.
   function Inverse_Transform
     (Block : Dequantized_Block;
      Precision : Sample_Precision) return Work_Block
   is
      --  libjpeg keeps two extra bits of precision between the passes for
      --  8-bit samples and one for 12-bit samples.
      Pass1_Bits : constant Natural := (if Precision = 8 then 2 else 1);
      Input : Work_Block;
      Work : Work_Block := [others => 0];
      Output : Work_Block := [others => 0];
      Value : Wide_Coefficient;
   begin
      for Index in Coefficient_Index loop
         Input (Index) := Wide_Coefficient (Block (Index));
      end loop;

      --  Pass 1: columns. A column with no AC coefficient is its scaled DC.
      for Column in Coefficient_Index range 0 .. 7 loop
         if Input (Column + 8) = 0 and then Input (Column + 16) = 0 and then Input (Column + 24) = 0
           and then Input (Column + 32) = 0 and then Input (Column + 40) = 0
           and then Input (Column + 48) = 0 and then Input (Column + 56) = 0
         then
            Value := Input (Column) * 2 ** Pass1_Bits;
            for Row in Natural range 0 .. 7 loop
               Work (Column + Coefficient_Index (Row * 8)) := Value;
            end loop;
         else
            Inverse_8 (Input, Work, Column, 8, Const_Bits - Pass1_Bits);
         end if;
      end loop;

      --  Pass 2: rows, descaled by the pass-1 gain and the transform's 8.
      for Row in Natural range 0 .. 7 loop
         declare
            First : constant Coefficient_Index := Coefficient_Index (Row * 8);
         begin
            if Work (First + 1) = 0 and then Work (First + 2) = 0 and then Work (First + 3) = 0
              and then Work (First + 4) = 0 and then Work (First + 5) = 0
              and then Work (First + 6) = 0 and then Work (First + 7) = 0
            then
               Value := Descale (Work (First), Pass1_Bits + 3);
               for Column in Coefficient_Index range 0 .. 7 loop
                  Output (First + Column) := Value;
               end loop;
            else
               Inverse_8 (Work, Output, First, 1, Const_Bits + Pass1_Bits + 3);
            end if;
         end;
      end loop;

      return Output;
   end Inverse_Transform;

   function Reconstruct_Block_Values
     (Block : Dequantized_Block;
      Precision : Sample_Precision := 8) return Sample_Value_Block
   is
      Level_Shift : constant Wide_Coefficient := 2 ** (Natural (Precision) - 1);
      Max_Sample : constant Wide_Coefficient := 2 ** Natural (Precision) - 1;
      Output : constant Work_Block := Inverse_Transform (Block, Precision);
      Result : Sample_Value_Block;
      Value : Wide_Coefficient;
   begin
      for Index in Coefficient_Index loop
         Value := Output (Index) + Level_Shift;
         if Value < 0 then
            Result (Index) := 0;
         elsif Value > Max_Sample then
            Result (Index) := Sample_Value (Max_Sample);
         else
            Result (Index) := Sample_Value (Value);
         end if;
      end loop;

      return Result;
   end Reconstruct_Block_Values;

   function Reconstruct_Difference
     (Block : Dequantized_Block;
      Precision : Sample_Precision := 8) return Difference_Block
   is
      Output : constant Work_Block := Inverse_Transform (Block, Precision);
      Result : Difference_Block;
   begin
      for Index in Coefficient_Index loop
         Result (Index) := Output (Index);
      end loop;
      return Result;
   end Reconstruct_Difference;

   function To_Output_Byte
     (Value : Sample_Value;
      Precision : Sample_Precision := 8) return Byte is
     (Scale_To_Output_Byte (Dequantized_Coefficient (Value), Precision));

   function Reconstruct_Block
     (Block : Dequantized_Block;
      Precision : Sample_Precision := 8) return Sample_Block
   is
      Values : constant Sample_Value_Block := Reconstruct_Block_Values (Block, Precision);
      Result : Sample_Block := [others => 0];
   begin
      for Index in Coefficient_Index loop
         Result (Index) := Scale_To_Output_Byte (Dequantized_Coefficient (Values (Index)), Precision);
      end loop;

      return Result;
   end Reconstruct_Block;

   --  The 8-point transform's weights (1 / (2 * sqrt (2)) for the DC term,
   --  1 / 2 for the others) times the cosines of an N-point grid, scaled by
   --  2 ** Const_Bits: Basis (M, K) is frequency K's share of sample M.
   type Reduced_Basis is array (Natural range 0 .. 7, Natural range 0 .. 7) of Wide_Coefficient;
   Basis_1 : constant Reduced_Basis :=
     [[2896, 0, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0]];
   Basis_2 : constant Reduced_Basis :=
     [[2896, 2896, 0, 0, 0, 0, 0, 0],
      [2896, -2896, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0]];
   Basis_4 : constant Reduced_Basis :=
     [[2896, 3784, 2896, 1567, 0, 0, 0, 0],
      [2896, 1567, -2896, -3784, 0, 0, 0, 0],
      [2896, -1567, -2896, 3784, 0, 0, 0, 0],
      [2896, -3784, 2896, -1567, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 0, 0, 0]];
   Basis_8 : constant Reduced_Basis :=
     [[2896, 4017, 3784, 3406, 2896, 2276, 1567, 799],
      [2896, 3406, 1567, -799, -2896, -4017, -3784, -2276],
      [2896, 2276, -1567, -4017, -2896, 799, 3784, 3406],
      [2896, 799, -3784, -2276, 2896, 3406, -1567, -4017],
      [2896, -799, -3784, 2276, 2896, -3406, -1567, 4017],
      [2896, -2276, -1567, 4017, -2896, -799, 3784, -3406],
      [2896, -3406, 1567, 799, -2896, 4017, -3784, 2276],
      [2896, -4017, 3784, -3406, 2896, -2276, 1567, -799]];

   function Reconstruct_Reduced
     (Block : Dequantized_Block;
      Columns : Reduced_Side;
      Rows : Reduced_Side;
      Precision : Sample_Precision := 8) return Sample_Block
   is
      Level : constant Dequantized_Coefficient := Dequantized_Coefficient (2 ** (Natural (Precision) - 1));

      function Basis_Of (Side : Reduced_Side) return Reduced_Basis is
        (case Side is when 1 => Basis_1, when 2 => Basis_2, when 4 => Basis_4, when others => Basis_8);

      function Sample (Value : Wide_Coefficient) return Byte is
        (Scale_To_Output_Byte
           (Dequantized_Coefficient
              (Clamp_To_Sample_Value
                 (Dequantized_Coefficient
                    (Wide_Coefficient'Max
                       (-65536, Wide_Coefficient'Min (65536, Descale (Value, 2 * Const_Bits)))) + Level,
                  Precision)),
            Precision));
   begin
      if Columns = 8 and then Rows = 8 then
         return Reconstruct_Block (Block, Precision);
      end if;

      declare
         Across : constant Reduced_Basis := Basis_Of (Columns);
         Down : constant Reduced_Basis := Basis_Of (Rows);
         --  Columns first: Work (Y, U) is frequency column U at sample row Y.
         Work : array (0 .. 7, 0 .. 7) of Wide_Coefficient;
         Sum : Wide_Coefficient;
         --  The DC term's share of every sample is an eighth of it, exactly:
         --  kept out of the table's rounding, so a flat block comes out as
         --  the whole transform gives it.
         DC : constant Wide_Coefficient := Wide_Coefficient (Block (0)) * 2 ** (2 * Const_Bits - 3);
         Result : Sample_Block := [others => 0];
      begin
         for U in 0 .. Columns - 1 loop
            for Y in 0 .. Rows - 1 loop
               Sum := 0;
               for V in 0 .. Rows - 1 loop
                  if U /= 0 or else V /= 0 then
                     Sum := Sum + Down (Y, V) * Wide_Coefficient (Block (Coefficient_Index (V * 8 + U)));
                  end if;
               end loop;
               Work (Y, U) := Sum;
            end loop;
         end loop;
         for Y in 0 .. Rows - 1 loop
            for X in 0 .. Columns - 1 loop
               Sum := 0;
               for U in 0 .. Columns - 1 loop
                  Sum := Sum + Across (X, U) * Work (Y, U);
               end loop;
               Result (Coefficient_Index (Y * 8 + X)) := Sample (Sum + DC);
            end loop;
         end loop;
         return Result;
      end;
   end Reconstruct_Reduced;

   function Reconstruct_DC_Only_Values
     (Block : Dequantized_Block;
      Precision : Sample_Precision := 8) return Sample_Value_Block
   is
      Sample : constant Sample_Value :=
        Clamp_To_Sample_Value
          (Rounded_Divide_By_8 (Block (0)) + Dequantized_Coefficient (2 ** (Natural (Precision) - 1)),
           Precision);
   begin
      return [others => Sample];
   end Reconstruct_DC_Only_Values;

   function Reconstruct_DC_Only
     (Block : Dequantized_Block;
      Precision : Sample_Precision := 8) return Sample_Block
   is
      Values : constant Sample_Value_Block := Reconstruct_DC_Only_Values (Block, Precision);
      Result : Sample_Block := [others => 0];
   begin
      for Index in Coefficient_Index loop
         Result (Index) := Scale_To_Output_Byte (Dequantized_Coefficient (Values (Index)), Precision);
      end loop;

      return Result;
   end Reconstruct_DC_Only;
end Jpeglib.Internal.Transforms;
