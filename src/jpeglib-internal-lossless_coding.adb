with Jpeglib.Errors;
with Jpeglib.Internal.Bit_Streams;

package body Jpeglib.Internal.Lossless_Coding is
   use type Bit_Streams.Bit_Value;

   --  Half of Value rounded towards minus infinity: an arithmetic right shift by one.
   function Shift_Right_Arithmetic (Value : Integer) return Integer is
     ((Value - Value mod 2) / 2);

   function Predict (Selection : Lossless_Predictor_Selection; Ra, Rb, Rc : Natural) return Integer is
   begin
      case Selection is
         when 1 =>
            return Ra;
         when 2 =>
            return Rb;
         when 3 =>
            return Rc;
         when 4 =>
            return Ra + Rb - Rc;
         when 5 =>
            return Ra + Shift_Right_Arithmetic (Rb - Rc);
         when 6 =>
            return Rb + Shift_Right_Arithmetic (Ra - Rc);
         when 7 =>
            return Shift_Right_Arithmetic (Ra + Rb);
      end case;
   end Predict;

   function Difference (Sample : Natural; Prediction : Integer) return Coded_Difference is
      Modular : constant Natural := (Sample - Prediction) mod 2 ** 16;
   begin
      return (if Modular > Largest_Difference then Modular - 2 ** 16 else Modular);
   end Difference;

   function Reconstruct (Prediction : Integer; Value : Coded_Difference) return Natural is
     ((Prediction + Value) mod 2 ** 16);

   function Initial_Bins return Bin_Array is
     ([others => Arithmetic.Initial_Probability_Bin]);

   function Classify (Value : Coded_Difference; Conditioning : Arithmetic.Conditioning_Value) return Natural is
      L : constant Natural := Arithmetic.DC_Lower_Bound (Conditioning);
      U : constant Natural := Arithmetic.DC_Upper_Bound (Conditioning);
      Lower : constant Natural := (if L = 0 then 0 else 2 ** (L - 1));
      Upper : constant Positive := 2 ** U;
      Magnitude : constant Natural := abs Value;
   begin
      if Magnitude <= Lower then
         return 0;
      elsif Magnitude <= Upper then
         return (if Value > 0 then 1 else 2);
      else
         return (if Value > 0 then 3 else 4);
      end if;
   end Classify;

   --  S0 of Table H.3: L_Context (Da, Db) of Figure H.2, rows by Da and columns by Db.
   function S0_Context (Da, Db : Coded_Difference; Conditioning : Arithmetic.Conditioning_Value) return Natural is
     (20 * Classify (Da, Conditioning) + 4 * Classify (Db, Conditioning));

   --  X1 of Table H.3: X1_Context (Db), 100 when Db is zero or small, 129 when it is large.
   function X1_Context (Db : Coded_Difference; Conditioning : Arithmetic.Conditioning_Value) return Natural is
     (if Classify (Db, Conditioning) >= 3 then 129 else 100);

   function Encode_Difference
     (Object : in out Arithmetic.Encoder;
      Bins : in out Bin_Array;
      Da, Db : Coded_Difference;
      Conditioning : Arithmetic.Conditioning_Value;
      Value : Coded_Difference) return Results.Result
   is
      S0 : constant Natural := S0_Context (Da, Db, Conditioning);
      Sign : constant Natural := (if Value < 0 then 1 else 0);
      Size : constant Natural := abs Value - (if Value = 0 then 0 else 1);
      Outcome : Results.Result;
      X : Natural := X1_Context (Db, Conditioning);
      M : Positive := 2;
      Bit : Natural;

      function Code (Bin : Natural; Decision : Bit_Streams.Bit_Value) return Results.Result is
        (Arithmetic.Encode_Bit (Object, Bins (Bin), Decision));
   begin
      --  T.81 F.1.4.1 (Figures F.4 .. F.8): V = 0, sign, Sz < 1, magnitude category, magnitude bits.
      if Value = 0 then
         return Code (S0, 0);
      end if;

      Outcome := Code (S0, 1);
      if Results.Succeeded (Outcome) then
         Outcome := Code (S0 + 1, Bit_Streams.Bit_Value (Sign));
      end if;
      if Results.Succeeded (Outcome) then
         Outcome := Code (S0 + 2 + Sign, (if Size = 0 then 0 else 1));
      end if;
      if not Results.Succeeded (Outcome) or else Size = 0 then
         return Outcome;
      end if;

      while Size >= M loop
         Outcome := Code (X, 1);
         if not Results.Succeeded (Outcome) then
            return Outcome;
         end if;
         M := M * 2;
         X := X + 1;
      end loop;

      Outcome := Code (X, 0);
      Bit := M / 4;
      while Results.Succeeded (Outcome) and then Bit > 0 loop
         Outcome := Code (X + 14, (if (Size / Bit) mod 2 = 1 then 1 else 0));
         Bit := Bit / 2;
      end loop;

      return Outcome;
   end Encode_Difference;

   function Decode_Difference
     (Object : in out Arithmetic.Decoder;
      Bins : in out Bin_Array;
      Da, Db : Coded_Difference;
      Conditioning : Arithmetic.Conditioning_Value) return Decode_Result
   is
      S0 : constant Natural := S0_Context (Da, Db, Conditioning);
      X1 : constant Natural := X1_Context (Db, Conditioning);
      X : Natural := X1;
      Sign : Natural;
      M : Positive := 1;
      Size : Natural;
      Decision : Arithmetic.Decision_Result;

      procedure Decide (Bin : Natural) is
      begin
         Decision := Arithmetic.Decode_Bit (Object, Bins (Bin));
      end Decide;

      function Failed return Decode_Result is
        (Outcome => Decision.Outcome, Source => Decision.Source, Value => 0);
   begin
      Decide (S0);
      if not Results.Succeeded (Decision.Outcome) then
         return Failed;
      elsif Decision.Decision = 0 then
         return (Outcome => Results.Success, Source => Decision.Source, Value => 0);
      end if;

      Decide (S0 + 1);
      if not Results.Succeeded (Decision.Outcome) then
         return Failed;
      end if;
      Sign := Natural (Decision.Decision);

      Decide (S0 + 2 + Sign);
      if not Results.Succeeded (Decision.Outcome) then
         return Failed;
      elsif Decision.Decision = 0 then
         return (Outcome => Results.Success, Source => Decision.Source, Value => (if Sign = 0 then 1 else -1));
      end if;

      loop
         Decide (X);
         if not Results.Succeeded (Decision.Outcome) then
            return Failed;
         end if;
         exit when Decision.Decision = 0;

         if X = X1 + 14 then
            --  A sixteenth magnitude category: Sz would reach 2 ** 15, beyond any difference.
            return
              (Outcome =>
                 Results.Failure
                   (Errors.Make
                      (Errors.Coefficient_Invalid_Encoding,
                       (Source => Decision.Source, Detail => Long_Long_Integer (M) * 2, others => <>))),
               Source => Decision.Source,
               Value => 0);
         end if;
         M := M * 2;
         X := X + 1;
      end loop;

      Size := M;
      while M > 1 loop
         M := M / 2;
         Decide (X + 14);
         if not Results.Succeeded (Decision.Outcome) then
            return Failed;
         elsif Decision.Decision = 1 then
            Size := Size + M;
         end if;
      end loop;

      return
        (Outcome => Results.Success,
         Source => Decision.Source,
         Value => (if Sign = 0 then Size + 1 else -(Size + 1)));
   end Decode_Difference;
end Jpeglib.Internal.Lossless_Coding;
