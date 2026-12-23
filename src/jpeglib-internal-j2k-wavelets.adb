package body Jpeglib.Internal.J2K.Wavelets is

   Margin : constant := 4;

   --  Index of the sample that whole-sample symmetric extension (F.3.7)
   --  places at offset K from the first of N samples.
   function Reflect (K, N : Int64) return Int64 is
      Period : constant Int64 := 2 * (N - 1);
      M      : Int64;
   begin
      if N = 1 then
         return 0;
      end if;
      M := K mod Period;
      return (if M >= N then Period - M else M);
   end Reflect;

   generic
      type Element is private;
      type Plane_Type is array (Int64 range <>) of Element;
      --  Lifting over Line (B .. B + N + 2 * Margin - 1), the interleaved
      --  signal starting at canvas coordinate I0 placed at B + Margin.
      with procedure Lift (Line : in out Plane_Type; B, N, I0 : Int64);
      --  The value of a lone sample (F.3.7: unchanged at an even
      --  coordinate, halved at an odd one).
      with function Lone (Value : Element; Odd : Boolean) return Element;
   procedure Synthesize
     (S : in out Session; Plane : in out Plane_Type; Stride : Int64; Levels : Extent_Array; Line : in out Plane_Type);

   procedure Synthesize
     (S : in out Session; Plane : in out Plane_Type; Stride : Int64; Levels : Extent_Array; Line : in out Plane_Type)
   is
      B : constant Int64 := Line'First;

      --  One 1D synthesis of N samples at Plane (Start + K * Step): the
      --  first Low of them low-pass, the rest high-pass.
      procedure One (Start, Step, N, Low, I0 : Int64) is
         Even_First : constant Boolean := I0 mod 2 = 0;
      begin
         if N = 0 then
            return;
         elsif N = 1 then
            Plane (Start) := Lone (Plane (Start), not Even_First);
            return;
         end if;
         --  Interleave into Line (B + Margin ..): low-pass at even canvas
         --  coordinates.
         declare
            L : Int64 := 0;
            H : Int64 := Low;
         begin
            for K in 0 .. N - 1 loop
               if (I0 + K) mod 2 = 0 then
                  Line (B + Margin + K) := Plane (Start + L * Step);
                  L := L + 1;
               else
                  Line (B + Margin + K) := Plane (Start + H * Step);
                  H := H + 1;
               end if;
            end loop;
         end;
         for K in 1 .. Margin loop
            Line (B + Margin - Int64 (K)) := Line (B + Margin + Reflect (-Int64 (K), N));
            Line (B + Margin + N - 1 + Int64 (K)) := Line (B + Margin + Reflect (N - 1 + Int64 (K), N));
         end loop;
         Lift (Line, B, N, I0);
         for K in 0 .. N - 1 loop
            Plane (Start + K * Step) := Line (B + Margin + K);
         end loop;
      end One;
   begin
      for R in Levels'First + 1 .. Levels'Last loop
         declare
            E     : constant Extent := Levels (R);
            Lower : constant Extent := Levels (R - 1);
            W     : constant Int64 := E.U1 - E.U0;
            H     : constant Int64 := E.V1 - E.V0;
            LW    : constant Int64 := Lower.U1 - Lower.U0;
            LH    : constant Int64 := Lower.V1 - Lower.V0;
         begin
            if W > 0 and then H > 0 then
               for Y in 0 .. H - 1 loop
                  One (Y * Stride, 1, W, LW, E.U0);
               end loop;
               Advance (S, W * H);
               for X in 0 .. W - 1 loop
                  One (X, Stride, H, LH, E.V0);
               end loop;
               Advance (S, W * H);
            end if;
         end;
      end loop;
   end Synthesize;

   package body Filter_53 is

      procedure Inverse
        (S : in out Session; Plane : in out Plane_Type; Stride : Int64; Levels : Extent_Array;
         Line : in out Plane_Type)
      is
         --  F.3.8.1, equations (F-5) and (F-6), with floor division, in 64-bit
         --  arithmetic.
         procedure Lift (Line : in out Plane_Type; B, N, I0 : Int64) is
            Lo : constant Int64 := B;
            Hi : constant Int64 := B + N + 2 * Margin - 1;
            --  Canvas coordinate parity of Line (P).
            function Even (P : Int64) return Boolean is ((I0 + (P - B - Margin)) mod 2 = 0);
         begin
            for P in Lo + 1 .. Hi - 1 loop
               if Even (P) then
                  Line (P) :=
                    Element (Int64 (Line (P)) - Floor_Div (Int64 (Line (P - 1)) + Int64 (Line (P + 1)) + 2, 4));
               end if;
            end loop;
            for P in Lo + 2 .. Hi - 2 loop
               if not Even (P) then
                  Line (P) := Element (Int64 (Line (P)) + Floor_Div (Int64 (Line (P - 1)) + Int64 (Line (P + 1)), 2));
               end if;
            end loop;
         end Lift;

         function Lone (Value : Element; Odd : Boolean) return Element is (if Odd then Value / 2 else Value);

         procedure Run is new Synthesize (Element, Plane_Type, Lift, Lone);
      begin
         Run (S, Plane, Stride, Levels, Line);
      end Inverse;

   end Filter_53;

   Alpha_Step : constant := -1.586_134_342_059_924;
   Beta_Step  : constant := -0.052_980_118_572_961;
   Gamma_Step : constant := 0.882_911_075_530_934;
   Delta_Step : constant := 0.443_506_852_043_971;
   Scale : constant := 1.230_174_104_914_001;

   package body Filter_97 is

      procedure Inverse
        (S : in out Session; Plane : in out Plane_Type; Stride : Int64; Levels : Extent_Array;
         Line : in out Plane_Type)
      is
         --  F.3.8.2, steps 1 to 6, in the element type's arithmetic.
         procedure Lift (Line : in out Plane_Type; B, N, I0 : Int64) is
            Lo : constant Int64 := B;
            Hi : constant Int64 := B + N + 2 * Margin - 1;
            function Even (P : Int64) return Boolean is ((I0 + (P - B - Margin)) mod 2 = 0);
         begin
            for P in Lo .. Hi loop
               Line (P) := (if Even (P) then Line (P) * Scale else Line (P) / Scale);
            end loop;
            for P in Lo + 1 .. Hi - 1 loop
               if Even (P) then
                  Line (P) := Line (P) - Delta_Step * (Line (P - 1) + Line (P + 1));
               end if;
            end loop;
            for P in Lo + 2 .. Hi - 2 loop
               if not Even (P) then
                  Line (P) := Line (P) - Gamma_Step * (Line (P - 1) + Line (P + 1));
               end if;
            end loop;
            for P in Lo + 3 .. Hi - 3 loop
               if Even (P) then
                  Line (P) := Line (P) - Beta_Step * (Line (P - 1) + Line (P + 1));
               end if;
            end loop;
            for P in Lo + 4 .. Hi - 4 loop
               if not Even (P) then
                  Line (P) := Line (P) - Alpha_Step * (Line (P - 1) + Line (P + 1));
               end if;
            end loop;
         end Lift;

         function Lone (Value : Element; Odd : Boolean) return Element is (if Odd then Value / 2.0 else Value);

         procedure Run is new Synthesize (Element, Plane_Type, Lift, Lone);
      begin
         Run (S, Plane, Stride, Levels, Line);
      end Inverse;

   end Filter_97;

end Jpeglib.Internal.J2K.Wavelets;
