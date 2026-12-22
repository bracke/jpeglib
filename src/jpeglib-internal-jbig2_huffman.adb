with Jpeglib.Errors;

package body Jpeglib.Internal.JBIG2_Huffman is

   procedure Build (S : in out Support.Session; T : in out Table) is
      Next : Length_Starts := [others => 0];
   begin
      T.Count := [others => 0];
      T.First_Code := [others => 0];
      T.Max_Length := 0;
      T.Has_OOB := False;
      for Item of T.Lines loop
         if Item.Prefix_Length > Max_Code_Length or else Item.Range_Length > 32 then
            Support.Fail (S, Errors.Huffman_Invalid_Definition, "huffman.line_length", Long_Long_Integer
                            (Item.Prefix_Length));
         end if;
         if Item.Prefix_Length > 0 then
            T.Count (Item.Prefix_Length) := T.Count (Item.Prefix_Length) + 1;
            T.Max_Length := Natural'Max (T.Max_Length, Item.Prefix_Length);
         end if;
         if Item.Kind = Out_Of_Band then
            T.Has_OOB := True;
         end if;
      end loop;
      --  B.3: FIRSTCODE[L] = (FIRSTCODE[L - 1] + LENCOUNT[L - 1]) x 2, with
      --  LENCOUNT[0] = 0. The codes of length L are FIRSTCODE[L] onwards; they
      --  form a prefix code exactly when none passes 2^L - 1.
      for Length in 1 .. T.Max_Length loop
         T.First_Code (Length) :=
           (T.First_Code (Length - 1) + (if Length = 1 then 0 else T.Count (Length - 1))) * 2;
         if T.First_Code (Length) + T.Count (Length) > 2 ** Length then
            Support.Fail (S, Errors.Huffman_Invalid_Definition, "huffman.not_prefix_code", Long_Long_Integer (Length));
         end if;
      end loop;
      --  Order the lines by length, keeping the line order within a length.
      declare
         Position : Natural := 0;
      begin
         for Length in 1 .. T.Max_Length loop
            T.Start (Length) := Position;
            Next (Length) := Position;
            Position := Position + Natural (T.Count (Length));
         end loop;
         T.Order.Clear;
         T.Order.Set_Length (Ada.Containers.Count_Type (Position));
      end;
      for Index in T.Lines.First_Index .. T.Lines.Last_Index loop
         declare
            Length : constant Natural := T.Lines (Index).Prefix_Length;
         begin
            if Length > 0 then
               T.Order.Replace_Element (Next (Length), Index);
               Next (Length) := Next (Length) + 1;
            end if;
         end;
      end loop;
   end Build;

   type Standard_Line is record
      Prefix_Length : Natural;
      Range_Length  : Natural;
      Range_Low     : Long_Long_Integer;
      Kind          : Line_Kind;
   end record;

   type Standard_Lines is array (Positive range <>) of Standard_Line;

   N : constant Line_Kind := Normal;
   L : constant Line_Kind := Lower;
   U : constant Line_Kind := Upper;
   O : constant Line_Kind := Out_Of_Band;

   --  T.88 Tables B.1 to B.15: the normal lines in the order the tables list
   --  them, then the lower range, upper range and out-of-band lines; a range
   --  line a table omits has no entry (its prefix length would be 0).
   Table_B1 : aliased constant Standard_Lines :=
     [(1, 4, 0, N), (2, 8, 16, N), (3, 16, 272, N), (3, 32, 65_808, U)];
   Table_B2 : aliased constant Standard_Lines :=
     [(1, 0, 0, N), (2, 0, 1, N), (3, 0, 2, N), (4, 3, 3, N), (5, 6, 11, N), (6, 32, 75, U), (6, 0, 0, O)];
   Table_B3 : aliased constant Standard_Lines :=
     [(8, 8, -256, N), (1, 0, 0, N), (2, 0, 1, N), (3, 0, 2, N), (4, 3, 3, N), (5, 6, 11, N),
      (8, 32, -257, L), (7, 32, 75, U), (6, 0, 0, O)];
   Table_B4 : aliased constant Standard_Lines :=
     [(1, 0, 1, N), (2, 0, 2, N), (3, 0, 3, N), (4, 3, 4, N), (5, 6, 12, N), (5, 32, 76, U)];
   Table_B5 : aliased constant Standard_Lines :=
     [(7, 8, -255, N), (1, 0, 1, N), (2, 0, 2, N), (3, 0, 3, N), (4, 3, 4, N), (5, 6, 12, N),
      (7, 32, -256, L), (6, 32, 76, U)];
   Table_B6 : aliased constant Standard_Lines :=
     [(5, 10, -2048, N), (4, 9, -1024, N), (4, 8, -512, N), (4, 7, -256, N), (5, 6, -128, N), (5, 5, -64, N),
      (4, 5, -32, N), (2, 7, 0, N), (3, 7, 128, N), (3, 8, 256, N), (4, 9, 512, N), (4, 10, 1024, N),
      (6, 32, -2049, L), (6, 32, 2048, U)];
   Table_B7 : aliased constant Standard_Lines :=
     [(4, 9, -1024, N), (3, 8, -512, N), (4, 7, -256, N), (5, 6, -128, N), (5, 5, -64, N), (4, 5, -32, N),
      (4, 5, 0, N), (5, 5, 32, N), (5, 6, 64, N), (4, 7, 128, N), (3, 8, 256, N), (3, 9, 512, N),
      (3, 10, 1024, N), (5, 32, -1025, L), (5, 32, 2048, U)];
   Table_B8 : aliased constant Standard_Lines :=
     [(8, 3, -15, N), (9, 1, -7, N), (8, 1, -5, N), (9, 0, -3, N), (7, 0, -2, N), (4, 0, -1, N), (2, 1, 0, N),
      (5, 0, 2, N), (6, 0, 3, N), (3, 4, 4, N), (6, 1, 20, N), (4, 4, 22, N), (4, 5, 38, N), (5, 6, 70, N),
      (5, 7, 134, N), (6, 7, 262, N), (7, 8, 390, N), (6, 10, 646, N), (9, 32, -16, L), (9, 32, 1670, U),
      (2, 0, 0, O)];
   Table_B9 : aliased constant Standard_Lines :=
     [(8, 4, -31, N), (9, 2, -15, N), (8, 2, -11, N), (9, 1, -7, N), (7, 1, -5, N), (4, 1, -3, N),
      (3, 1, -1, N), (3, 1, 1, N), (5, 1, 3, N), (6, 1, 5, N), (3, 5, 7, N), (6, 2, 39, N), (4, 5, 43, N),
      (4, 6, 75, N), (5, 7, 139, N), (5, 8, 267, N), (6, 8, 523, N), (7, 9, 779, N), (6, 11, 1291, N),
      (9, 32, -32, L), (9, 32, 3339, U), (2, 0, 0, O)];
   Table_B10 : aliased constant Standard_Lines :=
     [(7, 4, -21, N), (8, 0, -5, N), (7, 0, -4, N), (5, 0, -3, N), (2, 2, -2, N), (5, 0, 2, N), (6, 0, 3, N),
      (7, 0, 4, N), (8, 0, 5, N), (2, 6, 6, N), (5, 5, 70, N), (6, 5, 102, N), (6, 6, 134, N), (6, 7, 198, N),
      (6, 8, 326, N), (6, 9, 582, N), (6, 10, 1094, N), (7, 11, 2118, N), (8, 32, -22, L), (8, 32, 4166, U),
      (2, 0, 0, O)];
   Table_B11 : aliased constant Standard_Lines :=
     [(1, 0, 1, N), (2, 1, 2, N), (4, 0, 4, N), (4, 1, 5, N), (5, 1, 7, N), (5, 2, 9, N), (6, 2, 13, N),
      (7, 2, 17, N), (7, 3, 21, N), (7, 4, 29, N), (7, 5, 45, N), (7, 6, 77, N), (7, 32, 141, U)];
   Table_B12 : aliased constant Standard_Lines :=
     [(1, 0, 1, N), (2, 0, 2, N), (3, 1, 3, N), (5, 0, 5, N), (5, 1, 6, N), (6, 1, 8, N), (7, 0, 10, N),
      (7, 1, 11, N), (7, 2, 13, N), (7, 3, 17, N), (7, 4, 25, N), (8, 5, 41, N), (8, 32, 73, U)];
   Table_B13 : aliased constant Standard_Lines :=
     [(1, 0, 1, N), (3, 0, 2, N), (4, 0, 3, N), (5, 0, 4, N), (4, 1, 5, N), (3, 3, 7, N), (6, 1, 15, N),
      (6, 2, 17, N), (6, 3, 21, N), (6, 4, 29, N), (6, 5, 45, N), (7, 6, 77, N), (7, 32, 141, U)];
   Table_B14 : aliased constant Standard_Lines :=
     [(3, 0, -2, N), (3, 0, -1, N), (1, 0, 0, N), (3, 0, 1, N), (3, 0, 2, N)];
   Table_B15 : aliased constant Standard_Lines :=
     [(7, 4, -24, N), (6, 2, -8, N), (5, 1, -4, N), (4, 0, -2, N), (3, 0, -1, N), (1, 0, 0, N), (3, 0, 1, N),
      (4, 0, 2, N), (5, 1, 3, N), (6, 2, 5, N), (7, 4, 9, N), (7, 32, -25, L), (7, 32, 25, U)];

   type Standard_Access is access constant Standard_Lines;

   Standards : constant array (Standard_Index) of Standard_Access :=
     [Table_B1'Access, Table_B2'Access, Table_B3'Access, Table_B4'Access, Table_B5'Access, Table_B6'Access,
      Table_B7'Access, Table_B8'Access, Table_B9'Access, Table_B10'Access, Table_B11'Access, Table_B12'Access,
      Table_B13'Access, Table_B14'Access, Table_B15'Access];

   function Standard (S : in out Support.Session; Index : Standard_Index) return Table is
      Result : Table;
   begin
      for Item of Standards (Index).all loop
         Result.Lines.Append (Line'(Item.Prefix_Length, Item.Range_Length, Item.Range_Low, Item.Kind));
      end loop;
      Build (S, Result);
      return Result;
   end Standard;

   procedure Read_Table_Segment (S : in out Support.Session; R : in out Support.Reader; T : out Table) is
      Flags      : constant Long_Long_Integer := Support.Read_U8 (S, R);
      Has_OOB    : constant Boolean := Flags mod 2 = 1;
      Prefix_Bits : constant Natural := Natural (Flags / 2 mod 8) + 1;
      Range_Bits : constant Natural := Natural (Flags / 16 mod 8) + 1;
      Low        : constant Long_Long_Integer := Support.Read_S32 (S, R);
      High       : constant Long_Long_Integer := Support.Read_S32 (S, R);
      Current    : Long_Long_Integer := Low;
      Limit      : constant Natural := Support.Options_Of (S).Max_Table_Lines;
   begin
      if Flags >= 128 then
         Support.Fail (S, Errors.Huffman_Invalid_Definition, "table.reserved_flag");
      end if;
      T.Lines.Clear;
      loop
         if Natural (T.Lines.Length) >= Limit then
            Support.Fail (S, Errors.Metadata_Limit_Exceeded, "limit.table_lines", Long_Long_Integer (Limit));
         end if;
         declare
            Prefix : constant Natural := Natural (Support.Read_Bits (S, R, Prefix_Bits));
            Length : constant Natural := Natural (Support.Read_Bits (S, R, Range_Bits));
         begin
            if Length > 32 then
               Support.Fail (S, Errors.Huffman_Invalid_Definition, "table.range_length", Long_Long_Integer (Length));
            end if;
            T.Lines.Append (Line'(Prefix, Length, Current, Normal));
            Current := Current + 2 ** Length;
         end;
         Support.Tick (S);
         exit when Current >= High;
      end loop;
      T.Lines.Append (Line'(Natural (Support.Read_Bits (S, R, Prefix_Bits)), 32, Low - 1, Lower));
      T.Lines.Append (Line'(Natural (Support.Read_Bits (S, R, Prefix_Bits)), 32, High, Upper));
      if Has_OOB then
         T.Lines.Append (Line'(Natural (Support.Read_Bits (S, R, Prefix_Bits)), 0, 0, Out_Of_Band));
      end if;
      Build (S, T);
      T.Has_OOB := Has_OOB;
   end Read_Table_Segment;

   function Decode (S : in out Support.Session; R : in out Support.Reader; T : Table) return Value is
      Code : Long_Long_Integer := 0;
   begin
      --  One tick per prefix bit and per (part) byte of range bits: at
      --  most eight bits of input per tick.
      for Length in 1 .. T.Max_Length loop
         Support.Tick (S);
         Code := Code * 2 + Support.Read_Bits (S, R, 1);
         if T.Count (Length) > 0 and then Code - T.First_Code (Length) in 0 .. T.Count (Length) - 1 then
            declare
               Item   : constant Line :=
                 T.Lines (T.Order (T.Start (Length) + Natural (Code - T.First_Code (Length))));
               Offset : Long_Long_Integer;
            begin
               for K in 1 .. (Item.Range_Length + 7) / 8 loop
                  Support.Tick (S);
               end loop;
               Offset := Support.Read_Bits (S, R, Item.Range_Length);
               case Item.Kind is
                  when Out_Of_Band =>
                     return (OOB => True, Value => 0);
                  when Lower =>
                     return (OOB => False, Value => Item.Range_Low - Offset);
                  when Normal | Upper =>
                     return (OOB => False, Value => Item.Range_Low + Offset);
               end case;
            end;
         end if;
      end loop;
      Support.Fail (S, Errors.Huffman_Invalid_Definition, "huffman.invalid_code", Code);
   end Decode;

   function Decode_Number (S : in out Support.Session; R : in out Support.Reader; T : Table) return Long_Long_Integer is
      Result : constant Value := Decode (S, R, T);
   begin
      if Result.OOB then
         Support.Fail (S, Errors.Huffman_Invalid_Definition, "huffman.unexpected_oob");
      end if;
      return Result.Value;
   end Decode_Number;

   procedure Read_Symbol_Code_Table
     (S       : in out Support.Session;
      R       : in out Support.Reader;
      Symbols : Natural;
      T       : out Table)
   is
      Runs     : Table;
      Lengths  : Index_Vectors.Vector;
   begin
      for Code in 0 .. 34 loop
         Runs.Lines.Append (Line'(Natural (Support.Read_Bits (S, R, 4)), 0, Long_Long_Integer (Code), Normal));
      end loop;
      Build (S, Runs);
      Lengths.Reserve_Capacity (Ada.Containers.Count_Type (Symbols));
      while Natural (Lengths.Length) < Symbols loop
         declare
            Run_Code : constant Natural := Natural (Decode_Number (S, R, Runs));
            Repeat   : Natural := 1;
            Length   : Natural := 0;
         begin
            case Run_Code is
               when 0 .. 31 =>
                  Length := Run_Code;
               when 32 =>
                  if Lengths.Is_Empty then
                     Support.Fail (S, Errors.Huffman_Invalid_Definition, "symbol_codes.repeat_first");
                  end if;
                  Length := Lengths.Last_Element;
                  Repeat := 3 + Natural (Support.Read_Bits (S, R, 2));
               when 33 =>
                  Repeat := 3 + Natural (Support.Read_Bits (S, R, 3));
               when 34 =>
                  Repeat := 11 + Natural (Support.Read_Bits (S, R, 7));
               when others =>
                  Support.Fail (S, Errors.Huffman_Invalid_Definition, "symbol_codes.run_code");
            end case;
            if Repeat > Symbols - Natural (Lengths.Length) then
               Support.Fail (S, Errors.Huffman_Invalid_Definition, "symbol_codes.too_many");
            end if;
            for K in 1 .. Repeat loop
               Lengths.Append (Length);
            end loop;
         end;
      end loop;
      Support.Align (R);
      T.Lines.Clear;
      T.Lines.Reserve_Capacity (Ada.Containers.Count_Type (Symbols));
      for Index in 0 .. Symbols - 1 loop
         T.Lines.Append (Line'(Lengths (Index), 0, Long_Long_Integer (Index), Normal));
      end loop;
      Build (S, T);
   end Read_Symbol_Code_Table;

end Jpeglib.Internal.JBIG2_Huffman;
