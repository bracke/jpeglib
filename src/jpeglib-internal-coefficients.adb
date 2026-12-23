with Jpeglib.Errors;
with Jpeglib.Internal.Restarts;
with Jpeglib.Internal.Sampling;

package body Jpeglib.Internal.Coefficients is
   use type Bit_Streams.Entropy_Category;
   use type Bit_Streams.Entropy_Byte_Kind;
   use type Bit_Streams.Bit_Value;
   use type Jpeglib.Coefficients.Quantized_Coefficient;

   Zigzag_To_Natural : constant array (Coefficient_Index) of Coefficient_Index :=
     [0, 1, 8, 16, 9, 2, 3, 10,
      17, 24, 32, 25, 18, 11, 4, 5,
      12, 19, 26, 33, 40, 48, 41, 34,
      27, 20, 13, 6, 7, 14, 21, 28,
      35, 42, 49, 56, 57, 50, 43, 36,
      29, 22, 15, 23, 30, 37, 44, 51,
      58, 59, 52, 45, 38, 31, 39, 46,
      53, 60, 61, 54, 47, 55, 62, 63];

   function Invalid (Source : Source_Offset := 0; Detail : Long_Long_Integer := 0) return Results.Result is
   begin
      return
        Results.Failure
          (Errors.Make
             (Errors.Coefficient_Invalid_Encoding,
              (Source => Source, Detail => Detail, others => <>)));
   end Invalid;

   --  Why a fast-path block decode failed: a read the bit reader reports,
   --  or a symbol the block cannot hold.
   type Block_Failure is (No_Failure, Read_Failure, Invalid_Symbol);

   --  Decode one baseline block into Block through the tables' lookahead,
   --  building no result record. On Invalid_Symbol, Source and Detail are
   --  what Invalid reports.
   procedure Decode_Baseline_Block_Into
     (Bits : in out Bit_Streams.Bit_Reader;
      DC_Table : Huffman.Compiled_Huffman;
      AC_Table : Huffman.Compiled_Huffman;
      Predictor : in out DC_Predictor;
      Block : out Jpeglib.Coefficients.DCT_Block;
      Failure : out Block_Failure;
      Source : out Source_Offset;
      Detail : out Long_Long_Integer)
   is
      use type Bit_Streams.Read_Status;
      Symbol : Byte;
      Status : Bit_Streams.Read_Status;
      Value : Bit_Streams.Entropy_Value;
      Run : Natural;
      Size : Natural;
      K : Natural := 1;
   begin
      Block := [others => 0];
      Failure := No_Failure;
      Source := 0;
      Detail := 0;

      Huffman.Decode_Symbol (DC_Table, Bits, Symbol, Status);
      if Status /= Bit_Streams.Read_Ok then
         Failure := Read_Failure;
         return;
      elsif Natural (Symbol) > Natural (Bit_Streams.Entropy_Category'Last) then
         Failure := Invalid_Symbol;
         Source := Bit_Streams.Last_Source (Bits);
         Detail := Long_Long_Integer (Symbol);
         return;
      end if;

      Bit_Streams.Receive_Extend (Bits, Bit_Streams.Entropy_Category (Symbol), Value, Status);
      if Status /= Bit_Streams.Read_Ok then
         Failure := Read_Failure;
         return;
      end if;

      Predictor := Predictor + DC_Predictor (Value);
      Block (0) := Jpeglib.Coefficients.Quantized_Coefficient (Predictor);

      while K <= 63 loop
         Huffman.Decode_Symbol (AC_Table, Bits, Symbol, Status);
         if Status /= Bit_Streams.Read_Ok then
            Failure := Read_Failure;
            return;
         end if;

         Run := Natural (Symbol) / 16;
         Size := Natural (Symbol) mod 16;
         if Size /= 0 then
            K := K + Run;
            if K > 63 then
               Failure := Invalid_Symbol;
               Source := Bit_Streams.Last_Source (Bits);
               Detail := Long_Long_Integer (K);
               return;
            end if;

            Bit_Streams.Receive_Extend (Bits, Bit_Streams.Entropy_Category (Size), Value, Status);
            if Status /= Bit_Streams.Read_Ok then
               Failure := Read_Failure;
               return;
            end if;

            Block (Zigzag_To_Natural (Coefficient_Index (K))) := Jpeglib.Coefficients.Quantized_Coefficient (Value);
            K := K + 1;
         elsif Run = 15 then
            K := K + 16;
            if K > 64 then
               Failure := Invalid_Symbol;
               Source := Bit_Streams.Last_Source (Bits);
               Detail := Long_Long_Integer (K);
               return;
            end if;
         elsif Run = 0 then
            return;
         else
            --  A zero size with a run other than 0 (end of block) or 15
            --  (sixteen zeros) codes nothing.
            Failure := Invalid_Symbol;
            Source := Bit_Streams.Last_Source (Bits);
            Detail := Long_Long_Integer (Symbol);
            return;
         end if;
      end loop;
   exception
      when Constraint_Error =>
         Failure := Invalid_Symbol;
         Source := 0;
         Detail := 0;
   end Decode_Baseline_Block_Into;

   --  The result a failed fast-path block decode reports.
   function Block_Failure_Outcome
     (Bits : Bit_Streams.Bit_Reader;
      Failure : Block_Failure;
      Source : Source_Offset;
      Detail : Long_Long_Integer) return Results.Result is
     (if Failure = Read_Failure then Bit_Streams.Failure (Bits) else Invalid (Source, Detail));

   function Decode_Baseline_Block
     (Bits : in out Bit_Streams.Bit_Reader;
      DC_Table : Huffman.Compiled_Huffman;
      AC_Table : Huffman.Compiled_Huffman;
      Predictor : in out DC_Predictor) return Block_Result
   is
      Result : Block_Result;
      Failure : Block_Failure;
      Source : Source_Offset;
      Detail : Long_Long_Integer;
   begin
      Decode_Baseline_Block_Into (Bits, DC_Table, AC_Table, Predictor, Result.Block, Failure, Source, Detail);
      if Failure /= No_Failure then
         Result.Outcome := Block_Failure_Outcome (Bits, Failure, Source, Detail);
      end if;

      return Result;
   end Decode_Baseline_Block;

   function Approximation_Scale (Al : Successive_Approximation_Value) return Long_Long_Integer is
      Scale : Long_Long_Integer := 1;
   begin
      for Bit in 1 .. Natural (Al) loop
         Scale := Scale * 2;
      end loop;

      return Scale;
   end Approximation_Scale;

   --  Decode the DC coefficient of a first DC scan into Block (0), as the
   --  baseline fast path decodes a block: through the table's lookahead,
   --  building no result record. Failure, Source and Detail are as
   --  Decode_Baseline_Block_Into reports them.
   procedure Decode_DC_First_Into
     (Bits : in out Bit_Streams.Bit_Reader;
      DC_Table : Huffman.Compiled_Huffman;
      Predictor : in out DC_Predictor;
      Al : Successive_Approximation_Value;
      Block : in out Jpeglib.Coefficients.DCT_Block;
      Failure : out Block_Failure;
      Source : out Source_Offset;
      Detail : out Long_Long_Integer)
   is
      use type Bit_Streams.Read_Status;
      Symbol : Byte;
      Status : Bit_Streams.Read_Status;
      Value : Bit_Streams.Entropy_Value;
   begin
      Failure := No_Failure;
      Source := 0;
      Detail := 0;

      Huffman.Decode_Symbol (DC_Table, Bits, Symbol, Status);
      if Status /= Bit_Streams.Read_Ok then
         Failure := Read_Failure;
         return;
      elsif Natural (Symbol) > Natural (Bit_Streams.Entropy_Category'Last) then
         Failure := Invalid_Symbol;
         Source := Bit_Streams.Last_Source (Bits);
         Detail := Long_Long_Integer (Symbol);
         return;
      end if;

      Bit_Streams.Receive_Extend (Bits, Bit_Streams.Entropy_Category (Symbol), Value, Status);
      if Status /= Bit_Streams.Read_Ok then
         Failure := Read_Failure;
         return;
      end if;

      Predictor := Predictor + DC_Predictor (Value);
      Block (0) :=
        Jpeglib.Coefficients.Quantized_Coefficient (Long_Long_Integer (Predictor) * Approximation_Scale (Al));
   exception
      when Constraint_Error =>
         Failure := Invalid_Symbol;
         Source := 0;
         Detail := 0;
   end Decode_DC_First_Into;

   --  Refine the DC coefficient of Block by one bit; see
   --  Decode_DC_First_Into for Failure, Source and Detail.
   procedure Decode_DC_Refine_Into
     (Bits : in out Bit_Streams.Bit_Reader;
      Step : Jpeglib.Coefficients.Quantized_Coefficient;
      Block : in out Jpeglib.Coefficients.DCT_Block;
      Failure : out Block_Failure;
      Source : out Source_Offset;
      Detail : out Long_Long_Integer)
   is
      use type Bit_Streams.Read_Status;
      Bit : Natural;
      Status : Bit_Streams.Read_Status;
   begin
      Failure := No_Failure;
      Source := 0;
      Detail := 0;

      Bit_Streams.Get_Bits (Bits, 1, Bit, Status);
      if Status /= Bit_Streams.Read_Ok then
         Failure := Read_Failure;
      elsif Bit = 1 and then Block (0) mod (2 * Step) < Step then
         --  The DC point transform is an arithmetic shift of the signed
         --  value (T.81 G.1.2.1), so what the first scan left is the
         --  value rounded down to a multiple of the step, for a negative
         --  value as for a positive one, and a refinement bit is ORed in
         --  whatever the sign: -3 was sent as -4 and the bit brings it
         --  back. Taking the step away from a negative value made -5 of
         --  it, and every negative odd DC of a file another encoder wrote
         --  was off by two steps. ORed, not added: a bit already set --
         --  which only a corrupt stream sends twice -- stays what it is.
         Block (0) := Block (0) + Step;
      end if;
   exception
      when Constraint_Error =>
         Failure := Invalid_Symbol;
         Source := 0;
         Detail := 0;
   end Decode_DC_Refine_Into;

   --  Decode the band Ss .. Se of Block in a first AC scan, or count one
   --  block off EOB_Run; see Decode_DC_First_Into for Failure, Source and
   --  Detail.
   procedure Decode_AC_First_Into
     (Bits : in out Bit_Streams.Bit_Reader;
      AC_Table : Huffman.Compiled_Huffman;
      Ss : Spectral_Selection_Index;
      Se : Spectral_Selection_Index;
      Al : Successive_Approximation_Value;
      Block : in out Jpeglib.Coefficients.DCT_Block;
      EOB_Run : in out EOB_Run_Count;
      Failure : out Block_Failure;
      Source : out Source_Offset;
      Detail : out Long_Long_Integer)
   is
      use type Bit_Streams.Read_Status;
      Symbol : Byte;
      Status : Bit_Streams.Read_Status;
      Value : Bit_Streams.Entropy_Value;
      Raw : Natural;
      Run : Natural;
      Size : Natural;
      Last : constant Natural := Natural (Se);
      Scale : constant Long_Long_Integer := Approximation_Scale (Al);
      K : Natural := Natural (Ss);
   begin
      Failure := No_Failure;
      Source := 0;
      Detail := 0;

      if Ss = 0 or else Ss > Se then
         Failure := Invalid_Symbol;
         Detail := Long_Long_Integer (Ss);
         return;
      elsif EOB_Run > 0 then
         EOB_Run := EOB_Run - 1;
         return;
      end if;

      while K <= Last loop
         Huffman.Decode_Symbol (AC_Table, Bits, Symbol, Status);
         if Status /= Bit_Streams.Read_Ok then
            Failure := Read_Failure;
            return;
         end if;

         Run := Natural (Symbol) / 16;
         Size := Natural (Symbol) mod 16;
         if Size = 0 then
            if Run = 15 then
               K := K + 16;
               if K > Last + 1 then
                  Failure := Invalid_Symbol;
                  Source := Bit_Streams.Last_Source (Bits);
                  Detail := Long_Long_Integer (K);
                  return;
               end if;
            else
               --  An end-of-band run of 2 ** Run blocks or more, this one
               --  among them.
               Bit_Streams.Get_Bits (Bits, Bit_Streams.Entropy_Category (Run), Raw, Status);
               if Status /= Bit_Streams.Read_Ok then
                  Failure := Read_Failure;
                  return;
               end if;

               EOB_Run := EOB_Run_Count (2 ** Run - 1 + Raw);
               return;
            end if;
         else
            K := K + Run;
            if K > Last then
               Failure := Invalid_Symbol;
               Source := Bit_Streams.Last_Source (Bits);
               Detail := Long_Long_Integer (K);
               return;
            end if;

            Bit_Streams.Receive_Extend (Bits, Bit_Streams.Entropy_Category (Size), Value, Status);
            if Status /= Bit_Streams.Read_Ok then
               Failure := Read_Failure;
               return;
            end if;

            Block (Zigzag_To_Natural (Coefficient_Index (K))) :=
              Jpeglib.Coefficients.Quantized_Coefficient (Long_Long_Integer (Value) * Scale);
            K := K + 1;
         end if;
      end loop;
   exception
      when Constraint_Error =>
         Failure := Invalid_Symbol;
         Source := 0;
         Detail := 0;
   end Decode_AC_First_Into;

   --  Refine the band Ss .. Se of Block in an AC refinement scan; see
   --  Decode_DC_First_Into for Failure, Source and Detail.
   procedure Decode_AC_Refine_Into
     (Bits : in out Bit_Streams.Bit_Reader;
      AC_Table : Huffman.Compiled_Huffman;
      Ss : Spectral_Selection_Index;
      Se : Spectral_Selection_Index;
      Al : Successive_Approximation_Value;
      Block : in out Jpeglib.Coefficients.DCT_Block;
      EOB_Run : in out EOB_Run_Count;
      Failure : out Block_Failure;
      Source : out Source_Offset;
      Detail : out Long_Long_Integer)
   is
      use type Bit_Streams.Read_Status;
      Step : constant Jpeglib.Coefficients.Quantized_Coefficient :=
        Jpeglib.Coefficients.Quantized_Coefficient (Approximation_Scale (Al));
      Last : constant Natural := Natural (Se);
      Symbol : Byte;
      Symbol_Source : Source_Offset;
      Status : Bit_Streams.Read_Status;
      Sign_Bit : Natural := 0;
      Raw : Natural;
      Run : Natural;
      Size : Natural;
      K : Natural := Natural (Ss);
      Zeros_To_Skip : Natural;
      Natural_Index : Coefficient_Index;

      --  Read the correction bit of the coefficient at Index when an
      --  earlier scan made it nonzero; False when the read fails.
      function Refine_Nonzero (Index : Coefficient_Index) return Boolean
      with Inline
      is
         Bit : Natural;
         Bit_Status : Bit_Streams.Read_Status;
      begin
         if Block (Index) = 0 then
            return True;
         end if;

         Bit_Streams.Get_Bits (Bits, 1, Bit, Bit_Status);
         if Bit_Status /= Bit_Streams.Read_Ok then
            Failure := Read_Failure;
            return False;
         elsif Bit = 0
           or else (abs Block (Index) / Step) mod 2 = 1
         then
            --  A bit already set is left as it is, as libjpeg leaves it: a
            --  valid stream never refines a coefficient twice at one bit,
            --  and a corrupt one that does must not grow a coefficient past
            --  what the bit can mean.
            return True;
         elsif Block (Index) < 0 then
            Block (Index) := Block (Index) - Step;
         else
            Block (Index) := Block (Index) + Step;
         end if;

         return True;
      end Refine_Nonzero;
   begin
      Failure := No_Failure;
      Source := 0;
      Detail := 0;

      if Ss = 0 or else Ss > Se then
         Failure := Invalid_Symbol;
         Detail := Long_Long_Integer (Ss);
         return;
      elsif EOB_Run > 0 then
         while K <= Last loop
            if not Refine_Nonzero (Zigzag_To_Natural (Coefficient_Index (K))) then
               return;
            end if;
            K := K + 1;
         end loop;

         EOB_Run := EOB_Run - 1;
         return;
      end if;

      while K <= Last loop
         Huffman.Decode_Symbol (AC_Table, Bits, Symbol, Status);
         if Status /= Bit_Streams.Read_Ok then
            Failure := Read_Failure;
            return;
         end if;

         Symbol_Source := Bit_Streams.Last_Source (Bits);
         Run := Natural (Symbol) / 16;
         Size := Natural (Symbol) mod 16;
         if Size = 0 then
            if Run = 15 then
               --  A ZRL covers sixteen zero-history coefficients and ends
               --  on the sixteenth: fifteen are passed and the walk below
               --  stops on the next, as it stops on the coefficient a run
               --  and a new value name. Stopping one zero later read the
               --  correction bits of the coefficients between as if they
               --  came before the next symbol, which is not where the
               --  encoder puts them.
               Zeros_To_Skip := 15;
            else
               Bit_Streams.Get_Bits (Bits, Bit_Streams.Entropy_Category (Run), Raw, Status);
               if Status /= Bit_Streams.Read_Ok then
                  Failure := Read_Failure;
                  return;
               end if;

               while K <= Last loop
                  if not Refine_Nonzero (Zigzag_To_Natural (Coefficient_Index (K))) then
                     return;
                  end if;
                  K := K + 1;
               end loop;

               EOB_Run := EOB_Run_Count (2 ** Run - 1 + Raw);
               return;
            end if;
         elsif Size = 1 then
            Bit_Streams.Get_Bits (Bits, 1, Sign_Bit, Status);
            if Status /= Bit_Streams.Read_Ok then
               Failure := Read_Failure;
               return;
            end if;

            Zeros_To_Skip := Run;
         else
            Failure := Invalid_Symbol;
            Source := Symbol_Source;
            Detail := Long_Long_Integer (Symbol);
            return;
         end if;

         loop
            if K > Last then
               Failure := Invalid_Symbol;
               Source := Symbol_Source;
               Detail := Long_Long_Integer (K);
               return;
            end if;

            Natural_Index := Zigzag_To_Natural (Coefficient_Index (K));
            if Block (Natural_Index) = 0 then
               exit when Zeros_To_Skip = 0;
               Zeros_To_Skip := Zeros_To_Skip - 1;
            elsif not Refine_Nonzero (Natural_Index) then
               return;
            end if;

            K := K + 1;
         end loop;

         if Size = 1 then
            if Sign_Bit = 0 then
               Block (Natural_Index) := -Step;
            else
               Block (Natural_Index) := Step;
            end if;
         end if;

         K := K + 1;
      end loop;
   exception
      when Constraint_Error =>
         Failure := Invalid_Symbol;
         Source := 0;
         Detail := 0;
   end Decode_AC_Refine_Into;

   function Decode_Progressive_DC_First
     (Bits : in out Bit_Streams.Bit_Reader;
      DC_Table : Huffman.Compiled_Huffman;
      Predictor : in out DC_Predictor;
      Al : Successive_Approximation_Value;
      Block : in out Jpeglib.Coefficients.DCT_Block) return Results.Result
   is
      Failure : Block_Failure;
      Source : Source_Offset;
      Detail : Long_Long_Integer;
   begin
      Decode_DC_First_Into (Bits, DC_Table, Predictor, Al, Block, Failure, Source, Detail);
      return
        (if Failure = No_Failure then Results.Success else Block_Failure_Outcome (Bits, Failure, Source, Detail));
   end Decode_Progressive_DC_First;

   function Decode_Progressive_DC_Refine
     (Bits : in out Bit_Streams.Bit_Reader;
      Al : Successive_Approximation_Value;
      Block : in out Jpeglib.Coefficients.DCT_Block) return Results.Result
   is
      Failure : Block_Failure;
      Source : Source_Offset;
      Detail : Long_Long_Integer;
   begin
      Decode_DC_Refine_Into
        (Bits, Jpeglib.Coefficients.Quantized_Coefficient (Approximation_Scale (Al)), Block, Failure, Source, Detail);
      return
        (if Failure = No_Failure then Results.Success else Block_Failure_Outcome (Bits, Failure, Source, Detail));
   end Decode_Progressive_DC_Refine;

   function Decode_Progressive_AC_First
     (Bits : in out Bit_Streams.Bit_Reader;
      AC_Table : Huffman.Compiled_Huffman;
      Ss : Spectral_Selection_Index;
      Se : Spectral_Selection_Index;
      Al : Successive_Approximation_Value;
      Block : in out Jpeglib.Coefficients.DCT_Block;
      EOB_Run : in out EOB_Run_Count) return Results.Result
   is
      Failure : Block_Failure;
      Source : Source_Offset;
      Detail : Long_Long_Integer;
   begin
      Decode_AC_First_Into (Bits, AC_Table, Ss, Se, Al, Block, EOB_Run, Failure, Source, Detail);
      return
        (if Failure = No_Failure then Results.Success else Block_Failure_Outcome (Bits, Failure, Source, Detail));
   end Decode_Progressive_AC_First;

   function Decode_Progressive_AC_Refine
     (Bits : in out Bit_Streams.Bit_Reader;
      AC_Table : Huffman.Compiled_Huffman;
      Ss : Spectral_Selection_Index;
      Se : Spectral_Selection_Index;
      Al : Successive_Approximation_Value;
      Block : in out Jpeglib.Coefficients.DCT_Block;
      EOB_Run : in out EOB_Run_Count) return Results.Result
   is
      Failure : Block_Failure;
      Source : Source_Offset;
      Detail : Long_Long_Integer;
   begin
      Decode_AC_Refine_Into (Bits, AC_Table, Ss, Se, Al, Block, EOB_Run, Failure, Source, Detail);
      return
        (if Failure = No_Failure then Results.Success else Block_Failure_Outcome (Bits, Failure, Source, Detail));
   end Decode_Progressive_AC_Refine;

   type Amplitude_Result is record
      Outcome : Results.Result := Results.Success;
      Category : Bit_Streams.Entropy_Category := 0;
      Bits : Bit_Streams.Entropy_Bits := 0;
   end record;

   --  The largest magnitude category an AC symbol RRRRSSSS can carry: SSSS is four bits, and
   --  T.81 F.1.2.2.1 (Table F.2) defines AC categories up to 10 (14 for 12-bit samples). A category
   --  of 16, which Amplitude_For can return, would make Run * 16 + 16 alias the next run length
   --  (for Run = 14 it is ZRL), so the AC coders reject it instead of writing it.
   Largest_AC_Category : constant Bit_Streams.Entropy_Category := 15;

   function Amplitude_For
     (Value : Jpeglib.Coefficients.Quantized_Coefficient) return Amplitude_Result
   is
      Signed_Value : constant Long_Long_Integer := Long_Long_Integer (Value);
      Magnitude : Long_Long_Integer;
      Category : Natural := 0;
      Limit : Long_Long_Integer := 1;
   begin
      if Value = 0 then
         return (Outcome => Results.Success, Category => 0, Bits => 0);
      elsif Value > 0 then
         Magnitude := Signed_Value;
      else
         Magnitude := -Signed_Value;
      end if;

      while Limit <= Magnitude loop
         Category := Category + 1;
         Limit := Limit * 2;
      end loop;

      if Category > Natural (Bit_Streams.Entropy_Category'Last) then
         return (Outcome => Invalid (Detail => Long_Long_Integer (Value)), Category => 0, Bits => 0);
      elsif Value > 0 then
         return
           (Outcome => Results.Success,
            Category => Bit_Streams.Entropy_Category (Category),
            Bits => Bit_Streams.Entropy_Bits (Magnitude));
      else
         return
           (Outcome => Results.Success,
            Category => Bit_Streams.Entropy_Category (Category),
            Bits => Bit_Streams.Entropy_Bits (Limit - 1 - Magnitude));
      end if;
   exception
      when Constraint_Error =>
         return (Outcome => Invalid (Detail => Long_Long_Integer (Value)), Category => 0, Bits => 0);
   end Amplitude_For;

   function Write_Amplitude
     (Bits : in out Bit_Streams.Bit_Writer;
      Amplitude : Amplitude_Result) return Results.Result is
   begin
      if not Results.Succeeded (Amplitude.Outcome) then
         return Amplitude.Outcome;
      end if;

      return Bit_Streams.Write_Bits (Bits, Amplitude.Category, Amplitude.Bits);
   end Write_Amplitude;

   --  2 ** Al for the point transforms of T.81 G.1.1.1.1 (Al <= 13, Table B.3).
   subtype Approximation_Scale_Value is
     Long_Long_Integer range 1 .. 2 ** Natural (Successive_Approximation_Value'Last);

   --  The four point-transform helpers below are total by construction and carry no exception
   --  handler: Value is an Integer_32 and Scale_For (Al) lies in 1 .. 2 ** 13, so the arithmetic in
   --  Long_Long_Integer cannot overflow (the magnitude of Integer_32'First is 2 ** 31), the quotient
   --  of Successive_Value lies between 0 and Value, the floor quotient of DC_Successive_Value between
   --  Value and 0 (Value / Scale rounded down is no smaller than Integer_32'First), and a mod 2 is 0 or
   --  1. Their conversions keep their range checks; one could only fail on a defect, and the
   --  Constraint_Error would reach the encoder's handler, which reports a failure, instead of
   --  becoming a coded zero.
   function Scale_For (Al : Successive_Approximation_Value) return Approximation_Scale_Value is
     (Approximation_Scale (Al));

   --  The AC point transform of T.81 G.1.1.1.1: Value divided by 2 ** Al, rounded towards zero, so a
   --  coefficient keeps its sign.
   function Successive_Value
     (Value : Jpeglib.Coefficients.Quantized_Coefficient;
      Al : Successive_Approximation_Value) return Jpeglib.Coefficients.Quantized_Coefficient
   is
     (Jpeglib.Coefficients.Quantized_Coefficient (Long_Long_Integer (Value) / Scale_For (Al)))
   with Post => abs Long_Long_Integer (Successive_Value'Result) <= abs Long_Long_Integer (Value);

   --  The DC point transform: an arithmetic shift right by Al, which
   --  rounds towards minus infinity -- -3 by one is -2 -- where the AC
   --  transform divides the magnitude and keeps the sign (T.81 A.4). A
   --  decoder ORs each refinement bit into what the first scan gave, and
   --  that only restores the value when the first scan rounded down.
   function DC_Successive_Value
     (Value : Jpeglib.Coefficients.Quantized_Coefficient;
      Al : Successive_Approximation_Value) return Jpeglib.Coefficients.Quantized_Coefficient
   is
     (Jpeglib.Coefficients.Quantized_Coefficient
        ((Long_Long_Integer (Value) - Long_Long_Integer (Value) mod Scale_For (Al)) / Scale_For (Al)));

   --  Bit Al of the DC's two's complement, which is what a decoder ORs in (T.81 G.1.2.1).
   function DC_Refinement_Bit
     (Value : Jpeglib.Coefficients.Quantized_Coefficient;
      Al : Successive_Approximation_Value) return Bit_Streams.Bit_Value
   is
     (Bit_Streams.Bit_Value (Long_Long_Integer (DC_Successive_Value (Value, Al)) mod 2));

   --  Bit Al of the magnitude of an AC coefficient, the correction bit of a refinement scan (T.81
   --  G.1.2.3).
   function Refinement_Bit
     (Value : Jpeglib.Coefficients.Quantized_Coefficient;
      Al : Successive_Approximation_Value) return Bit_Streams.Bit_Value
   is
     (Bit_Streams.Bit_Value ((abs Long_Long_Integer (Value) / Scale_For (Al)) mod 2));

   function Encode_Baseline_Block
     (Bits : in out Bit_Streams.Bit_Writer;
      DC_Table : Huffman.Compiled_Huffman;
      AC_Table : Huffman.Compiled_Huffman;
      Predictor : in out DC_Predictor;
      Block : Jpeglib.Coefficients.DCT_Block) return Results.Result
   is
      Difference : Jpeglib.Coefficients.Quantized_Coefficient;
      Amplitude : Amplitude_Result;
      Outcome : Results.Result;
      Run : Natural := 0;
      Value : Jpeglib.Coefficients.Quantized_Coefficient;
      Symbol : Byte;
   begin
      Difference :=
        Block (0) - Jpeglib.Coefficients.Quantized_Coefficient (Predictor);
      Amplitude := Amplitude_For (Difference);
      if not Results.Succeeded (Amplitude.Outcome) then
         return Amplitude.Outcome;
      end if;

      Outcome := Huffman.Encode (DC_Table, Bits, Byte (Amplitude.Category));
      if not Results.Succeeded (Outcome) then
         return Outcome;
      end if;

      Outcome := Write_Amplitude (Bits, Amplitude);
      if not Results.Succeeded (Outcome) then
         return Outcome;
      end if;

      Predictor := DC_Predictor (Block (0));

      for Zigzag_Index in Coefficient_Index range 1 .. 63 loop
         Value := Block (Zigzag_To_Natural (Zigzag_Index));
         if Value = 0 then
            Run := Run + 1;
         else
            while Run >= 16 loop
               Outcome := Huffman.Encode (AC_Table, Bits, 16#F0#);
               if not Results.Succeeded (Outcome) then
                  return Outcome;
               end if;
               Run := Run - 16;
            end loop;

            Amplitude := Amplitude_For (Value);
            if not Results.Succeeded (Amplitude.Outcome) then
               return Amplitude.Outcome;
            elsif Amplitude.Category = 0 then
               return Invalid;
            elsif Amplitude.Category > Largest_AC_Category then
               return Invalid (Detail => Long_Long_Integer (Value));
            end if;

            Symbol := Byte (Run * 16 + Natural (Amplitude.Category));
            Outcome := Huffman.Encode (AC_Table, Bits, Symbol);
            if not Results.Succeeded (Outcome) then
               return Outcome;
            end if;

            Outcome := Write_Amplitude (Bits, Amplitude);
            if not Results.Succeeded (Outcome) then
               return Outcome;
            end if;

            Run := 0;
         end if;
      end loop;

      if Run > 0 then
         return Huffman.Encode (AC_Table, Bits, 0);
      end if;

      return Results.Success;
   exception
      when Constraint_Error =>
         return Invalid;
   end Encode_Baseline_Block;

   function Encode_Lossless_Difference
     (Bits : in out Bit_Streams.Bit_Writer;
      DC_Table : Huffman.Compiled_Huffman;
      Difference : Interfaces.Integer_32) return Results.Result
   is
      Amplitude : Amplitude_Result;
      Outcome : Results.Result;
   begin
      if Interfaces."=" (Difference, 32_768) then
         --  T.81 H.1.2.2, Table H.2: SSSS = 16 codes 32768 alone, and "no extra bits are appended".
         return Huffman.Encode (DC_Table, Bits, 16);
      end if;

      Amplitude :=
        Amplitude_For
          (Jpeglib.Coefficients.Quantized_Coefficient (Difference));
      if not Results.Succeeded (Amplitude.Outcome) then
         return Amplitude.Outcome;
      end if;

      Outcome := Huffman.Encode (DC_Table, Bits, Byte (Amplitude.Category));
      if not Results.Succeeded (Outcome) then
         return Outcome;
      end if;

      return Write_Amplitude (Bits, Amplitude);
   exception
      when Constraint_Error =>
         return Invalid;
   end Encode_Lossless_Difference;

   function Encode_Progressive_DC_First_Block
     (Bits : in out Bit_Streams.Bit_Writer;
      DC_Table : Huffman.Compiled_Huffman;
      Predictor : in out DC_Predictor;
      Block : Jpeglib.Coefficients.DCT_Block;
      Al : Successive_Approximation_Value := 0) return Results.Result
   is
      DC_Value : constant Jpeglib.Coefficients.Quantized_Coefficient := DC_Successive_Value (Block (0), Al);
      Difference : Jpeglib.Coefficients.Quantized_Coefficient;
      Amplitude : Amplitude_Result;
      Outcome : Results.Result;
   begin
      Difference :=
        DC_Value - Jpeglib.Coefficients.Quantized_Coefficient (Predictor);
      Amplitude := Amplitude_For (Difference);
      if not Results.Succeeded (Amplitude.Outcome) then
         return Amplitude.Outcome;
      end if;

      Outcome := Huffman.Encode (DC_Table, Bits, Byte (Amplitude.Category));
      if not Results.Succeeded (Outcome) then
         return Outcome;
      end if;

      Outcome := Write_Amplitude (Bits, Amplitude);
      if not Results.Succeeded (Outcome) then
         return Outcome;
      end if;

      Predictor := DC_Predictor (DC_Value);
      return Results.Success;
   exception
      when Constraint_Error =>
         return Invalid;
   end Encode_Progressive_DC_First_Block;

   function Encode_Progressive_DC_Refine_Block
     (Bits : in out Bit_Streams.Bit_Writer;
      Block : Jpeglib.Coefficients.DCT_Block;
      Al : Successive_Approximation_Value := 0) return Results.Result is
   begin
      return Bit_Streams.Write_Bits (Bits, 1, Bit_Streams.Entropy_Bits (DC_Refinement_Bit (Block (0), Al)));
   exception
      when Constraint_Error =>
         return Invalid;
   end Encode_Progressive_DC_Refine_Block;

   function Encode_Progressive_AC_First_Block
     (Bits : in out Bit_Streams.Bit_Writer;
      AC_Table : Huffman.Compiled_Huffman;
      Block : Jpeglib.Coefficients.DCT_Block;
      Al : Successive_Approximation_Value := 0) return Results.Result
   is
      Amplitude : Amplitude_Result;
      Outcome : Results.Result;
      Run : Natural := 0;
      Value : Jpeglib.Coefficients.Quantized_Coefficient;
      Symbol : Byte;
   begin
      for Zigzag_Index in Coefficient_Index range 1 .. 63 loop
         Value := Successive_Value (Block (Zigzag_To_Natural (Zigzag_Index)), Al);
         if Value = 0 then
            Run := Run + 1;
         else
            while Run >= 16 loop
               Outcome := Huffman.Encode (AC_Table, Bits, 16#F0#);
               if not Results.Succeeded (Outcome) then
                  return Outcome;
               end if;
               Run := Run - 16;
            end loop;

            Amplitude := Amplitude_For (Value);
            if not Results.Succeeded (Amplitude.Outcome) then
               return Amplitude.Outcome;
            elsif Amplitude.Category = 0 then
               return Invalid;
            elsif Amplitude.Category > Largest_AC_Category then
               return Invalid (Detail => Long_Long_Integer (Value));
            end if;

            Symbol := Byte (Run * 16 + Natural (Amplitude.Category));
            Outcome := Huffman.Encode (AC_Table, Bits, Symbol);
            if not Results.Succeeded (Outcome) then
               return Outcome;
            end if;

            Outcome := Write_Amplitude (Bits, Amplitude);
            if not Results.Succeeded (Outcome) then
               return Outcome;
            end if;

            Run := 0;
         end if;
      end loop;

      if Run > 0 then
         return Huffman.Encode (AC_Table, Bits, 0);
      end if;

      return Results.Success;
   exception
      when Constraint_Error =>
         return Invalid;
   end Encode_Progressive_AC_First_Block;

   function Encode_Progressive_AC_Refine_Block
     (Bits : in out Bit_Streams.Bit_Writer;
      AC_Table : Huffman.Compiled_Huffman;
      Block : Jpeglib.Coefficients.DCT_Block;
      Ss : Spectral_Selection_Index := 1;
      Se : Spectral_Selection_Index := 63;
      Al : Successive_Approximation_Value := 0) return Results.Result
   is
      K : Natural := Natural (Ss);
      Run : Natural := 0;
      Target : Natural;
      Natural_Index : Coefficient_Index;
      Prior : Jpeglib.Coefficients.Quantized_Coefficient;
      Current : Jpeglib.Coefficients.Quantized_Coefficient;
      Outcome : Results.Result;

      function Existing_Nonzero (Zigzag_Index : Natural) return Boolean is
        (Successive_Value (Block (Zigzag_To_Natural (Coefficient_Index (Zigzag_Index))), Al + 1) /= 0);

      function Newly_Significant (Zigzag_Index : Natural) return Boolean is
      begin
         Natural_Index := Zigzag_To_Natural (Coefficient_Index (Zigzag_Index));
         Prior := Successive_Value (Block (Natural_Index), Al + 1);
         Current := Successive_Value (Block (Natural_Index), Al);
         return Prior = 0 and then Current /= 0;
      end Newly_Significant;

      function Write_Refinement_Bits
        (From_Zigzag : Natural;
         To_Zigzag : Natural) return Results.Result
      is
         Index : Coefficient_Index;
         Refine_Outcome : Results.Result;
      begin
         if From_Zigzag > To_Zigzag then
            return Results.Success;
         end if;

         for Zigzag_Index in From_Zigzag .. To_Zigzag loop
            if Existing_Nonzero (Zigzag_Index) then
               Index := Zigzag_To_Natural (Coefficient_Index (Zigzag_Index));
               Refine_Outcome :=
                 Bit_Streams.Write_Bits (Bits, 1, Bit_Streams.Entropy_Bits (Refinement_Bit (Block (Index), Al)));
               if not Results.Succeeded (Refine_Outcome) then
                  return Refine_Outcome;
               end if;
            end if;
         end loop;

         return Results.Success;
      end Write_Refinement_Bits;
   begin
      if Ss = 0 or else Ss > Se then
         return Invalid (Detail => Long_Long_Integer (Ss));
      end if;

      while K <= Natural (Se) loop
         Target := K;
         while Target <= Natural (Se) and then not Newly_Significant (Target) loop
            if not Existing_Nonzero (Target) then
               Run := Run + 1;
            end if;
            Target := Target + 1;
         end loop;

         if Target > Natural (Se) then
            Outcome := Huffman.Encode (AC_Table, Bits, 0);
            if not Results.Succeeded (Outcome) then
               return Outcome;
            end if;

            return Write_Refinement_Bits (K, Natural (Se));
         end if;

         while Run >= 16 loop
            Outcome := Huffman.Encode (AC_Table, Bits, 16#F0#);
            if not Results.Succeeded (Outcome) then
               return Outcome;
            end if;

            declare
               Zero_Count : Natural := 0;
               Stop : Natural := K;
            begin
               while Stop <= Natural (Se) and then Zero_Count < 16 loop
                  if not Existing_Nonzero (Stop) then
                     Zero_Count := Zero_Count + 1;
                  end if;
                  Stop := Stop + 1;
               end loop;

               Outcome := Write_Refinement_Bits (K, Stop - 1);
               if not Results.Succeeded (Outcome) then
                  return Outcome;
               end if;

               K := Stop;
               Run := Run - 16;
            end;
         end loop;

         Natural_Index := Zigzag_To_Natural (Coefficient_Index (Target));
         Current := Successive_Value (Block (Natural_Index), Al);
         Outcome := Huffman.Encode (AC_Table, Bits, Byte (Run * 16 + 1));
         if not Results.Succeeded (Outcome) then
            return Outcome;
         end if;

         Outcome := Bit_Streams.Write_Bits (Bits, 1, (if Current < 0 then 0 else 1));
         if not Results.Succeeded (Outcome) then
            return Outcome;
         end if;

         Outcome := Write_Refinement_Bits (K, Target - 1);
         if not Results.Succeeded (Outcome) then
            return Outcome;
         end if;

         K := Target + 1;
         Run := 0;
      end loop;

      return Results.Success;
   exception
      when Constraint_Error =>
         return Invalid;
   end Encode_Progressive_AC_Refine_Block;

   function Missing_Table (Detail : Long_Long_Integer := 0) return Results.Result is
   begin
      return
        Results.Failure
          (Errors.Make
             (Errors.Huffman_Invalid_Definition,
              (Detail => Detail, others => <>)));
   end Missing_Table;

   function Missing_Arithmetic_Table (Detail : Long_Long_Integer := 0) return Results.Result is
   begin
      return
        Results.Failure
          (Errors.Make
             (Errors.Table_Invalid_Definition,
              (Detail => Detail, others => <>)));
   end Missing_Arithmetic_Table;

   --  A scan component's Huffman tables, compiled when its first block is
   --  decoded and kept for the rest of the scan. The first four scan
   --  components keep theirs; a wider scan, which only a caller raising
   --  Max_Components can decode, compiles the rest block by block.
   type Scan_Tables is record
      Compiled : Boolean := False;
      DC : Huffman.Compiled_Huffman;
      AC : Huffman.Compiled_Huffman;
   end record;

   type Scan_Table_Array is array (Component_Index range 1 .. 4) of Scan_Tables;

   --  The index a Block_Layout gives a block it does not store.
   Dropped_Block : constant Natural := 0;

   type Layout_Offset_Array is array (Component_Index) of Long_Long_Integer;

   --  What a Block_Layout needs to place the blocks of a frame.
   --  @field Layout The layout.
   --  @field First The index of the frame's first block.
   --  @field Offsets With Component_Order, each component's first block counted from First; with MCU_Order,
   --  each component's first block counted from the start of its MCU.
   --  @field MCU_Blocks With MCU_Order, the blocks of one MCU.
   type Layout_Plan is record
      Layout : Block_Layout := Scan_Order;
      First : Long_Long_Integer := 1;
      Offsets : Layout_Offset_Array := [others => 0];
      MCU_Blocks : Long_Long_Integer := 0;
   end record;

   --  The plan of Layout over the frame's components, its blocks from First. Every count is below
   --  2 ** 40 (at most 255 components of at most 2 ** 16 x 2 ** 16 blocks), so none overflows.
   function Plan_Layout (Frame : Frames.Frame; Layout : Block_Layout; First : Natural) return Layout_Plan is
      Result : Layout_Plan := (Layout => Layout, First => Long_Long_Integer (First), others => <>);
      Total : Long_Long_Integer := 0;
      Item : Frames.Frame_Component;
   begin
      for Index in Component_Index range 1 .. Component_Index (Frames.Components (Frame)) loop
         Item := Frames.Component (Frame, Index);
         Result.Offsets (Index) := Total;
         Total :=
           Total
           + (if Layout = MCU_Order
              then Long_Long_Integer (Item.Horizontal_Sampling) * Long_Long_Integer (Item.Vertical_Sampling)
              else Long_Long_Integer (Item.Block_Columns) * Long_Long_Integer (Item.Block_Rows));
      end loop;
      Result.MCU_Blocks := Total;
      return Result;
   end Plan_Layout;

   --  The index in Blocks that Plan gives the block at Row and Column (from 0) of Component's block grid,
   --  the grid padded to whole MCUs (T.81 A.2.4); Dropped_Block for an MCU padding block Component_Order
   --  does not store; Natural'Last for an index beyond Natural, which no block array reaches. Not for
   --  Scan_Order.
   function Layout_Index
     (Plan : Layout_Plan;
      Frame : Frames.Frame;
      Component : Component_Index;
      Row : Natural;
      Column : Natural) return Natural
   is
      Item : constant Frames.Frame_Component := Frames.Component (Frame, Component);
      H : constant Long_Long_Integer := Long_Long_Integer (Item.Horizontal_Sampling);
      V : constant Long_Long_Integer := Long_Long_Integer (Item.Vertical_Sampling);
      Index : Long_Long_Integer;
   begin
      if Plan.Layout = MCU_Order then
         Index :=
           Plan.First
           + (Long_Long_Integer (Row) / V * Long_Long_Integer (Frames.MCU_Columns (Frame))
              + Long_Long_Integer (Column) / H)
             * Plan.MCU_Blocks
           + Plan.Offsets (Component)
           + Long_Long_Integer (Row) mod V * H
           + Long_Long_Integer (Column) mod H;
      elsif Row >= Natural (Item.Block_Rows) or else Column >= Natural (Item.Block_Columns) then
         return Dropped_Block;
      else
         Index :=
           Plan.First + Plan.Offsets (Component)
           + Long_Long_Integer (Row) * Long_Long_Integer (Item.Block_Columns)
           + Long_Long_Integer (Column);
      end if;

      return (if Index > Long_Long_Integer (Natural'Last) then Natural'Last else Natural (Index));
   end Layout_Index;

   --  The blocks Plan holds for the components of Scan: their Block_Columns x Block_Rows with
   --  Component_Order, their grids padded to whole MCUs with MCU_Order.
   function Layout_Blocks (Plan : Layout_Plan; Frame : Frames.Frame; Scan : Scans.Scan) return Natural is
      Item : Frames.Frame_Component;
      Total : Long_Long_Integer := 0;
   begin
      for Index in Component_Index range 1 .. Component_Index (Scans.Components (Scan)) loop
         Item := Frames.Component (Frame, Scans.Component (Scan, Index).Frame_Component);
         Total :=
           Total
           + (if Plan.Layout = MCU_Order
              then Long_Long_Integer (Frames.MCU_Columns (Frame)) * Long_Long_Integer (Item.Horizontal_Sampling)
                   * Long_Long_Integer (Frames.MCU_Rows (Frame)) * Long_Long_Integer (Item.Vertical_Sampling)
              else Long_Long_Integer (Item.Block_Columns) * Long_Long_Integer (Item.Block_Rows));
      end loop;

      return (if Total > Long_Long_Integer (Natural'Last) then Natural'Last else Natural (Total));
   end Layout_Blocks;

   --  Sets to zero, with MCU_Order, the MCU padding blocks of the component of a one-component scan, which
   --  the scan does not code (T.81 A.2.2). False when a block falls outside Blocks.
   function Clear_Padding
     (Plan : Layout_Plan;
      Frame : Frames.Frame;
      Component : Component_Index;
      Blocks : in out Block_Array) return Boolean
   is
      Item : constant Frames.Frame_Component := Frames.Component (Frame, Component);
      Rows : constant Natural := Natural (Frames.MCU_Rows (Frame)) * Natural (Item.Vertical_Sampling);
      Columns : constant Natural := Natural (Frames.MCU_Columns (Frame)) * Natural (Item.Horizontal_Sampling);
      Target : Natural;
   begin
      if Plan.Layout /= MCU_Order then
         return True;
      end if;

      for Row in 0 .. Rows - 1 loop
         for Column in 0 .. Columns - 1 loop
            if Row >= Natural (Item.Block_Rows) or else Column >= Natural (Item.Block_Columns) then
               Target := Layout_Index (Plan, Frame, Component, Row, Column);
               if Target not in Blocks'Range then
                  return False;
               end if;
               Blocks (Target) := [others => 0];
            end if;
         end loop;
      end loop;

      return True;
   end Clear_Padding;

   function Decode_Component_Block
     (Bits : in out Bit_Streams.Bit_Reader;
      Tables : Huffman.Huffman_State;
      Scan_Component : Scans.Scan_Component;
      Compiled : in out Scan_Tables;
      Predictors : in out Predictor_Array;
      Blocks : in out Block_Array;
      Target : Natural;
      Cache : Boolean := True;
      Differential : Boolean := False) return Boolean
   is
      Block : Jpeglib.Coefficients.DCT_Block;
      Failure : Block_Failure;
      Source : Source_Offset;
      Detail : Long_Long_Integer;
   begin
      if not Compiled.Compiled or else not Cache then
         if not Huffman.Has_Table (Tables, Huffman.DC, Scan_Component.DC_Table)
           or else not Huffman.Has_Table (Tables, Huffman.AC, Scan_Component.AC_Table)
         then
            Bit_Streams.Set_Failure (Bits, Missing_Table);
            return False;
         end if;

         declare
            DC_Compile : constant Huffman.Compile_Result :=
              Huffman.Compile (Huffman.Definition (Tables, Huffman.DC, Scan_Component.DC_Table));
         begin
            if not Results.Succeeded (DC_Compile.Outcome) then
               Bit_Streams.Set_Failure (Bits, DC_Compile.Outcome);
               return False;
            end if;
            Compiled.DC := DC_Compile.Table;
         end;

         declare
            AC_Compile : constant Huffman.Compile_Result :=
              Huffman.Compile (Huffman.Definition (Tables, Huffman.AC, Scan_Component.AC_Table));
         begin
            if not Results.Succeeded (AC_Compile.Outcome) then
               Bit_Streams.Set_Failure (Bits, AC_Compile.Outcome);
               return False;
            end if;
            Compiled.AC := AC_Compile.Table;
         end;

         Compiled.Compiled := Cache;
      end if;

      if Differential then
         --  T.81 J.2.3.1: in a differential frame "the DC coefficient of the DCT is decoded directly -
         --  without prediction".
         Predictors (Scan_Component.Frame_Component) := 0;
      end if;
      Decode_Baseline_Block_Into
        (Bits, Compiled.DC, Compiled.AC, Predictors (Scan_Component.Frame_Component), Block, Failure, Source, Detail);
      if Failure /= No_Failure then
         Bit_Streams.Set_Failure (Bits, Block_Failure_Outcome (Bits, Failure, Source, Detail));
         return False;
      elsif Target = Dropped_Block then
         return True;
      elsif Target not in Blocks'Range then
         Bit_Streams.Set_Failure (Bits, Invalid (Detail => Long_Long_Integer (Target)));
         return False;
      end if;

      Blocks (Target) := Block;
      return True;
   end Decode_Component_Block;

   function Encode_Component_Block
     (Bits : in out Bit_Streams.Bit_Writer;
      Tables : Huffman.Huffman_State;
      Scan_Component : Scans.Scan_Component;
      Predictors : in out Predictor_Array;
      Blocks : Block_Array;
      Next_Block : in out Natural) return Results.Result
   is
      DC_Compile : Huffman.Compile_Result;
      AC_Compile : Huffman.Compile_Result;
   begin
      if Next_Block > Blocks'Last then
         return Invalid (Detail => Long_Long_Integer (Next_Block));
      elsif not Huffman.Has_Table (Tables, Huffman.DC, Scan_Component.DC_Table)
        or else not Huffman.Has_Table (Tables, Huffman.AC, Scan_Component.AC_Table)
      then
         return Missing_Table;
      end if;

      DC_Compile := Huffman.Compile (Huffman.Definition (Tables, Huffman.DC, Scan_Component.DC_Table));
      if not Results.Succeeded (DC_Compile.Outcome) then
         return DC_Compile.Outcome;
      end if;

      AC_Compile := Huffman.Compile (Huffman.Definition (Tables, Huffman.AC, Scan_Component.AC_Table));
      if not Results.Succeeded (AC_Compile.Outcome) then
         return AC_Compile.Outcome;
      end if;

      declare
         Outcome : constant Results.Result :=
           Encode_Baseline_Block
             (Bits,
              DC_Compile.Table,
              AC_Compile.Table,
              Predictors (Scan_Component.Frame_Component),
              Blocks (Next_Block));
      begin
         if not Results.Succeeded (Outcome) then
            return Outcome;
         end if;
      end;

      Next_Block := Next_Block + 1;
      return Results.Success;
   end Encode_Component_Block;

   function Encode_Baseline_Scan
     (Frame : Frames.Frame;
      Scan : Scans.Scan;
      Tables : Huffman.Huffman_State;
      Bits : in out Bit_Streams.Bit_Writer;
      Blocks : Block_Array;
      Restart : Restart_Interval := 0) return Scan_Result
   is
      Result : Scan_Result;
      Outcome : Results.Result;
      Scan_Component : Scans.Scan_Component;
      Frame_Component : Frames.Frame_Component;
      Predictors : Predictor_Array := [others => 0];
      Next_Block : Natural := Blocks'First;
      Restart_State : Restarts.Restart_State;

      function Write_Restart_When_Due (More_MCUs : Boolean) return Results.Result is
         Marker : Marker_Code;
         Restart_Outcome : Results.Result;
      begin
         if Restart = 0 or else Restarts.MCUs_Until_Restart (Restart_State) /= 0 or else not More_MCUs then
            return Results.Success;
         end if;

         Marker := Restarts.Expected_Marker (Restart_State);
         Restart_Outcome := Bit_Streams.Write_Restart_Marker (Bits, Marker);
         if not Results.Succeeded (Restart_Outcome) then
            return Restart_Outcome;
         end if;

         Restart_Outcome := Restarts.Accept_Restart (Restart_State, Marker, 0);
         if Results.Succeeded (Restart_Outcome) then
            Predictors := [others => 0];
         end if;

         return Restart_Outcome;
      end Write_Restart_When_Due;
   begin
      if not Results.Succeeded (Frames.Status (Frame)) then
         Result.Outcome := Frames.Status (Frame);
         return Result;
      elsif not Results.Succeeded (Scans.Status (Scan)) then
         Result.Outcome := Scans.Status (Scan);
         return Result;
      end if;

      Restarts.Configure (Restart_State, Restart);

      if Scans.Components (Scan) = 1 then
         Scan_Component := Scans.Component (Scan, 1);
         Frame_Component := Frames.Component (Frame, Scan_Component.Frame_Component);
         for Row in 1 .. Natural (Frame_Component.Block_Rows) loop
            for Column in 1 .. Natural (Frame_Component.Block_Columns) loop
               Outcome :=
                 Encode_Component_Block
                   (Bits, Tables, Scan_Component, Predictors, Blocks, Next_Block);
               if not Results.Succeeded (Outcome) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;

               Outcome := Restarts.Advance_MCU (Restart_State);
               if not Results.Succeeded (Outcome) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;

               Outcome :=
                 Write_Restart_When_Due
                   (Row /= Natural (Frame_Component.Block_Rows)
                    or else Column /= Natural (Frame_Component.Block_Columns));
               if not Results.Succeeded (Outcome) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;
            end loop;
         end loop;
      else
         for MCU_R in 1 .. Natural (Frames.MCU_Rows (Frame)) loop
            for MCU_C in 1 .. Natural (Frames.MCU_Columns (Frame)) loop
               for Scan_Index in Component_Index range 1 .. Component_Index (Scans.Components (Scan)) loop
                  Scan_Component := Scans.Component (Scan, Scan_Index);
                  Frame_Component := Frames.Component (Frame, Scan_Component.Frame_Component);
                  for V in 1 .. Natural (Frame_Component.Vertical_Sampling) loop
                     for H in 1 .. Natural (Frame_Component.Horizontal_Sampling) loop
                        Outcome :=
                          Encode_Component_Block
                            (Bits, Tables, Scan_Component, Predictors, Blocks, Next_Block);
                        if not Results.Succeeded (Outcome) then
                           Result.Outcome := Outcome;
                           return Result;
                        end if;
                     end loop;
                  end loop;
               end loop;

               Outcome := Restarts.Advance_MCU (Restart_State);
               if not Results.Succeeded (Outcome) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;

               Outcome :=
                 Write_Restart_When_Due
                   (MCU_R /= Natural (Frames.MCU_Rows (Frame)) or else MCU_C /= Natural (Frames.MCU_Columns (Frame)));
               if not Results.Succeeded (Outcome) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;
            end loop;
         end loop;
      end if;

      Outcome := Bit_Streams.Flush_Byte (Bits);
      if not Results.Succeeded (Outcome) then
         Result.Outcome := Outcome;
         return Result;
      end if;

      Result.Blocks_Decoded := Block_Count (Next_Block - Blocks'First);
      return Result;
   end Encode_Baseline_Scan;

   function Decode_Baseline_Scan
     (Frame : Frames.Frame;
      Scan : Scans.Scan;
      Tables : Huffman.Huffman_State;
      Entropy : not null access Bit_Streams.Entropy_Reader;
      Blocks : in out Block_Array;
      Restart : Restart_Interval := 0) return Scan_Result
   is
      Predictors : Predictor_Array := [others => 0];
      Next_Block : Natural := Blocks'First;
   begin
      return Decode_Baseline_Scan (Frame, Scan, Tables, Entropy, Blocks, Next_Block, Predictors, Restart);
   end Decode_Baseline_Scan;

   function Component_Block_Start
     (Frame : Frames.Frame;
      Component : Component_Index;
      Blocks : Block_Array) return Natural
   is
      Start : Natural := Blocks'First;
      Frame_Component : Frames.Frame_Component;
   begin
      for Index in Component_Index range 1 .. Component - 1 loop
         Frame_Component := Frames.Component (Frame, Index);
         Start := Start + Natural (Frame_Component.Block_Columns) * Natural (Frame_Component.Block_Rows);
      end loop;

      return Start;
   exception
      when Constraint_Error =>
         return Blocks'Last + 1;
   end Component_Block_Start;

   function Padded_Component_Block_Start
     (Frame : Frames.Frame;
      Component : Component_Index;
      Blocks : Block_Array) return Natural
   is
      Start : Natural := Blocks'First;
   begin
      for Index in Component_Index range 1 .. Component - 1 loop
         Start :=
           Start
           + Natural (Frames.Padded_Block_Columns (Frame, Index))
             * Natural (Frames.Padded_Block_Rows (Frame, Index));
      end loop;

      return Start;
   exception
      when Constraint_Error =>
         return Blocks'Last + 1;
   end Padded_Component_Block_Start;

   function Decode_Progressive_Scan
     (Frame : Frames.Frame;
      Scan : Scans.Scan;
      Tables : Huffman.Huffman_State;
      Entropy : not null access Bit_Streams.Entropy_Reader;
      Blocks : in out Block_Array;
      Restart : Restart_Interval := 0) return Scan_Result
   is
      Result : Scan_Result;
      Bits : Bit_Streams.Bit_Reader (Entropy);
      Outcome : Results.Result;
      Scan_Component : Scans.Scan_Component;
      Frame_Component : Frames.Frame_Component;
      AC_Table : Huffman.Compiled_Huffman;
      Compiled : Scan_Table_Array;
      Predictors : Predictor_Array := [others => 0];
      EOB_Run : EOB_Run_Count := 0;
      Block_Number : Natural;
      Block_Start : Natural;
      Restart_State : Restarts.Restart_State;
      Refining : Boolean := False;
      Ss : Spectral_Selection_Index := 0;
      Se : Spectral_Selection_Index := 0;
      Al : Successive_Approximation_Value := 0;
      Step : Jpeglib.Coefficients.Quantized_Coefficient := 1;
      Failure : Block_Failure;
      Source : Source_Offset;
      Detail : Long_Long_Integer;

      function Accept_Restart_When_Due (More_Blocks : Boolean) return Results.Result is
         Marker : Bit_Streams.Entropy_Read_Result;
      begin
         if Restart = 0 or else Restarts.MCUs_Until_Restart (Restart_State) /= 0 or else not More_Blocks then
            return Results.Success;
         end if;

         Bit_Streams.Byte_Align (Bits);
         Marker := Bit_Streams.Read_Byte (Entropy.all);
         if not Results.Succeeded (Marker.Outcome) then
            return Marker.Outcome;
         elsif Marker.Kind /= Bit_Streams.Restart_Marker then
            return
              Results.Failure
                (Errors.Make
                   (Errors.Restart_Invalid_State,
                    (Source => Marker.Source, Marker => Marker.Marker, others => <>)));
         end if;

         Outcome := Restarts.Accept_Restart (Restart_State, Marker.Marker, Marker.Source);
         if Results.Succeeded (Outcome) then
            Predictors := [others => 0];
            EOB_Run := 0;
         end if;

         return Outcome;
      end Accept_Restart_When_Due;

      --  Count the block just decoded off the restart interval, and read
      --  the restart marker when one is due and More_Blocks follow. False,
      --  with Outcome set, when either fails.
      function Advance (More_Blocks : Boolean) return Boolean is
      begin
         if Restart = 0 then
            return True;
         end if;

         Outcome := Restarts.Advance_MCU (Restart_State);
         if Results.Succeeded (Outcome) then
            Outcome := Accept_Restart_When_Due (More_Blocks);
         end if;

         return Results.Succeeded (Outcome);
      end Advance;

      --  Decode one block of a DC scan, first or refining, into Block. The
      --  DC table of the scan component at Scan_Index is compiled when its
      --  first block is decoded and kept for the rest of the scan, as the
      --  baseline scan keeps its tables. False, with Outcome set, on a
      --  failure.
      function Decode_DC_Block
        (Scan_Index : Component_Index;
         Item : Scans.Scan_Component;
         Block : in out Jpeglib.Coefficients.DCT_Block) return Boolean
      is
         Slot : Scan_Tables renames Compiled (Component_Index'Min (Scan_Index, Compiled'Last));
      begin
         if Refining then
            Decode_DC_Refine_Into (Bits, Step, Block, Failure, Source, Detail);
         else
            if not Slot.Compiled or else Scan_Index > Compiled'Last then
               if not Huffman.Has_Table (Tables, Huffman.DC, Item.DC_Table) then
                  Outcome := Missing_Table;
                  return False;
               end if;

               declare
                  DC_Compile : constant Huffman.Compile_Result :=
                    Huffman.Compile (Huffman.Definition (Tables, Huffman.DC, Item.DC_Table));
               begin
                  if not Results.Succeeded (DC_Compile.Outcome) then
                     Outcome := DC_Compile.Outcome;
                     return False;
                  end if;
                  Slot.DC := DC_Compile.Table;
               end;

               Slot.Compiled := Scan_Index <= Compiled'Last;
            end if;

            if Frames.Mode (Frame) = Differential_Progressive_DCT then
               --  T.81 J.2.3.1: the DC coefficient of a differential frame is decoded without prediction.
               Predictors (Item.Frame_Component) := 0;
            end if;
            Decode_DC_First_Into (Bits, Slot.DC, Predictors (Item.Frame_Component), Al, Block, Failure, Source, Detail);
         end if;

         if Failure /= No_Failure then
            Outcome := Block_Failure_Outcome (Bits, Failure, Source, Detail);
            return False;
         end if;

         return True;
      end Decode_DC_Block;

      --  Decode the block at Block_Number of a DC scan; False, with Outcome
      --  set, on a failure.
      function Decode_DC_Block_At
        (Scan_Index : Component_Index;
         Item : Scans.Scan_Component;
         Block_Number : Natural) return Boolean is
      begin
         if Block_Number > Blocks'Last then
            Outcome := Invalid (Detail => Long_Long_Integer (Block_Number));
            return False;
         end if;

         return Decode_DC_Block (Scan_Index, Item, Blocks (Block_Number));
      end Decode_DC_Block_At;
   begin
      if not Results.Succeeded (Frames.Status (Frame)) then
         Result.Outcome := Frames.Status (Frame);
         return Result;
      elsif Frames.Mode (Frame) not in Progressive_DCT | Differential_Progressive_DCT then
         Result.Outcome := Results.Failure (Errors.Unsupported_Feature);
         return Result;
      elsif not Results.Succeeded (Scans.Status (Scan)) then
         Result.Outcome := Scans.Status (Scan);
         return Result;
      end if;

      Restarts.Configure (Restart_State, Restart);
      Refining := Scans.Successive_High (Scan) /= 0;
      Ss := Scans.Spectral_Start (Scan);
      Se := Scans.Spectral_End (Scan);
      Al := Scans.Successive_Low (Scan);
      Step := Jpeglib.Coefficients.Quantized_Coefficient (Approximation_Scale (Al));

      if Ss = 0 then
         --  A DC scan, first or refining. A DC refinement scan walks the
         --  same order as the DC first scan did: one component in block
         --  order, or several interleaved by MCU with each component's
         --  sampling factors, the blocks beyond a component's edge read
         --  and dropped. One code and its bits a block in a first scan,
         --  one bit in a refinement.
         if Scans.Components (Scan) = 1 then
            Scan_Component := Scans.Component (Scan, 1);
            Frame_Component := Frames.Component (Frame, Scan_Component.Frame_Component);
            Block_Start := Component_Block_Start (Frame, Scan_Component.Frame_Component, Blocks);
            for Row in 0 .. Natural (Frame_Component.Block_Rows) - 1 loop
               for Column in 0 .. Natural (Frame_Component.Block_Columns) - 1 loop
                  Block_Number := Block_Start + Row * Natural (Frame_Component.Block_Columns) + Column;
                  if not Decode_DC_Block_At (1, Scan_Component, Block_Number) then
                     Result.Outcome := Outcome;
                     return Result;
                  end if;

                  Result.Blocks_Decoded := Result.Blocks_Decoded + 1;
                  if not Advance
                      (Row /= Natural (Frame_Component.Block_Rows) - 1
                       or else Column /= Natural (Frame_Component.Block_Columns) - 1)
                  then
                     Result.Outcome := Outcome;
                     return Result;
                  end if;
               end loop;
            end loop;
         else
            for MCU_R_Value in MCU_Row range 0 .. Frames.MCU_Rows (Frame) - 1 loop
               for MCU_C_Value in MCU_Column range 0 .. Frames.MCU_Columns (Frame) - 1 loop
                  for Scan_Index in Component_Index range 1 .. Component_Index (Scans.Components (Scan)) loop
                     Scan_Component := Scans.Component (Scan, Scan_Index);
                     Frame_Component := Frames.Component (Frame, Scan_Component.Frame_Component);
                     Block_Start := Component_Block_Start (Frame, Scan_Component.Frame_Component, Blocks);

                     for V in 0 .. Natural (Frame_Component.Vertical_Sampling) - 1 loop
                        for H in 0 .. Natural (Frame_Component.Horizontal_Sampling) - 1 loop
                           declare
                              Row : constant Natural :=
                                Natural (MCU_R_Value) * Natural (Frame_Component.Vertical_Sampling) + V;
                              Column : constant Natural :=
                                Natural (MCU_C_Value) * Natural (Frame_Component.Horizontal_Sampling) + H;
                           begin
                              if Row < Natural (Frame_Component.Block_Rows)
                                and then Column < Natural (Frame_Component.Block_Columns)
                              then
                                 Block_Number := Block_Start + Row * Natural (Frame_Component.Block_Columns) + Column;
                                 if not Decode_DC_Block_At (Scan_Index, Scan_Component, Block_Number) then
                                    Result.Outcome := Outcome;
                                    return Result;
                                 end if;

                                 Result.Blocks_Decoded := Result.Blocks_Decoded + 1;
                              else
                                 declare
                                    Dummy_Block : Jpeglib.Coefficients.DCT_Block := [others => 0];
                                 begin
                                    if not Decode_DC_Block (Scan_Index, Scan_Component, Dummy_Block) then
                                       Result.Outcome := Outcome;
                                       return Result;
                                    end if;
                                 end;
                              end if;
                           end;
                        end loop;
                     end loop;
                  end loop;

                  if not Advance
                      (MCU_R_Value /= Frames.MCU_Rows (Frame) - 1
                       or else MCU_C_Value /= Frames.MCU_Columns (Frame) - 1)
                  then
                     Result.Outcome := Outcome;
                     return Result;
                  end if;
               end loop;
            end loop;
         end if;

         return Result;
      end if;

      Scan_Component := Scans.Component (Scan, 1);
      if not Huffman.Has_Table (Tables, Huffman.AC, Scan_Component.AC_Table) then
         Result.Outcome := Missing_Table;
         return Result;
      end if;

      declare
         AC_Compile : constant Huffman.Compile_Result :=
           Huffman.Compile (Huffman.Definition (Tables, Huffman.AC, Scan_Component.AC_Table));
      begin
         if not Results.Succeeded (AC_Compile.Outcome) then
            Result.Outcome := AC_Compile.Outcome;
            return Result;
         end if;
         AC_Table := AC_Compile.Table;
      end;

      Frame_Component := Frames.Component (Frame, Scan_Component.Frame_Component);
      Block_Start := Component_Block_Start (Frame, Scan_Component.Frame_Component, Blocks);
      for Row in 0 .. Natural (Frame_Component.Block_Rows) - 1 loop
         for Column in 0 .. Natural (Frame_Component.Block_Columns) - 1 loop
            Block_Number := Block_Start + Row * Natural (Frame_Component.Block_Columns) + Column;
            if Block_Number > Blocks'Last then
               Result.Outcome := Invalid (Detail => Long_Long_Integer (Block_Number));
               return Result;
            end if;

            if Refining then
               Decode_AC_Refine_Into
                 (Bits, AC_Table, Ss, Se, Al, Blocks (Block_Number), EOB_Run, Failure, Source, Detail);
            else
               Decode_AC_First_Into
                 (Bits, AC_Table, Ss, Se, Al, Blocks (Block_Number), EOB_Run, Failure, Source, Detail);
            end if;

            if Failure /= No_Failure then
               Result.Outcome := Block_Failure_Outcome (Bits, Failure, Source, Detail);
               return Result;
            end if;

            Result.Blocks_Decoded := Result.Blocks_Decoded + 1;
            if not Advance
                (Row /= Natural (Frame_Component.Block_Rows) - 1
                 or else Column /= Natural (Frame_Component.Block_Columns) - 1)
            then
               Result.Outcome := Outcome;
               return Result;
            end if;
         end loop;
      end loop;

      return Result;
   exception
      when Constraint_Error =>
         Result.Outcome := Invalid;
         return Result;
   end Decode_Progressive_Scan;

   function Decode_Progressive_Scan
     (Frame : Frames.Frame;
      Scan : Scans.Scan;
      Tables : Huffman.Huffman_State;
      Entropy : not null access Bit_Streams.Entropy_Reader;
      Blocks : in out Block_Array;
      State : in out Progressive.Scan_State;
      Restart : Restart_Interval := 0) return Scan_Result
   is
      Candidate_State : Progressive.Scan_State := State;
      Result : Scan_Result;
      Outcome : Results.Result;
   begin
      Outcome := Progressive.Accept_Scan (Candidate_State, Frame, Scan);
      if not Results.Succeeded (Outcome) then
         Result.Outcome := Outcome;
         return Result;
      end if;

      Result := Decode_Progressive_Scan (Frame, Scan, Tables, Entropy, Blocks, Restart);
      if Results.Succeeded (Result.Outcome) then
         State := Candidate_State;
      end if;

      return Result;
   end Decode_Progressive_Scan;

   function Decode_Baseline_Scan
     (Frame : Frames.Frame;
      Scan : Scans.Scan;
      Tables : Huffman.Huffman_State;
      Entropy : not null access Bit_Streams.Entropy_Reader;
      Blocks : in out Block_Array;
      Next_Block : in out Natural;
      Predictors : in out Predictor_Array;
      Restart : Restart_Interval := 0;
      Layout : Block_Layout := Scan_Order) return Scan_Result
   is
      Result : Scan_Result;
      Bits : Bit_Streams.Bit_Reader (Entropy);
      Outcome : Results.Result;
      Scan_Component : Scans.Scan_Component;
      Frame_Component : Frames.Frame_Component;
      Restart_State : Restarts.Restart_State;
      Compiled : Scan_Table_Array;
      Plan : constant Layout_Plan := Plan_Layout (Frame, Layout, Blocks'First);

      --  Where the block at Row and Column (from 0) of the scan component's block grid goes.
      function Target (Row : Natural; Column : Natural) return Natural is
        (if Layout /= Scan_Order then Layout_Index (Plan, Frame, Scan_Component.Frame_Component, Row, Column)
         elsif Next_Block = Dropped_Block then Natural'Last
         else Next_Block);

      function Accept_Restart_When_Due (More_MCUs : Boolean) return Results.Result is
         Marker : Bit_Streams.Entropy_Read_Result;
      begin
         if Restarts.MCUs_Until_Restart (Restart_State) /= 0 or else not More_MCUs then
            return Results.Success;
         end if;

         Bit_Streams.Byte_Align (Bits);
         Marker := Bit_Streams.Read_Byte (Entropy.all);
         if not Results.Succeeded (Marker.Outcome) then
            return Marker.Outcome;
         elsif Marker.Kind /= Bit_Streams.Restart_Marker then
            return
              Results.Failure
                (Errors.Make
                   (Errors.Restart_Invalid_State,
                    (Source => Marker.Source, Marker => Marker.Marker, others => <>)));
         end if;

         Outcome := Restarts.Accept_Restart (Restart_State, Marker.Marker, Marker.Source);
         if Results.Succeeded (Outcome) then
            Predictors := [others => 0];
         end if;

         return Outcome;
      end Accept_Restart_When_Due;
   begin
      if not Results.Succeeded (Frames.Status (Frame)) then
         Result.Outcome := Frames.Status (Frame);
         return Result;
      elsif not Results.Succeeded (Scans.Status (Scan)) then
         Result.Outcome := Scans.Status (Scan);
         return Result;
      end if;

      Restarts.Configure (Restart_State, Restart);

      if Scans.Components (Scan) = 1 then
         Scan_Component := Scans.Component (Scan, 1);
         Frame_Component := Frames.Component (Frame, Scan_Component.Frame_Component);
         for Row in 1 .. Natural (Frame_Component.Block_Rows) loop
            for Column in 1 .. Natural (Frame_Component.Block_Columns) loop
               if not Decode_Component_Block
                   (Bits, Tables, Scan_Component, Compiled (1), Predictors, Blocks, Target (Row - 1, Column - 1),
                    Differential => Frames.Mode (Frame) = Differential_Sequential_DCT)
               then
                  Result.Outcome := Bit_Streams.Failure (Bits);
                  return Result;
               elsif Layout = Scan_Order then
                  Next_Block := Next_Block + 1;
               end if;

               if Restart /= 0 then
                  Outcome := Restarts.Advance_MCU (Restart_State);
                  if not Results.Succeeded (Outcome) then
                     Result.Outcome := Outcome;
                     return Result;
                  end if;

                  Outcome :=
                    Accept_Restart_When_Due
                      (Row /= Natural (Frame_Component.Block_Rows)
                       or else Column /= Natural (Frame_Component.Block_Columns));
                  if not Results.Succeeded (Outcome) then
                     Result.Outcome := Outcome;
                     return Result;
                  end if;
               end if;
            end loop;
         end loop;
      else
         for MCU_R in 1 .. Natural (Frames.MCU_Rows (Frame)) loop
            for MCU_C in 1 .. Natural (Frames.MCU_Columns (Frame)) loop
               for Scan_Index in Component_Index range 1 .. Component_Index (Scans.Components (Scan)) loop
                  Scan_Component := Scans.Component (Scan, Scan_Index);
                  Frame_Component := Frames.Component (Frame, Scan_Component.Frame_Component);
                  for V in 1 .. Natural (Frame_Component.Vertical_Sampling) loop
                     for H in 1 .. Natural (Frame_Component.Horizontal_Sampling) loop
                        if not Decode_Component_Block
                            (Bits,
                             Tables,
                             Scan_Component,
                             Compiled (Component_Index'Min (Scan_Index, Compiled'Last)),
                             Predictors,
                             Blocks,
                             Target
                               ((MCU_R - 1) * Natural (Frame_Component.Vertical_Sampling) + V - 1,
                                (MCU_C - 1) * Natural (Frame_Component.Horizontal_Sampling) + H - 1),
                             Cache => Scan_Index <= Compiled'Last,
                             Differential => Frames.Mode (Frame) = Differential_Sequential_DCT)
                        then
                           Result.Outcome := Bit_Streams.Failure (Bits);
                           return Result;
                        elsif Layout = Scan_Order then
                           Next_Block := Next_Block + 1;
                        end if;
                     end loop;
                  end loop;
               end loop;

               if Restart /= 0 then
                  Outcome := Restarts.Advance_MCU (Restart_State);
                  if not Results.Succeeded (Outcome) then
                     Result.Outcome := Outcome;
                     return Result;
                  end if;

                  Outcome :=
                    Accept_Restart_When_Due
                      (MCU_R /= Natural (Frames.MCU_Rows (Frame))
                       or else MCU_C /= Natural (Frames.MCU_Columns (Frame)));
                  if not Results.Succeeded (Outcome) then
                     Result.Outcome := Outcome;
                     return Result;
                  end if;
               end if;
            end loop;
         end loop;
      end if;

      if Layout /= Scan_Order then
         if Scans.Components (Scan) = 1
           and then not Clear_Padding (Plan, Frame, Scans.Component (Scan, 1).Frame_Component, Blocks)
         then
            Result.Outcome := Invalid (Detail => Long_Long_Integer (Blocks'Length));
            return Result;
         end if;
         Next_Block := Next_Block + Layout_Blocks (Plan, Frame, Scan);
      end if;

      Result.Blocks_Decoded := Block_Count (Next_Block - Blocks'First);
      Bit_Streams.Byte_Align (Bits);
      return Result;
   end Decode_Baseline_Scan;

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
   is
      Result : Scan_Result;
      Decoder : Arithmetic.Decoder (Entropy);
      Outcome : Results.Result;
      Scan_Component : Scans.Scan_Component;
      Frame_Component : Frames.Frame_Component;
      Component : Frames.Frame_Component;
      Restart_State : Restarts.Restart_State;
      Block : Arithmetic.Block_Result;
      Arithmetic_Predictor : Arithmetic.DC_Difference;
      More_Blocks : Boolean;

      function Accept_Restart_When_Due (More_MCUs : Boolean) return Results.Result is
         Marker : Bit_Streams.Entropy_Read_Result;
      begin
         if Restart = 0 or else Restarts.MCUs_Until_Restart (Restart_State) /= 0 or else not More_MCUs then
            return Results.Success;
         end if;

         Marker := Bit_Streams.Read_Byte (Entropy.all);
         if not Results.Succeeded (Marker.Outcome) then
            return Marker.Outcome;
         elsif Marker.Kind /= Bit_Streams.Restart_Marker then
            return
              Results.Failure
                (Errors.Make
                   (Errors.Restart_Invalid_State,
                    (Source => Marker.Source, Marker => Marker.Marker, others => <>)));
         end if;

         Outcome := Restarts.Accept_Restart (Restart_State, Marker.Marker, Marker.Source);
         if Results.Succeeded (Outcome) then
            Arithmetic.Reset (Decoder);
            Predictors := [others => 0];
            DC_Bins := [others => Arithmetic.Initial_Probability_Bin];
            AC_Bins := [others => Arithmetic.Initial_Probability_Bin];
            DC_Contexts := [others => 0];
         end if;

         return Outcome;
      end Accept_Restart_When_Due;

      function Decode_Component_Block (Component_Item : Scans.Scan_Component) return Results.Result is
      begin
         if Next_Block > Blocks'Last then
            return Invalid (Detail => Long_Long_Integer (Next_Block));
         end if;

         --  T.81 J.2.3.1: the DC coefficient of a differential frame is decoded without prediction.
         Arithmetic_Predictor :=
           (if Frames.Mode (Frame) in Differential_Sequential_DCT | Differential_Progressive_DCT then 0
            else Arithmetic.DC_Difference (Predictors (Component_Item.Frame_Component)));
         Block :=
           Arithmetic.Decode_DC_EOB_Block
             (Decoder,
              DC_Bins,
              AC_Bins,
              DC_Contexts (Component_Item.Frame_Component),
              Arithmetic_Predictor,
              Arithmetic.Value (Tables, Arithmetic.DC, Component_Item.DC_Table));
         if not Results.Succeeded (Block.Outcome) then
            return Block.Outcome;
         end if;

         Blocks (Next_Block) := Block.Block;
         Predictors (Component_Item.Frame_Component) := DC_Predictor (Arithmetic_Predictor);
         Next_Block := Next_Block + 1;
         return Results.Success;
      end Decode_Component_Block;
   begin
      if not Results.Succeeded (Frames.Status (Frame)) then
         Result.Outcome := Frames.Status (Frame);
         return Result;
      elsif Frames.Mode (Frame) not in Baseline_DCT | Extended_Sequential_DCT | Differential_Sequential_DCT then
         Result.Outcome := Results.Failure (Errors.Unsupported_Feature);
         return Result;
      elsif not Results.Succeeded (Scans.Status (Scan)) then
         Result.Outcome := Scans.Status (Scan);
         return Result;
      end if;

      for Scan_Index in Component_Index range 1 .. Component_Index (Scans.Components (Scan)) loop
         Scan_Component := Scans.Component (Scan, Scan_Index);
         if not Arithmetic.Has_Table (Tables, Arithmetic.DC, Scan_Component.DC_Table)
           or else not Arithmetic.Has_Table (Tables, Arithmetic.AC, Scan_Component.AC_Table)
         then
            Result.Outcome := Missing_Arithmetic_Table;
            return Result;
         end if;
      end loop;

      Restarts.Configure (Restart_State, Restart);
      if Scans.Components (Scan) = 1 then
         Scan_Component := Scans.Component (Scan, 1);
         Frame_Component := Frames.Component (Frame, Scan_Component.Frame_Component);
         for Row in 1 .. Natural (Frame_Component.Block_Rows) loop
            for Column in 1 .. Natural (Frame_Component.Block_Columns) loop
               Outcome := Decode_Component_Block (Scan_Component);
               if not Results.Succeeded (Outcome) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;

               Outcome := Restarts.Advance_MCU (Restart_State);
               if not Results.Succeeded (Outcome) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;

               More_Blocks :=
                 Row /= Natural (Frame_Component.Block_Rows)
                 or else Column /= Natural (Frame_Component.Block_Columns);
               Outcome := Accept_Restart_When_Due (More_Blocks);
               if not Results.Succeeded (Outcome) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;
            end loop;
         end loop;
      else
         for MCU_Row_Index in MCU_Row range 0 .. Frames.MCU_Rows (Frame) - 1 loop
            for MCU_Column_Index in MCU_Column range 0 .. Frames.MCU_Columns (Frame) - 1 loop
               for Scan_Index in Component_Index range 1 .. Component_Index (Scans.Components (Scan)) loop
                  Scan_Component := Scans.Component (Scan, Scan_Index);
                  Component := Frames.Component (Frame, Scan_Component.Frame_Component);
                  for V in Jpeglib.Internal.Sampling.Block_Offset range 0
                    .. Jpeglib.Internal.Sampling.Block_Offset (Natural (Component.Vertical_Sampling) - 1)
                  loop
                     for H in Jpeglib.Internal.Sampling.Block_Offset range 0
                       .. Jpeglib.Internal.Sampling.Block_Offset (Natural (Component.Horizontal_Sampling) - 1)
                     loop
                        Outcome := Decode_Component_Block (Scan_Component);
                        if not Results.Succeeded (Outcome) then
                           Result.Outcome := Outcome;
                           return Result;
                        end if;
                     end loop;
                  end loop;
               end loop;

               Outcome := Restarts.Advance_MCU (Restart_State);
               if not Results.Succeeded (Outcome) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;

               More_Blocks :=
                 MCU_Row_Index /= Frames.MCU_Rows (Frame) - 1
                 or else MCU_Column_Index /= Frames.MCU_Columns (Frame) - 1;
               Outcome := Accept_Restart_When_Due (More_Blocks);
               if not Results.Succeeded (Outcome) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;
            end loop;
         end loop;
      end if;

      Result.Blocks_Decoded := Block_Count (Next_Block - Blocks'First);
      return Result;
   end Decode_Arithmetic_DC_EOB_Scan;

   function Decode_Arithmetic_Sequential_Scan
     (Frame : Frames.Frame;
      Scan : Scans.Scan;
      Tables : Arithmetic.Arithmetic_State;
      Entropy : not null access Bit_Streams.Entropy_Reader;
      Blocks : in out Block_Array;
      Next_Block : in out Natural;
      Predictors : in out Predictor_Array;
      Restart : Restart_Interval := 0;
      Layout : Block_Layout := Scan_Order) return Scan_Result
   is
      use type Bit_Streams.Read_Status;

      type Conditioning_Array is array (Component_Index) of Arithmetic.Conditioning_Value;
      type Scan_Component_Array is array (Component_Index) of Scans.Scan_Component;
      type Frame_Component_Array is array (Component_Index) of Frames.Frame_Component;

      Result : Scan_Result;
      Decoder : Arithmetic.Decoder (Entropy);
      Outcome : Results.Result;
      Frame_Component : Frames.Frame_Component;
      Restart_State : Restarts.Restart_State;
      Block : Jpeglib.Coefficients.DCT_Block;
      Status : Bit_Streams.Read_Status;
      Arithmetic_Predictor : Arithmetic.DC_Difference;
      More_Blocks : Boolean;
      Component_Total : Component_Index;
      Scan_Components : Scan_Component_Array;
      Frame_Components : Frame_Component_Array;
      DC_Conditioning : Conditioning_Array := [others => 0];
      AC_Conditioning : Conditioning_Array := [others => 0];
      DC_Stats : Arithmetic.DC_Bin_Tables;
      AC_Stats : Arithmetic.AC_Bin_Tables;
      Fixed_Bin : Arithmetic.Probability_Bin := Arithmetic.Fixed_Probability_Bin;
      DC_Contexts : Arithmetic.DC_Context_Array := [others => 0];

      --  Start the statistics of the scan's tables afresh, as libjpeg does
      --  at the start of a scan and at every restart.
      procedure Reset_Statistics is
      begin
         for Scan_Index in Component_Index range 1 .. Component_Total loop
            DC_Stats (Scan_Components (Scan_Index).DC_Table) := [others => Arithmetic.Initial_Probability_Bin];
            AC_Stats (Scan_Components (Scan_Index).AC_Table) := [others => Arithmetic.Initial_Probability_Bin];
         end loop;
         DC_Contexts := [others => 0];
      end Reset_Statistics;

      function Accept_Restart_When_Due (More_MCUs : Boolean) return Results.Result is
         Marker : Bit_Streams.Entropy_Read_Result;
      begin
         if Restart = 0 or else Restarts.MCUs_Until_Restart (Restart_State) /= 0 or else not More_MCUs then
            return Results.Success;
         end if;

         Marker := Bit_Streams.Read_Byte (Entropy.all);
         if not Results.Succeeded (Marker.Outcome) then
            return Marker.Outcome;
         elsif Marker.Kind /= Bit_Streams.Restart_Marker then
            return
              Results.Failure
                (Errors.Make
                   (Errors.Restart_Invalid_State,
                    (Source => Marker.Source, Marker => Marker.Marker, others => <>)));
         end if;

         Outcome := Restarts.Accept_Restart (Restart_State, Marker.Marker, Marker.Source);
         if Results.Succeeded (Outcome) then
            Arithmetic.Reset (Decoder);
            Predictors := [others => 0];
            Reset_Statistics;
         end if;

         return Outcome;
      end Accept_Restart_When_Due;

      --  Count the MCU just decoded off the restart interval, and read the
      --  restart marker when one is due and More_MCUs follow. False, with
      --  Outcome set, when either fails. Without a restart interval both
      --  succeed and change nothing.
      function Advance (More_MCUs : Boolean) return Boolean is
      begin
         if Restart = 0 then
            return True;
         end if;

         Outcome := Restarts.Advance_MCU (Restart_State);
         if Results.Succeeded (Outcome) then
            Outcome := Accept_Restart_When_Due (More_MCUs);
         end if;

         return Results.Succeeded (Outcome);
      end Advance;

      Plan : constant Layout_Plan := Plan_Layout (Frame, Layout, Blocks'First);

      --  Decode the next block of the component at Scan_Index, the block at Row and Column (from 0) of
      --  its block grid, into the block of Blocks that Layout gives it: Blocks (Next_Block) with
      --  Scan_Order, none for a padding block Component_Order drops. False, with Result.Outcome set, on a
      --  failure.
      function Decode_Block (Scan_Index : Component_Index; Row : Natural; Column : Natural) return Boolean is
         Component : constant Component_Index := Scan_Components (Scan_Index).Frame_Component;
         Target : constant Natural :=
           (if Layout /= Scan_Order then Layout_Index (Plan, Frame, Component, Row, Column)
            elsif Next_Block = Dropped_Block then Natural'Last
            else Next_Block);
      begin
         if Target /= Dropped_Block and then Target not in Blocks'Range then
            Result.Outcome := Invalid (Detail => Long_Long_Integer (Target));
            return False;
         end if;

         --  T.81 J.2.3.1: the DC coefficient of a differential frame is decoded without prediction.
         Arithmetic_Predictor :=
           (if Frames.Mode (Frame) = Differential_Sequential_DCT then 0
            else Arithmetic.DC_Difference (Predictors (Component)));
         Arithmetic.Decode_Sequential_Block_Into
           (Decoder,
            DC_Stats (Scan_Components (Scan_Index).DC_Table),
            AC_Stats (Scan_Components (Scan_Index).AC_Table),
            Fixed_Bin,
            DC_Contexts (Component),
            Arithmetic_Predictor,
            DC_Conditioning (Scan_Index),
            AC_Conditioning (Scan_Index),
            Block,
            Status);
         if Status /= Bit_Streams.Read_Ok then
            Result.Outcome := Arithmetic.Failure (Decoder);
            return False;
         end if;

         if Target /= Dropped_Block then
            Blocks (Target) := Block;
         end if;
         Predictors (Component) := DC_Predictor (Arithmetic_Predictor);
         if Layout = Scan_Order then
            Next_Block := Next_Block + 1;
         end if;
         return True;
      end Decode_Block;
   begin
      if not Results.Succeeded (Frames.Status (Frame)) then
         Result.Outcome := Frames.Status (Frame);
         return Result;
      elsif Frames.Mode (Frame) not in Baseline_DCT | Extended_Sequential_DCT | Differential_Sequential_DCT then
         Result.Outcome := Results.Failure (Errors.Unsupported_Feature);
         return Result;
      elsif not Results.Succeeded (Scans.Status (Scan)) then
         Result.Outcome := Scans.Status (Scan);
         return Result;
      end if;

      Component_Total := Component_Index (Scans.Components (Scan));
      for Scan_Index in Component_Index range 1 .. Component_Total loop
         Scan_Components (Scan_Index) := Scans.Component (Scan, Scan_Index);
         Frame_Components (Scan_Index) := Frames.Component (Frame, Scan_Components (Scan_Index).Frame_Component);
         DC_Conditioning (Scan_Index) :=
           Arithmetic.Conditioning (Tables, Arithmetic.DC, Scan_Components (Scan_Index).DC_Table);
         AC_Conditioning (Scan_Index) :=
           Arithmetic.Conditioning (Tables, Arithmetic.AC, Scan_Components (Scan_Index).AC_Table);
      end loop;
      Reset_Statistics;

      Restarts.Configure (Restart_State, Restart);
      --  Every read of the scan, the restart markers included, goes through
      --  Entropy, and the scan ending is read through it too.
      Arithmetic.Set_Read_Ahead (Decoder, True);

      if Component_Total = 1 then
         Frame_Component := Frame_Components (1);
         --  A scan of one component covers the blocks the component's
         --  samples reach, not the padding of the MCUs (T.81 A.2.2), and
         --  stores them in rows of the component's blocks, as the Huffman
         --  path does.
         declare
            Block_Rows : constant Natural := Natural (Frame_Component.Block_Rows);
            Block_Columns : constant Natural := Natural (Frame_Component.Block_Columns);
         begin
         for Row in 1 .. Block_Rows loop
            for Column in 1 .. Block_Columns loop
               if not Decode_Block (1, Row - 1, Column - 1) then
                  return Result;
               end if;

               More_Blocks :=
                 Row /= Block_Rows
                 or else Column /= Block_Columns;
               if not Advance (More_Blocks) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;
            end loop;
         end loop;
         end;
      else
         for MCU_R in 1 .. Natural (Frames.MCU_Rows (Frame)) loop
            for MCU_C in 1 .. Natural (Frames.MCU_Columns (Frame)) loop
               for Scan_Index in Component_Index range 1 .. Component_Total loop
                  for V in 1 .. Natural (Frame_Components (Scan_Index).Vertical_Sampling) loop
                     for H in 1 .. Natural (Frame_Components (Scan_Index).Horizontal_Sampling) loop
                        if not Decode_Block
                            (Scan_Index,
                             (MCU_R - 1) * Natural (Frame_Components (Scan_Index).Vertical_Sampling) + V - 1,
                             (MCU_C - 1) * Natural (Frame_Components (Scan_Index).Horizontal_Sampling) + H - 1)
                        then
                           return Result;
                        end if;
                     end loop;
                  end loop;
               end loop;

               if not Advance
                   (MCU_R /= Natural (Frames.MCU_Rows (Frame)) or else MCU_C /= Natural (Frames.MCU_Columns (Frame)))
               then
                  Result.Outcome := Outcome;
                  return Result;
               end if;
            end loop;
         end loop;
      end if;

      if Layout /= Scan_Order then
         if Component_Total = 1
           and then not Clear_Padding (Plan, Frame, Scan_Components (1).Frame_Component, Blocks)
         then
            Result.Outcome := Invalid (Detail => Long_Long_Integer (Blocks'Length));
            return Result;
         end if;
         Next_Block := Next_Block + Layout_Blocks (Plan, Frame, Scan);
      end if;

      Result.Blocks_Decoded := Block_Count (Next_Block - Blocks'First);
      return Result;
   end Decode_Arithmetic_Sequential_Scan;

   function Decode_Arithmetic_Progressive_Scan
     (Frame : Frames.Frame;
      Scan : Scans.Scan;
      Tables : Arithmetic.Arithmetic_State;
      Entropy : not null access Bit_Streams.Entropy_Reader;
      Blocks : in out Block_Array;
      Predictors : in out Predictor_Array;
      Restart : Restart_Interval := 0) return Scan_Result
   is
      use type Arithmetic.DC_Difference;
      use type Bit_Streams.Read_Status;

      type Natural_By_Component is array (Component_Index) of Natural;
      type Scan_Component_Array is array (Component_Index) of Scans.Scan_Component;
      type Frame_Component_Array is array (Component_Index) of Frames.Frame_Component;

      Result : Scan_Result;
      Decoder : Arithmetic.Decoder (Entropy);
      Outcome : Results.Result;
      Scan_Component : Scans.Scan_Component;
      Status : Bit_Streams.Read_Status;
      Arithmetic_Predictor : Arithmetic.DC_Difference;
      Difference : Arithmetic.DC_Difference;
      Block_Number : Natural;
      Block_Start : Natural;
      Restart_State : Restarts.Restart_State;
      Fixed_Bin : Arithmetic.Probability_Bin := Arithmetic.Fixed_Probability_Bin;
      DC_Stats : Arithmetic.DC_Bin_Tables;
      AC_Stats : Arithmetic.AC_Bin_Tables;
      DC_Contexts : Arithmetic.DC_Context_Array := [others => 0];
      Refining : Boolean;
      Ss : Coefficient_Index;
      Se : Coefficient_Index;
      Al : Natural;
      DC_Scale : Long_Long_Integer;

      --  Start the statistics of the scan's tables afresh, as libjpeg does
      --  at the start of a scan and at every restart: the DC statistics,
      --  contexts and predictors in a DC first scan, the AC statistics in
      --  an AC scan.
      procedure Reset_Statistics is
         Item : Scans.Scan_Component;
      begin
         for Scan_Index in Component_Index range 1 .. Component_Index (Scans.Components (Scan)) loop
            Item := Scans.Component (Scan, Scan_Index);
            if Scans.Spectral_Start (Scan) = 0 then
               if not Refining then
                  DC_Stats (Item.DC_Table) := [others => Arithmetic.Initial_Probability_Bin];
                  DC_Contexts (Item.Frame_Component) := 0;
                  Predictors (Item.Frame_Component) := 0;
               end if;
            else
               AC_Stats (Item.AC_Table) := [others => Arithmetic.Initial_Probability_Bin];
            end if;
         end loop;
      end Reset_Statistics;

      function Accept_Restart_When_Due (More_Blocks : Boolean) return Results.Result is
         Marker : Bit_Streams.Entropy_Read_Result;
      begin
         if Restart = 0 or else Restarts.MCUs_Until_Restart (Restart_State) /= 0 or else not More_Blocks then
            return Results.Success;
         end if;

         Marker := Bit_Streams.Read_Byte (Entropy.all);
         if not Results.Succeeded (Marker.Outcome) then
            return Marker.Outcome;
         elsif Marker.Kind /= Bit_Streams.Restart_Marker then
            return
              Results.Failure
                (Errors.Make
                   (Errors.Restart_Invalid_State,
                    (Source => Marker.Source, Marker => Marker.Marker, others => <>)));
         end if;

         Outcome := Restarts.Accept_Restart (Restart_State, Marker.Marker, Marker.Source);
         if Results.Succeeded (Outcome) then
            Arithmetic.Reset (Decoder);
            Reset_Statistics;
         end if;

         return Outcome;
      end Accept_Restart_When_Due;

      --  Count the block or MCU just decoded off the restart interval, and
      --  read the restart marker when one is due and More_Blocks follow.
      --  False, with Outcome set, when either fails. Without a restart
      --  interval both succeed and change nothing.
      function Advance (More_Blocks : Boolean) return Boolean is
      begin
         if Restart = 0 then
            return True;
         end if;

         Outcome := Restarts.Advance_MCU (Restart_State);
         if Results.Succeeded (Outcome) then
            Outcome := Accept_Restart_When_Due (More_Blocks);
         end if;

         return Results.Succeeded (Outcome);
      end Advance;

      --  The block decoders below return False, with Outcome set, on a
      --  failure.

      function Decode_DC_First_Block
        (Scan_Component : Scans.Scan_Component;
         Block_Number : Natural) return Boolean
      is
      begin
         if Block_Number > Blocks'Last then
            Outcome := Invalid (Detail => Long_Long_Integer (Block_Number));
            return False;
         end if;

         --  T.81 J.2.3.1: the DC coefficient of a differential frame is decoded without prediction.
         Arithmetic_Predictor :=
           (if Frames.Mode (Frame) = Differential_Progressive_DCT then 0
            else Arithmetic.DC_Difference (Predictors (Scan_Component.Frame_Component)));
         Arithmetic.Decode_DC_Difference_Into
           (Decoder,
            DC_Stats (Scan_Component.DC_Table),
            DC_Contexts (Scan_Component.Frame_Component),
            Arithmetic.Conditioning (Tables, Arithmetic.DC, Scan_Component.DC_Table),
            Difference,
            Status);
         if Status /= Bit_Streams.Read_Ok then
            Outcome := Arithmetic.Failure (Decoder);
            return False;
         end if;

         Arithmetic_Predictor := Arithmetic_Predictor + Difference;
         Predictors (Scan_Component.Frame_Component) := DC_Predictor (Arithmetic_Predictor);
         Blocks (Block_Number) (0) :=
           Jpeglib.Coefficients.Quantized_Coefficient (Long_Long_Integer (Arithmetic_Predictor) * DC_Scale);
         return True;
      exception
         when Constraint_Error =>
            Outcome := Invalid;
            return False;
      end Decode_DC_First_Block;

      function Decode_DC_Refine_Block (Block_Number : Natural) return Boolean is
         Decision : Bit_Streams.Bit_Value;
         Step : constant Jpeglib.Coefficients.Quantized_Coefficient :=
           Jpeglib.Coefficients.Quantized_Coefficient (DC_Scale);
      begin
         if Block_Number > Blocks'Last then
            Outcome := Invalid (Detail => Long_Long_Integer (Block_Number));
            return False;
         end if;

         Arithmetic.Decode_Decision (Decoder, Fixed_Bin, Decision, Status);
         if Status /= Bit_Streams.Read_Ok then
            Outcome := Arithmetic.Failure (Decoder);
            return False;
         elsif Decision = 1
           and then Blocks (Block_Number) (0) mod (2 * Step) < Step
         then
            --  ORed in whatever the sign: the DC point transform is an
            --  arithmetic shift, as in the Huffman path.
            Blocks (Block_Number) (0) := Blocks (Block_Number) (0) + Step;
         end if;

         return True;
      exception
         when Constraint_Error =>
            Outcome := Invalid;
            return False;
      end Decode_DC_Refine_Block;

      function Decode_DC_Block
        (Scan_Component : Scans.Scan_Component;
         Block_Number : Natural) return Boolean
      is
      begin
         if Refining then
            return Decode_DC_Refine_Block (Block_Number);
         else
            return Decode_DC_First_Block (Scan_Component, Block_Number);
         end if;
      end Decode_DC_Block;

      function Decode_AC_Block
        (Scan_Component : Scans.Scan_Component;
         Block_Number : Natural) return Boolean
      is
      begin
         if Block_Number > Blocks'Last then
            Outcome := Invalid (Detail => Long_Long_Integer (Block_Number));
            return False;
         end if;

         if Refining then
            Arithmetic.Decode_Progressive_AC_Refine_Into
              (Decoder,
               AC_Stats (Scan_Component.AC_Table),
               Fixed_Bin,
               Ss,
               Se,
               Al,
               Blocks (Block_Number),
               Status);
         else
            Arithmetic.Decode_Progressive_AC_First_Into
              (Decoder,
               AC_Stats (Scan_Component.AC_Table),
               Fixed_Bin,
               Arithmetic.Conditioning (Tables, Arithmetic.AC, Scan_Component.AC_Table),
               Ss,
               Se,
               Al,
               Blocks (Block_Number),
               Status);
         end if;

         if Status /= Bit_Streams.Read_Ok then
            Outcome := Arithmetic.Failure (Decoder);
            return False;
         end if;

         return True;
      end Decode_AC_Block;
   begin
      if not Results.Succeeded (Frames.Status (Frame)) then
         Result.Outcome := Frames.Status (Frame);
         return Result;
      elsif Frames.Mode (Frame) not in Progressive_DCT | Differential_Progressive_DCT then
         Result.Outcome := Results.Failure (Errors.Unsupported_Feature);
         return Result;
      elsif not Results.Succeeded (Scans.Status (Scan)) then
         Result.Outcome := Scans.Status (Scan);
         return Result;
      elsif Scans.Spectral_Start (Scan) = 0
        and then Scans.Spectral_End (Scan) /= 0
      then
         Result.Outcome := Results.Failure (Errors.Unsupported_Feature);
         return Result;
      end if;

      Restarts.Configure (Restart_State, Restart);
      Refining := Scans.Successive_High (Scan) /= 0;
      Al := Natural (Scans.Successive_Low (Scan));
      DC_Scale := Approximation_Scale (Scans.Successive_Low (Scan));
      --  Every read of the scan, the restart markers included, goes through
      --  Entropy, and the scan ending is read through it too.
      Arithmetic.Set_Read_Ahead (Decoder, True);
      Reset_Statistics;

      if Scans.Spectral_Start (Scan) /= 0 then
         Ss := Coefficient_Index (Scans.Spectral_Start (Scan));
         Se := Coefficient_Index (Scans.Spectral_End (Scan));
         Scan_Component := Scans.Component (Scan, 1);
         Block_Start := Padded_Component_Block_Start (Frame, Scan_Component.Frame_Component, Blocks);
         --  A scan of one component covers the blocks the component's
         --  samples reach, not the padding of the MCUs (T.81 A.2.2): they
         --  sit in the component's padded rows.
         declare
            Item : constant Frames.Frame_Component := Frames.Component (Frame, Scan_Component.Frame_Component);
            Block_Rows : constant Natural := Natural (Item.Block_Rows);
            Block_Columns : constant Natural := Natural (Item.Block_Columns);
            Padded_Block_Columns : constant Natural :=
              Natural (Frames.Padded_Block_Columns (Frame, Scan_Component.Frame_Component));
         begin
         for Row in 0 .. Block_Rows - 1 loop
            for Column in 0 .. Block_Columns - 1 loop
               Block_Number := Block_Start + Row * Padded_Block_Columns + Column;
               if not Decode_AC_Block (Scan_Component, Block_Number) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;

               Result.Blocks_Decoded := Result.Blocks_Decoded + 1;
               if not Advance
                   (Row /= Block_Rows - 1
                    or else Column /= Block_Columns - 1)
               then
                  Result.Outcome := Outcome;
                  return Result;
               end if;
            end loop;
         end loop;
         end;
      elsif Scans.Components (Scan) = 1 then
         Scan_Component := Scans.Component (Scan, 1);
         Block_Start := Padded_Component_Block_Start (Frame, Scan_Component.Frame_Component, Blocks);
         --  A scan of one component covers the blocks the component's
         --  samples reach, not the padding of the MCUs (T.81 A.2.2): they
         --  sit in the component's padded rows.
         declare
            Item : constant Frames.Frame_Component := Frames.Component (Frame, Scan_Component.Frame_Component);
            Block_Rows : constant Natural := Natural (Item.Block_Rows);
            Block_Columns : constant Natural := Natural (Item.Block_Columns);
            Padded_Block_Columns : constant Natural :=
              Natural (Frames.Padded_Block_Columns (Frame, Scan_Component.Frame_Component));
         begin
         for Row in 0 .. Block_Rows - 1 loop
            for Column in 0 .. Block_Columns - 1 loop
               Block_Number := Block_Start + Row * Padded_Block_Columns + Column;
               if not Decode_DC_Block (Scan_Component, Block_Number) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;

               Result.Blocks_Decoded := Result.Blocks_Decoded + 1;
               if not Advance
                   (Row /= Block_Rows - 1
                    or else Column /= Block_Columns - 1)
               then
                  Result.Outcome := Outcome;
                  return Result;
               end if;
            end loop;
         end loop;
         end;
      else
         declare
            Component_Total : constant Component_Index := Component_Index (Scans.Components (Scan));
            Scan_Components : Scan_Component_Array;
            Frame_Components : Frame_Component_Array;
            Starts : Natural_By_Component := [others => 0];
            Columns : Natural_By_Component := [others => 0];
         begin
            for Scan_Index in Component_Index range 1 .. Component_Total loop
               Scan_Components (Scan_Index) := Scans.Component (Scan, Scan_Index);
               Frame_Components (Scan_Index) :=
                 Frames.Component (Frame, Scan_Components (Scan_Index).Frame_Component);
               Starts (Scan_Index) :=
                 Padded_Component_Block_Start (Frame, Scan_Components (Scan_Index).Frame_Component, Blocks);
               Columns (Scan_Index) :=
                 Natural (Frames.Padded_Block_Columns (Frame, Scan_Components (Scan_Index).Frame_Component));
            end loop;

            for MCU_R_Value in MCU_Row range 0 .. Frames.MCU_Rows (Frame) - 1 loop
               for MCU_C_Value in MCU_Column range 0 .. Frames.MCU_Columns (Frame) - 1 loop
                  for Scan_Index in Component_Index range 1 .. Component_Total loop
                     for V in 0 .. Natural (Frame_Components (Scan_Index).Vertical_Sampling) - 1 loop
                        for H in 0 .. Natural (Frame_Components (Scan_Index).Horizontal_Sampling) - 1 loop
                           declare
                              Row : constant Natural :=
                                Natural (MCU_R_Value) * Natural (Frame_Components (Scan_Index).Vertical_Sampling) + V;
                              Column : constant Natural :=
                                Natural (MCU_C_Value) * Natural (Frame_Components (Scan_Index).Horizontal_Sampling)
                                + H;
                           begin
                              Block_Number := Starts (Scan_Index) + Row * Columns (Scan_Index) + Column;
                              if not Decode_DC_Block (Scan_Components (Scan_Index), Block_Number) then
                                 Result.Outcome := Outcome;
                                 return Result;
                              end if;

                              Result.Blocks_Decoded := Result.Blocks_Decoded + 1;
                           end;
                        end loop;
                     end loop;
                  end loop;

                  if not Advance
                      (MCU_R_Value /= Frames.MCU_Rows (Frame) - 1
                       or else MCU_C_Value /= Frames.MCU_Columns (Frame) - 1)
                  then
                     Result.Outcome := Outcome;
                     return Result;
                  end if;
               end loop;
            end loop;
         end;
      end if;

      return Result;
   exception
      when Constraint_Error =>
         Result.Outcome := Invalid;
         return Result;
   end Decode_Arithmetic_Progressive_Scan;
end Jpeglib.Internal.Coefficients;
