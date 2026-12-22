with Ada.Containers.Vectors;
with Interfaces;
with Jpeglib.Errors;

package body Jpeglib.Internal.JBIG2_MMR is

   use type Interfaces.Unsigned_32;

   Peek_Bits : constant := 13;

   type Entry_Kind is (Invalid, Run, Pass, Horizontal, Vertical, Extension, End_Of_Line);

   type Code_Entry is record
      Kind   : Entry_Kind := Invalid;
      Length : Natural range 0 .. Peek_Bits := 0;
      Value  : Integer := 0;   --  the run length, or the vertical offset
   end record;

   type Lookup is array (0 .. 2 ** Peek_Bits - 1) of Code_Entry;

   White_Table : Lookup;
   Black_Table : Lookup;
   Mode_Table  : Lookup;

   --  ITU-T T.4 Table 2 (terminating codes 0 .. 63), Table 3a (make-up codes
   --  64 .. 1728) and Table 3b (make-up codes 1792 .. 2560, both colours).
   White_Terminating : constant String :=
     "00110101 000111 0111 1000 1011 1100 1110 1111 10011 10100 00111 01000 001000 000011 110100 110101 " &
     "101010 101011 0100111 0001100 0001000 0010111 0000011 0000100 0101000 0101011 0010011 0100100 " &
     "0011000 00000010 00000011 00011010 00011011 00010010 00010011 00010100 00010101 00010110 00010111 " &
     "00101000 00101001 00101010 00101011 00101100 00101101 00000100 00000101 00001010 00001011 01010010 " &
     "01010011 01010100 01010101 00100100 00100101 01011000 01011001 01011010 01011011 01001010 01001011 " &
     "00110010 00110011 00110100 ";
   Black_Terminating : constant String :=
     "0000110111 010 11 10 011 0011 0010 00011 000101 000100 0000100 0000101 0000111 00000100 00000111 " &
     "000011000 0000010111 0000011000 0000001000 00001100111 00001101000 00001101100 00000110111 " &
     "00000101000 00000010111 00000011000 000011001010 000011001011 000011001100 000011001101 000001101000 " &
     "000001101001 000001101010 000001101011 000011010010 000011010011 000011010100 000011010101 " &
     "000011010110 000011010111 000001101100 000001101101 000011011010 000011011011 000001010100 " &
     "000001010101 000001010110 000001010111 000001100100 000001100101 000001010010 000001010011 " &
     "000000100100 000000110111 000000111000 000000100111 000000101000 000001011000 000001011001 " &
     "000000101011 000000101100 000001011010 000001100110 000001100111 ";
   White_Makeup : constant String :=
     "11011 10010 010111 0110111 00110110 00110111 01100100 01100101 01101000 01100111 011001100 011001101 " &
     "011010010 011010011 011010100 011010101 011010110 011010111 011011000 011011001 011011010 011011011 " &
     "010011000 010011001 010011010 011000 010011011 ";
   Black_Makeup : constant String :=
     "0000001111 000011001000 000011001001 000001011011 000000110011 000000110100 000000110101 " &
     "0000001101100 0000001101101 0000001001010 0000001001011 0000001001100 0000001001101 0000001110010 " &
     "0000001110011 0000001110100 0000001110101 0000001110110 0000001110111 0000001010010 0000001010011 " &
     "0000001010100 0000001010101 0000001011010 0000001011011 0000001100100 0000001100101 ";
   Extended_Makeup : constant String :=
     "00000001000 00000001100 00000001101 000000010010 000000010011 000000010100 000000010101 " &
     "000000010110 000000010111 000000011100 000000011101 000000011110 000000011111 ";

   procedure Enter (Table : in out Lookup; Code : String; Item : Code_Entry) is
      Value : Natural := 0;
      Fill  : Code_Entry := Item;
   begin
      for C of Code loop
         Value := Value * 2 + (if C = '1' then 1 else 0);
      end loop;
      Fill.Length := Code'Length;
      for Low in 0 .. 2 ** (Peek_Bits - Code'Length) - 1 loop
         Table (Value * 2 ** (Peek_Bits - Code'Length) + Low) := Fill;
      end loop;
   end Enter;

   --  Enters the space-separated codes of List with runs First, First + Step, ...
   procedure Enter_List (Table : in out Lookup; List : String; First, Step : Natural) is
      Start : Positive := List'First;
      Run_Length : Natural := First;
   begin
      for Index in List'Range loop
         if List (Index) = ' ' then
            Enter (Table, List (Start .. Index - 1), (Kind => Run, Length => 0, Value => Run_Length));
            Run_Length := Run_Length + Step;
            Start := Index + 1;
         end if;
      end loop;
   end Enter_List;

   --  The next Peek_Bits bits (0 past the end) and how many of them exist.
   procedure Peek (R : Support.Reader; Value : out Natural; Available : out Natural) is
      Window : Interfaces.Unsigned_32 := 0;
   begin
      for K in 0 .. 2 loop
         Window := Interfaces.Shift_Left (Window, 8);
         if R.Next + K <= R.Last then
            Window := Window or Interfaces.Unsigned_32 (R.Data (R.Next + K));
         end if;
      end loop;
      Value := Natural (Interfaces.Shift_Right (Window, 24 - Peek_Bits - R.Bits) and (2 ** Peek_Bits - 1));
      if R.Next > R.Last then
         Available := 0;
      else
         Available := (R.Last - R.Next + 1) * 8 - R.Bits;
      end if;
   end Peek;

   procedure Consume (S : in out Support.Session; R : in out Support.Reader; Count : Natural) is
      Position : constant Natural := R.Bits + Count;
   begin
      if R.Next > R.Last or else (R.Last - R.Next + 1) * 8 - R.Bits < Count then
         Support.Fail (S, Errors.Source_Unexpected_EOI, "mmr.truncated", Long_Long_Integer (R.Next));
      end if;
      R.Next := R.Next + Position / 8;
      R.Bits := Position mod 8;
   end Consume;

   function Read_Run (S : in out Support.Session; R : in out Support.Reader; Black : Boolean; Width : Natural)
                      return Natural
   is
      Total : Natural := 0;
   begin
      loop
         declare
            Value, Available : Natural;
            Item : Code_Entry;
         begin
            Peek (R, Value, Available);
            Item := (if Black then Black_Table (Value) else White_Table (Value));
            if Item.Kind /= Run then
               Support.Fail (S, Errors.Entropy_Invalid_Category, "mmr.invalid_run_code", Long_Long_Integer (R.Next));
            end if;
            Consume (S, R, Item.Length);
            Support.Tick (S);
            if Item.Value > Width - Total then
               Support.Fail (S, Errors.Entropy_Invalid_Category, "mmr.run_past_row", Long_Long_Integer (R.Next));
            end if;
            Total := Total + Item.Value;
            exit when Item.Value < 64;
         end;
      end loop;
      return Total;
   end Read_Run;

   procedure Fill_Black (B : Support.Bitmap; Y : Natural; From, To : Natural) is
   begin
      for X in From .. To - 1 loop
         Support.Set (B, X, Y, 1);
      end loop;
   end Fill_Black;

   package Change_Vectors is new Ada.Containers.Vectors (Natural, Natural);

   procedure Decode (S : in out Support.Session; R : in out Support.Reader; Result : Support.Bitmap) is
      Width     : constant Natural := Result.Width;
      Reference : Change_Vectors.Vector;
      Coding    : Change_Vectors.Vector;
      Ended     : Boolean := False;
      Bytes     : constant Long_Long_Integer := 2 * (Long_Long_Integer (Width) + 4) * 4;

      procedure Add_Sentinels (V : in out Change_Vectors.Vector) is
      begin
         for K in 1 .. 3 loop
            V.Append (Width);
         end loop;
      end Add_Sentinels;
   begin
      Support.Align (R);
      if Width = 0 or else Result.Height = 0 then
         return;
      end if;
      Support.Reserve (S, Bytes);
      Reference.Reserve_Capacity (Ada.Containers.Count_Type (Width + 4));
      Coding.Reserve_Capacity (Ada.Containers.Count_Type (Width + 4));
      Add_Sentinels (Reference);
      for Y in 0 .. Result.Height - 1 loop
         Support.Poll (S);
         declare
            A0    : Integer := -1;
            Black : Boolean := False;
            I     : Natural := 0;   --  the reference change b1 was last found at
         begin
            Coding.Clear;
            while A0 < Width loop
               declare
                  Value, Available : Natural;
                  Item  : Code_Entry;
                  Start : constant Natural := Natural'Max (A0, 0);
                  B1, B2 : Natural;
                  Parity : constant Natural := (if Black then 1 else 0);
               begin
                  --  b1: the first change on the reference line right of a0
                  --  to the colour opposite a0's: changes to black have even
                  --  indices, changes to white odd ones.
                  while I > 0 and then Reference (I - 1) > A0 loop
                     I := I - 1;
                  end loop;
                  while not (Reference (I) > A0 and then I mod 2 = Parity) loop
                     I := I + 1;
                  end loop;
                  B1 := Reference (I);
                  B2 := Reference (I + 1);
                  Peek (R, Value, Available);
                  Item := Mode_Table (Value);
                  if Item.Kind = End_Of_Line and then A0 = -1 then
                     --  EOFB: the rest of the bitmap is 0.
                     Consume (S, R, Item.Length);
                     Peek (R, Value, Available);
                     if Mode_Table (Value).Kind = End_Of_Line then
                        Consume (S, R, Mode_Table (Value).Length);
                     end if;
                     Ended := True;
                     exit;
                  end if;
                  Support.Tick (S);
                  case Item.Kind is
                     when Pass =>
                        Consume (S, R, Item.Length);
                        if Black then
                           Fill_Black (Result, Y, Start, B2);
                        end if;
                        A0 := B2;
                     when Horizontal =>
                        Consume (S, R, Item.Length);
                        declare
                           Run_1 : constant Natural := Read_Run (S, R, Black, Width - Start);
                           A1    : constant Natural := Start + Run_1;
                           Run_2 : constant Natural := Read_Run (S, R, not Black, Width - A1);
                           A2    : constant Natural := A1 + Run_2;
                        begin
                           Fill_Black (Result, Y, (if Black then Start else A1), (if Black then A1 else A2));
                           Coding.Append (A1);
                           Coding.Append (A2);
                           A0 := A2;
                        end;
                     when Vertical =>
                        Consume (S, R, Item.Length);
                        declare
                           A1 : constant Integer := B1 + Item.Value;
                        begin
                           if A1 < Start or else A1 > Width then
                              Support.Fail (S, Errors.Entropy_Invalid_Category, "mmr.vertical_past_row",
                                            Long_Long_Integer (A1));
                           end if;
                           if Black then
                              Fill_Black (Result, Y, Start, A1);
                           end if;
                           Coding.Append (A1);
                           Black := not Black;
                           A0 := A1;
                        end;
                     when Extension =>
                        Support.Fail (S, Errors.Unsupported_Feature, "mmr.extension", Long_Long_Integer (R.Next));
                     when End_Of_Line | Run | Invalid =>
                        Support.Fail (S, Errors.Entropy_Invalid_Category, "mmr.invalid_mode_code",
                                      Long_Long_Integer (R.Next));
                  end case;
               end;
            end loop;
            exit when Ended;
            Reference.Clear;
            for Change of Coding loop
               Reference.Append (Change);
            end loop;
            Add_Sentinels (Reference);
         end;
      end loop;
      if not Ended then
         --  An EOFB after the last row is consumed when present.
         declare
            Value, Available : Natural;
         begin
            Peek (R, Value, Available);
            if Available >= 24 and then Mode_Table (Value).Kind = End_Of_Line then
               Consume (S, R, 12);
               Peek (R, Value, Available);
               if Mode_Table (Value).Kind = End_Of_Line then
                  Consume (S, R, 12);
               end if;
            end if;
         end;
      end if;
      Support.Align (R);
      Support.Unreserve (S, Bytes);
   end Decode;

begin
   Enter_List (White_Table, White_Terminating, 0, 1);
   Enter_List (White_Table, White_Makeup, 64, 64);
   Enter_List (White_Table, Extended_Makeup, 1792, 64);
   Enter_List (Black_Table, Black_Terminating, 0, 1);
   Enter_List (Black_Table, Black_Makeup, 64, 64);
   Enter_List (Black_Table, Extended_Makeup, 1792, 64);
   Enter (Mode_Table, "0001", (Kind => Pass, Length => 0, Value => 0));
   Enter (Mode_Table, "001", (Kind => Horizontal, Length => 0, Value => 0));
   Enter (Mode_Table, "1", (Kind => Vertical, Length => 0, Value => 0));
   Enter (Mode_Table, "011", (Kind => Vertical, Length => 0, Value => 1));
   Enter (Mode_Table, "000011", (Kind => Vertical, Length => 0, Value => 2));
   Enter (Mode_Table, "0000011", (Kind => Vertical, Length => 0, Value => 3));
   Enter (Mode_Table, "010", (Kind => Vertical, Length => 0, Value => -1));
   Enter (Mode_Table, "000010", (Kind => Vertical, Length => 0, Value => -2));
   Enter (Mode_Table, "0000010", (Kind => Vertical, Length => 0, Value => -3));
   Enter (Mode_Table, "0000001", (Kind => Extension, Length => 0, Value => 0));
   Enter (Mode_Table, "000000000001", (Kind => End_Of_Line, Length => 0, Value => 0));
end Jpeglib.Internal.JBIG2_MMR;
