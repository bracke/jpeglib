
package body Jpeglib_Testing.JBIG2_Encoder is

   use type Interfaces.Unsigned_8;
   use type Interfaces.Unsigned_32;
   use type Jpeglib.Byte;

   subtype U32 is Interfaces.Unsigned_32;

   ---------------------------------------------------------------------
   --  Images

   function Blank (Width, Height : Natural; Value : Bit := 0) return Image is
      Result : Image := (Width => Width, Height => Height, Pixels => Bit_Vectors.Empty_Vector);
   begin
      Result.Pixels.Append (Value, Ada.Containers.Count_Type (Width * Height));
      return Result;
   end Blank;

   function Get (I : Image; X, Y : Integer) return Bit is
     (if X < 0 or else Y < 0 or else X >= I.Width or else Y >= I.Height then 0
      else I.Pixels (Y * I.Width + X));

   procedure Set (I : in out Image; X, Y : Integer; Value : Bit) is
   begin
      if X >= 0 and then Y >= 0 and then X < I.Width and then Y < I.Height then
         I.Pixels.Replace_Element (Y * I.Width + X, Value);
      end if;
   end Set;

   function Pattern (Width, Height : Natural; Seed : Positive; Density : Natural := 30) return Image is
      Result : Image := Blank (Width, Height);
      State  : Long_Long_Integer := Long_Long_Integer (Seed) * 7_919 + 17;

      function Next return Natural is
      begin
         State := (State * 1_103_515_245 + 12_345) mod 2 ** 31;
         return Natural (State / 2 ** 8 mod 100);
      end Next;
   begin
      for Y in 0 .. Height - 1 loop
         if Y mod 7 = 6 then
            null;   --  a white row
         elsif Y mod 5 = 3 and then Y > 0 then
            for X in 0 .. Width - 1 loop
               Set (Result, X, Y, Get (Result, X, Y - 1));
            end loop;
         else
            for X in 0 .. Width - 1 loop
               --  Vertical strokes over noise.
               if (X + Seed) mod 11 in 0 .. 1 or else Next < Density then
                  Set (Result, X, Y, 1);
               end if;
            end loop;
         end if;
      end loop;
      return Result;
   end Pattern;

   function From_Text (Rows : String; Width : Positive) return Image is
      Result : Image := Blank (Width, Rows'Length / Width);
   begin
      for K in 0 .. Rows'Length - 1 loop
         if Rows (Rows'First + K) in '#' | 'X' then
            Set (Result, K mod Width, K / Width, 1);
         end if;
      end loop;
      return Result;
   end From_Text;

   function Packed (I : Image) return Jpeglib.Streams.Byte_Array is
      Stride : constant Natural := (I.Width + 7) / 8;
      Result : Jpeglib.Streams.Byte_Array (1 .. Stride * I.Height) := [others => 0];
   begin
      for Y in 0 .. I.Height - 1 loop
         for X in 0 .. I.Width - 1 loop
            if Get (I, X, Y) = 1 then
               Result (1 + Y * Stride + X / 8) :=
                 Result (1 + Y * Stride + X / 8) or Jpeglib.Byte (2 ** (7 - X mod 8));
            end if;
         end loop;
      end loop;
      return Result;
   end Packed;

   function Combine (Old, Value : Bit; Op : Natural) return Bit is
     (case Op is
         when 0 => (if Old = 1 or else Value = 1 then 1 else 0),
         when 1 => (if Old = 1 and then Value = 1 then 1 else 0),
         when 2 => (if Old /= Value then 1 else 0),
         when 3 => (if Old = Value then 1 else 0),
         when others => Value);

   procedure Draw (Dst : in out Image; Src : Image; X, Y : Integer; Op : Natural) is
   begin
      for J in 0 .. Src.Height - 1 loop
         for I in 0 .. Src.Width - 1 loop
            if X + I in 0 .. Dst.Width - 1 and then Y + J in 0 .. Dst.Height - 1 then
               Set (Dst, X + I, Y + J, Combine (Get (Dst, X + I, Y + J), Get (Src, I, J), Op));
            end if;
         end loop;
      end loop;
   end Draw;

   function Sub_Image (I : Image; X, Y, Width, Height : Integer) return Image is
      Result : Image := Blank (Width, Height);
   begin
      for J in 0 .. Height - 1 loop
         for K in 0 .. Width - 1 loop
            Set (Result, K, J, Get (I, X + K, Y + J));
         end loop;
      end loop;
      return Result;
   end Sub_Image;

   ---------------------------------------------------------------------
   --  Bytes

   function To_Array (V : Bytes) return Jpeglib.Streams.Byte_Array is
      Result : Jpeglib.Streams.Byte_Array (1 .. Natural (V.Length));
   begin
      for K in Result'Range loop
         Result (K) := V (K);
      end loop;
      return Result;
   end To_Array;

   procedure Put_U8 (V : in out Bytes; Value : Long_Long_Integer) is
   begin
      V.Append (Jpeglib.Byte (Value mod 256));
   end Put_U8;

   procedure Put_U16 (V : in out Bytes; Value : Long_Long_Integer) is
   begin
      Put_U8 (V, Value / 256 mod 256);
      Put_U8 (V, Value mod 256);
   end Put_U16;

   procedure Put_U32 (V : in out Bytes; Value : Long_Long_Integer) is
      Unsigned : constant Long_Long_Integer := Value mod 2 ** 32;
   begin
      Put_U16 (V, Unsigned / 2 ** 16);
      Put_U16 (V, Unsigned mod 2 ** 16);
   end Put_U32;

   procedure Append (V : in out Bytes; Data : Bytes) is
   begin
      for B of Data loop
         V.Append (B);
      end loop;
   end Append;

   ---------------------------------------------------------------------
   --  MQ encoder (E.2), from Table E.1 and Figures E.3 to E.11

   type Qe_Row is record
      Qe         : U32;
      NMPS, NLPS : Interfaces.Unsigned_8;
      Switch     : Boolean;
   end record;

   function R (Qe : U32; NMPS, NLPS, Switch : Natural) return Qe_Row is
     ((Qe, Interfaces.Unsigned_8 (NMPS), Interfaces.Unsigned_8 (NLPS), Switch = 1));

   Qe_Table : constant array (Interfaces.Unsigned_8 range 0 .. 46) of Qe_Row :=
     [R (16#5601#, 1, 1, 1), R (16#3401#, 2, 6, 0), R (16#1801#, 3, 9, 0), R (16#0AC1#, 4, 12, 0),
      R (16#0521#, 5, 29, 0), R (16#0221#, 38, 33, 0), R (16#5601#, 7, 6, 1), R (16#5401#, 8, 14, 0),
      R (16#4801#, 9, 14, 0), R (16#3801#, 10, 14, 0), R (16#3001#, 11, 17, 0), R (16#2401#, 12, 18, 0),
      R (16#1C01#, 13, 20, 0), R (16#1601#, 29, 21, 0), R (16#5601#, 15, 14, 1), R (16#5401#, 16, 14, 0),
      R (16#5101#, 17, 15, 0), R (16#4801#, 18, 16, 0), R (16#3801#, 19, 17, 0), R (16#3401#, 20, 18, 0),
      R (16#3001#, 21, 19, 0), R (16#2801#, 22, 19, 0), R (16#2401#, 23, 20, 0), R (16#2201#, 24, 21, 0),
      R (16#1C01#, 25, 22, 0), R (16#1801#, 26, 23, 0), R (16#1601#, 27, 24, 0), R (16#1401#, 28, 25, 0),
      R (16#1201#, 29, 26, 0), R (16#1101#, 30, 27, 0), R (16#0AC1#, 31, 28, 0), R (16#09C1#, 32, 29, 0),
      R (16#08A1#, 33, 30, 0), R (16#0521#, 34, 31, 0), R (16#0441#, 35, 32, 0), R (16#02A1#, 36, 33, 0),
      R (16#0221#, 37, 34, 0), R (16#0141#, 38, 35, 0), R (16#0111#, 39, 36, 0), R (16#0085#, 40, 37, 0),
      R (16#0049#, 41, 38, 0), R (16#0025#, 42, 39, 0), R (16#0015#, 43, 40, 0), R (16#0009#, 44, 41, 0),
      R (16#0005#, 45, 42, 0), R (16#0001#, 45, 43, 0), R (16#5601#, 46, 46, 0)];

   procedure Init (E : in out MQ_Encoder) is
   begin
      E.A := 16#8000#;
      E.C := 0;
      E.CT := 12;
      E.Output.Clear;
      E.Output.Append (0);   --  the byte before the first, discarded by Finish
   end Init;

   procedure Byte_Out (E : in out MQ_Encoder) is
      Last : constant Positive := E.Output.Last_Index;
   begin
      if E.Output (Last) = 16#FF# then
         E.Output.Append (Jpeglib.Byte (Interfaces.Shift_Right (E.C, 20) and 16#FF#));
         E.C := E.C and 16#F_FFFF#;
         E.CT := 7;
      elsif E.C < 16#800_0000# then
         E.Output.Append (Jpeglib.Byte (Interfaces.Shift_Right (E.C, 19) and 16#FF#));
         E.C := E.C and 16#7_FFFF#;
         E.CT := 8;
      else
         E.Output.Replace_Element (Last, E.Output (Last) + 1);
         if E.Output (Last) = 16#FF# then
            E.C := E.C and 16#7FF_FFFF#;
            E.Output.Append (Jpeglib.Byte (Interfaces.Shift_Right (E.C, 20) and 16#FF#));
            E.C := E.C and 16#F_FFFF#;
            E.CT := 7;
         else
            E.Output.Append (Jpeglib.Byte (Interfaces.Shift_Right (E.C, 19) and 16#FF#));
            E.C := E.C and 16#7_FFFF#;
            E.CT := 8;
         end if;
      end if;
   end Byte_Out;

   procedure Renorm (E : in out MQ_Encoder) is
   begin
      loop
         E.A := Interfaces.Shift_Left (E.A, 1) and 16#FFFF#;
         E.C := Interfaces.Shift_Left (E.C, 1);
         E.CT := E.CT - 1;
         if E.CT = 0 then
            Byte_Out (E);
         end if;
         exit when (E.A and 16#8000#) /= 0;
      end loop;
   end Renorm;

   procedure Encode (E : in out MQ_Encoder; Item : in out Context; D : Bit) is
      Row : constant Qe_Row := Qe_Table (Item.Index);
   begin
      if Interfaces.Unsigned_8 (D) = Item.MPS then
         --  CODEMPS
         E.A := E.A - Row.Qe;
         if (E.A and 16#8000#) = 0 then
            if E.A < Row.Qe then
               E.A := Row.Qe;
            else
               E.C := E.C + Row.Qe;
            end if;
            Item.Index := Row.NMPS;
            Renorm (E);
         else
            E.C := E.C + Row.Qe;
         end if;
      else
         --  CODELPS
         E.A := E.A - Row.Qe;
         if E.A < Row.Qe then
            E.C := E.C + Row.Qe;
         else
            E.A := Row.Qe;
         end if;
         if Row.Switch then
            Item.MPS := 1 - Item.MPS;
         end if;
         Item.Index := Row.NLPS;
         Renorm (E);
      end if;
   end Encode;

   function Finish (E : in out MQ_Encoder) return Bytes is
      Temp   : constant U32 := E.C + E.A;
      Result : Bytes;
   begin
      --  SETBITS
      E.C := E.C or 16#FFFF#;
      if E.C >= Temp then
         E.C := E.C - 16#8000#;
      end if;
      E.C := Interfaces.Shift_Left (E.C, E.CT);
      Byte_Out (E);
      E.C := Interfaces.Shift_Left (E.C, E.CT);
      Byte_Out (E);
      if E.Output (E.Output.Last_Index) /= 16#FF# then
         E.Output.Append (16#FF#);
      end if;
      E.Output.Append (16#AC#);
      for K in E.Output.First_Index + 1 .. E.Output.Last_Index loop
         Result.Append (E.Output (K));
      end loop;
      return Result;
   end Finish;

   ---------------------------------------------------------------------
   --  Integer and symbol ID encoding (A.2, A.3)

   procedure Start (A : in out Arith; Code_Length : Natural := 0) is
   begin
      A.GB := [others => (0, 0)];
      A.GR := [others => (0, 0)];
      A.Ints := [others => (0, 0)];
      Set_Code_Length (A, Code_Length);
      Init (A.E);
   end Start;

   procedure Restart (A : in out Arith) is
   begin
      Init (A.E);
   end Restart;

   procedure Set_Code_Length (A : in out Arith; Code_Length : Natural) is
   begin
      A.Code_Len := Code_Length;
      A.IAID := [others => (0, 0)];
   end Set_Code_Length;

   procedure Encode_Bits
     (A     : in out Arith;
      Kind  : Integer_Kind;
      Prev  : in out Natural;
      Value : Long_Long_Integer;
      Count : Natural)
   is
      Base : constant Natural := Integer_Kind'Pos (Kind) * 512;
   begin
      for K in reverse 0 .. Count - 1 loop
         declare
            D : constant Bit := Bit (Value / 2 ** K mod 2);
         begin
            Encode (A.E, A.Ints (Base + Prev), D);
            if Prev < 256 then
               Prev := Prev * 2 + D;
            else
               Prev := ((Prev * 2 + D) mod 256) + 256;
            end if;
         end;
      end loop;
   end Encode_Bits;

   procedure Encode_Integer (A : in out Arith; Kind : Integer_Kind; Value : Long_Long_Integer) is
      Prev      : Natural := 1;
      Magnitude : constant Long_Long_Integer := abs Value;
   begin
      Encode_Bits (A, Kind, Prev, (if Value < 0 then 1 else 0), 1);
      if Magnitude <= 3 then
         Encode_Bits (A, Kind, Prev, 0, 1);
         Encode_Bits (A, Kind, Prev, Magnitude, 2);
      elsif Magnitude <= 19 then
         Encode_Bits (A, Kind, Prev, 2#10#, 2);
         Encode_Bits (A, Kind, Prev, Magnitude - 4, 4);
      elsif Magnitude <= 83 then
         Encode_Bits (A, Kind, Prev, 2#110#, 3);
         Encode_Bits (A, Kind, Prev, Magnitude - 20, 6);
      elsif Magnitude <= 339 then
         Encode_Bits (A, Kind, Prev, 2#1110#, 4);
         Encode_Bits (A, Kind, Prev, Magnitude - 84, 8);
      elsif Magnitude <= 4435 then
         Encode_Bits (A, Kind, Prev, 2#11110#, 5);
         Encode_Bits (A, Kind, Prev, Magnitude - 340, 12);
      else
         Encode_Bits (A, Kind, Prev, 2#11111#, 5);
         Encode_Bits (A, Kind, Prev, Magnitude - 4436, 32);
      end if;
   end Encode_Integer;

   procedure Encode_OOB (A : in out Arith; Kind : Integer_Kind) is
      Prev : Natural := 1;
   begin
      Encode_Bits (A, Kind, Prev, 1, 1);
      Encode_Bits (A, Kind, Prev, 0, 3);
   end Encode_OOB;

   procedure Encode_ID (A : in out Arith; Value : Natural) is
      Prev : Natural := 1;
   begin
      for K in reverse 0 .. A.Code_Len - 1 loop
         declare
            D : constant Bit := Bit (Value / 2 ** K mod 2);
         begin
            Encode (A.E, A.IAID (Prev), D);
            Prev := Prev * 2 + D;
         end;
      end loop;
   end Encode_ID;

   ---------------------------------------------------------------------
   --  Generic region and refinement encoding (6.2.5, 6.3.5)

   function Nominal (Template : Natural) return AT_Pixels is
     (case Template is
         when 0 => [(3, -1), (-3, -1), (2, -2), (-2, -2)],
         when 1 => [(3, -1), (0, 0), (0, 0), (0, 0)],
         when others => [(2, -1), (0, 0), (0, 0), (0, 0)]);

   type Offsets is array (Positive range <>) of AT_Pixel;

   --  The template pixels in the order of gathering: reading order with
   --  each AT pixel in its nominal slot (Figures 3 to 6 and 8 to 11).
   function Generic_Template (Template : Natural; P : AT_Pixels) return Offsets is
     (case Template is
         when 0 => [P (4), (-1, -2), (0, -2), (1, -2), P (3), P (2), (-2, -1), (-1, -1), (0, -1), (1, -1), (2, -1),
                    P (1), (-4, 0), (-3, 0), (-2, 0), (-1, 0)],
         when 1 => [(-1, -2), (0, -2), (1, -2), (2, -2), (-2, -1), (-1, -1), (0, -1), (1, -1), (2, -1), P (1),
                    (-3, 0), (-2, 0), (-1, 0)],
         when 2 => [(-1, -2), (0, -2), (1, -2), (-2, -1), (-1, -1), (0, -1), (1, -1), P (1), (-2, 0), (-1, 0)],
         when others => [(-3, -1), (-2, -1), (-1, -1), (0, -1), (1, -1), P (1), (-4, 0), (-3, 0), (-2, 0),
                         (-1, 0)]);

   --  The contexts of Figures 8 to 11 for SLTP.
   function SLTP_Context (Template : Natural) return Natural is
     (case Template is
         when 0 => 16#9B25#,
         when 1 => 16#0795#,
         when 2 => 16#00E5#,
         when others => 16#0195#);

   procedure Encode_Generic
     (A        : in out Arith;
      I        : Image;
      Template : Natural;
      TPGDON   : Boolean;
      Pixels   : AT_Pixels;
      Use_Skip : Boolean := False;
      Skip     : Image := (others => <>))
   is
      Shape : constant Offsets := Generic_Template (Template, Pixels);
      Work  : Image := I;
      LTP   : Bit := 0;
   begin
      if Use_Skip then
         for Y in 0 .. I.Height - 1 loop
            for X in 0 .. I.Width - 1 loop
               if Get (Skip, X, Y) = 1 then
                  Set (Work, X, Y, 0);
               end if;
            end loop;
         end loop;
      end if;
      for Y in 0 .. Work.Height - 1 loop
         if TPGDON then
            declare
               Typical : Bit := 1;
            begin
               for X in 0 .. Work.Width - 1 loop
                  if Get (Work, X, Y) /= Get (Work, X, Y - 1) then
                     Typical := 0;
                  end if;
               end loop;
               Encode (A.E, A.GB (SLTP_Context (Template)), (if Typical /= LTP then 1 else 0));
               LTP := Typical;
            end;
         end if;
         if LTP = 0 then
            for X in 0 .. Work.Width - 1 loop
               if not (Use_Skip and then Get (Skip, X, Y) = 1) then
                  declare
                     CX : Natural := 0;
                  begin
                     for Item of Shape loop
                        CX := CX * 2 + Get (Work, X + Item.X, Y + Item.Y);
                     end loop;
                     Encode (A.E, A.GB (CX), Get (Work, X, Y));
                  end;
               end if;
            end loop;
         end if;
      end loop;
   end Encode_Generic;

   procedure Encode_Generic_Extended (A : in out Arith; I : Image; Pixels : Extended_AT_Pixels) is
      P : Extended_AT_Pixels renames Pixels;
      --  Figure 3(b) in reading order, each AT pixel in its nominal slot.
      Shape : constant Offsets :=
        [P (11), P (4), P (2), P (5), P (9),
         P (12), P (3), (-1, -1), (0, -1), (1, -1), P (6), P (10),
         P (8), P (7), P (1), (-1, 0)];
   begin
      for Y in 0 .. I.Height - 1 loop
         for X in 0 .. I.Width - 1 loop
            declare
               CX : Natural := 0;
            begin
               for Item of Shape loop
                  CX := CX * 2 + Get (I, X + Item.X, Y + Item.Y);
               end loop;
               Encode (A.E, A.GB (CX), Get (I, X, Y));
            end;
         end loop;
      end loop;
   end Encode_Generic_Extended;

   procedure Encode_Refinement
     (A         : in out Arith;
      I         : Image;
      Reference : Image;
      DX, DY    : Integer;
      Template  : Natural;
      TPGRON    : Boolean;
      Pixels    : AT_Pixels)
   is
      --  Figures 12 and 13: the refined bitmap's pixels, then the reference's
      --  (relative to the reference pixel at (x - DX, y - DY)).
      Own : constant Offsets :=
        (if Template = 0 then [Pixels (1), (0, -1), (1, -1), (-1, 0)] else [(-1, -1), (0, -1), (1, -1), (-1, 0)]);
      Ref : constant Offsets :=
        (if Template = 0 then [Pixels (2), (0, -1), (1, -1), (-1, 0), (0, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]
         else [(0, -1), (-1, 0), (0, 0), (1, 0), (0, 1), (1, 1)]);
      SLTP : constant Natural := (if Template = 0 then 16#0010# else 16#0008#);
      LTP  : Bit := 0;

      function Uniform (X, Y : Integer; Value : out Bit) return Boolean is
      begin
         Value := Get (Reference, X - DX, Y - DY);
         for J in -1 .. 1 loop
            for K in -1 .. 1 loop
               if Get (Reference, X - DX + K, Y - DY + J) /= Value then
                  return False;
               end if;
            end loop;
         end loop;
         return True;
      end Uniform;

      procedure Code_Pixel (X, Y : Integer) is
         CX : Natural := 0;
      begin
         for Item of Own loop
            CX := CX * 2 + Get (I, X + Item.X, Y + Item.Y);
         end loop;
         for Item of Ref loop
            CX := CX * 2 + Get (Reference, X - DX + Item.X, Y - DY + Item.Y);
         end loop;
         Encode (A.E, A.GR (CX), Get (I, X, Y));
      end Code_Pixel;
   begin
      for Y in 0 .. I.Height - 1 loop
         if TPGRON then
            declare
               Typical : Bit := 1;
               Value   : Bit;
            begin
               for X in 0 .. I.Width - 1 loop
                  if Uniform (X, Y, Value) and then Get (I, X, Y) /= Value then
                     Typical := 0;
                  end if;
               end loop;
               Encode (A.E, A.GR (SLTP), (if Typical /= LTP then 1 else 0));
               LTP := Typical;
            end;
         end if;
         for X in 0 .. I.Width - 1 loop
            declare
               Value : Bit;
            begin
               if LTP = 0 or else not Uniform (X, Y, Value) then
                  Code_Pixel (X, Y);
               end if;
            end;
         end loop;
      end loop;
   end Encode_Refinement;

   ---------------------------------------------------------------------
   --  Bits and Huffman tables

   procedure Put_Bits (W : in out Bit_Writer; Value : Long_Long_Integer; Count : Natural) is
   begin
      for K in reverse 0 .. Count - 1 loop
         if W.Count = 0 then
            W.Output.Append (0);
         end if;
         if Value / 2 ** K mod 2 = 1 then
            W.Output.Replace_Element
              (W.Output.Last_Index, W.Output (W.Output.Last_Index) or Jpeglib.Byte (2 ** (7 - W.Count)));
         end if;
         W.Count := (W.Count + 1) mod 8;
      end loop;
   end Put_Bits;

   procedure Align (W : in out Bit_Writer) is
   begin
      W.Count := 0;
   end Align;

   procedure Assign (T : in out Table) is
      Max_Length : Natural := 0;
   begin
      for Item of T.Lines loop
         Max_Length := Natural'Max (Max_Length, Item.Prefix_Length);
      end loop;
      declare
         Count : array (0 .. Max_Length) of Long_Long_Integer := [others => 0];
         First : array (0 .. Max_Length) of Long_Long_Integer := [others => 0];
      begin
         for Item of T.Lines loop
            Count (Item.Prefix_Length) := Count (Item.Prefix_Length) + 1;
         end loop;
         Count (0) := 0;
         for Length in 1 .. Max_Length loop
            First (Length) := (First (Length - 1) + Count (Length - 1)) * 2;
            declare
               Code : Long_Long_Integer := First (Length);
            begin
               for Item of T.Lines loop
                  if Item.Prefix_Length = Length then
                     Item.Code := Code;
                     Code := Code + 1;
                  end if;
               end loop;
            end;
         end loop;
      end;
   end Assign;

   --  A line from Table B.n: the code is given as written there.
   function L (Kind : Line_Kind; Low : Long_Long_Integer; Range_Length : Natural; Code : String) return Table_Line is
      Value : Long_Long_Integer := 0;
   begin
      for C of Code loop
         Value := Value * 2 + (if C = '1' then 1 else 0);
      end loop;
      return (Prefix_Length => Code'Length, Range_Length => Range_Length, Range_Low => Low, Kind => Kind,
              Code => Value);
   end L;

   type Line_Array is array (Positive range <>) of Table_Line;

   function Make (Lines : Line_Array) return Table is
      Result : Table;
   begin
      for Item of Lines loop
         Result.Lines.Append (Item);
      end loop;
      return Result;
   end Make;

   function Standard (N : Positive) return Table is
   begin
      case N is
         when 1 => return Make ([L (Normal, 0, 4, "0"), L (Normal, 16, 8, "10"), L (Normal, 272, 16, "110"),
               L (Upper, 65808, 32, "111")]);
         when 2 => return Make ([L (Normal, 0, 0, "0"), L (Normal, 1, 0, "10"), L (Normal, 2, 0, "110"),
               L (Normal, 3, 3, "1110"), L (Normal, 11, 6, "11110"), L (Upper, 75, 32, "111110"),
               L (Out_Of_Band, 0, 0, "111111")]);
         when 3 => return Make ([L (Normal, -256, 8, "11111110"), L (Normal, 0, 0, "0"), L (Normal, 1, 0, "10"),
               L (Normal, 2, 0, "110"), L (Normal, 3, 3, "1110"), L (Normal, 11, 6, "11110"),
               L (Lower, -257, 32, "11111111"), L (Upper, 75, 32, "1111110"), L (Out_Of_Band, 0, 0, "111110")]);
         when 4 => return Make ([L (Normal, 1, 0, "0"), L (Normal, 2, 0, "10"), L (Normal, 3, 0, "110"),
               L (Normal, 4, 3, "1110"), L (Normal, 12, 6, "11110"), L (Upper, 76, 32, "11111")]);
         when 5 => return Make ([L (Normal, -255, 8, "1111110"), L (Normal, 1, 0, "0"), L (Normal, 2, 0, "10"),
               L (Normal, 3, 0, "110"), L (Normal, 4, 3, "1110"), L (Normal, 12, 6, "11110"),
               L (Lower, -256, 32, "1111111"), L (Upper, 76, 32, "111110")]);
         when 6 => return Make ([L (Normal, -2048, 10, "11100"), L (Normal, -1024, 9, "1000"),
               L (Normal, -512, 8, "1001"), L (Normal, -256, 7, "1010"), L (Normal, -128, 6, "11101"),
               L (Normal, -64, 5, "11110"), L (Normal, -32, 5, "1011"), L (Normal, 0, 7, "00"),
               L (Normal, 128, 7, "010"), L (Normal, 256, 8, "011"), L (Normal, 512, 9, "1100"),
               L (Normal, 1024, 10, "1101"), L (Lower, -2049, 32, "111110"), L (Upper, 2048, 32, "111111")]);
         when 7 => return Make ([L (Normal, -1024, 9, "1000"), L (Normal, -512, 8, "000"),
               L (Normal, -256, 7, "1001"), L (Normal, -128, 6, "11010"), L (Normal, -64, 5, "11011"),
               L (Normal, -32, 5, "1010"), L (Normal, 0, 5, "1011"), L (Normal, 32, 5, "11100"),
               L (Normal, 64, 6, "11101"), L (Normal, 128, 7, "1100"), L (Normal, 256, 8, "001"),
               L (Normal, 512, 9, "010"), L (Normal, 1024, 10, "011"), L (Lower, -1025, 32, "11110"),
               L (Upper, 2048, 32, "11111")]);
         when 8 => return Make ([L (Normal, -15, 3, "11111100"), L (Normal, -7, 1, "111111100"),
               L (Normal, -5, 1, "11111101"), L (Normal, -3, 0, "111111101"), L (Normal, -2, 0, "1111100"),
               L (Normal, -1, 0, "1010"), L (Normal, 0, 1, "00"), L (Normal, 2, 0, "11010"),
               L (Normal, 3, 0, "111010"), L (Normal, 4, 4, "100"), L (Normal, 20, 1, "111011"),
               L (Normal, 22, 4, "1011"), L (Normal, 38, 5, "1100"), L (Normal, 70, 6, "11011"),
               L (Normal, 134, 7, "11100"), L (Normal, 262, 7, "111100"), L (Normal, 390, 8, "1111101"),
               L (Normal, 646, 10, "111101"), L (Lower, -16, 32, "111111110"), L (Upper, 1670, 32, "111111111"),
               L (Out_Of_Band, 0, 0, "01")]);
         when 9 => return Make ([L (Normal, -31, 4, "11111100"), L (Normal, -15, 2, "111111100"),
               L (Normal, -11, 2, "11111101"), L (Normal, -7, 1, "111111101"), L (Normal, -5, 1, "1111100"),
               L (Normal, -3, 1, "1010"), L (Normal, -1, 1, "010"), L (Normal, 1, 1, "011"),
               L (Normal, 3, 1, "11010"), L (Normal, 5, 1, "111010"), L (Normal, 7, 5, "100"),
               L (Normal, 39, 2, "111011"), L (Normal, 43, 5, "1011"), L (Normal, 75, 6, "1100"),
               L (Normal, 139, 7, "11011"), L (Normal, 267, 8, "11100"), L (Normal, 523, 8, "111100"),
               L (Normal, 779, 9, "1111101"), L (Normal, 1291, 11, "111101"), L (Lower, -32, 32, "111111110"),
               L (Upper, 3339, 32, "111111111"), L (Out_Of_Band, 0, 0, "00")]);
         when 10 => return Make ([L (Normal, -21, 4, "1111010"), L (Normal, -5, 0, "11111100"),
               L (Normal, -4, 0, "1111011"), L (Normal, -3, 0, "11000"), L (Normal, -2, 2, "00"),
               L (Normal, 2, 0, "11001"), L (Normal, 3, 0, "110110"), L (Normal, 4, 0, "1111100"),
               L (Normal, 5, 0, "11111101"), L (Normal, 6, 6, "01"), L (Normal, 70, 5, "11010"),
               L (Normal, 102, 5, "110111"), L (Normal, 134, 6, "111000"), L (Normal, 198, 7, "111001"),
               L (Normal, 326, 8, "111010"), L (Normal, 582, 9, "111011"), L (Normal, 1094, 10, "111100"),
               L (Normal, 2118, 11, "1111101"), L (Lower, -22, 32, "11111110"), L (Upper, 4166, 32, "11111111"),
               L (Out_Of_Band, 0, 0, "10")]);
         when 11 => return Make ([L (Normal, 1, 0, "0"), L (Normal, 2, 1, "10"), L (Normal, 4, 0, "1100"),
               L (Normal, 5, 1, "1101"), L (Normal, 7, 1, "11100"), L (Normal, 9, 2, "11101"),
               L (Normal, 13, 2, "111100"), L (Normal, 17, 2, "1111010"), L (Normal, 21, 3, "1111011"),
               L (Normal, 29, 4, "1111100"), L (Normal, 45, 5, "1111101"), L (Normal, 77, 6, "1111110"),
               L (Upper, 141, 32, "1111111")]);
         when 12 => return Make ([L (Normal, 1, 0, "0"), L (Normal, 2, 0, "10"), L (Normal, 3, 1, "110"),
               L (Normal, 5, 0, "11100"), L (Normal, 6, 1, "11101"), L (Normal, 8, 1, "111100"),
               L (Normal, 10, 0, "1111010"), L (Normal, 11, 1, "1111011"), L (Normal, 13, 2, "1111100"),
               L (Normal, 17, 3, "1111101"), L (Normal, 25, 4, "1111110"), L (Normal, 41, 5, "11111110"),
               L (Upper, 73, 32, "11111111")]);
         when 13 => return Make ([L (Normal, 1, 0, "0"), L (Normal, 2, 0, "100"), L (Normal, 3, 0, "1100"),
               L (Normal, 4, 0, "11100"), L (Normal, 5, 1, "1101"), L (Normal, 7, 3, "101"),
               L (Normal, 15, 1, "111010"), L (Normal, 17, 2, "111011"), L (Normal, 21, 3, "111100"),
               L (Normal, 29, 4, "111101"), L (Normal, 45, 5, "111110"), L (Normal, 77, 6, "1111110"),
               L (Upper, 141, 32, "1111111")]);
         when 14 => return Make ([L (Normal, -2, 0, "100"), L (Normal, -1, 0, "101"), L (Normal, 0, 0, "0"),
               L (Normal, 1, 0, "110"), L (Normal, 2, 0, "111")]);
         when 15 => return Make ([L (Normal, -24, 4, "1111100"), L (Normal, -8, 2, "111100"),
               L (Normal, -4, 1, "11100"), L (Normal, -2, 0, "1100"), L (Normal, -1, 0, "100"), L (Normal, 0, 0, "0"),
               L (Normal, 1, 0, "101"), L (Normal, 2, 0, "1101"), L (Normal, 3, 1, "11101"),
               L (Normal, 5, 2, "111101"), L (Normal, 9, 4, "1111101"), L (Lower, -25, 32, "1111110"),
               L (Upper, 25, 32, "1111111")]);
         when others => raise Constraint_Error with "no standard table" & N'Image;
      end case;
   end Standard;

   function User_Table
     (Low       : Long_Long_Integer;
      Prefixes  : Jpeglib.Streams.Byte_Array;
      Ranges    : Jpeglib.Streams.Byte_Array;
      Lower_Prefix, Upper_Prefix : Natural;
      OOB_Prefix : Natural := 0) return Table
   is
      Result  : Table;
      Current : Long_Long_Integer := Low;
   begin
      for K in Prefixes'Range loop
         Result.Lines.Append
           (Table_Line'(Prefix_Length => Natural (Prefixes (K)),
                        Range_Length  => Natural (Ranges (K - Prefixes'First + Ranges'First)),
                        Range_Low     => Current, Kind => Normal, Code => 0));
         Current := Current + 2 ** Natural (Ranges (K - Prefixes'First + Ranges'First));
      end loop;
      Result.Lines.Append (Table_Line'(Lower_Prefix, 32, Low - 1, Lower, 0));
      Result.Lines.Append (Table_Line'(Upper_Prefix, 32, Current, Upper, 0));
      if OOB_Prefix > 0 then
         Result.Lines.Append (Table_Line'(OOB_Prefix, 0, 0, Out_Of_Band, 0));
      end if;
      Assign (Result);
      return Result;
   end User_Table;

   function Table_Segment_Data (T : Table; Prefix_Bits, Range_Bits : Positive) return Bytes is
      W      : Bit_Writer;
      Result : Bytes;
      Low    : Long_Long_Integer := 0;
      High   : Long_Long_Integer := 0;
      Has_OOB, First : Boolean := True;
   begin
      Has_OOB := False;
      for Item of T.Lines loop
         if Item.Kind = Normal then
            if First then
               Low := Item.Range_Low;
               First := False;
            end if;
            High := Item.Range_Low + 2 ** Item.Range_Length;
         elsif Item.Kind = Out_Of_Band then
            Has_OOB := True;
         end if;
      end loop;
      Put_U8 (Result, (if Has_OOB then 1 else 0) + (Long_Long_Integer (Prefix_Bits) - 1) * 2
                       + (Long_Long_Integer (Range_Bits) - 1) * 16);
      Put_U32 (Result, Low);
      Put_U32 (Result, High);
      for Item of T.Lines loop
         if Item.Kind = Normal then
            Put_Bits (W, Long_Long_Integer (Item.Prefix_Length), Prefix_Bits);
            Put_Bits (W, Long_Long_Integer (Item.Range_Length), Range_Bits);
         end if;
      end loop;
      for Kind in Lower .. Out_Of_Band loop
         for Item of T.Lines loop
            if Item.Kind = Kind then
               Put_Bits (W, Long_Long_Integer (Item.Prefix_Length), Prefix_Bits);
            end if;
         end loop;
      end loop;
      Append (Result, W.Output);
      return Result;
   end Table_Segment_Data;

   procedure Put_Value (W : in out Bit_Writer; T : Table; Value : Long_Long_Integer) is
   begin
      for Item of T.Lines loop
         if Item.Kind = Normal and then Item.Prefix_Length > 0 and then Value >= Item.Range_Low
           and then Value < Item.Range_Low + 2 ** Item.Range_Length
         then
            Put_Bits (W, Item.Code, Item.Prefix_Length);
            Put_Bits (W, Value - Item.Range_Low, Item.Range_Length);
            return;
         end if;
      end loop;
      for Item of T.Lines loop
         if Item.Kind = Lower and then Item.Prefix_Length > 0 and then Value <= Item.Range_Low then
            Put_Bits (W, Item.Code, Item.Prefix_Length);
            Put_Bits (W, Item.Range_Low - Value, 32);
            return;
         elsif Item.Kind = Upper and then Item.Prefix_Length > 0 and then Value >= Item.Range_Low then
            Put_Bits (W, Item.Code, Item.Prefix_Length);
            Put_Bits (W, Value - Item.Range_Low, 32);
            return;
         end if;
      end loop;
      raise Constraint_Error with "value not in table:" & Value'Image;
   end Put_Value;

   procedure Put_OOB (W : in out Bit_Writer; T : Table) is
   begin
      for Item of T.Lines loop
         if Item.Kind = Out_Of_Band then
            Put_Bits (W, Item.Code, Item.Prefix_Length);
            return;
         end if;
      end loop;
      raise Constraint_Error with "table without OOB";
   end Put_OOB;

   ---------------------------------------------------------------------
   --  MMR encoding (T.6 2.2, codes from T.4 Tables 1 to 3)

   type Code_Word is record
      Value  : Long_Long_Integer;
      Length : Natural;
   end record;

   type Code_Words is array (Natural range <>) of Code_Word;

   function C (Code : String) return Code_Word is
      Value : Long_Long_Integer := 0;
   begin
      for Ch of Code loop
         Value := Value * 2 + (if Ch = '1' then 1 else 0);
      end loop;
      return (Value, Code'Length);
   end C;

   White_Terminating : constant Code_Words := [C ("00110101"), C ("000111"), C ("0111"), C ("1000"), C ("1011"),
      C ("1100"), C ("1110"), C ("1111"), C ("10011"), C ("10100"), C ("00111"), C ("01000"), C ("001000"),
      C ("000011"), C ("110100"), C ("110101"), C ("101010"), C ("101011"), C ("0100111"), C ("0001100"),
      C ("0001000"), C ("0010111"), C ("0000011"), C ("0000100"), C ("0101000"), C ("0101011"), C ("0010011"),
      C ("0100100"), C ("0011000"), C ("00000010"), C ("00000011"), C ("00011010"), C ("00011011"), C ("00010010"),
      C ("00010011"), C ("00010100"), C ("00010101"), C ("00010110"), C ("00010111"), C ("00101000"), C ("00101001"),
      C ("00101010"), C ("00101011"), C ("00101100"), C ("00101101"), C ("00000100"), C ("00000101"), C ("00001010"),
      C ("00001011"), C ("01010010"), C ("01010011"), C ("01010100"), C ("01010101"), C ("00100100"), C ("00100101"),
      C ("01011000"), C ("01011001"), C ("01011010"), C ("01011011"), C ("01001010"), C ("01001011"), C ("00110010"),
      C ("00110011"), C ("00110100")];

   Black_Terminating : constant Code_Words := [C ("0000110111"), C ("010"), C ("11"), C ("10"), C ("011"), C ("0011"),
      C ("0010"), C ("00011"), C ("000101"), C ("000100"), C ("0000100"), C ("0000101"), C ("0000111"),
      C ("00000100"), C ("00000111"), C ("000011000"), C ("0000010111"), C ("0000011000"), C ("0000001000"),
      C ("00001100111"), C ("00001101000"), C ("00001101100"), C ("00000110111"), C ("00000101000"),
      C ("00000010111"), C ("00000011000"), C ("000011001010"), C ("000011001011"), C ("000011001100"),
      C ("000011001101"), C ("000001101000"), C ("000001101001"), C ("000001101010"), C ("000001101011"),
      C ("000011010010"), C ("000011010011"), C ("000011010100"), C ("000011010101"), C ("000011010110"),
      C ("000011010111"), C ("000001101100"), C ("000001101101"), C ("000011011010"), C ("000011011011"),
      C ("000001010100"), C ("000001010101"), C ("000001010110"), C ("000001010111"), C ("000001100100"),
      C ("000001100101"), C ("000001010010"), C ("000001010011"), C ("000000100100"), C ("000000110111"),
      C ("000000111000"), C ("000000100111"), C ("000000101000"), C ("000001011000"), C ("000001011001"),
      C ("000000101011"), C ("000000101100"), C ("000001011010"), C ("000001100110"), C ("000001100111")];

   White_Makeup : constant Code_Words := [C ("11011"), C ("10010"), C ("010111"), C ("0110111"), C ("00110110"),
      C ("00110111"), C ("01100100"), C ("01100101"), C ("01101000"), C ("01100111"), C ("011001100"),
      C ("011001101"), C ("011010010"), C ("011010011"), C ("011010100"), C ("011010101"), C ("011010110"),
      C ("011010111"), C ("011011000"), C ("011011001"), C ("011011010"), C ("011011011"), C ("010011000"),
      C ("010011001"), C ("010011010"), C ("011000"), C ("010011011")];

   Black_Makeup : constant Code_Words := [C ("0000001111"), C ("000011001000"), C ("000011001001"),
      C ("000001011011"), C ("000000110011"), C ("000000110100"), C ("000000110101"), C ("0000001101100"),
      C ("0000001101101"), C ("0000001001010"), C ("0000001001011"), C ("0000001001100"), C ("0000001001101"),
      C ("0000001110010"), C ("0000001110011"), C ("0000001110100"), C ("0000001110101"), C ("0000001110110"),
      C ("0000001110111"), C ("0000001010010"), C ("0000001010011"), C ("0000001010100"), C ("0000001010101"),
      C ("0000001011010"), C ("0000001011011"), C ("0000001100100"), C ("0000001100101")];

   Extended_Makeup : constant Code_Words := [C ("00000001000"), C ("00000001100"), C ("00000001101"),
      C ("000000010010"), C ("000000010011"), C ("000000010100"), C ("000000010101"), C ("000000010110"),
      C ("000000010111"), C ("000000011100"), C ("000000011101"), C ("000000011110"), C ("000000011111")];

   procedure Put (W : in out Bit_Writer; Item : Code_Word) is
   begin
      Put_Bits (W, Item.Value, Item.Length);
   end Put;

   procedure Put_Run (W : in out Bit_Writer; Run : Natural; Black : Boolean) is
      Left : Natural := Run;
   begin
      while Left >= 2560 loop
         Put (W, Extended_Makeup (12));
         Left := Left - 2560;
      end loop;
      if Left >= 1792 then
         Put (W, Extended_Makeup ((Left - 1792) / 64));
         Left := Left mod 64;
      elsif Left >= 64 then
         Put (W, (if Black then Black_Makeup (Left / 64 - 1) else White_Makeup (Left / 64 - 1)));
         Left := Left mod 64;
      end if;
      Put (W, (if Black then Black_Terminating (Left) else White_Terminating (Left)));
   end Put_Run;

   function Encode_MMR (I : Image; End_Of_Block : Boolean := True) return Bytes is
      W : Bit_Writer;

      --  The first changing element of row Y (-1: the all-white reference
      --  line above the first row) after position After whose colour is
      --  Colour (any colour when Colour < 0); I.Width when there is none.
      function Change (Y, After : Integer; Colour : Integer := -1) return Natural is
      begin
         for X in Integer'Max (After + 1, 0) .. I.Width - 1 loop
            declare
               Here     : constant Bit := (if Y < 0 then 0 else Get (I, X, Y));
               Previous : constant Bit := (if Y < 0 or else X = 0 then 0 else Get (I, X - 1, Y));
            begin
               if Here /= Previous and then (Colour < 0 or else Here = Colour) then
                  return X;
               end if;
            end;
         end loop;
         return I.Width;
      end Change;
   begin
      for Y in 0 .. I.Height - 1 loop
         declare
            A0     : Integer := -1;
            Colour : Bit := 0;
         begin
            while A0 < I.Width loop
               declare
                  A1 : constant Natural := Change (Y, A0);
                  A2 : constant Natural := Change (Y, A1);
                  B1 : constant Natural := Change (Y - 1, A0, 1 - Colour);
                  B2 : constant Natural := Change (Y - 1, B1);
               begin
                  if B2 < A1 then
                     Put_Bits (W, 2#0001#, 4);
                     A0 := B2;
                  elsif abs (A1 - B1) <= 3 then
                     case A1 - B1 is
                        when 0 => Put_Bits (W, 2#1#, 1);
                        when 1 => Put_Bits (W, 2#011#, 3);
                        when 2 => Put_Bits (W, 2#000011#, 6);
                        when 3 => Put_Bits (W, 2#0000011#, 7);
                        when -1 => Put_Bits (W, 2#010#, 3);
                        when -2 => Put_Bits (W, 2#000010#, 6);
                        when others => Put_Bits (W, 2#0000010#, 7);
                     end case;
                     A0 := A1;
                     Colour := 1 - Colour;
                  else
                     Put_Bits (W, 2#001#, 3);
                     Put_Run (W, A1 - Integer'Max (A0, 0), Colour = 1);
                     Put_Run (W, A2 - A1, Colour = 0);
                     A0 := A2;
                  end if;
               end;
            end loop;
         end;
      end loop;
      if End_Of_Block then
         Put_Bits (W, 1, 12);
         Put_Bits (W, 1, 12);
      end if;
      return W.Output;
   end Encode_MMR;

   ---------------------------------------------------------------------
   --  Segments

   function Floor_Div (A, B : Long_Long_Integer) return Long_Long_Integer is
     (if A >= 0 then A / B else -((-A + B - 1) / B));

   function Ceiling_Log2 (N : Natural) return Natural is
      Result : Natural := 0;
   begin
      while 2 ** Result < N loop
         Result := Result + 1;
      end loop;
      return Result;
   end Ceiling_Log2;

   function Segment_Header
     (Number : Long_Long_Integer;
      Kind   : Natural;
      Page   : Long_Long_Integer;
      Length : Long_Long_Integer;
      Refs   : Jpeglib.Streams.Byte_Array := [1 .. 0 => 0];
      Long_Refs : Boolean := False;
      Long_Page : Boolean := False) return Bytes
   is
      Result : Bytes;
      Wide   : constant Boolean := Long_Page or else Page > 255;
   begin
      Put_U32 (Result, Number);
      Put_U8 (Result, Long_Long_Integer (Kind) + (if Wide then 64 else 0));
      if Refs'Length <= 4 and then not Long_Refs then
         Put_U8 (Result, Long_Long_Integer (Refs'Length) * 32);
      else
         Put_U32 (Result, 7 * 2 ** 29 + Long_Long_Integer (Refs'Length));
         for K in 1 .. (Refs'Length + 8) / 8 loop
            Put_U8 (Result, 0);
         end loop;
      end if;
      for Item of Refs loop
         if Number <= 256 then
            Put_U8 (Result, Long_Long_Integer (Item));
         elsif Number <= 65_536 then
            Put_U16 (Result, Long_Long_Integer (Item));
         else
            Put_U32 (Result, Long_Long_Integer (Item));
         end if;
      end loop;
      if Wide then
         Put_U32 (Result, Page);
      else
         Put_U8 (Result, Page);
      end if;
      Put_U32 (Result, Length);
      return Result;
   end Segment_Header;

   function Segment
     (Number    : Long_Long_Integer;
      Kind      : Natural;
      Page      : Long_Long_Integer;
      Data      : Bytes;
      Refs      : Jpeglib.Streams.Byte_Array := [1 .. 0 => 0];
      Long_Page : Boolean := False;
      Unknown_Length : Boolean := False) return Bytes
   is
      Result : Bytes :=
        Segment_Header (Number, Kind, Page, (if Unknown_Length then 16#FFFF_FFFF# else Long_Long_Integer (Data.Length)),
                        Refs, Long_Page => Long_Page);
   begin
      Append (Result, Data);
      return Result;
   end Segment;

   function Page_Info_Data
     (Width, Height   : Long_Long_Integer;
      Default_Pixel   : Bit := 0;
      Default_Op      : Natural := 0;
      Striped         : Boolean := False;
      Max_Stripe      : Natural := 0;
      Lossless        : Boolean := True;
      Aux_Buffers     : Boolean := False;
      Refinements     : Boolean := False;
      Override        : Boolean := True) return Bytes
   is
      Result : Bytes;
   begin
      Put_U32 (Result, Width);
      Put_U32 (Result, Height);
      Put_U32 (Result, 0);
      Put_U32 (Result, 0);
      Put_U8 (Result, (if Lossless then 1 else 0) + (if Refinements then 2 else 0)
                       + Long_Long_Integer (Default_Pixel) * 4
                       + Long_Long_Integer (Default_Op) * 8 + (if Aux_Buffers then 32 else 0)
                       + (if Override then 64 else 0));
      Put_U16 (Result, (if Striped then 2 ** 15 else 0) + Long_Long_Integer (Max_Stripe));
      return Result;
   end Page_Info_Data;

   function Region_Info (Width, Height, X, Y : Long_Long_Integer; Op : Natural := 0) return Bytes is
      Result : Bytes;
   begin
      Put_U32 (Result, Width);
      Put_U32 (Result, Height);
      Put_U32 (Result, X);
      Put_U32 (Result, Y);
      Put_U8 (Result, Long_Long_Integer (Op));
      return Result;
   end Region_Info;

   procedure Put_AT (Result : in out Bytes; Pixels : AT_Pixels; Count : Natural) is
   begin
      for K in 1 .. Count loop
         Put_U8 (Result, Long_Long_Integer (Pixels (K).X) mod 256);
         Put_U8 (Result, Long_Long_Integer (Pixels (K).Y) mod 256);
      end loop;
   end Put_AT;

   type Arith_Access is access Arith;

   function Generic_Region_Data
     (I        : Image;
      X, Y     : Long_Long_Integer;
      Op       : Natural := 0;
      MMR      : Boolean := False;
      Template : Natural := 0;
      TPGDON   : Boolean := False;
      Pixels   : AT_Pixels := Nominal (0);
      Unknown_Length : Boolean := False;
      EOFB     : Boolean := True) return Bytes
   is
      Result : Bytes := Region_Info (Long_Long_Integer (I.Width), Long_Long_Integer (I.Height), X, Y, Op);
   begin
      Put_U8 (Result, (if MMR then 1 else 0) + Long_Long_Integer (Template) * 2 + (if TPGDON then 8 else 0));
      if MMR then
         Append (Result, Encode_MMR (I, EOFB));
         if Unknown_Length then
            Put_U16 (Result, 0);
         end if;
      else
         Put_AT (Result, Pixels, (if Template = 0 then 4 else 1));
         declare
            A : constant Arith_Access := new Arith;
         begin
            Start (A.all);
            Encode_Generic (A.all, I, Template, TPGDON, Pixels);
            Append (Result, Finish (A.E));
         end;
      end if;
      if Unknown_Length then
         Put_U32 (Result, Long_Long_Integer (I.Height));
      end if;
      return Result;
   end Generic_Region_Data;

   function Extended_Generic_Region_Data
     (I      : Image;
      X, Y   : Long_Long_Integer;
      Pixels : Extended_AT_Pixels := Extended_Nominal;
      Op     : Natural := 0;
      TPGDON : Boolean := False;
      Unknown_Length : Boolean := False) return Bytes
   is
      Result : Bytes := Region_Info (Long_Long_Integer (I.Width), Long_Long_Integer (I.Height), X, Y, Op);
      A      : constant Arith_Access := new Arith;
   begin
      Put_U8 (Result, 16#10# + (if TPGDON then 8 else 0));
      for Item of Pixels loop
         Put_U8 (Result, Long_Long_Integer (Item.X) mod 256);
         Put_U8 (Result, Long_Long_Integer (Item.Y) mod 256);
      end loop;
      Start (A.all);
      Encode_Generic_Extended (A.all, I, Pixels);
      Append (Result, Finish (A.E));
      if Unknown_Length then
         Put_U32 (Result, Long_Long_Integer (I.Height));
      end if;
      return Result;
   end Extended_Generic_Region_Data;

   function Refinement_Region_Data
     (I         : Image;
      Reference : Image;
      X, Y      : Long_Long_Integer;
      Op        : Natural := 4;
      Template  : Natural := 0;
      TPGRON    : Boolean := False;
      Pixels    : AT_Pixels := Refinement_Nominal) return Bytes
   is
      Result : Bytes := Region_Info (Long_Long_Integer (I.Width), Long_Long_Integer (I.Height), X, Y, Op);
      A      : constant Arith_Access := new Arith;
   begin
      Put_U8 (Result, Long_Long_Integer (Template) + (if TPGRON then 2 else 0));
      if Template = 0 then
         Put_AT (Result, Pixels, 2);
      end if;
      Start (A.all);
      Encode_Refinement (A.all, I, Reference, 0, 0, Template, TPGRON, Pixels);
      Append (Result, Finish (A.E));
      return Result;
   end Refinement_Region_Data;

   ---------------------------------------------------------------------
   --  Text regions (6.4, 7.4.3)

   function Instance_Bitmap (Symbols : Image_Vectors.Vector; Item : Instance) return Image is
     (if Item.Refine then Item.Refined else Symbols (Item.ID));

   --  The CURS adjustments of 6.4.5 3 c) vi) and x).
   function Before_Adjust (O : Text_Options; B : Image) return Integer is
     (if not O.Transposed and then O.Corner in 2 | 3 then B.Width - 1
      elsif O.Transposed and then O.Corner in 0 | 2 then B.Height - 1
      else 0);

   function After_Adjust (O : Text_Options; B : Image) return Integer is
     (if not O.Transposed and then O.Corner in 0 | 1 then B.Width - 1
      elsif O.Transposed and then O.Corner in 1 | 3 then B.Height - 1
      else 0);

   --  The instances grouped by strip, in their given order within a strip
   --  (a stable sort on the strip): the order they are coded and drawn in.
   function Coding_Order (O : Text_Options; Instances : Instance_Vectors.Vector) return Instance_Vectors.Vector is
      Strips : constant Long_Long_Integer := 2 ** O.Log_Strips;
      Result : Instance_Vectors.Vector;
   begin
      for Item of Instances loop
         declare
            Position : Positive := Result.Last_Index + 1;
         begin
            while Position > 1
              and then Floor_Div (Long_Long_Integer (Result (Position - 1).T), Strips)
                       > Floor_Div (Long_Long_Integer (Item.T), Strips)
            loop
               Position := Position - 1;
            end loop;
            Result.Insert (Position, Item);
         end;
      end loop;
      return Result;
   end Coding_Order;

   procedure Put_Symbol_Code_Table (W : in out Bit_Writer; Lengths : Natural_Vectors.Vector) is
      K : Natural := Lengths.First_Index;

      procedure Run_Code (Code : Natural) is
      begin
         Put_Bits (W, Long_Long_Integer (Code), 6);
      end Run_Code;

      function Run (From : Natural; Value : Natural) return Natural is
         Count : Natural := 0;
      begin
         while From + Count <= Lengths.Last_Index and then Lengths (From + Count) = Value loop
            Count := Count + 1;
         end loop;
         return Count;
      end Run;
   begin
      --  Every run code has length 6, so RUNCODEn is n in six bits.
      for Code in 0 .. 34 loop
         Put_Bits (W, 6, 4);
      end loop;
      while K <= Lengths.Last_Index loop
         declare
            Value : constant Natural := Lengths (K);
         begin
            if Value = 0 and then Run (K, 0) >= 11 then
               declare
                  N : constant Natural := Natural'Min (Run (K, 0), 138);
               begin
                  Run_Code (34);
                  Put_Bits (W, Long_Long_Integer (N - 11), 7);
                  K := K + N;
               end;
            elsif Value = 0 and then Run (K, 0) >= 3 then
               declare
                  N : constant Natural := Natural'Min (Run (K, 0), 10);
               begin
                  Run_Code (33);
                  Put_Bits (W, Long_Long_Integer (N - 3), 3);
                  K := K + N;
               end;
            elsif K > Lengths.First_Index and then Lengths (K - 1) = Value and then Run (K, Value) >= 3 then
               declare
                  N : constant Natural := Natural'Min (Run (K, Value), 6);
               begin
                  Run_Code (32);
                  Put_Bits (W, Long_Long_Integer (N - 3), 2);
                  K := K + N;
               end;
            else
               Run_Code (Value);
               K := K + 1;
            end if;
         end;
      end loop;
      Align (W);
   end Put_Symbol_Code_Table;

   function Symbol_Lengths (O : Text_Options; Count : Natural) return Natural_Vectors.Vector is
      Result : Natural_Vectors.Vector;
   begin
      if not O.Code_Lengths.Is_Empty then
         return O.Code_Lengths;
      end if;
      for K in 1 .. Count loop
         Result.Append (Natural'Max (Ceiling_Log2 (Count), 1));
      end loop;
      return Result;
   end Symbol_Lengths;

   procedure Encode_Text_Body
     (A         : in out Arith;
      W         : in out Bit_Writer;
      O         : Text_Options;
      Symbols   : Image_Vectors.Vector;
      Given     : Instance_Vectors.Vector;
      User      : Table_Vectors.Vector;
      Fixed_Code_Length : Integer := -1)
   is
      Strips    : constant Long_Long_Integer := 2 ** O.Log_Strips;
      Instances : constant Instance_Vectors.Vector := Coding_Order (O, Given);
      Next_User : Positive := 1;
      FS, DS, DT, RDW, RDH, RDX, RDY, RSIZE : Table;
      Codes     : Table;   --  the symbol ID codes, one line per symbol
      Strip_T   : Long_Long_Integer;
      First_S   : Long_Long_Integer := 0;
      Cur_S     : Long_Long_Integer := 0;
      K         : Positive := 1;

      function Pick (Selection, User_Selection : Natural; Standard_Numbers : Jpeglib.Streams.Byte_Array)
                     return Table is
      begin
         if Selection = User_Selection then
            Next_User := Next_User + 1;
            return User (Next_User - 1);
         end if;
         return Standard (Positive (Standard_Numbers (Standard_Numbers'First + Selection)));
      end Pick;

      procedure Put_Int (Kind : Integer_Kind; T : Table; Value : Long_Long_Integer) is
      begin
         if O.Huffman then
            Put_Value (W, T, Value);
         else
            Encode_Integer (A, Kind, Value);
         end if;
      end Put_Int;
   begin
      if O.Huffman then
         FS := Pick (O.FS_Sel, 3, [6, 7, 0, 0]);
         DS := Pick (O.DS_Sel, 3, [8, 9, 10, 0]);
         DT := Pick (O.DT_Sel, 3, [11, 12, 13, 0]);
         RDW := Pick (O.RDW_Sel, 3, [14, 15, 0, 0]);
         RDH := Pick (O.RDH_Sel, 3, [14, 15, 0, 0]);
         RDX := Pick (O.RDX_Sel, 3, [14, 15, 0, 0]);
         RDY := Pick (O.RDY_Sel, 3, [14, 15, 0, 0]);
         RSIZE := Pick (O.RSIZE_Sel, 1, [1, 0]);
         if Fixed_Code_Length < 0 then
            declare
               Lengths : constant Natural_Vectors.Vector := Symbol_Lengths (O, Natural (Symbols.Length));
            begin
               for Length of Lengths loop
                  Codes.Lines.Append (Table_Line'(Length, 0, 0, Normal, 0));
               end loop;
               Assign (Codes);
            end;
         end if;
      end if;
      Put_Int (IADT, DT, 1);
      Strip_T := -Strips;
      while K <= Instances.Last_Index loop
         declare
            Base  : constant Long_Long_Integer := Floor_Div (Long_Long_Integer (Instances (K).T), Strips) * Strips;
            First : Boolean := True;
         begin
            Put_Int (IADT, DT, (Base - Strip_T) / Strips);
            Strip_T := Base;
            while K <= Instances.Last_Index
              and then Floor_Div (Long_Long_Integer (Instances (K).T), Strips) * Strips = Base
            loop
               declare
                  Item   : constant Instance := Instances (K);
                  B      : constant Image := Instance_Bitmap (Symbols, Item);
                  Before : constant Long_Long_Integer :=
                    Long_Long_Integer (Item.S) - Long_Long_Integer (Before_Adjust (O, B));
                  Cur_T  : constant Long_Long_Integer := Long_Long_Integer (Item.T) - Base;
               begin
                  if First then
                     Put_Int (IAFS, FS, Before - First_S);
                     First_S := Before;
                  else
                     Put_Int (IADS, DS, Before - Cur_S - Long_Long_Integer (O.DS_Offset));
                  end if;
                  if Strips > 1 then
                     if O.Huffman then
                        Put_Bits (W, Cur_T, O.Log_Strips);
                     else
                        Encode_Integer (A, IAIT, Cur_T);
                     end if;
                  end if;
                  if O.Huffman then
                     if Fixed_Code_Length >= 0 then
                        Put_Bits (W, Long_Long_Integer (Item.ID), Fixed_Code_Length);
                     else
                        Put_Bits (W, Codes.Lines (Item.ID + 1).Code, Codes.Lines (Item.ID + 1).Prefix_Length);
                     end if;
                  else
                     Encode_ID (A, Item.ID);
                  end if;
                  if O.Refine then
                     if O.Huffman then
                        Put_Bits (W, (if Item.Refine then 1 else 0), 1);
                     else
                        Encode_Integer (A, IARI, (if Item.Refine then 1 else 0));
                     end if;
                     if Item.Refine then
                        declare
                           Ref    : constant Image := Symbols (Item.ID);
                           Del_W  : constant Long_Long_Integer :=
                             Long_Long_Integer (Item.Refined.Width) - Long_Long_Integer (Ref.Width);
                           Del_H  : constant Long_Long_Integer :=
                             Long_Long_Integer (Item.Refined.Height) - Long_Long_Integer (Ref.Height);
                           DX     : constant Integer := Integer (Floor_Div (Del_W, 2)) + Item.RDX;
                           DY     : constant Integer := Integer (Floor_Div (Del_H, 2)) + Item.RDY;
                        begin
                           Put_Int (IARDW, RDW, Del_W);
                           Put_Int (IARDH, RDH, Del_H);
                           Put_Int (IARDX, RDX, Long_Long_Integer (Item.RDX));
                           Put_Int (IARDY, RDY, Long_Long_Integer (Item.RDY));
                           if O.Huffman then
                              Restart (A);
                              Encode_Refinement (A, Item.Refined, Ref, DX, DY, O.R_Template, False, O.R_Pixels);
                              declare
                                 Coded : constant Bytes := Finish (A.E);
                              begin
                                 Put_Value (W, RSIZE, Long_Long_Integer (Coded.Length));
                                 Align (W);
                                 Append (W.Output, Coded);
                              end;
                           else
                              Encode_Refinement (A, Item.Refined, Ref, DX, DY, O.R_Template, False, O.R_Pixels);
                           end if;
                        end;
                     end if;
                  end if;
                  Cur_S := Long_Long_Integer (Item.S) + Long_Long_Integer (After_Adjust (O, B));
                  First := False;
                  K := K + 1;
               end;
            end loop;
            if O.Huffman then
               Put_OOB (W, DS);
            else
               Encode_OOB (A, IADS);
            end if;
         end;
      end loop;
   end Encode_Text_Body;

   function Text_Region_Data
     (Width, Height : Long_Long_Integer;
      X, Y          : Long_Long_Integer;
      Region_Op     : Natural;
      O             : Text_Options;
      Symbols       : Image_Vectors.Vector;
      Instances     : Instance_Vectors.Vector;
      User          : Table_Vectors.Vector := Table_Vectors.Empty_Vector) return Bytes
   is
      Result : Bytes := Region_Info (Width, Height, X, Y, Region_Op);
      A      : constant Arith_Access := new Arith;
      W      : Bit_Writer;
   begin
      Put_U16 (Result, (if O.Huffman then 1 else 0) + (if O.Refine then 2 else 0) + Long_Long_Integer (O.Log_Strips) * 4
                        + Long_Long_Integer (O.Corner) * 16 + (if O.Transposed then 64 else 0)
                        + Long_Long_Integer (O.Op) * 128 + Long_Long_Integer (O.Default_Pixel) * 512
                        + Long_Long_Integer (O.DS_Offset) mod 32 * 1024 + Long_Long_Integer (O.R_Template) * 32768);
      if O.Huffman then
         Put_U16 (Result, Long_Long_Integer (O.FS_Sel + O.DS_Sel * 4 + O.DT_Sel * 16 + O.RDW_Sel * 64 + O.RDH_Sel * 256
                                              + O.RDX_Sel * 1024 + O.RDY_Sel * 4096 + O.RSIZE_Sel * 16384));
      end if;
      if O.Refine and then O.R_Template = 0 then
         Put_AT (Result, O.R_Pixels, 2);
      end if;
      Put_U32 (Result, Long_Long_Integer (Instances.Length));
      Start (A.all, Ceiling_Log2 (Natural (Symbols.Length)));
      if O.Huffman then
         Put_Symbol_Code_Table (W, Symbol_Lengths (O, Natural (Symbols.Length)));
         Encode_Text_Body (A.all, W, O, Symbols, Instances, User);
         Append (Result, W.Output);
      else
         Encode_Text_Body (A.all, W, O, Symbols, Instances, User);
         Append (Result, Finish (A.E));
      end if;
      return Result;
   end Text_Region_Data;

   function Render_Text
     (Width, Height : Natural;
      O             : Text_Options;
      Symbols       : Image_Vectors.Vector;
      Instances     : Instance_Vectors.Vector) return Image
   is
      Result : Image := Blank (Width, Height, O.Default_Pixel);
   begin
      for Item of Coding_Order (O, Instances) loop
         declare
            B    : constant Image := Instance_Bitmap (Symbols, Item);
            X    : Integer := (if O.Transposed then Item.T else Item.S);
            Y    : Integer := (if O.Transposed then Item.S else Item.T);
         begin
            if O.Corner in 2 | 3 then
               X := X - B.Width + 1;
            end if;
            if O.Corner in 0 | 2 then
               Y := Y - B.Height + 1;
            end if;
            Draw (Result, B, X, Y, O.Op);
         end;
      end loop;
      return Result;
   end Render_Text;

   ---------------------------------------------------------------------
   --  Symbol dictionaries (6.5, 7.4.2)

   function Symbol_Dictionary_Data
     (A       : in out Arith;
      O       : Dictionary_Options;
      Inputs  : Image_Vectors.Vector;
      Symbols : in out New_Symbol_Vectors.Vector;
      Export  : Bit_Vectors.Vector;
      User    : Table_Vectors.Vector := Table_Vectors.Empty_Vector) return Bytes
   is
      Result    : Bytes;
      W         : Bit_Writer;
      All_Syms  : Image_Vectors.Vector := Inputs;
      Total     : constant Natural := Natural (Inputs.Length) + Natural (Symbols.Length);
      Code_Len  : constant Natural :=
        (if O.Huffman then Natural'Max (Ceiling_Log2 (Total), 1) else Ceiling_Log2 (Total));
      Next_User : Positive := 1;
      DH, DW, BMSIZE, AGGINST : Table;
      K         : Positive := 1;
      Height    : Long_Long_Integer := 0;
      Exported  : Natural := 0;

      function Pick (Selection, User_Selection : Natural; Standard_Numbers : Jpeglib.Streams.Byte_Array)
                     return Table is
      begin
         if Selection = User_Selection then
            Next_User := Next_User + 1;
            return User (Next_User - 1);
         end if;
         return Standard (Positive (Standard_Numbers (Standard_Numbers'First + Selection)));
      end Pick;

      procedure Put_Int (Kind : Integer_Kind; T : Table; Value : Long_Long_Integer) is
      begin
         if O.Huffman then
            Put_Value (W, T, Value);
         else
            Encode_Integer (A, Kind, Value);
         end if;
      end Put_Int;

      Aggregate_Options : Text_Options;
   begin
      Aggregate_Options.Huffman := O.Huffman;
      Aggregate_Options.Refine := True;
      Aggregate_Options.Corner := 1;
      Aggregate_Options.R_Template := O.R_Template;
      Aggregate_Options.R_Pixels := O.R_Pixels;
      Aggregate_Options.RDW_Sel := 1;
      Aggregate_Options.RDH_Sel := 1;
      Aggregate_Options.RDX_Sel := 1;
      Aggregate_Options.RDY_Sel := 1;
      for Flag of Export loop
         Exported := Exported + Flag;
      end loop;
      Put_U16 (Result, (if O.Huffman then 1 else 0) + (if O.Ref_Agg then 2 else 0)
                        + Long_Long_Integer (O.DH_Sel * 4 + O.DW_Sel * 16 + O.BMSIZE_Sel * 64 + O.AGGINST_Sel * 128)
                        + (if O.Context_Used then 256 else 0) + (if O.Context_Retained then 512 else 0)
                        + Long_Long_Integer (O.Template * 1024 + O.R_Template * 4096));
      if not O.Huffman then
         Put_AT (Result, O.Pixels, (if O.Template = 0 then 4 else 1));
      end if;
      if O.Ref_Agg and then O.R_Template = 0 then
         Put_AT (Result, O.R_Pixels, 2);
      end if;
      Put_U32 (Result, Long_Long_Integer (Exported));
      Put_U32 (Result, Long_Long_Integer (Symbols.Length));
      if O.Huffman then
         DH := Pick (O.DH_Sel, 3, [4, 5, 0, 0]);
         DW := Pick (O.DW_Sel, 3, [2, 3, 0, 0]);
         BMSIZE := Pick (O.BMSIZE_Sel, 1, [1, 0]);
         AGGINST := Pick (O.AGGINST_Sel, 1, [1, 0]);
      end if;
      if O.Context_Used then
         A.Ints := [others => (0, 0)];
         Restart (A);
      else
         Start (A);
      end if;
      Set_Code_Length (A, Code_Len);
      while K <= Symbols.Last_Index loop
         declare
            Class_Height : constant Natural := Symbols (K).Bitmap.Height;
            Last         : Positive := K;
            Sym_Width    : Long_Long_Integer := 0;
            Collective   : Image_Vectors.Vector;
         begin
            while Last < Symbols.Last_Index and then Symbols (Last + 1).Bitmap.Height = Class_Height loop
               Last := Last + 1;
            end loop;
            Put_Int (IADH, DH, Long_Long_Integer (Class_Height) - Height);
            Height := Long_Long_Integer (Class_Height);
            for J in K .. Last loop
               declare
                  Item : New_Symbol := Symbols (J);
               begin
                  Put_Int (IADW, DW, Long_Long_Integer (Item.Bitmap.Width) - Sym_Width);
                  Sym_Width := Long_Long_Integer (Item.Bitmap.Width);
                  if not O.Ref_Agg then
                     if O.Huffman then
                        Collective.Append (Item.Bitmap);
                     else
                        Encode_Generic (A, Item.Bitmap, O.Template, False, O.Pixels);
                     end if;
                  elsif Item.Aggregate.Is_Empty then
                     Put_Int (IAAI, AGGINST, 1);
                     if O.Huffman then
                        Put_Bits (W, Long_Long_Integer (Item.Refine_ID), Code_Len);
                        Put_Value (W, Standard (15), Long_Long_Integer (Item.RDX));
                        Put_Value (W, Standard (15), Long_Long_Integer (Item.RDY));
                        Restart (A);
                        Encode_Refinement (A, Item.Bitmap, All_Syms (Item.Refine_ID), Item.RDX, Item.RDY,
                                           O.R_Template, False, O.R_Pixels);
                        declare
                           Coded : constant Bytes := Finish (A.E);
                        begin
                           Put_Value (W, Standard (1), Long_Long_Integer (Coded.Length));
                           Align (W);
                           Append (W.Output, Coded);
                        end;
                     else
                        Encode_ID (A, Item.Refine_ID);
                        Encode_Integer (A, IARDX, Long_Long_Integer (Item.RDX));
                        Encode_Integer (A, IARDY, Long_Long_Integer (Item.RDY));
                        Encode_Refinement (A, Item.Bitmap, All_Syms (Item.Refine_ID), Item.RDX, Item.RDY,
                                           O.R_Template, False, O.R_Pixels);
                     end if;
                  else
                     Put_Int (IAAI, AGGINST, Long_Long_Integer (Item.Aggregate.Length));
                     Item.Bitmap := Render_Text (Item.Bitmap.Width, Item.Bitmap.Height, Aggregate_Options, All_Syms,
                                                 Item.Aggregate);
                     Symbols.Replace_Element (J, Item);
                     Encode_Text_Body (A, W, Aggregate_Options, All_Syms, Item.Aggregate, Table_Vectors.Empty_Vector,
                                       Fixed_Code_Length => Code_Len);
                  end if;
                  All_Syms.Append (Item.Bitmap);
               end;
            end loop;
            if O.Huffman then
               Put_OOB (W, DW);
            else
               Encode_OOB (A, IADW);
            end if;
            if O.Huffman and then not O.Ref_Agg then
               declare
                  Total_Width : Natural := 0;
               begin
                  for B of Collective loop
                     Total_Width := Total_Width + B.Width;
                  end loop;
                  declare
                     Whole : Image := Blank (Total_Width, Class_Height);
                     X     : Natural := 0;
                  begin
                     for B of Collective loop
                        Draw (Whole, B, X, 0, 4);
                        X := X + B.Width;
                     end loop;
                     if O.MMR_Collective then
                        declare
                           Coded : constant Bytes := Encode_MMR (Whole);
                        begin
                           Put_Value (W, BMSIZE, Long_Long_Integer (Coded.Length));
                           Align (W);
                           Append (W.Output, Coded);
                        end;
                     else
                        Put_Value (W, BMSIZE, 0);
                        Align (W);
                        declare
                           Rows : constant Jpeglib.Streams.Byte_Array := Packed (Whole);
                        begin
                           for B of Rows loop
                              W.Output.Append (B);
                           end loop;
                        end;
                     end if;
                  end;
               end;
            end if;
            K := Last + 1;
         end;
      end loop;
      --  Export flags (6.5.10): runs of alternating flags, starting with 0.
      declare
         Flag  : Bit := 0;
         Index : Natural := Export.First_Index;
      begin
         while Index <= Export.Last_Index loop
            declare
               Count : Natural := 0;
            begin
               while Index + Count <= Export.Last_Index and then Export (Index + Count) = Flag loop
                  Count := Count + 1;
               end loop;
               Put_Int (IAEX, Standard (1), Long_Long_Integer (Count));
               Index := Index + Count;
               Flag := 1 - Flag;
            end;
         end loop;
      end;
      if O.Huffman then
         Append (Result, W.Output);
      else
         Append (Result, Finish (A.E));
      end if;
      return Result;
   end Symbol_Dictionary_Data;

   ---------------------------------------------------------------------
   --  Patterns and halftone regions (6.6, 6.7, 7.4.4, 7.4.5)

   function Pattern_Dictionary_Data
     (Patterns : Image_Vectors.Vector;
      MMR      : Boolean;
      Template : Natural := 0) return Bytes
   is
      Width  : constant Natural := Patterns.First_Element.Width;
      Height : constant Natural := Patterns.First_Element.Height;
      Whole  : Image := Blank (Width * Natural (Patterns.Length), Height);
      Result : Bytes;
   begin
      for K in Patterns.First_Index .. Patterns.Last_Index loop
         Draw (Whole, Patterns (K), K * Width, 0, 4);
      end loop;
      Put_U8 (Result, (if MMR then 1 else 0) + Long_Long_Integer (Template) * 2);
      Put_U8 (Result, Long_Long_Integer (Width));
      Put_U8 (Result, Long_Long_Integer (Height));
      Put_U32 (Result, Long_Long_Integer (Patterns.Length) - 1);
      if MMR then
         Append (Result, Encode_MMR (Whole));
      else
         declare
            A : constant Arith_Access := new Arith;
         begin
            Start (A.all);
            Encode_Generic (A.all, Whole, Template, False, [(-Width, 0), (-3, -1), (2, -2), (-2, -2)]);
            Append (Result, Finish (A.E));
         end;
      end if;
      return Result;
   end Pattern_Dictionary_Data;

   --  The top left corner of grid cell (M, N) (6.6.5.2).
   procedure Grid_Position (O : Halftone_Options; M, N : Natural; X, Y : out Long_Long_Integer) is
   begin
      X := Floor_Div (O.Grid_X + Long_Long_Integer (M) * O.Step_Y + Long_Long_Integer (N) * O.Step_X, 256);
      Y := Floor_Div (O.Grid_Y + Long_Long_Integer (M) * O.Step_X - Long_Long_Integer (N) * O.Step_Y, 256);
   end Grid_Position;

   function Halftone_Region_Data
     (Width, Height : Long_Long_Integer;
      X, Y          : Long_Long_Integer;
      Region_Op     : Natural;
      O             : Halftone_Options;
      Pattern_Count : Natural;
      Pattern_Width, Pattern_Height : Natural;
      Values        : Natural_Vectors.Vector) return Bytes
   is
      Result : Bytes := Region_Info (Width, Height, X, Y, Region_Op);
      GW     : constant Natural := Natural (O.Grid_Width);
      GH     : constant Natural := Natural (O.Grid_Height);
      Skip   : Image := Blank (GW, GH);
      Planes : constant Natural := Ceiling_Log2 (Pattern_Count);
      A      : constant Arith_Access := new Arith;
   begin
      Put_U8 (Result, (if O.MMR then 1 else 0) + Long_Long_Integer (O.Template) * 2 + (if O.Enable_Skip then 8 else 0)
                       + Long_Long_Integer (O.Op) * 16 + Long_Long_Integer (O.Default_Pixel) * 128);
      Put_U32 (Result, O.Grid_Width);
      Put_U32 (Result, O.Grid_Height);
      Put_U32 (Result, O.Grid_X);
      Put_U32 (Result, O.Grid_Y);
      Put_U16 (Result, O.Step_X);
      Put_U16 (Result, O.Step_Y);
      if O.Enable_Skip then
         for M in 0 .. GH - 1 loop
            for N in 0 .. GW - 1 loop
               declare
                  PX, PY : Long_Long_Integer;
               begin
                  Grid_Position (O, M, N, PX, PY);
                  if PX + Long_Long_Integer (Pattern_Width) <= 0 or else PX >= Width
                    or else PY + Long_Long_Integer (Pattern_Height) <= 0 or else PY >= Height
                  then
                     Set (Skip, N, M, 1);
                  end if;
               end;
            end loop;
         end loop;
      end if;
      Start (A.all);
      for J in reverse 0 .. Planes - 1 loop
         declare
            Plane : Image := Blank (GW, GH);
         begin
            for M in 0 .. GH - 1 loop
               for N in 0 .. GW - 1 loop
                  declare
                     V    : constant Natural := Values (M * GW + N);
                     Gray : constant Natural := V / 2 ** J mod 2;
                     Up   : constant Natural := V / 2 ** (J + 1) mod 2;
                  begin
                     if Get (Skip, N, M) = 0 then
                        Set (Plane, N, M, (if Gray /= Up then 1 else 0));
                     end if;
                  end;
               end loop;
            end loop;
            if O.MMR then
               Append (Result, Encode_MMR (Plane));
            else
               Encode_Generic (A.all, Plane, O.Template, False,
                               [((if O.Template <= 1 then 3 else 2), -1), (-3, -1), (2, -2), (-2, -2)],
                               O.Enable_Skip, Skip);
            end if;
         end;
      end loop;
      if not O.MMR then
         Append (Result, Finish (A.E));
      end if;
      return Result;
   end Halftone_Region_Data;

   function Render_Halftone
     (Width, Height : Natural;
      O             : Halftone_Options;
      Patterns      : Image_Vectors.Vector;
      Values        : Natural_Vectors.Vector) return Image
   is
      Result : Image := Blank (Width, Height, O.Default_Pixel);
      GW     : constant Natural := Natural (O.Grid_Width);
   begin
      for M in 0 .. Natural (O.Grid_Height) - 1 loop
         for N in 0 .. GW - 1 loop
            declare
               PX, PY : Long_Long_Integer;
            begin
               Grid_Position (O, M, N, PX, PY);
               Draw (Result, Patterns (Values (M * GW + N)), Integer (PX), Integer (PY), O.Op);
            end;
         end loop;
      end loop;
      return Result;
   end Render_Halftone;

   function File_Header (Sequential : Boolean; Pages : Natural) return Bytes is
      Result : Bytes;
   begin
      for B of Jpeglib.Streams.Byte_Array'[16#97#, 16#4A#, 16#42#, 16#32#, 16#0D#, 16#0A#, 16#1A#, 16#0A#] loop
         Result.Append (B);
      end loop;
      Put_U8 (Result, (if Sequential then 1 else 0) + (if Pages = 0 then 2 else 0));
      if Pages > 0 then
         Put_U32 (Result, Long_Long_Integer (Pages));
      end if;
      return Result;
   end File_Header;

end Jpeglib_Testing.JBIG2_Encoder;
