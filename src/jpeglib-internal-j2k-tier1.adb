with Interfaces;
with Jpeglib.Errors;
with Jpeglib.Internal.Heap_Arrays;
with Jpeglib.Internal.J2K.Codestream;
with Jpeglib.Internal.MQ;

package body Jpeglib.Internal.J2K.Tier1 is

   use type Interfaces.Unsigned_8;
   use type Interfaces.Unsigned_64;
   package CS renames Jpeglib.Internal.J2K.Codestream;

   --  A code-block's state flags and magnitudes, on the heap: a 64 x 64 code-block's are 36 KiB.
   type Flag_Array is array (Natural range <>) of Interfaces.Unsigned_8;
   type Magnitude_Array is array (Natural range <>) of Interfaces.Unsigned_64;
   package Flag_Heap is new Jpeglib.Internal.Heap_Arrays (Interfaces.Unsigned_8, Flag_Array, 0);
   package Magnitude_Heap is new Jpeglib.Internal.Heap_Arrays (Interfaces.Unsigned_64, Magnitude_Array, 0);

   SIG     : constant Interfaces.Unsigned_8 := 1;
   NEG     : constant Interfaces.Unsigned_8 := 2;
   VISIT   : constant Interfaces.Unsigned_8 := 4;
   REFINED : constant Interfaces.Unsigned_8 := 8;

   Ctx_SC  : constant := 9;
   Ctx_MR  : constant := 14;
   Ctx_RL  : constant := 17;
   Ctx_UNI : constant := 18;

   --  The raw (bypass) bit reader of D.6: 0xFF is followed by a stuffed 0
   --  bit; past the end it supplies 1 bits.
   type Raw_Reader is record
      Next : Positive := 1;
      Last : Natural := 0;
      C    : Natural := 0;
      CT   : Natural := 0;
   end record;

   procedure Decode
     (S        : in out Session;
      Data     : not null Streams.Const_Byte_Array_Access;
      Segments : Segment_Array;
      Width    : Positive;
      Height   : Positive;
      Band     : Orientation;
      Planes   : Natural;
      Style    : Natural;
      Output   : out Coefficient_Array)
   is
      Stride : constant Natural := Width + 2;
      Flags_Room : Flag_Heap.Holder (0, Stride * (Height + 2) - 1);
      Mag_Room   : Magnitude_Heap.Holder (0, Width * Height - 1);
      Flags  : Flag_Array renames Flags_Room.Data.all;
      Mag    : Magnitude_Array renames Mag_Room.Data.all;

      Bypass  : constant Boolean := (Style / CS.Style_Bypass) mod 2 = 1;
      Reset   : constant Boolean := (Style / CS.Style_Reset) mod 2 = 1;
      Causal  : constant Boolean := (Style / CS.Style_Causal) mod 2 = 1;
      Symbols : constant Boolean := (Style / CS.Style_Segmentation) mod 2 = 1;

      Contexts : MQ.Context_Array (0 .. 18);
      Coder    : MQ.Decoder;
      Raw      : Raw_Reader;
      Use_Raw  : Boolean := False;
      Plane    : Natural := 0;
      Symbol   : Natural := 0;
      Mismatches : Natural := 0;

      procedure Reset_Contexts is
      begin
         MQ.Reset (Contexts);
         Contexts (Ctx_UNI).Index := 46;
         Contexts (Ctx_RL).Index := 3;
         Contexts (0).Index := 4;
      end Reset_Contexts;

      function Byte (Position : Positive; Last : Natural) return Natural is
        (if Position <= Last then Natural (Data (Position)) else 16#FF#);

      function Raw_Bit return Natural is
      begin
         if Raw.CT = 0 then
            if Raw.C = 16#FF# then
               if Byte (Raw.Next, Raw.Last) > 16#8F# then
                  Raw.C := 16#FF#;
                  Raw.CT := 8;
               else
                  Raw.C := Byte (Raw.Next, Raw.Last);
                  Raw.Next := Raw.Next + (if Raw.Next <= Raw.Last then 1 else 0);
                  Raw.CT := 7;
               end if;
            else
               Raw.C := Byte (Raw.Next, Raw.Last);
               Raw.Next := Raw.Next + (if Raw.Next <= Raw.Last then 1 else 0);
               Raw.CT := 8;
            end if;
         end if;
         Raw.CT := Raw.CT - 1;
         return (Raw.C / 2 ** Raw.CT) mod 2;
      end Raw_Bit;

      function Bit (Context : Natural) return Natural is
         Value : Natural;
      begin
         MQ.Decode (Coder, Contexts (Context), Value);
         return Value;
      end Bit;

      function Is_Sig (Index : Natural) return Natural is (if (Flags (Index) and SIG) /= 0 then 1 else 0);

      --  The flag index of (X, Y).
      function At_XY (X, Y : Natural) return Natural is ((Y + 1) * Stride + X + 1);

      --  Whether the row below Y is excluded from the context (D.7).
      function Below_Hidden (Y : Natural) return Boolean is (Causal and then Y mod 4 = 3);

      function Zero_Context (X, Y : Natural) return Natural is
         I : constant Natural := At_XY (X, Y);
         Hide : constant Boolean := Below_Hidden (Y);
         H : Natural := Is_Sig (I - 1) + Is_Sig (I + 1);
         V : Natural := Is_Sig (I - Stride) + (if Hide then 0 else Is_Sig (I + Stride));
         D : constant Natural :=
           Is_Sig (I - Stride - 1) + Is_Sig (I - Stride + 1)
           + (if Hide then 0 else Is_Sig (I + Stride - 1) + Is_Sig (I + Stride + 1));
         T : Natural;
      begin
         case Band is
            when HH =>
               declare
                  HV : constant Natural := H + V;
               begin
                  if D >= 3 then
                     return 8;
                  elsif D = 2 then
                     return (if HV >= 1 then 7 else 6);
                  elsif D = 1 then
                     return (if HV >= 2 then 5 elsif HV = 1 then 4 else 3);
                  else
                     return (if HV >= 2 then 2 elsif HV = 1 then 1 else 0);
                  end if;
               end;
            when LL | LH | HL =>
               if Band = HL then
                  T := H;
                  H := V;
                  V := T;
               end if;
               if H = 2 then
                  return 8;
               elsif H = 1 then
                  return (if V >= 1 then 7 elsif D >= 1 then 6 else 5);
               elsif V = 2 then
                  return 4;
               elsif V = 1 then
                  return 3;
               else
                  return (if D >= 2 then 2 elsif D = 1 then 1 else 0);
               end if;
         end case;
      end Zero_Context;

      function Contribution (Index : Natural) return Integer is
        (if (Flags (Index) and SIG) = 0 then 0 elsif (Flags (Index) and NEG) /= 0 then -1 else 1);

      --  Decodes the sign of (X, Y) with the sign contexts of Table D.3.
      function Sign_Of (X, Y : Natural) return Natural is
         I : constant Natural := At_XY (X, Y);
         H : constant Integer := Integer'Max (-1, Integer'Min (1, Contribution (I - 1) + Contribution (I + 1)));
         V : constant Integer :=
           Integer'Max
             (-1,
              Integer'Min
                (1, Contribution (I - Stride) + (if Below_Hidden (Y) then 0 else Contribution (I + Stride))));
         Context : Natural;
         Flip    : Natural;
      begin
         if H = 0 then
            Context := (if V = 0 then 0 else 1);
            Flip := (if V < 0 then 1 else 0);
         else
            Context := (if V = 0 then 3 elsif V = H then 4 else 2);
            Flip := (if H < 0 then 1 else 0);
         end if;
         return (if Flip = 1 then 1 - Bit (Ctx_SC + Context) else Bit (Ctx_SC + Context));
      end Sign_Of;

      procedure Become_Significant (X, Y : Natural; Negative : Natural) is
         I : constant Natural := At_XY (X, Y);
      begin
         Flags (I) := Flags (I) or SIG or (if Negative = 1 then NEG else 0);
         Mag (Y * Width + X) := Interfaces.Shift_Left (3, Plane);
      end Become_Significant;

      procedure Significance_Pass is
      begin
         for Y0 in 0 .. (Height - 1) / 4 loop
            for X in 0 .. Width - 1 loop
               for Y in Y0 * 4 .. Natural'Min (Y0 * 4 + 3, Height - 1) loop
                  declare
                     I : constant Natural := At_XY (X, Y);
                  begin
                     if (Flags (I) and SIG) = 0 then
                        declare
                           Context : constant Natural := Zero_Context (X, Y);
                        begin
                           if Context /= 0 then
                              if Use_Raw then
                                 if Raw_Bit = 1 then
                                    Become_Significant (X, Y, Raw_Bit);
                                 end if;
                              elsif Bit (Context) = 1 then
                                 Become_Significant (X, Y, Sign_Of (X, Y));
                              end if;
                              Flags (I) := Flags (I) or VISIT;
                           end if;
                        end;
                     end if;
                  end;
               end loop;
            end loop;
         end loop;
      end Significance_Pass;

      procedure Refinement_Pass is
         Half : constant Interfaces.Unsigned_64 := Interfaces.Shift_Left (1, Plane);
      begin
         for Y0 in 0 .. (Height - 1) / 4 loop
            for X in 0 .. Width - 1 loop
               for Y in Y0 * 4 .. Natural'Min (Y0 * 4 + 3, Height - 1) loop
                  declare
                     I : constant Natural := At_XY (X, Y);
                     B : Natural;
                  begin
                     if (Flags (I) and (SIG or VISIT)) = SIG then
                        if Use_Raw then
                           B := Raw_Bit;
                        elsif (Flags (I) and REFINED) /= 0 then
                           B := Bit (Ctx_MR + 2);
                        else
                           B := Bit (Ctx_MR + (if Zero_Context (X, Y) = 0 then 0 else 1));
                        end if;
                        if B = 1 then
                           Mag (Y * Width + X) := Mag (Y * Width + X) + Half;
                        else
                           Mag (Y * Width + X) := Mag (Y * Width + X) - Half;
                        end if;
                        Flags (I) := Flags (I) or REFINED;
                     end if;
                  end;
               end loop;
            end loop;
         end loop;
      end Refinement_Pass;

      procedure Cleanup_Pass is
      begin
         for Y0 in 0 .. (Height - 1) / 4 loop
            for X in 0 .. Width - 1 loop
               declare
                  Top   : constant Natural := Y0 * 4;
                  First : Natural := Top;
               begin
                  if Top + 3 < Height then
                     declare
                        Run : Boolean := True;
                     begin
                        for Y in Top .. Top + 3 loop
                           if (Flags (At_XY (X, Y)) and (SIG or VISIT)) /= 0 or else Zero_Context (X, Y) /= 0 then
                              Run := False;
                              exit;
                           end if;
                        end loop;
                        if Run then
                           if Bit (Ctx_RL) = 0 then
                              First := Top + 4;   --  all four stay insignificant
                           else
                              declare
                                 High : constant Natural := Bit (Ctx_UNI);
                                 Low  : constant Natural := Bit (Ctx_UNI);
                                 Y    : constant Natural := Top + High * 2 + Low;
                              begin
                                 Become_Significant (X, Y, Sign_Of (X, Y));
                                 First := Y + 1;
                              end;
                           end if;
                        end if;
                     end;
                  end if;
                  for Y in First .. Natural'Min (Top + 3, Height - 1) loop
                     declare
                        I : constant Natural := At_XY (X, Y);
                     begin
                        if (Flags (I) and (SIG or VISIT)) = 0 and then Bit (Zero_Context (X, Y)) = 1 then
                           Become_Significant (X, Y, Sign_Of (X, Y));
                        end if;
                     end;
                  end loop;
               end;
            end loop;
         end loop;
         for F of Flags loop
            F := F and not VISIT;
         end loop;
         if Symbols then
            --  The symbol 1010 only detects errors; like other decoders,
            --  a mismatch is not treated as fatal.
            Symbol := 0;
            for K in 1 .. 4 loop
               Symbol := Symbol * 2 + Bit (Ctx_UNI);
            end loop;
            Mismatches := Mismatches + (if Symbol mod 16 = 10 then 0 else 1);
         end if;
      end Cleanup_Pass;

      Pass : Natural := 0;
   begin
      Symbol := 0;
      Output := [others => 0];
      if Planes > Max_Planes then
         Fail (S, Errors.Unsupported_Feature, Detail => Int64 (Planes));
      end if;
      Reset_Contexts;
      for Seg of Segments loop
         if Seg.Passes > 0 then
            if Pass + Seg.Passes > 3 * Planes - 2 or else Planes = 0 then
               Fail (S, Errors.Coefficient_Invalid_Encoding, Detail => Int64 (Pass + Seg.Passes));
            end if;
            Use_Raw := Bypass and then Pass >= 10 and then (Pass + 2) mod 3 /= 2;
            if Use_Raw then
               Raw := (Next => Seg.First, Last => Seg.Last, C => 0, CT => 0);
            else
               MQ.Initialize (Coder, Data, Seg.First, Seg.Last);
            end if;
            Advance (S, Int64 (Seg.Last) - Int64 (Seg.First) + 1);
            for K in 1 .. Seg.Passes loop
               Plane := Planes - 1 - (Pass + 2) / 3;
               case (Pass + 2) mod 3 is
                  when 0 => Significance_Pass;
                  when 1 => Refinement_Pass;
                  when others => Cleanup_Pass;
               end case;
               if Reset then
                  Reset_Contexts;
               end if;
               Pass := Pass + 1;
            end loop;
         end if;
      end loop;
      for Y in 0 .. Height - 1 loop
         for X in 0 .. Width - 1 loop
            declare
               M : constant Int64 := Int64 (Mag (Y * Width + X));
            begin
               Output (Y * Width + X) := (if (Flags (At_XY (X, Y)) and NEG) /= 0 then -M else M);
            end;
         end loop;
      end loop;
      S.Symbol_Mismatches := S.Symbol_Mismatches + Mismatches;
   end Decode;

end Jpeglib.Internal.J2K.Tier1;
