with Ada.Containers.Vectors;
with Jpeglib.Errors;
with Jpeglib.Streams;
with Jpeglib.Internal.JBIG2_MMR;

package body Jpeglib.Internal.JBIG2_Halftone is

   use type Streams.Byte_Array_Access;

   procedure Decode_Patterns
     (S        : in out Support.Session;
      MMR      : Boolean;
      Template : Generic_Region.Template_Number;
      Width    : Natural;
      Height   : Natural;
      Gray_Max : Long_Long_Integer;
      C        : in out Arith.Coder;
      R        : in out Support.Reader;
      Patterns : out Support.Bitmap_Vectors.Vector)
   is
      Count : constant Long_Long_Integer := Gray_Max + 1;
      All_Patterns : Support.Bitmap;
   begin
      if Count > Long_Long_Integer (Support.Options_Of (S).Max_Patterns) then
         Support.Fail (S, Errors.Metadata_Limit_Exceeded, "limit.patterns", Count);
      end if;
      All_Patterns := Support.New_Bitmap (S, Count * Long_Long_Integer (Width), Long_Long_Integer (Height));
      if MMR then
         JBIG2_MMR.Decode (S, R, All_Patterns);
      else
         Generic_Region.Decode
           (S, C, Template, False, [(-Width, 0), (-3, -1), (2, -2), (-2, -2)], All_Patterns);
      end if;
      Patterns.Clear;
      Patterns.Reserve_Capacity (Ada.Containers.Count_Type (Count));
      for Gray in 0 .. Count - 1 loop
         Support.Poll (S);
         Patterns.Append
           (Support.Extract (S, All_Patterns, Gray * Long_Long_Integer (Width), 0, Long_Long_Integer (Width),
                             Long_Long_Integer (Height)));
      end loop;
      Support.Release (S, All_Patterns);
   end Decode_Patterns;

   package Value_Vectors is new Ada.Containers.Vectors (Natural, Long_Long_Integer);

   --  floor (Value / 256), the ">> A 8" of 6.6.5.
   function Shift_8 (Value : Long_Long_Integer) return Long_Long_Integer is ((Value - Value mod 256) / 256);

   procedure Decode_Region
     (S        : in out Support.Session;
      P        : Parameters;
      Patterns : Support.Bitmap_Vectors.Vector;
      C        : in out Arith.Coder;
      R        : in out Support.Reader;
      Result   : Support.Bitmap)
   is
      Count    : constant Long_Long_Integer := Long_Long_Integer (Patterns.Length);
      Planes   : constant Natural := Support.Ceiling_Log2 (Count);
      Pattern_Width  : constant Long_Long_Integer :=
        (if Count > 0 then Long_Long_Integer (Patterns (0).Width) else 0);
      Pattern_Height : constant Long_Long_Integer :=
        (if Count > 0 then Long_Long_Integer (Patterns (0).Height) else 0);
      Cells    : Long_Long_Integer;
      Skip     : Support.Bitmap;
      Values   : Value_Vectors.Vector;

      function X_Of (M, N : Long_Long_Integer) return Long_Long_Integer is
        (Shift_8 (P.Grid_X + M * P.Step_Y + N * P.Step_X));
      function Y_Of (M, N : Long_Long_Integer) return Long_Long_Integer is
        (Shift_8 (P.Grid_Y + M * P.Step_X - N * P.Step_Y));
   begin
      if Count = 0 then
         Support.Fail (S, Errors.Table_Invalid_Definition, "halftone.no_patterns");
      end if;
      Support.Check_Region (S, P.Grid_Width, P.Grid_Height, "halftone.grid");
      Cells := P.Grid_Width * P.Grid_Height;
      if Cells = 0 then
         return;
      end if;
      Support.Reserve (S, Cells * 8);
      Values.Set_Length (Ada.Containers.Count_Type (Cells));
      for K in 0 .. Natural (Cells) - 1 loop
         Values.Replace_Element (K, 0);
      end loop;
      if P.Enable_Skip then
         --  6.6.5.1: skip the cells whose pattern falls wholly outside.
         Skip := Support.New_Bitmap (S, P.Grid_Width, P.Grid_Height);
         for M in 0 .. P.Grid_Height - 1 loop
            for N in 0 .. P.Grid_Width - 1 loop
               declare
                  X : constant Long_Long_Integer := X_Of (M, N);
                  Y : constant Long_Long_Integer := Y_Of (M, N);
               begin
                  if X + Pattern_Width <= 0 or else X >= Long_Long_Integer (Result.Width)
                    or else Y + Pattern_Height <= 0 or else Y >= Long_Long_Integer (Result.Height)
                  then
                     Support.Set (Skip, Natural (N), Natural (M), 1);
                  end if;
               end;
            end loop;
         end loop;
      end if;
      --  Annex C: the bitplanes from the most significant, each Gray coded
      --  against the one above it.
      declare
         Previous : Support.Bitmap;
         Pixels   : constant Generic_Region.AT_Pixels :=
           [(X => (if P.Template <= 1 then 3 else 2), Y => -1), (-3, -1), (2, -2), (-2, -2)];
      begin
         for J in reverse 0 .. Planes - 1 loop
            declare
               Plane : constant Support.Bitmap := Support.New_Bitmap (S, P.Grid_Width, P.Grid_Height);
            begin
               if P.MMR then
                  JBIG2_MMR.Decode (S, R, Plane);
               else
                  Generic_Region.Decode (S, C, P.Template, False, Pixels, Plane, P.Enable_Skip, Skip);
               end if;
               for M in 0 .. Plane.Height - 1 loop
                  for N in 0 .. Plane.Width - 1 loop
                     declare
                        Bit : Natural := Support.Get (Plane, N, M);
                     begin
                        if Previous.Data /= null then
                           Bit := (Bit + Support.Get (Previous, N, M)) mod 2;
                           if Bit /= Support.Get (Plane, N, M) then
                              Support.Set (Plane, N, M, Bit);
                           end if;
                        end if;
                        if Bit = 1 then
                           declare
                              Index : constant Natural := M * Plane.Width + N;
                           begin
                              Values.Replace_Element (Index, Values (Index) + 2 ** J);
                           end;
                        end if;
                     end;
                  end loop;
               end loop;
               Support.Release (S, Previous);
               Previous := Plane;
            end;
         end loop;
         Support.Release (S, Previous);
      end;
      if P.Enable_Skip then
         Support.Release (S, Skip);
      end if;
      --  6.6.5.2: draw the patterns.
      for M in 0 .. P.Grid_Height - 1 loop
         Support.Poll (S);
         for N in 0 .. P.Grid_Width - 1 loop
            declare
               Gray : constant Long_Long_Integer := Values (Natural (M * P.Grid_Width + N));
            begin
               if Gray >= Count then
                  Support.Fail (S, Errors.Entropy_Invalid_Category, "halftone.gray_value", Gray);
               end if;
               Support.Charge (S, 1);
               Support.Compose (S, Result, Patterns (Natural (Gray)), X_Of (M, N), Y_Of (M, N), P.Operator);
            end;
         end loop;
      end loop;
      Support.Unreserve (S, Cells * 8);
   end Decode_Region;

end Jpeglib.Internal.JBIG2_Halftone;
