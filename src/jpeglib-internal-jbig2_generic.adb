with Jpeglib.Errors;

package body Jpeglib.Internal.JBIG2_Generic is

   function Nominal (Template : Template_Number) return AT_Pixels is
     (case Template is
         when 0 => [(3, -1), (-3, -1), (2, -2), (-2, -2)],
         when 1 => [(3, -1), (0, 0), (0, 0), (0, 0)],
         when 2 | 3 => [(2, -1), (0, 0), (0, 0), (0, 0)]);

   function In_Field (Pixel : AT_Pixel) return Boolean is
     (Pixel.Y < 0 or else (Pixel.Y = 0 and then Pixel.X < 0));

   procedure Check_AT (S : in out Support.Session; Template : Template_Number; Pixels : AT_Pixels) is
   begin
      for K in 1 .. (if Template = 0 then 4 else 1) loop
         if not In_Field (Pixels (K)) then
            Support.Fail (S, Errors.Frame_Invalid_Definition, "generic.at_pixel", Long_Long_Integer (K));
         end if;
      end loop;
   end Check_AT;

   --  The context for SLTP (Figures 8 to 11) in this package's bit order.
   SLTP_Context : constant array (Template_Number) of Natural := [16#9B25#, 16#0795#, 16#00E5#, 16#0195#];

   procedure Copy_Row (B : Support.Bitmap; From, To : Natural) is
      Source : constant Natural := From * B.Stride;
      Target : constant Natural := To * B.Stride;
   begin
      B.Data (Target + 1 .. Target + B.Stride) := B.Data (Source + 1 .. Source + B.Stride);
   end Copy_Row;

   procedure Decode
     (S        : in out Support.Session;
      C        : in out Arith.Coder;
      Template : Template_Number;
      TPGDON   : Boolean;
      Pixels   : AT_Pixels;
      Result   : Support.Bitmap;
      Use_Skip : Boolean := False;
      Skip     : Support.Bitmap := (others => <>))
   is
      Width : constant Natural := Result.Width;
      LTP   : Support.Bit := 0;

      function P (X, Y : Integer) return Natural is (Support.Get (Result, X, Y)) with Inline;
   begin
      Check_AT (S, Template, Pixels);
      if Width = 0 or else Result.Height = 0 then
         return;
      end if;
      Support.Charge (S, Long_Long_Integer (Width) * Long_Long_Integer (Result.Height));
      for Y in 0 .. Result.Height - 1 loop
         Support.Poll (S);
         if TPGDON then
            LTP := (LTP + Arith.Decode_Generic (S, C, SLTP_Context (Template))) mod 2;
         end if;
         if LTP = 1 then
            if Y > 0 then
               Copy_Row (Result, Y - 1, Y);
            end if;
         else
            declare
               W2, W1, W0 : Natural := 0;
               Context    : Natural;
               Value      : Support.Bit;
            begin
               case Template is
                  when 0 =>
                     W2 := P (0, Y - 2) * 2 + P (1, Y - 2);
                     W1 := P (0, Y - 1) * 4 + P (1, Y - 1) * 2 + P (2, Y - 1);
                  when 1 =>
                     W2 := P (0, Y - 2) * 4 + P (1, Y - 2) * 2 + P (2, Y - 2);
                     W1 := P (0, Y - 1) * 4 + P (1, Y - 1) * 2 + P (2, Y - 1);
                  when 2 =>
                     W2 := P (0, Y - 2) * 2 + P (1, Y - 2);
                     W1 := P (0, Y - 1) * 2 + P (1, Y - 1);
                  when 3 =>
                     W1 := P (0, Y - 1) * 2 + P (1, Y - 1);
               end case;
               for X in 0 .. Width - 1 loop
                  if Use_Skip and then Support.Get (Skip, X, Y) = 1 then
                     Value := 0;
                  else
                     case Template is
                        when 0 =>
                           Context := P (X + Pixels (4).X, Y + Pixels (4).Y) * 2 ** 15 + W2 * 2 ** 12
                             + P (X + Pixels (3).X, Y + Pixels (3).Y) * 2 ** 11
                             + P (X + Pixels (2).X, Y + Pixels (2).Y) * 2 ** 10 + W1 * 2 ** 5
                             + P (X + Pixels (1).X, Y + Pixels (1).Y) * 2 ** 4 + W0;
                        when 1 =>
                           Context := W2 * 2 ** 9 + W1 * 2 ** 4
                             + P (X + Pixels (1).X, Y + Pixels (1).Y) * 2 ** 3 + W0;
                        when 2 =>
                           Context := W2 * 2 ** 7 + W1 * 2 ** 3
                             + P (X + Pixels (1).X, Y + Pixels (1).Y) * 2 ** 2 + W0;
                        when 3 =>
                           Context := W1 * 2 ** 5 + P (X + Pixels (1).X, Y + Pixels (1).Y) * 2 ** 4 + W0;
                     end case;
                     Value := Arith.Decode_Generic (S, C, Context);
                     if Value = 1 then
                        Support.Set (Result, X, Y, 1);
                     end if;
                  end if;
                  --  Slide the windows one pixel right.
                  case Template is
                     when 0 =>
                        W2 := (W2 * 2 + P (X + 2, Y - 2)) mod 8;
                        W1 := (W1 * 2 + P (X + 3, Y - 1)) mod 32;
                        W0 := (W0 * 2 + Value) mod 16;
                     when 1 =>
                        W2 := (W2 * 2 + P (X + 3, Y - 2)) mod 16;
                        W1 := (W1 * 2 + P (X + 3, Y - 1)) mod 32;
                        W0 := (W0 * 2 + Value) mod 8;
                     when 2 =>
                        W2 := (W2 * 2 + P (X + 2, Y - 2)) mod 8;
                        W1 := (W1 * 2 + P (X + 2, Y - 1)) mod 16;
                        W0 := (W0 * 2 + Value) mod 4;
                     when 3 =>
                        W1 := (W1 * 2 + P (X + 2, Y - 1)) mod 32;
                        W0 := (W0 * 2 + Value) mod 16;
                  end case;
               end loop;
            end;
         end if;
      end loop;
   end Decode;

   procedure Decode_Extended
     (S      : in out Support.Session;
      C      : in out Arith.Coder;
      Pixels : Extended_AT_Pixels;
      Result : Support.Bitmap)
   is
      function P (X, Y : Integer) return Natural is (Support.Get (Result, X, Y)) with Inline;
   begin
      for K in Pixels'Range loop
         if not In_Field (Pixels (K)) then
            Support.Fail (S, Errors.Frame_Invalid_Definition, "generic.at_pixel", Long_Long_Integer (K));
         end if;
      end loop;
      if Result.Width = 0 or else Result.Height = 0 then
         return;
      end if;
      Support.Charge (S, Long_Long_Integer (Result.Width) * Long_Long_Integer (Result.Height));
      for Y in 0 .. Result.Height - 1 loop
         Support.Poll (S);
         for X in 0 .. Result.Width - 1 loop
            declare
               --  A12 .. A1 in the high bits, then the fixed pixels: the order
               --  of the T.88 Annex K sample software (any fixed order decodes
               --  the same, 6.2.5.7 step 3 d) ii)).
               Context : Natural := 0;
            begin
               for K in reverse Pixels'Range loop
                  Context := Context * 2 + P (X + Pixels (K).X, Y + Pixels (K).Y);
               end loop;
               Context := Context * 16 + P (X - 1, Y - 1) * 8 + P (X, Y - 1) * 4 + P (X + 1, Y - 1) * 2 + P (X - 1, Y);
               if Arith.Decode_Generic (S, C, Context) = 1 then
                  Support.Set (Result, X, Y, 1);
               end if;
            end;
         end loop;
      end loop;
   end Decode_Extended;

   procedure Check_Refinement_AT (S : in out Support.Session; Template : Refinement_Template; Pixels : AT_Pixels) is
   begin
      if Template = 0 and then not In_Field (Pixels (1)) then
         Support.Fail (S, Errors.Frame_Invalid_Definition, "refinement.at_pixel");
      end if;
   end Check_Refinement_AT;

   Refinement_SLTP : constant array (Refinement_Template) of Natural := [16#0010#, 16#0008#];

   procedure Refine
     (S         : in out Support.Session;
      C         : in out Arith.Coder;
      Template  : Refinement_Template;
      Reference : Support.Bitmap;
      DX        : Long_Long_Integer;
      DY        : Long_Long_Integer;
      TPGRON    : Boolean;
      Pixels    : AT_Pixels;
      Result    : Support.Bitmap)
   is
      LTP : Support.Bit := 0;
      --  Offsets beyond any bitmap put the whole reference outside.
      Limit : constant Long_Long_Integer := 2 ** 29;
      Far   : constant Boolean := abs DX > Limit or else abs DY > Limit;
      Off_X : constant Integer := (if Far then 0 else Integer (DX));
      Off_Y : constant Integer := (if Far then 0 else Integer (DY));

      function G (X, Y : Integer) return Natural is (Support.Get (Result, X, Y)) with Inline;

      function F (X, Y : Integer) return Natural is
        (if Far then 0 else Support.Get (Reference, X - Off_X, Y - Off_Y)) with Inline;
   begin
      Check_Refinement_AT (S, Template, Pixels);
      if Result.Width = 0 or else Result.Height = 0 then
         return;
      end if;
      Support.Charge (S, Long_Long_Integer (Result.Width) * Long_Long_Integer (Result.Height));
      for Y in 0 .. Result.Height - 1 loop
         Support.Poll (S);
         if TPGRON then
            LTP := (LTP + Arith.Decode_Refinement (S, C, Refinement_SLTP (Template))) mod 2;
         end if;
         for X in 0 .. Result.Width - 1 loop
            declare
               Value     : Support.Bit;
               Predicted : Boolean := False;
            begin
               if LTP = 1 then
                  declare
                     Center : constant Natural := F (X, Y);
                     Same   : Boolean := True;
                  begin
                     for J in -1 .. 1 loop
                        for I in -1 .. 1 loop
                           if F (X + I, Y + J) /= Center then
                              Same := False;
                           end if;
                        end loop;
                     end loop;
                     if Same then
                        Predicted := True;
                        Value := Center;
                     end if;
                  end;
               end if;
               if not Predicted then
                  declare
                     Context : Natural;
                  begin
                     if Template = 0 then
                        Context :=
                          G (X + Pixels (1).X, Y + Pixels (1).Y) * 2 ** 12 + G (X, Y - 1) * 2 ** 11
                          + G (X + 1, Y - 1) * 2 ** 10 + G (X - 1, Y) * 2 ** 9
                          + F (X + Pixels (2).X, Y + Pixels (2).Y) * 2 ** 8 + F (X, Y - 1) * 2 ** 7
                          + F (X + 1, Y - 1) * 2 ** 6 + F (X - 1, Y) * 2 ** 5 + F (X, Y) * 2 ** 4
                          + F (X + 1, Y) * 2 ** 3 + F (X - 1, Y + 1) * 2 ** 2 + F (X, Y + 1) * 2
                          + F (X + 1, Y + 1);
                     else
                        Context :=
                          G (X - 1, Y - 1) * 2 ** 9 + G (X, Y - 1) * 2 ** 8 + G (X + 1, Y - 1) * 2 ** 7
                          + G (X - 1, Y) * 2 ** 6 + F (X, Y - 1) * 2 ** 5 + F (X - 1, Y) * 2 ** 4
                          + F (X, Y) * 2 ** 3 + F (X + 1, Y) * 2 ** 2 + F (X, Y + 1) * 2 + F (X + 1, Y + 1);
                     end if;
                     Value := Arith.Decode_Refinement (S, C, Context);
                  end;
               end if;
               if Value = 1 then
                  Support.Set (Result, X, Y, 1);
               end if;
            end;
         end loop;
      end loop;
   end Refine;

end Jpeglib.Internal.JBIG2_Generic;
