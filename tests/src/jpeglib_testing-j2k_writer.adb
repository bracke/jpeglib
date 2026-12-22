with Ada.Containers.Vectors;

package body Jpeglib_Testing.J2K_Writer is

   use type Interfaces.Unsigned_64;
   use type Jpeglib.Byte;
   use type Int64;
   use type Jpeglib.Streams.Byte_Array;

   package Byte_Vectors is new Ada.Containers.Vectors (Positive, Jpeglib.Byte);
   subtype Bytes is Byte_Vectors.Vector;

   function To_Array (V : Bytes) return Jpeglib.Streams.Byte_Array is
      Result : Jpeglib.Streams.Byte_Array (1 .. Natural (V.Length));
   begin
      for K in Result'Range loop
         Result (K) := V (K);
      end loop;
      return Result;
   end To_Array;

   procedure Put (V : in out Bytes; Data : Jpeglib.Streams.Byte_Array) is
   begin
      for B of Data loop
         V.Append (B);
      end loop;
   end Put;

   function U8 (V : Int64) return Jpeglib.Streams.Byte_Array is [1 => Jpeglib.Byte (V mod 256)];
   function U16 (V : Int64) return Jpeglib.Streams.Byte_Array is
     [Jpeglib.Byte ((V / 256) mod 256), Jpeglib.Byte (V mod 256)];
   function U32 (V : Int64) return Jpeglib.Streams.Byte_Array is (U16 (V / 65_536) & U16 (V mod 65_536));

   function Ceil_Div (A, B : Int64) return Int64 is (if A rem B > 0 then A / B + 1 else A / B);
   function Floor_Div (A, B : Int64) return Int64 is (if A rem B < 0 then A / B - 1 else A / B);
   function Pow2 (N : Natural) return Int64 is (Int64 (2) ** N);

   function Component_Width (P : Params; C : Positive) return Natural is
     (Natural (Ceil_Div (Int64 (P.X0 + P.Width), Int64 (P.Comp (C).XR))
      - Ceil_Div (Int64 (P.X0), Int64 (P.Comp (C).XR))));
   function Component_Height (P : Params; C : Positive) return Natural is
     (Natural (Ceil_Div (Int64 (P.Y0 + P.Height), Int64 (P.Comp (C).YR))
      - Ceil_Div (Int64 (P.Y0), Int64 (P.Comp (C).YR))));

   function Sample_Count (P : Params) return Natural is
      Total : Natural := 0;
   begin
      for C in 1 .. P.Components loop
         Total := Total + Component_Width (P, C) * Component_Height (P, C);
      end loop;
      return Total;
   end Sample_Count;

   function Test_Image (P : Params; Seed : Natural := 1) return Sample_Array is
      Result : Sample_Array (1 .. Sample_Count (P));
      State  : Interfaces.Unsigned_64 := Interfaces.Unsigned_64 (Seed) * 6_364_136_223_846_793_005 + 1;
      K      : Positive := 1;
   begin
      for C in 1 .. P.Components loop
         declare
            Prec : constant Natural := P.Comp (C).Precision;
            W    : constant Natural := Component_Width (P, C);
         begin
            for Y in 0 .. Component_Height (P, C) - 1 loop
               for X in 0 .. W - 1 loop
                  State := State * 6_364_136_223_846_793_005 + 1_442_695_040_888_963_407;
                  declare
                     --  A smooth ramp plus noise, so that every pass type occurs.
                     Noise : constant Int64 := Int64 (Interfaces.Shift_Right (State, 40) mod 2 ** 20);
                     Ramp  : constant Int64 := Int64 ((X * 7 + Y * 5 + C * 31) mod 64);
                     Span  : constant Int64 := Pow2 (Prec);
                     V     : Int64 := (Ramp * Span / 64 + Noise mod Int64'Max (1, Span / 8)) mod Span;
                  begin
                     if P.Comp (C).Signed then
                        V := V - Span / 2;
                     end if;
                     Result (K) := V;
                     K := K + 1;
                  end;
               end loop;
            end loop;
         end;
      end loop;
      return Result;
   end Test_Image;

   --  MQ encoder (ISO/IEC 15444-1 C.2) ----------------------------------

   type Qe_Row is record
      Qe     : Interfaces.Unsigned_64;
      NMPS   : Natural;
      NLPS   : Natural;
      Switch : Boolean;
   end record;
   Table : constant array (0 .. 46) of Qe_Row :=
     [(16#5601#, 1, 1, True), (16#3401#, 2, 6, False), (16#1801#, 3, 9, False), (16#0AC1#, 4, 12, False),
      (16#0521#, 5, 29, False), (16#0221#, 38, 33, False), (16#5601#, 7, 6, True), (16#5401#, 8, 14, False),
      (16#4801#, 9, 14, False), (16#3801#, 10, 14, False), (16#3001#, 11, 17, False), (16#2401#, 12, 18, False),
      (16#1C01#, 13, 20, False), (16#1601#, 29, 21, False), (16#5601#, 15, 14, True), (16#5401#, 16, 14, False),
      (16#5101#, 17, 15, False), (16#4801#, 18, 16, False), (16#3801#, 19, 17, False), (16#3401#, 20, 18, False),
      (16#3001#, 21, 19, False), (16#2801#, 22, 19, False), (16#2401#, 23, 20, False), (16#2201#, 24, 21, False),
      (16#1C01#, 25, 22, False), (16#1801#, 26, 23, False), (16#1601#, 27, 24, False), (16#1401#, 28, 25, False),
      (16#1201#, 29, 26, False), (16#1101#, 30, 27, False), (16#0AC1#, 31, 28, False), (16#09C1#, 32, 29, False),
      (16#08A1#, 33, 30, False), (16#0521#, 34, 31, False), (16#0441#, 35, 32, False), (16#02A1#, 36, 33, False),
      (16#0221#, 37, 34, False), (16#0141#, 38, 35, False), (16#0111#, 39, 36, False), (16#0085#, 40, 37, False),
      (16#0049#, 41, 38, False), (16#0025#, 42, 39, False), (16#0015#, 43, 40, False), (16#0009#, 44, 41, False),
      (16#0005#, 45, 42, False), (16#0001#, 45, 43, False), (16#5601#, 46, 46, False)];

   type Context is record
      Index : Natural := 0;
      MPS   : Natural := 0;
   end record;
   type Context_Array is array (0 .. 18) of Context;

   type MQ_Encoder is record
      A, C : Interfaces.Unsigned_64 := 0;
      CT   : Natural := 12;
      Output  : Bytes;   --  Output (1) is the dummy byte before the segment
   end record;

   procedure MQ_Init (E : in out MQ_Encoder) is
   begin
      E.A := 16#8000#;
      E.C := 0;
      E.CT := 12;
      E.Output.Clear;
      E.Output.Append (0);
   end MQ_Init;

   procedure Byte_Out (E : in out MQ_Encoder) is
      B : constant Jpeglib.Byte := E.Output.Last_Element;
   begin
      if B = 16#FF# then
         E.Output.Append (Jpeglib.Byte (Interfaces.Shift_Right (E.C, 20) mod 256));
         E.C := E.C and 16#F_FFFF#;
         E.CT := 7;
      elsif E.C < 16#800_0000# then
         E.Output.Append (Jpeglib.Byte (Interfaces.Shift_Right (E.C, 19) mod 256));
         E.C := E.C and 16#7_FFFF#;
         E.CT := 8;
      else
         E.Output.Replace_Element (E.Output.Last_Index, B + 1);
         if B + 1 = 16#FF# then
            E.C := E.C and 16#7FF_FFFF#;
            E.Output.Append (Jpeglib.Byte (Interfaces.Shift_Right (E.C, 20) mod 256));
            E.C := E.C and 16#F_FFFF#;
            E.CT := 7;
         else
            E.Output.Append (Jpeglib.Byte (Interfaces.Shift_Right (E.C, 19) mod 256));
            E.C := E.C and 16#7_FFFF#;
            E.CT := 8;
         end if;
      end if;
   end Byte_Out;

   procedure Renormalize (E : in out MQ_Encoder) is
   begin
      loop
         E.A := Interfaces.Shift_Left (E.A, 1);
         E.C := Interfaces.Shift_Left (E.C, 1);
         E.CT := E.CT - 1;
         if E.CT = 0 then
            Byte_Out (E);
         end if;
         exit when (E.A and 16#8000#) /= 0;
      end loop;
   end Renormalize;

   procedure MQ_Code (E : in out MQ_Encoder; Cx : in out Context; Bit : Natural) is
      Row : constant Qe_Row := Table (Cx.Index);
   begin
      if Bit = Cx.MPS then
         E.A := E.A - Row.Qe;
         if (E.A and 16#8000#) = 0 then
            if E.A < Row.Qe then
               E.A := Row.Qe;
            else
               E.C := E.C + Row.Qe;
            end if;
            Cx.Index := Row.NMPS;
            Renormalize (E);
         else
            E.C := E.C + Row.Qe;
         end if;
      else
         E.A := E.A - Row.Qe;
         if E.A < Row.Qe then
            E.C := E.C + Row.Qe;
         else
            E.A := Row.Qe;
         end if;
         if Row.Switch then
            Cx.MPS := 1 - Cx.MPS;
         end if;
         Cx.Index := Row.NLPS;
         Renormalize (E);
      end if;
   end MQ_Code;

   --  FLUSH (C.2.9); returns the segment without the dummy byte.
   procedure MQ_Flush (E : in out MQ_Encoder; Segment : out Bytes) is
      Temp : constant Interfaces.Unsigned_64 := E.C + E.A;
   begin
      E.C := E.C or 16#FFFF#;
      if E.C >= Temp then
         E.C := E.C - 16#8000#;
      end if;
      E.C := Interfaces.Shift_Left (E.C, E.CT);
      Byte_Out (E);
      E.C := Interfaces.Shift_Left (E.C, E.CT);
      Byte_Out (E);
      if E.Output.Last_Element = 16#FF# then
         E.Output.Delete_Last;
      end if;
      Segment.Clear;
      for K in 2 .. E.Output.Last_Index loop
         Segment.Append (E.Output (K));
      end loop;
   end MQ_Flush;

   --  Raw (bypass) bits, D.6.
   type Raw_Encoder is record
      Value, Count : Natural := 0;
      Capacity     : Natural := 8;
      Output          : Bytes;
   end record;

   procedure Raw_Put (E : in out Raw_Encoder; Bit : Natural) is
   begin
      E.Value := E.Value * 2 + Bit;
      E.Count := E.Count + 1;
      if E.Count = E.Capacity then
         E.Output.Append (Jpeglib.Byte (E.Value));
         E.Capacity := (if E.Value = 16#FF# then 7 else 8);
         E.Value := 0;
         E.Count := 0;
      end if;
   end Raw_Put;

   procedure Raw_Flush (E : in out Raw_Encoder; Segment : out Bytes) is
   begin
      if E.Count > 0 then
         E.Output.Append (Jpeglib.Byte (E.Value * 2 ** (E.Capacity - E.Count)));
      end if;
      Segment := E.Output;
      E := (others => <>);
   end Raw_Flush;

   --  Tier-1 encoding ------------------------------------------------------

   Style_Bypass    : constant := 1;
   Style_Reset     : constant := 2;
   Style_Terminate : constant := 4;
   Style_Causal    : constant := 8;
   Style_Segment   : constant := 32;

   type Orientation is (LL, HL, LH, HH);

   type Segment_Data is record
      First_Pass, Passes : Natural := 0;
      Data               : Bytes;
   end record;
   package Segment_Vectors is new Ada.Containers.Vectors (Positive, Segment_Data);

   type Coefficients is array (Natural range <>) of Int64;

   function Max_Passes (Style : Natural; Index : Natural; Previous : Natural) return Natural is
     (if (Style / Style_Terminate) mod 2 = 1 then 1
      elsif (Style / Style_Bypass) mod 2 = 1 then
        (if Index = 0 then 10 elsif Previous = 1 or else Previous = 10 then 2 else 1)
      else Natural'Last);

   procedure Encode_Block
     (Coef : Coefficients; W, H : Positive; Band : Orientation; Planes : Natural; Style : Natural;
      Segments : out Segment_Vectors.Vector)
   is
      Stride : constant Natural := W + 2;
      SIG     : constant := 1;
      NEG     : constant := 2;
      VISIT   : constant := 4;
      REFINED : constant := 8;
      Flags : array (0 .. Stride * (H + 2) - 1) of Natural := [others => 0];
      Mag   : array (0 .. W * H - 1) of Interfaces.Unsigned_64;
      Contexts : Context_Array;
      MQ   : MQ_Encoder;
      Raw  : Raw_Encoder;
      Use_Raw : Boolean := False;
      Plane : Natural := 0;
      Causal : constant Boolean := (Style / Style_Causal) mod 2 = 1;

      function Has (F, Bit : Natural) return Boolean is ((F / Bit) mod 2 = 1);
      function Is_Sig (I : Natural) return Natural is (if Has (Flags (I), SIG) then 1 else 0);
      function At_XY (X, Y : Natural) return Natural is ((Y + 1) * Stride + X + 1);
      function Hidden (Y : Natural) return Boolean is (Causal and then Y mod 4 = 3);

      procedure Reset_Contexts is
      begin
         Contexts := [others => (0, 0)];
         Contexts (18).Index := 46;
         Contexts (17).Index := 3;
         Contexts (0).Index := 4;
      end Reset_Contexts;

      procedure Code (Cx : Natural; Bit : Natural) is
      begin
         MQ_Code (MQ, Contexts (Cx), Bit);
      end Code;

      function Zero_Context (X, Y : Natural) return Natural is
         I : constant Natural := At_XY (X, Y);
         Hv : Natural := Is_Sig (I - 1) + Is_Sig (I + 1);
         Vv : Natural := Is_Sig (I - Stride) + (if Hidden (Y) then 0 else Is_Sig (I + Stride));
         D  : constant Natural := Is_Sig (I - Stride - 1) + Is_Sig (I - Stride + 1)
           + (if Hidden (Y) then 0 else Is_Sig (I + Stride - 1) + Is_Sig (I + Stride + 1));
         T : Natural;
      begin
         if Band = HH then
            return (if D >= 3 then 8
                    elsif D = 2 then (if Hv + Vv >= 1 then 7 else 6)
                    elsif D = 1 then (if Hv + Vv >= 2 then 5 elsif Hv + Vv = 1 then 4 else 3)
                    else (if Hv + Vv >= 2 then 2 elsif Hv + Vv = 1 then 1 else 0));
         end if;
         if Band = HL then
            T := Hv;
            Hv := Vv;
            Vv := T;
         end if;
         return (if Hv = 2 then 8
                 elsif Hv = 1 then (if Vv >= 1 then 7 elsif D >= 1 then 6 else 5)
                 elsif Vv = 2 then 4 elsif Vv = 1 then 3
                 else (if D >= 2 then 2 elsif D = 1 then 1 else 0));
      end Zero_Context;

      function Contribution (I : Natural) return Integer is
        (if not Has (Flags (I), SIG) then 0 elsif Has (Flags (I), NEG) then -1 else 1);

      procedure Code_Sign (X, Y : Natural) is
         I : constant Natural := At_XY (X, Y);
         Hc : constant Integer := Integer'Max (-1, Integer'Min (1, Contribution (I - 1) + Contribution (I + 1)));
         Vc : constant Integer := Integer'Max
           (-1, Integer'Min (1, Contribution (I - Stride) + (if Hidden (Y) then 0 else Contribution (I + Stride))));
         Cx, Flip : Natural;
         Sign : constant Natural := (if Coef (Y * W + X) < 0 then 1 else 0);
      begin
         if Hc = 0 then
            Cx := (if Vc = 0 then 0 else 1);
            Flip := (if Vc < 0 then 1 else 0);
         else
            Cx := (if Vc = 0 then 3 elsif Vc = Hc then 4 else 2);
            Flip := (if Hc < 0 then 1 else 0);
         end if;
         Code (9 + Cx, (if Flip = 1 then 1 - Sign else Sign));
      end Code_Sign;

      procedure Set_Significant (X, Y : Natural) is
         I : constant Natural := At_XY (X, Y);
      begin
         Flags (I) := Flags (I) + SIG + (if Coef (Y * W + X) < 0 then NEG else 0);
      end Set_Significant;

      function Bit_Of (X, Y : Natural) return Natural is
        (Natural (Interfaces.Shift_Right (Mag (Y * W + X), Plane) and 1));

      procedure Significance_Pass is
      begin
         for Y0 in 0 .. (H - 1) / 4 loop
            for X in 0 .. W - 1 loop
               for Y in Y0 * 4 .. Natural'Min (Y0 * 4 + 3, H - 1) loop
                  declare
                     I : constant Natural := At_XY (X, Y);
                     Cx : Natural;
                  begin
                     if not Has (Flags (I), SIG) then
                        Cx := Zero_Context (X, Y);
                        if Cx /= 0 then
                           if Use_Raw then
                              Raw_Put (Raw, Bit_Of (X, Y));
                              if Bit_Of (X, Y) = 1 then
                                 Raw_Put (Raw, (if Coef (Y * W + X) < 0 then 1 else 0));
                                 Set_Significant (X, Y);
                              end if;
                           else
                              Code (Cx, Bit_Of (X, Y));
                              if Bit_Of (X, Y) = 1 then
                                 Code_Sign (X, Y);
                                 Set_Significant (X, Y);
                              end if;
                           end if;
                           Flags (I) := Flags (I) + VISIT;
                        end if;
                     end if;
                  end;
               end loop;
            end loop;
         end loop;
      end Significance_Pass;

      procedure Refinement_Pass is
      begin
         for Y0 in 0 .. (H - 1) / 4 loop
            for X in 0 .. W - 1 loop
               for Y in Y0 * 4 .. Natural'Min (Y0 * 4 + 3, H - 1) loop
                  declare
                     I : constant Natural := At_XY (X, Y);
                  begin
                     if Has (Flags (I), SIG) and then not Has (Flags (I), VISIT) then
                        if Use_Raw then
                           Raw_Put (Raw, Bit_Of (X, Y));
                        elsif Has (Flags (I), REFINED) then
                           Code (16, Bit_Of (X, Y));
                        else
                           Code ((if Zero_Context (X, Y) = 0 then 14 else 15), Bit_Of (X, Y));
                        end if;
                        if not Has (Flags (I), REFINED) then
                           Flags (I) := Flags (I) + REFINED;
                        end if;
                     end if;
                  end;
               end loop;
            end loop;
         end loop;
      end Refinement_Pass;

      procedure Cleanup_Pass is
      begin
         for Y0 in 0 .. (H - 1) / 4 loop
            for X in 0 .. W - 1 loop
               declare
                  Top   : constant Natural := Y0 * 4;
                  First : Natural := Top;
               begin
                  if Top + 3 < H then
                     declare
                        Run : Boolean := True;
                        Hit : Integer := -1;
                     begin
                        for Y in Top .. Top + 3 loop
                           if Has (Flags (At_XY (X, Y)), SIG) or else Has (Flags (At_XY (X, Y)), VISIT)
                             or else Zero_Context (X, Y) /= 0
                           then
                              Run := False;
                           end if;
                        end loop;
                        if Run then
                           for Y in reverse Top .. Top + 3 loop
                              if Bit_Of (X, Y) = 1 then
                                 Hit := Y - Top;
                              end if;
                           end loop;
                           if Hit < 0 then
                              Code (17, 0);
                              First := Top + 4;
                           else
                              Code (17, 1);
                              Code (18, Hit / 2);
                              Code (18, Hit mod 2);
                              Code_Sign (X, Top + Hit);
                              Set_Significant (X, Top + Hit);
                              First := Top + Hit + 1;
                           end if;
                        end if;
                     end;
                  end if;
                  for Y in First .. Natural'Min (Top + 3, H - 1) loop
                     declare
                        I : constant Natural := At_XY (X, Y);
                     begin
                        if not Has (Flags (I), SIG) and then not Has (Flags (I), VISIT) then
                           Code (Zero_Context (X, Y), Bit_Of (X, Y));
                           if Bit_Of (X, Y) = 1 then
                              Code_Sign (X, Y);
                              Set_Significant (X, Y);
                           end if;
                        end if;
                     end;
                  end loop;
               end;
            end loop;
         end loop;
         for F of Flags loop
            if Has (F, VISIT) then
               F := F - VISIT;
            end if;
         end loop;
         if (Style / Style_Segment) mod 2 = 1 then
            Code (18, 1);
            Code (18, 0);
            Code (18, 1);
            Code (18, 0);
         end if;
      end Cleanup_Pass;

      Total : constant Natural := (if Planes = 0 then 0 else 3 * Planes - 2);
      Pass  : Natural := 0;
      Previous_Max : Natural := 0;
   begin
      Segments.Clear;
      for K in Mag'Range loop
         Mag (K) := Interfaces.Unsigned_64 (abs Coef (K));
      end loop;
      Reset_Contexts;
      while Pass < Total loop
         declare
            Max  : constant Natural := Max_Passes (Style, Natural (Segments.Length), Previous_Max);
            Seg  : Segment_Data;
         begin
            Seg.First_Pass := Pass;
            Use_Raw := (Style / Style_Bypass) mod 2 = 1 and then Pass >= 10 and then (Pass + 2) mod 3 /= 2;
            if not Use_Raw then
               MQ_Init (MQ);
            end if;
            while Pass < Total and then Seg.Passes < Max loop
               Plane := Planes - 1 - (Pass + 2) / 3;
               case (Pass + 2) mod 3 is
                  when 0 => Significance_Pass;
                  when 1 => Refinement_Pass;
                  when others => Cleanup_Pass;
               end case;
               if (Style / Style_Reset) mod 2 = 1 then
                  Reset_Contexts;
               end if;
               Pass := Pass + 1;
               Seg.Passes := Seg.Passes + 1;
            end loop;
            if Use_Raw then
               Raw_Flush (Raw, Seg.Data);
            else
               MQ_Flush (MQ, Seg.Data);
            end if;
            Previous_Max := Max;
            Segments.Append (Seg);
         end;
      end loop;
   end Encode_Block;

   --  Forward 5/3 wavelet (F.4.8.1) ---------------------------------------

   type Plane_Array is array (Int64 range <>) of Int64;

   function Reflect (K, N : Int64) return Int64 is
      Period : constant Int64 := 2 * (N - 1);
      M : Int64;
   begin
      if N = 1 then
         return 0;
      end if;
      M := K mod Period;
      return (if M >= N then Period - M else M);
   end Reflect;

   --  Analyses N samples at Plane (Start + K * Step) starting at canvas
   --  coordinate I0; writes the low-pass half first.
   procedure Analyse (Plane : in out Plane_Array; Start, Step, N, I0 : Int64) is
      M    : constant := 4;
      Line : array (-M .. N - 1 + M) of Int64;
      Low  : Int64 := 0;
      Lows : constant Int64 := (N + (if I0 mod 2 = 0 then 1 else 0)) / 2;
      High : Int64 := Lows;
   begin
      if N = 0 then
         return;
      elsif N = 1 then
         if I0 mod 2 = 1 then
            Plane (Start) := 2 * Plane (Start);
         end if;
         return;
      end if;
      for K in -M .. N - 1 + M loop
         Line (K) := Plane (Start + Reflect (K, N) * Step);
      end loop;
      for K in -M + 1 .. N - 2 + M loop
         if (I0 + K) mod 2 = 1 then
            Line (K) := Line (K) - Floor_Div (Line (K - 1) + Line (K + 1), 2);
         end if;
      end loop;
      for K in -M + 2 .. N - 3 + M loop
         if (I0 + K) mod 2 = 0 then
            Line (K) := Line (K) + Floor_Div (Line (K - 1) + Line (K + 1) + 2, 4);
         end if;
      end loop;
      for K in 0 .. N - 1 loop
         if (I0 + K) mod 2 = 0 then
            Plane (Start + Low * Step) := Line (K);
            Low := Low + 1;
         else
            Plane (Start + High * Step) := Line (K);
            High := High + 1;
         end if;
      end loop;
   end Analyse;

   --  Encoder ----------------------------------------------------------------

   type Band_Geometry is record
      Orient         : Orientation := LL;
      X0, X1, Y0, Y1 : Int64 := 0;
      X_Offset       : Int64 := 0;
      Y_Offset       : Int64 := 0;
      Mb             : Natural := 0;
      Eps            : Natural := 0;
   end record;

   type Block is record
      Planes      : Natural := 0;     --  coded bit-planes (with the ROI shift)
      Zero_Planes : Natural := 0;
      Passes      : Natural := 0;
      Segments    : Segment_Vectors.Vector;
      Included    : Boolean := False;
      Lblock      : Natural := 3;
      Sent_Bytes  : Natural := 0;     --  bytes of the current segment already sent
   end record;
   package Block_Vectors is new Ada.Containers.Vectors (Positive, Block);

   type Node is record
      Value : Natural := 0;
      Low   : Natural := 0;
      Known : Boolean := False;
   end record;
   package Node_Vectors is new Ada.Containers.Vectors (Natural, Node);

   type Tree is record
      W, H  : Natural := 0;
      Nodes : Node_Vectors.Vector;
   end record;

   type Bit_Writer is record
      Output   : Bytes;
      Value : Natural := 0;
      Count : Natural := 0;
      Capacity : Natural := 8;
   end record;

   procedure Put_Bit (B : in out Bit_Writer; Bit : Natural) is
   begin
      B.Value := B.Value * 2 + Bit;
      B.Count := B.Count + 1;
      if B.Count = B.Capacity then
         B.Output.Append (Jpeglib.Byte (B.Value));
         B.Capacity := (if B.Value = 16#FF# then 7 else 8);
         B.Value := 0;
         B.Count := 0;
      end if;
   end Put_Bit;

   procedure Put_Bits (B : in out Bit_Writer; Value : Int64; N : Natural) is
   begin
      for K in reverse 0 .. N - 1 loop
         Put_Bit (B, Natural ((Value / Pow2 (K)) mod 2));
      end loop;
   end Put_Bits;

   procedure Flush_Bits (B : in out Bit_Writer) is
   begin
      if B.Count > 0 then
         B.Output.Append (Jpeglib.Byte (B.Value * 2 ** (B.Capacity - B.Count)));
         B.Capacity := (if B.Value * 2 ** (B.Capacity - B.Count) = 16#FF# then 7 else 8);
      end if;
      if not B.Output.Is_Empty and then B.Output.Last_Element = 16#FF# then
         B.Output.Append (0);
      end if;
      B.Value := 0;
      B.Count := 0;
      B.Capacity := 8;
   end Flush_Bits;

   function Level_Offset (T : Tree; Level : Natural) return Natural is
      Offset : Natural := 0;
      A : Natural := T.W;
      B : Natural := T.H;
   begin
      for L in 1 .. Level loop
         Offset := Offset + A * B;
         A := (A + 1) / 2;
         B := (B + 1) / 2;
      end loop;
      return Offset;
   end Level_Offset;

   function Level_Width (T : Tree; Level : Natural) return Natural is
      A : Natural := T.W;
   begin
      for L in 1 .. Level loop
         A := (A + 1) / 2;
      end loop;
      return A;
   end Level_Width;

   function Levels_Of (T : Tree) return Natural is
      A : Natural := T.W;
      B : Natural := T.H;
      L : Natural := 0;
   begin
      while A > 1 or else B > 1 loop
         A := (A + 1) / 2;
         B := (B + 1) / 2;
         L := L + 1;
      end loop;
      return L;
   end Levels_Of;

   procedure Build_Tree (T : in out Tree; W, H : Natural; Leaf : access function (X, Y : Natural) return Natural) is
      Top : Natural;
   begin
      T.W := W;
      T.H := H;
      T.Nodes.Clear;
      if W = 0 or else H = 0 then
         return;
      end if;
      Top := Levels_Of (T);
      T.Nodes.Set_Length (Ada.Containers.Count_Type (Level_Offset (T, Top) + 1));
      for Y in 0 .. H - 1 loop
         for X in 0 .. W - 1 loop
            T.Nodes (Y * W + X) := (Value => Leaf (X, Y), Low => 0, Known => False);
         end loop;
      end loop;
      for L in 1 .. Top loop
         declare
            PW : constant Natural := Level_Width (T, L - 1);
            PH : Natural := T.H;
            CW : constant Natural := Level_Width (T, L);
         begin
            for K in 1 .. L - 1 loop
               PH := (PH + 1) / 2;
            end loop;
            for Y in 0 .. (PH + 1) / 2 - 1 loop
               for X in 0 .. CW - 1 loop
                  declare
                     V : Natural := Natural'Last;
                  begin
                     for DY in 0 .. 1 loop
                        for DX in 0 .. 1 loop
                           if 2 * X + DX < PW and then 2 * Y + DY < PH then
                              V := Natural'Min
                                (V, T.Nodes (Level_Offset (T, L - 1) + (2 * Y + DY) * PW + 2 * X + DX).Value);
                           end if;
                        end loop;
                     end loop;
                     T.Nodes (Level_Offset (T, L) + Y * CW + X) := (Value => V, Low => 0, Known => False);
                  end;
               end loop;
            end loop;
         end;
      end loop;
   end Build_Tree;

   procedure Tree_Encode (T : in out Tree; B : in out Bit_Writer; X, Y : Natural; Threshold : Natural) is
      Top : constant Natural := Levels_Of (T);
      Low : Natural := 0;
   begin
      for L in reverse 0 .. Top loop
         declare
            Index : constant Natural := Level_Offset (T, L) + (Y / 2 ** L) * Level_Width (T, L) + X / 2 ** L;
            N : Node := T.Nodes (Index);
         begin
            if Low > N.Low then
               N.Low := Low;
            else
               Low := N.Low;
            end if;
            while Low < Threshold loop
               if Low >= N.Value then
                  if not N.Known then
                     Put_Bit (B, 1);
                     N.Known := True;
                  end if;
                  exit;
               end if;
               Put_Bit (B, 0);
               Low := Low + 1;
            end loop;
            N.Low := Low;
            T.Nodes (Index) := N;
         end;
      end loop;
   end Tree_Encode;

   function Floor_Log2 (N : Natural) return Natural is
      R : Natural := 0;
      V : Natural := N;
   begin
      while V > 1 loop
         V := V / 2;
         R := R + 1;
      end loop;
      return R;
   end Floor_Log2;

   function Bits_For (N : Natural) return Natural is
      R : Natural := 0;
   begin
      while Pow2 (R) <= Int64 (N) loop
         R := R + 1;
      end loop;
      return R;
   end Bits_For;

   --  Passes of a code-block with Total passes in layer L of Layers.
   function Layer_Start (Total, L, Layers : Natural) return Natural is (L * Total / Layers);

   type Band_Set is record
      Geometry : Band_Geometry;
      CW, CH   : Natural := 0;
      Cb_X0, Cb_Y0 : Int64 := 0;
      Cb_W, Cb_H : Natural := 0;
      First    : Positive := 1;   --  first block in Blocks
      Inclusion, Zero : Tree;
   end record;
   package Band_Vectors is new Ada.Containers.Vectors (Positive, Band_Set);

   function Encode (P : Params; Samples : Sample_Array) return Jpeglib.Streams.Byte_Array is
      X1 : constant Int64 := Int64 (P.X0 + P.Width);
      Y1 : constant Int64 := Int64 (P.Y0 + P.Height);
      TW : constant Int64 := (if P.Tile_W = 0 then X1 else Int64 (P.Tile_W));
      TH : constant Int64 := (if P.Tile_H = 0 then Y1 else Int64 (P.Tile_H));
      Grid_X0 : constant Int64 := (if P.Tile_W = 0 then 0 else Int64 (P.Tile_X0));
      Grid_Y0 : constant Int64 := (if P.Tile_H = 0 then 0 else Int64 (P.Tile_Y0));
      Tiles_X : constant Int64 := Ceil_Div (X1 - Grid_X0, TW);
      Tiles_Y : constant Int64 := Ceil_Div (Y1 - Grid_Y0, TH);
      NL : constant Natural := P.Levels;
      Gain_Extra : constant Natural := (if P.MCT then 1 else 0);

      function Eps_For (C : Positive; R : Natural; K : Natural) return Natural is
         Gain : constant Natural := (if R = 0 then 0 elsif K = 2 then 2 else 1);
      begin
         return Natural'Min (31, P.Comp (C).Precision + Gain + Gain_Extra);
      end Eps_For;

      function Plane_Offset (C : Positive) return Natural is
         Total : Natural := 0;
      begin
         for K in 1 .. C - 1 loop
            Total := Total + Component_Width (P, K) * Component_Height (P, K);
         end loop;
         return Total;
      end Plane_Offset;

      function ROI_Shift (C : Positive) return Natural is
         Max : Natural := 0;
      begin
         if not P.Comp (C).ROI then
            return 0;
         end if;
         for R in 0 .. NL loop
            for K in 0 .. (if R = 0 then 0 else 2) loop
               Max := Natural'Max (Max, P.Guard + Eps_For (C, R, K) - 1);
            end loop;
         end loop;
         return Max;
      end ROI_Shift;

      Stream : Bytes;
      Main_Packed : Bytes;   --  PPM payload (Nppm + Ippm per tile-part, codestream order)

      type Part_Record is record
         Tile    : Natural;
         Index   : Natural;
         Headers : Bytes;   --  packed headers of the part's packets
         Data    : Bytes;   --  tile-part body
         Lengths : Bytes;   --  PLT payload
      end record;
      package Part_Vectors is new Ada.Containers.Vectors (Positive, Part_Record);
      Parts : Part_Vectors.Vector;

      procedure Encode_Tile (T : Natural) is
         PX : constant Int64 := Int64 (T) mod Tiles_X;
         PY : constant Int64 := Int64 (T) / Tiles_X;
         Tx0 : constant Int64 := Int64'Max (Grid_X0 + PX * TW, Int64 (P.X0));
         Tx1 : constant Int64 := Int64'Min (Grid_X0 + (PX + 1) * TW, X1);
         Ty0 : constant Int64 := Int64'Max (Grid_Y0 + PY * TH, Int64 (P.Y0));
         Ty1 : constant Int64 := Int64'Min (Grid_Y0 + (PY + 1) * TH, Y1);
         Blocks : Block_Vectors.Vector;
         Bands  : Band_Vectors.Vector;
         --  Bands (First_Band (C, R) .. + Count - 1) of a resolution.
         First_Band : array (1 .. P.Components, 0 .. NL) of Positive;
         Next_Layer : array (1 .. P.Components, 0 .. NL) of Natural := [others => [others => 0]];
         type Plane_Access is access Plane_Array;
         Planes : array (1 .. P.Components) of Plane_Access;
         Rects  : array (1 .. P.Components) of Band_Geometry;   --  tile-component extents
         Packets : Bytes;
         Packet_Count : Natural := 0;
         type Packet_Record is record
            Header, Payload : Bytes;
         end record;
         package Packet_Vectors is new Ada.Containers.Vectors (Positive, Packet_Record);
         Sequence : Packet_Vectors.Vector;

         procedure Emit_Packet (L, C, R : Natural) is
            Header  : Bit_Writer;
            Payload : Bytes;
            Any     : Boolean := False;
            Record_P : Packet_Record;
         begin
            for BI in First_Band (C, R) .. First_Band (C, R) + (if R = 0 then 0 else 2) loop
               declare
                  BS : constant Band_Set := Bands (BI);
               begin
                  for K in 0 .. BS.CW * BS.CH - 1 loop
                     declare
                        Bl : constant Block := Blocks (BS.First + K);
                     begin
                        if Layer_Start (Bl.Passes, L + 1, P.Layers) > Layer_Start (Bl.Passes, L, P.Layers) then
                           Any := True;
                        end if;
                     end;
                  end loop;
               end;
            end loop;
            Put_Bit (Header, (if Any then 1 else 0));
            if Any then
               for BI in First_Band (C, R) .. First_Band (C, R) + (if R = 0 then 0 else 2) loop
                  for Y in 0 .. Bands (BI).CH - 1 loop
                     for X in 0 .. Bands (BI).CW - 1 loop
                        declare
                           Index : constant Positive := Bands (BI).First + Y * Bands (BI).CW + X;
                           Bl : Block := Blocks (Index);
                           A  : constant Natural := Layer_Start (Bl.Passes, L, P.Layers);
                           Z  : constant Natural := Layer_Start (Bl.Passes, L + 1, P.Layers);
                           N  : constant Natural := Z - A;
                        begin
                           if not Bl.Included then
                              declare
                                 BS : Band_Set := Bands (BI);
                              begin
                                 Tree_Encode (BS.Inclusion, Header, X, Y, L + 1);
                                 Bands.Replace_Element (BI, BS);
                              end;
                           else
                              Put_Bit (Header, (if N > 0 then 1 else 0));
                           end if;
                           if N > 0 then
                              if not Bl.Included then
                                 declare
                                    BS : Band_Set := Bands (BI);
                                 begin
                                    Tree_Encode (BS.Zero, Header, X, Y, 1_000);
                                    Bands.Replace_Element (BI, BS);
                                 end;
                                 Bl.Included := True;
                              end if;
                              --  Number of passes (Table B.4).
                              if N = 1 then
                                 Put_Bit (Header, 0);
                              elsif N = 2 then
                                 Put_Bits (Header, 2#10#, 2);
                              elsif N <= 5 then
                                 Put_Bits (Header, 2#11#, 2);
                                 Put_Bits (Header, Int64 (N - 3), 2);
                              elsif N <= 36 then
                                 Put_Bits (Header, 2#1111#, 4);
                                 Put_Bits (Header, Int64 (N - 6), 5);
                              else
                                 pragma Assert (N <= 164);
                                 Put_Bits (Header, 2#1_1111_1111#, 9);
                                 Put_Bits (Header, Int64 (N - 37), 7);
                              end if;
                              --  Pieces: the parts of segments these passes fall in.
                              declare
                                 type Piece is record
                                    Seg, Passes, Length : Natural;
                                 end record;
                                 Pieces : array (1 .. N) of Piece;
                                 Count  : Natural := 0;
                                 Need   : Natural := 0;
                                 Pass   : Natural := A;
                              begin
                                 while Pass < Z loop
                                    for S in 1 .. Natural (Bl.Segments.Length) loop
                                       declare
                                          Seg : constant Segment_Data := Bl.Segments (S);
                                       begin
                                          if Pass >= Seg.First_Pass and then Pass < Seg.First_Pass + Seg.Passes then
                                             declare
                                                Last : constant Natural :=
                                                  Natural'Min (Z, Seg.First_Pass + Seg.Passes);
                                                Len  : constant Natural := Natural (Seg.Data.Length);
                                                Cut0 : constant Natural := Len * (Pass - Seg.First_Pass) / Seg.Passes;
                                                Cut1 : constant Natural := Len * (Last - Seg.First_Pass) / Seg.Passes;
                                             begin
                                                Count := Count + 1;
                                                Pieces (Count) := (Seg => S, Passes => Last - Pass,
                                                                   Length => Cut1 - Cut0);
                                                for K in Cut0 + 1 .. Cut1 loop
                                                   Payload.Append (Seg.Data (K));
                                                end loop;
                                                Need := Natural'Max
                                                  (Need, Bits_For (Cut1 - Cut0) - Natural'Min
                                                     (Bits_For (Cut1 - Cut0), Floor_Log2 (Last - Pass)));
                                                Pass := Last;
                                             end;
                                             exit;
                                          end if;
                                       end;
                                    end loop;
                                 end loop;
                                 while Bl.Lblock < Need loop
                                    Put_Bit (Header, 1);
                                    Bl.Lblock := Bl.Lblock + 1;
                                 end loop;
                                 Put_Bit (Header, 0);
                                 for K in 1 .. Count loop
                                    Put_Bits (Header, Int64 (Pieces (K).Length),
                                              Bl.Lblock + Floor_Log2 (Pieces (K).Passes));
                                 end loop;
                              end;
                           end if;
                           Blocks.Replace_Element (Index, Bl);
                        end;
                     end loop;
                  end loop;
               end loop;
            end if;
            Flush_Bits (Header);
            Record_P.Header := Header.Output;
            if P.EPH then
               Record_P.Header.Append (16#FF#);
               Record_P.Header.Append (16#92#);
            end if;
            if P.SOP then
               Put (Record_P.Payload, [16#FF#, 16#91#, 0, 4] & U16 (Int64 (Packet_Count mod 65_536)));
            end if;
            Packet_Count := Packet_Count + 1;
            if P.Packed = In_Tile_Data then
               Byte_Vectors.Append (Record_P.Payload, Record_P.Header);
               Record_P.Header.Clear;
            end if;
            Byte_Vectors.Append (Record_P.Payload, Payload);
            Sequence.Append (Record_P);
         end Emit_Packet;

         --  A resolution without samples has no precincts, hence no packets.
         function Empty (C, R : Natural) return Boolean is
            D : constant Int64 := Pow2 (NL - R);
         begin
            return Ceil_Div (Rects (C).X0, D) = Ceil_Div (Rects (C).X1, D)
              or else Ceil_Div (Rects (C).Y0, D) = Ceil_Div (Rects (C).Y1, D);
         end Empty;

         procedure Visit (L, C, R : Natural) is
         begin
            if R <= NL and then Next_Layer (C, R) = L and then not Empty (C, R) then
               Next_Layer (C, R) := L + 1;
               Emit_Packet (L, C, R);
            end if;
         end Visit;

         procedure Run (E : Change_Entry) is
            Layers : constant Natural := Natural'Min (E.LYE, P.Layers);
            RE     : constant Natural := Natural'Min (E.RE, NL + 1);
            CE     : constant Natural := Natural'Min (E.CE, P.Components);
         begin
            case E.Order is
               when LRCP =>
                  for L in 0 .. Layers - 1 loop
                     for R in E.RS .. RE - 1 loop
                        for C in E.CS + 1 .. CE loop
                           Visit (L, C, R);
                        end loop;
                     end loop;
                  end loop;
               when RLCP =>
                  for R in E.RS .. RE - 1 loop
                     for L in 0 .. Layers - 1 loop
                        for C in E.CS + 1 .. CE loop
                           Visit (L, C, R);
                        end loop;
                     end loop;
                  end loop;
               when RPCL =>
                  for R in E.RS .. RE - 1 loop
                     for C in E.CS + 1 .. CE loop
                        for L in 0 .. Layers - 1 loop
                           Visit (L, C, R);
                        end loop;
                     end loop;
                  end loop;
               when PCRL | CPRL =>
                  for C in E.CS + 1 .. CE loop
                     for R in E.RS .. RE - 1 loop
                        for L in 0 .. Layers - 1 loop
                           Visit (L, C, R);
                        end loop;
                     end loop;
                  end loop;
            end case;
         end Run;

      begin
         --  Tile-component samples, MCT, DC shift, forward wavelet.
         for C in 1 .. P.Components loop
            declare
               XR : constant Int64 := Int64 (P.Comp (C).XR);
               YR : constant Int64 := Int64 (P.Comp (C).YR);
               G  : Band_Geometry;
               CX0 : constant Int64 := Ceil_Div (Int64 (P.X0), XR);
               CY0 : constant Int64 := Ceil_Div (Int64 (P.Y0), YR);
               W   : constant Int64 := Int64 (Component_Width (P, C));
            begin
               G.X0 := Ceil_Div (Tx0, XR);
               G.X1 := Ceil_Div (Tx1, XR);
               G.Y0 := Ceil_Div (Ty0, YR);
               G.Y1 := Ceil_Div (Ty1, YR);
               Rects (C) := G;
               Planes (C) := new Plane_Array (0 .. Int64'Max (1, (G.X1 - G.X0) * (G.Y1 - G.Y0)) - 1);
               for Y in G.Y0 .. G.Y1 - 1 loop
                  for X in G.X0 .. G.X1 - 1 loop
                     Planes (C) ((Y - G.Y0) * (G.X1 - G.X0) + (X - G.X0)) :=
                       Samples (Plane_Offset (C) + 1 + Natural ((Y - CY0) * W + (X - CX0)))
                       - (if P.Comp (C).Signed then 0 else Pow2 (P.Comp (C).Precision - 1));
                  end loop;
               end loop;
            end;
         end loop;
         if P.MCT then
            for I in Planes (1)'Range loop
               declare
                  R  : constant Int64 := Planes (1) (I);
                  G  : constant Int64 := Planes (2) (I);
                  B  : constant Int64 := Planes (3) (I);
               begin
                  Planes (1) (I) := Floor_Div (R + 2 * G + B, 4);
                  Planes (2) (I) := B - G;
                  Planes (3) (I) := R - G;
               end;
            end loop;
         end if;
         for C in 1 .. P.Components loop
            declare
               G      : constant Band_Geometry := Rects (C);
               Stride : constant Int64 := G.X1 - G.X0;
            begin
               if Stride > 0 and then G.Y1 > G.Y0 then
                  for R in reverse 1 .. NL loop
                     declare
                        D   : constant Int64 := Pow2 (NL - R);
                        U0  : constant Int64 := Ceil_Div (G.X0, D);
                        U1  : constant Int64 := Ceil_Div (G.X1, D);
                        V0  : constant Int64 := Ceil_Div (G.Y0, D);
                        V1  : constant Int64 := Ceil_Div (G.Y1, D);
                     begin
                        for X in 0 .. U1 - U0 - 1 loop
                           Analyse (Planes (C).all, X, Stride, V1 - V0, V0);
                        end loop;
                        for Y in 0 .. V1 - V0 - 1 loop
                           Analyse (Planes (C).all, Y * Stride, 1, U1 - U0, U0);
                        end loop;
                     end;
                  end loop;
               end if;
            end;
         end loop;

         --  Bands and code-blocks.
         for C in 1 .. P.Components loop
            declare
               G      : constant Band_Geometry := Rects (C);
               Stride : constant Int64 := G.X1 - G.X0;
               Shift  : constant Natural := ROI_Shift (C);
            begin
               for R in 0 .. NL loop
                  First_Band (C, R) := Natural (Bands.Length) + 1;
                  for K in 0 .. (if R = 0 then 0 else 2) loop
                     declare
                        BS  : Band_Set;
                        NB  : constant Natural := (if R = 0 then NL else NL - R + 1);
                        XOB : constant Int64 := (if R > 0 and then K /= 1 then 1 else 0);
                        YOB : constant Int64 := (if R > 0 and then K /= 0 then 1 else 0);
                        Half : constant Int64 := (if NB = 0 then 0 else Pow2 (NB - 1));
                        B   : Band_Geometry renames BS.Geometry;
                     begin
                        B.Orient := (if R = 0 then LL elsif K = 0 then HL elsif K = 1 then LH else HH);
                        B.X0 := Ceil_Div (G.X0 - Half * XOB, Pow2 (NB));
                        B.X1 := Ceil_Div (G.X1 - Half * XOB, Pow2 (NB));
                        B.Y0 := Ceil_Div (G.Y0 - Half * YOB, Pow2 (NB));
                        B.Y1 := Ceil_Div (G.Y1 - Half * YOB, Pow2 (NB));
                        if R > 0 then
                           declare
                              D : constant Int64 := Pow2 (NL - R + 1);
                           begin
                              B.X_Offset := (if XOB = 1 then Ceil_Div (G.X1, D) - Ceil_Div (G.X0, D) else 0);
                              B.Y_Offset := (if YOB = 1 then Ceil_Div (G.Y1, D) - Ceil_Div (G.Y0, D) else 0);
                           end;
                        end if;
                        B.Eps := Eps_For (C, R, K);
                        B.Mb := P.Guard + B.Eps - 1;
                        BS.Cb_W := Natural'Min (P.Block_W, (if R > 0 then 14 else 15));
                        BS.Cb_H := Natural'Min (P.Block_H, (if R > 0 then 14 else 15));
                        BS.First := Natural (Blocks.Length) + 1;
                        if B.X1 > B.X0 and then B.Y1 > B.Y0 then
                           BS.Cb_X0 := Floor_Div (B.X0, Pow2 (BS.Cb_W));
                           BS.Cb_Y0 := Floor_Div (B.Y0, Pow2 (BS.Cb_H));
                           BS.CW := Natural (Ceil_Div (B.X1, Pow2 (BS.Cb_W)) - BS.Cb_X0);
                           BS.CH := Natural (Ceil_Div (B.Y1, Pow2 (BS.Cb_H)) - BS.Cb_Y0);
                        end if;
                        for CY in 0 .. BS.CH - 1 loop
                           for CX in 0 .. BS.CW - 1 loop
                              declare
                                 BX0 : constant Int64 := Int64'Max (B.X0, (BS.Cb_X0 + Int64 (CX)) * Pow2 (BS.Cb_W));
                                 BX1 : constant Int64 := Int64'Min (B.X1, (BS.Cb_X0 + Int64 (CX) + 1) * Pow2 (BS.Cb_W));
                                 BY0 : constant Int64 := Int64'Max (B.Y0, (BS.Cb_Y0 + Int64 (CY)) * Pow2 (BS.Cb_H));
                                 BY1 : constant Int64 := Int64'Min (B.Y1, (BS.Cb_Y0 + Int64 (CY) + 1) * Pow2 (BS.Cb_H));
                                 W   : constant Natural := Natural (BX1 - BX0);
                                 H   : constant Natural := Natural (BY1 - BY0);
                                 Co  : Coefficients (0 .. W * H - 1);
                                 Max : Int64 := 0;
                                 Bl  : Block;
                              begin
                                 for Y in 0 .. H - 1 loop
                                    for X in 0 .. W - 1 loop
                                       declare
                                          U : constant Int64 := BX0 + Int64 (X);
                                          V : constant Int64 := BY0 + Int64 (Y);
                                          Value : Int64 := Planes (C)
                                            ((V - B.Y0 + B.Y_Offset) * Stride + (U - B.X0 + B.X_Offset));
                                       begin
                                          if Abs Value >= Pow2 (B.Mb) then
                                             raise Program_Error with "coefficient exceeds Mb";
                                          end if;
                                          if Shift > 0 and then U - B.X0 < Ceil_Div (B.X1 - B.X0, 2)
                                            and then V - B.Y0 < Ceil_Div (B.Y1 - B.Y0, 2)
                                          then
                                             Value := Value * Pow2 (Shift);
                                          end if;
                                          Co (Y * W + X) := Value;
                                          Max := Int64'Max (Max, abs Value);
                                       end;
                                    end loop;
                                 end loop;
                                 while Pow2 (Bl.Planes) <= Max loop
                                    Bl.Planes := Bl.Planes + 1;
                                 end loop;
                                 Bl.Zero_Planes := B.Mb + Shift - Bl.Planes;
                                 Bl.Passes := (if Bl.Planes = 0 then 0 else 3 * Bl.Planes - 2);
                                 Encode_Block (Co, W, H, B.Orient, Bl.Planes, P.Style, Bl.Segments);
                                 Blocks.Append (Bl);
                              end;
                           end loop;
                        end loop;
                        declare
                           function Inclusion_Leaf (X, Y : Natural) return Natural is
                              Bl : constant Block := Blocks (BS.First + Y * BS.CW + X);
                           begin
                              for L in 0 .. P.Layers - 1 loop
                                 if Layer_Start (Bl.Passes, L + 1, P.Layers) > Layer_Start (Bl.Passes, L, P.Layers)
                                 then
                                    return L;
                                 end if;
                              end loop;
                              return P.Layers;
                           end Inclusion_Leaf;
                           function Zero_Leaf (X, Y : Natural) return Natural is
                             (Blocks (BS.First + Y * BS.CW + X).Zero_Planes);
                        begin
                           Build_Tree (BS.Inclusion, BS.CW, BS.CH, Inclusion_Leaf'Access);
                           Build_Tree (BS.Zero, BS.CW, BS.CH, Zero_Leaf'Access);
                        end;
                        Bands.Append (BS);
                     end;
                  end loop;
               end loop;
            end;
         end loop;

         --  Packets in progression order.
         if P.Changes = 0 then
            Run ((RS => 0, CS => 0, LYE => P.Layers, RE => NL + 1, CE => P.Components, Order => P.Order));
         else
            for K in 1 .. P.Changes loop
               Run (P.Change_Table (K));
            end loop;
         end if;

         --  Split the packets into tile-parts.
         declare
            N : constant Natural := Natural (Sequence.Length);
         begin
            for Part in 0 .. P.Parts_Per_Tile - 1 loop
               declare
                  Item : Part_Record;
               begin
                  Item.Tile := T;
                  Item.Index := Part;
                  for K in Part * N / P.Parts_Per_Tile + 1 .. (Part + 1) * N / P.Parts_Per_Tile loop
                     Byte_Vectors.Append (Item.Headers, Sequence (K).Header);
                     Byte_Vectors.Append (Item.Data, Sequence (K).Payload);
                     --  PLT: packet length in 7-bit groups.
                     declare
                        Len : Natural := Natural (Sequence (K).Payload.Length);
                        Groups : array (1 .. 5) of Natural;
                        G : Natural := 0;
                     begin
                        loop
                           G := G + 1;
                           Groups (G) := Len mod 128;
                           Len := Len / 128;
                           exit when Len = 0;
                        end loop;
                        for J in reverse 1 .. G loop
                           Item.Lengths.Append (Jpeglib.Byte (Groups (J) + (if J > 1 then 128 else 0)));
                        end loop;
                     end;
                  end loop;
                  Parts.Append (Item);
               end;
            end loop;
         end;
         Packets.Clear;
      end Encode_Tile;

      Tile_Count : constant Natural := Natural (Tiles_X * Tiles_Y);
      Order : array (1 .. Tile_Count * P.Parts_Per_Tile) of Positive;
      Part_Headers : array (1 .. Tile_Count * P.Parts_Per_Tile) of Bytes;
      Tile_Z : array (0 .. Tile_Count - 1) of Natural := [others => 0];
   begin
      for T in 0 .. Tile_Count - 1 loop
         Encode_Tile (T);
      end loop;
      --  Codestream order of the tile-parts.
      for K in Order'Range loop
         if P.Interleave_Parts then
            declare
               Part : constant Natural := (K - 1) / Tile_Count;
               Tile : constant Natural := (K - 1) mod Tile_Count;
            begin
               Order (K) := Tile * P.Parts_Per_Tile + Part + 1;
            end;
         else
            Order (K) := K;
         end if;
      end loop;

      --  Tile-part headers.
      for K in Order'Range loop
         declare
            Item : constant Part_Record := Parts (Order (K));
            H    : Bytes renames Part_Headers (K);
         begin
            if P.Packed = PPT_Headers and then not Item.Headers.Is_Empty then
               declare
                  Pos : Positive := 1;
                  Z   : Natural renames Tile_Z (Item.Tile);
                  Len : constant Natural := Natural (Item.Headers.Length);
               begin
                  while Pos <= Len loop
                     declare
                        Chunk : constant Natural := Natural'Min (Len - Pos + 1, 60_000);
                     begin
                        Put (H, [16#FF#, 16#61#] & U16 (Int64 (Chunk + 3)) & U8 (Int64 (Z)));
                        for J in Pos .. Pos + Chunk - 1 loop
                           H.Append (Item.Headers (J));
                        end loop;
                        Pos := Pos + Chunk;
                        Z := Z + 1;
                     end;
                  end loop;
               end;
            end if;
            if P.Extra_Markers and then P.Packed = In_Tile_Data and then not Item.Lengths.Is_Empty then
               Put (H, [16#FF#, 16#58#] & U16 (Int64 (Item.Lengths.Length) + 3) & U8 (0));
               Byte_Vectors.Append (H, Item.Lengths);
            end if;
            if P.Extra_Markers then
               Put (H, [16#FF#, 16#64#] & U16 (6) & U16 (1) & [Character'Pos ('t'), Character'Pos ('p')]);
            end if;
            if P.Packed = PPM_Headers then
               Put (Main_Packed, U32 (Int64 (Item.Headers.Length)));
               Byte_Vectors.Append (Main_Packed, Item.Headers);
            end if;
         end;
      end loop;

      --  Main header.
      Put (Stream, [16#FF#, 16#4F#]);
      Put (Stream, [16#FF#, 16#51#] & U16 (Int64 (38 + 3 * P.Components)) & U16 (0)
                   & U32 (X1) & U32 (Y1) & U32 (Int64 (P.X0)) & U32 (Int64 (P.Y0))
                   & U32 (TW) & U32 (TH) & U32 (Grid_X0) & U32 (Grid_Y0) & U16 (Int64 (P.Components)));
      for C in 1 .. P.Components loop
         Put (Stream, U8 (Int64 (P.Comp (C).Precision - 1 + (if P.Comp (C).Signed then 128 else 0)))
                      & U8 (Int64 (P.Comp (C).XR)) & U8 (Int64 (P.Comp (C).YR)));
      end loop;
      Put (Stream, [16#FF#, 16#52#] & U16 (12)
                   & U8 (Int64 ((if P.SOP then 2 else 0) + (if P.EPH then 4 else 0)))
                   & U8 (Int64 (Order_Kind'Pos (P.Order))) & U16 (Int64 (P.Layers)) & U8 (if P.MCT then 1 else 0)
                   & U8 (Int64 (NL)) & U8 (Int64 (P.Block_W - 2)) & U8 (Int64 (P.Block_H - 2))
                   & U8 (Int64 (P.Style)) & U8 (1));
      for C in 1 .. P.Components loop
         --  QCD for the first component, QCC for the others.
         declare
            Values : Bytes;
         begin
            for R in 0 .. NL loop
               for K in 0 .. (if R = 0 then 0 else 2) loop
                  Values.Append (Jpeglib.Byte (Eps_For (C, R, K) * 8));
               end loop;
            end loop;
            if C = 1 then
               Put (Stream, [16#FF#, 16#5C#] & U16 (Int64 (Values.Length) + 3) & U8 (Int64 (P.Guard * 32)));
            else
               Put (Stream, [16#FF#, 16#5D#] & U16 (Int64 (Values.Length) + 4) & U8 (Int64 (C - 1))
                            & U8 (Int64 (P.Guard * 32)));
            end if;
            Byte_Vectors.Append (Stream, Values);
         end;
         if P.Comp (C).ROI then
            Put (Stream, [16#FF#, 16#5E#] & U16 (5) & U8 (Int64 (C - 1)) & U8 (0) & U8 (Int64 (ROI_Shift (C))));
         end if;
      end loop;
      if P.Changes > 0 then
         Put (Stream, [16#FF#, 16#5F#] & U16 (Int64 (2 + 7 * P.Changes)));
         for K in 1 .. P.Changes loop
            declare
               E : constant Change_Entry := P.Change_Table (K);
            begin
               Put (Stream, U8 (Int64 (E.RS)) & U8 (Int64 (E.CS)) & U16 (Int64 (E.LYE)) & U8 (Int64 (E.RE))
                            & U8 (Int64 (E.CE)) & U8 (Int64 (Order_Kind'Pos (E.Order))));
            end;
         end loop;
      end if;
      if P.Extra_Markers then
         Put (Stream, [16#FF#, 16#64#] & U16 (8) & U16 (1)
                      & [Character'Pos ('j'), Character'Pos ('p'), Character'Pos ('e'), Character'Pos ('g')]);
         Put (Stream, [16#FF#, 16#63#] & U16 (Int64 (2 + 4 * P.Components)));
         for C in 1 .. P.Components loop
            Put (Stream, U16 (0) & U16 (0));
         end loop;
         --  TLM: Ttlm 16-bit, Ptlm 32-bit.
         Put (Stream, [16#FF#, 16#55#] & U16 (Int64 (4 + 6 * Order'Length)) & U8 (0) & U8 (16#60#));
         for K in Order'Range loop
            declare
               Item : constant Part_Record := Parts (Order (K));
            begin
               Put (Stream, U16 (Int64 (Item.Tile))
                            & U32 (Int64 (12 + Natural (Part_Headers (K).Length) + 2 + Natural (Item.Data.Length))));
            end;
         end loop;
      end if;
      if P.Packed = PPM_Headers then
         declare
            Pos : Positive := 1;
            Z   : Natural := 0;
            Len : constant Natural := Natural (Main_Packed.Length);
         begin
            while Pos <= Len loop
               declare
                  Chunk : constant Natural := Natural'Min (Len - Pos + 1, 1_000);
               begin
                  Put (Stream, [16#FF#, 16#60#] & U16 (Int64 (Chunk + 3)) & U8 (Int64 (Z)));
                  for J in Pos .. Pos + Chunk - 1 loop
                     Stream.Append (Main_Packed (J));
                  end loop;
                  Pos := Pos + Chunk;
                  Z := Z + 1;
               end;
            end loop;
         end;
      end if;

      --  Tile-parts.
      for K in Order'Range loop
         declare
            Item : constant Part_Record := Parts (Order (K));
            Length : constant Natural := 12 + Natural (Part_Headers (K).Length) + 2 + Natural (Item.Data.Length);
         begin
            Put (Stream, [16#FF#, 16#90#] & U16 (10) & U16 (Int64 (Item.Tile)) & U32 (Int64 (Length))
                         & U8 (Int64 (Item.Index)) & U8 (Int64 (P.Parts_Per_Tile)));
            Byte_Vectors.Append (Stream, Part_Headers (K));
            Put (Stream, [16#FF#, 16#93#]);
            Byte_Vectors.Append (Stream, Item.Data);
         end;
      end loop;
      Put (Stream, [16#FF#, 16#D9#]);
      return To_Array (Stream);
   end Encode;

   --  JP2 boxes --------------------------------------------------------------

   function Type_Bytes (Kind : Box_Type) return Jpeglib.Streams.Byte_Array is
     [for C of Kind => Jpeglib.Byte (Character'Pos (C))];

   function Box (Kind : Box_Type; Content : Jpeglib.Streams.Byte_Array) return Jpeglib.Streams.Byte_Array is
     (U32 (Int64 (Content'Length) + 8) & Type_Bytes (Kind) & Content);

   function Long_Box (Kind : Box_Type; Content : Jpeglib.Streams.Byte_Array) return Jpeglib.Streams.Byte_Array is
     (U32 (1) & Type_Bytes (Kind) & U32 (0) & U32 (Int64 (Content'Length) + 16) & Content);

   function Signature return Jpeglib.Streams.Byte_Array is
     (Box ("jP  ", [16#0D#, 16#0A#, 16#87#, 16#0A#]));

   function File_Type (Brand : Box_Type := "jp2 ") return Jpeglib.Streams.Byte_Array is
     (Box ("ftyp", Type_Bytes (Brand) & U32 (0) & Type_Bytes ("jp2 ")));

   function Image_Header (P : Params) return Jpeglib.Streams.Byte_Array is
     (Box ("ihdr", U32 (Int64 (P.Height)) & U32 (Int64 (P.Width)) & U16 (Int64 (P.Components))
                   & U8 (Int64 (P.Comp (1).Precision - 1)) & U8 (7) & U8 (0) & U8 (0)));

   function Colour_Enumerated (Space : Natural) return Jpeglib.Streams.Byte_Array is
     (Box ("colr", U8 (1) & U8 (0) & U8 (0) & U32 (Int64 (Space))));

   function Colour_ICC (Profile : Jpeglib.Streams.Byte_Array; Method : Natural := 2) return Jpeglib.Streams.Byte_Array
   is (Box ("colr", U8 (Int64 (Method)) & U8 (0) & U8 (0) & Profile));

   function JP2
     (P : Params; Codestream : Jpeglib.Streams.Byte_Array; Header_Extra : Jpeglib.Streams.Byte_Array)
      return Jpeglib.Streams.Byte_Array is
     (Signature & File_Type & Box ("jp2h", Image_Header (P) & Header_Extra) & Box ("jp2c", Codestream));

end Jpeglib_Testing.J2K_Writer;
