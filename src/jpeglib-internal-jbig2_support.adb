with Ada.Unchecked_Deallocation;
with Interfaces;
with Jpeglib.Decoding;

package body Jpeglib.Internal.JBIG2_Support is

   use type Interfaces.Unsigned_8;
   use type Streams.Byte_Array_Access;
   use type Decoding.Continue_Function;
   use type Errors.Error_Code;

   procedure Free is new Ada.Unchecked_Deallocation (Streams.Byte_Array, Streams.Byte_Array_Access);

   Poll_Interval : constant := 2_048;

   procedure Start (S : in out Session; Opts : JBIG2.Options) is
   begin
      S.Opts := Opts;
      S.Error := Errors.Make (Errors.No_Error);
      S.Working := 0;
      S.Operations := 0;
      S.Ticks := 0;
      S.Symbols := 0;
   end Start;

   function Options_Of (S : Session) return JBIG2.Options is (S.Opts);

   function Error_Of (S : Session) return Errors.Error is (S.Error);

   procedure Set_Error
     (S          : in out Session;
      Code       : Errors.Error_Code;
      Identifier : String;
      Detail     : Long_Long_Integer)
   is
      Name  : constant String := "jbig2." & Identifier;
      Limit : constant Natural := Natural'Min (Name'Length, Errors.Identifiers.Max_Length);
   begin
      if S.Error.Code = Errors.No_Error then
         S.Error := Errors.Make (Code);
         S.Error.Identifier := Errors.Identifiers.To_Bounded_String (Name (Name'First .. Name'First + Limit - 1));
         S.Error.Context.Detail := Detail;
      end if;
   end Set_Error;

   procedure Fail
     (S          : in out Session;
      Code       : Errors.Error_Code;
      Identifier : String;
      Detail     : Long_Long_Integer := 0) is
   begin
      Set_Error (S, Code, Identifier, Detail);
      raise Decode_Failure;
   end Fail;

   procedure Record_Internal (S : in out Session; Identifier : String) is
   begin
      Set_Error (S, Errors.Internal_Invariant_Failed, Identifier, 0);
   end Record_Internal;

   procedure Poll (S : in out Session) is
   begin
      S.Ticks := 0;
      if S.Opts.Continue /= null and then not S.Opts.Continue.all then
         Fail (S, Errors.Operation_Cancelled, "cancelled");
      end if;
   end Poll;

   procedure Tick (S : in out Session) is
   begin
      S.Ticks := S.Ticks + 1;
      if S.Ticks >= Poll_Interval then
         Poll (S);
      end if;
   end Tick;

   procedure Charge (S : in out Session; Count : Long_Long_Integer) is
   begin
      if Count > S.Opts.Max_Pixel_Operations - S.Operations then
         Fail (S, Errors.Output_Limit_Exceeded, "limit.pixel_operations", Count);
      end if;
      S.Operations := S.Operations + Count;
   end Charge;

   procedure Reserve (S : in out Session; Bytes : Long_Long_Integer) is
   begin
      if Bytes < 0 or else Bytes > Long_Long_Integer (S.Opts.Max_Working_Bytes) - S.Working then
         Fail (S, Errors.Output_Limit_Exceeded, "limit.working_bytes", Bytes);
      end if;
      S.Working := S.Working + Bytes;
   end Reserve;

   procedure Unreserve (S : in out Session; Bytes : Long_Long_Integer) is
   begin
      S.Working := Long_Long_Integer'Max (0, S.Working - Bytes);
   end Unreserve;

   procedure Count_Symbols (S : in out Session; Count : Long_Long_Integer) is
   begin
      if Count > Long_Long_Integer (S.Opts.Max_Symbols) - S.Symbols then
         Fail (S, Errors.Metadata_Limit_Exceeded, "limit.symbols", Count);
      end if;
      S.Symbols := S.Symbols + Count;
   end Count_Symbols;

   procedure Check_Region (S : in out Session; Width, Height : Long_Long_Integer; What : String) is
   begin
      if Width < 0 or else Height < 0 then
         Fail (S, Errors.Frame_Invalid_Definition, What & ".size", Width);
      elsif Width > Max_Dimension or else Height > Max_Dimension then
         Fail (S, Errors.Pixel_Count_Exceeded, "limit.dimension", Long_Long_Integer'Max (Width, Height));
      elsif Width * Height > Long_Long_Integer (S.Opts.Max_Region_Pixels) then
         Fail (S, Errors.Pixel_Count_Exceeded, "limit.region_pixels", Width * Height);
      end if;
   end Check_Region;

   function Allocate
     (S      : in out Session;
      Width  : Long_Long_Integer;
      Height : Long_Long_Integer;
      Value  : Bit) return Bitmap
   is
      Stride : constant Long_Long_Integer := (Width + 7) / 8;
      Bytes  : constant Long_Long_Integer := Stride * Height;
      Result : Bitmap;
   begin
      if Bytes > Long_Long_Integer (Natural'Last) then
         Fail (S, Errors.Pixel_Count_Exceeded, "limit.bitmap_bytes", Bytes);
      end if;
      Result.Width := Natural (Width);
      Result.Height := Natural (Height);
      Result.Stride := Natural (Stride);
      if Bytes = 0 then
         return Result;
      end if;
      Reserve (S, Bytes);
      Result.Data := new Streams.Byte_Array (1 .. Natural (Bytes));
      S.Store.Append (Result.Data);
      Result.Slot := S.Store.Last_Index;
      Fill (Result, Value);
      return Result;
   end Allocate;

   function New_Bitmap
     (S      : in out Session;
      Width  : Long_Long_Integer;
      Height : Long_Long_Integer;
      Value  : Bit := 0) return Bitmap is
   begin
      Check_Region (S, Width, Height, "bitmap");
      return Allocate (S, Width, Height, Value);
   end New_Bitmap;

   function New_Page (S : in out Session; Width, Height : Long_Long_Integer; Value : Bit) return Bitmap is
   begin
      if Width < 0 or else Height < 0 then
         Fail (S, Errors.Frame_Invalid_Definition, "page.size", Width);
      elsif Width > Max_Dimension or else Height > Max_Dimension then
         Fail (S, Errors.Pixel_Count_Exceeded, "limit.dimension", Long_Long_Integer'Max (Width, Height));
      elsif Width * Height > Long_Long_Integer (S.Opts.Max_Page_Pixels) then
         Fail (S, Errors.Pixel_Count_Exceeded, "limit.page_pixels", Width * Height);
      end if;
      return Allocate (S, Width, Height, Value);
   end New_Page;

   procedure Release (S : in out Session; B : in out Bitmap) is
   begin
      if B.Data /= null then
         Unreserve (S, Long_Long_Integer (B.Data'Length));
         if B.Slot in S.Store.First_Index .. S.Store.Last_Index and then S.Store (B.Slot) = B.Data then
            declare
               Item : Streams.Byte_Array_Access := S.Store (B.Slot);
            begin
               Free (Item);
               S.Store.Replace_Element (B.Slot, null);
            end;
         end if;
      end if;
      B := (others => <>);
   end Release;

   function Get (B : Bitmap; X, Y : Integer) return Bit is
   begin
      if X < 0 or else Y < 0 or else X >= B.Width or else Y >= B.Height then
         return 0;
      end if;
      return Bit (Interfaces.Shift_Right
                    (Interfaces.Unsigned_8 (B.Data (Y * B.Stride + X / 8 + 1)), 7 - X mod 8) and 1);
   end Get;

   procedure Set (B : Bitmap; X, Y : Natural; Value : Bit) is
      Index : constant Positive := Y * B.Stride + X / 8 + 1;
      Mask  : constant Interfaces.Unsigned_8 := Interfaces.Shift_Left (1, 7 - X mod 8);
   begin
      if Value = 1 then
         B.Data (Index) := Byte (Interfaces.Unsigned_8 (B.Data (Index)) or Mask);
      else
         B.Data (Index) := Byte (Interfaces.Unsigned_8 (B.Data (Index)) and not Mask);
      end if;
   end Set;

   procedure Fill (B : Bitmap; Value : Bit) is
      Pad : constant Natural := B.Stride * 8 - B.Width;
      Last_Byte : constant Byte :=
        (if Value = 0 then 0 else Byte (Interfaces.Shift_Left (Interfaces.Unsigned_8'(16#FF#), Pad)));
   begin
      if B.Data = null then
         return;
      end if;
      for Row in 0 .. B.Height - 1 loop
         for K in 1 .. B.Stride loop
            B.Data (Row * B.Stride + K) := (if Value = 0 then 0 else 16#FF#);
         end loop;
         B.Data (Row * B.Stride + B.Stride) := Last_Byte;
      end loop;
   end Fill;

   function Combine (Old, New_Value : Bit; Op : Combination_Operator) return Bit is
     (case Op is
         when Op_Or      => (if Old = 1 or else New_Value = 1 then 1 else 0),
         when Op_And     => (if Old = 1 and then New_Value = 1 then 1 else 0),
         when Op_Xor     => (if Old /= New_Value then 1 else 0),
         when Op_Xnor    => (if Old = New_Value then 1 else 0),
         when Op_Replace => New_Value)
   with Inline;

   procedure Compose
     (S   : in out Session;
      Dst : Bitmap;
      Src : Bitmap;
      X   : Long_Long_Integer;
      Y   : Long_Long_Integer;
      Op  : Combination_Operator)
   is
      --  The part of Src that falls in Dst: Src columns First_X .. Last_X,
      --  rows First_Y .. Last_Y.
      First_X : constant Long_Long_Integer := Long_Long_Integer'Max (0, -X);
      First_Y : constant Long_Long_Integer := Long_Long_Integer'Max (0, -Y);
      Last_X  : constant Long_Long_Integer :=
        Long_Long_Integer'Min (Long_Long_Integer (Src.Width) - 1, Long_Long_Integer (Dst.Width) - 1 - X);
      Last_Y  : constant Long_Long_Integer :=
        Long_Long_Integer'Min (Long_Long_Integer (Src.Height) - 1, Long_Long_Integer (Dst.Height) - 1 - Y);
   begin
      if First_X > Last_X or else First_Y > Last_Y then
         return;
      end if;
      Charge (S, (Last_X - First_X + 1) * (Last_Y - First_Y + 1));
      for Row in Natural (First_Y) .. Natural (Last_Y) loop
         declare
            Dst_Y : constant Natural := Natural (Long_Long_Integer (Row) + Y);
         begin
            if Op = Op_Or and then (X - First_X) mod 8 = 0 then
               --  Byte-aligned OR, the common text and generic case.
               declare
                  Dst_X0 : constant Natural := Natural (X + First_X);
               begin
                  for Col in Natural (First_X) .. Natural (Last_X) loop
                     if Get (Src, Col, Row) = 1 then
                        Set (Dst, Dst_X0 + (Col - Natural (First_X)), Dst_Y, 1);
                     end if;
                  end loop;
               end;
            else
               for Col in Natural (First_X) .. Natural (Last_X) loop
                  declare
                     Dst_X : constant Natural := Natural (Long_Long_Integer (Col) + X);
                  begin
                     Set (Dst, Dst_X, Dst_Y, Combine (Get (Dst, Dst_X, Dst_Y), Get (Src, Col, Row), Op));
                  end;
               end loop;
            end if;
         end;
         if Row mod 64 = 63 then
            Poll (S);
         end if;
      end loop;
   end Compose;

   function Extract
     (S      : in out Session;
      Src    : Bitmap;
      X      : Long_Long_Integer;
      Y      : Long_Long_Integer;
      Width  : Long_Long_Integer;
      Height : Long_Long_Integer) return Bitmap
   is
      Result : constant Bitmap := New_Bitmap (S, Width, Height);
   begin
      Charge (S, Width * Height);
      for Row in 0 .. Result.Height - 1 loop
         declare
            Src_Y : constant Long_Long_Integer := Long_Long_Integer (Row) + Y;
         begin
            if Src_Y in 0 .. Long_Long_Integer (Src.Height) - 1 then
               for Col in 0 .. Result.Width - 1 loop
                  declare
                     Src_X : constant Long_Long_Integer := Long_Long_Integer (Col) + X;
                  begin
                     if Src_X in 0 .. Long_Long_Integer (Src.Width) - 1
                       and then Get (Src, Integer (Src_X), Integer (Src_Y)) = 1
                     then
                        Set (Result, Col, Row, 1);
                     end if;
                  end;
               end loop;
            end if;
         end;
      end loop;
      return Result;
   end Extract;

   function Copy_Input (S : in out Session; Src : Streams.Byte_Array) return Streams.Const_Byte_Array_Access is
      Copy : Streams.Byte_Array_Access;
   begin
      Reserve (S, Long_Long_Integer (Src'Length) + 1);
      --  Indexed from 1, and never empty, so that every cursor is in range.
      Copy := new Streams.Byte_Array (1 .. Src'Length + 1);
      S.Store.Append (Copy);
      Copy (1 .. Src'Length) := Src;
      Copy (Copy'Last) := 0;
      return Streams.Const_Byte_Array_Access (Copy);
   end Copy_Input;

   function Make_Reader (Data : Streams.Const_Byte_Array_Access; First : Positive; Last : Natural) return Reader is
     ((Data => Data, Next => First, Last => Last, Bits => 0));

   function Remaining (R : Reader) return Natural is
     (if R.Next > R.Last then 0 else R.Last - R.Next + 1 - (if R.Bits > 0 then 1 else 0));

   procedure Align (R : in out Reader) is
   begin
      if R.Bits > 0 then
         R.Bits := 0;
         R.Next := R.Next + 1;
      end if;
   end Align;

   function Read_Unsigned (S : in out Session; R : in out Reader; Count : Positive) return Long_Long_Integer is
      Value : Long_Long_Integer := 0;
   begin
      Align (R);
      if Remaining (R) < Count then
         Fail (S, Errors.Source_Unexpected_EOI, "data.truncated", Long_Long_Integer (R.Next));
      end if;
      for K in 0 .. Count - 1 loop
         Value := Value * 256 + Long_Long_Integer (R.Data (R.Next + K));
      end loop;
      R.Next := R.Next + Count;
      return Value;
   end Read_Unsigned;

   function Read_U8 (S : in out Session; R : in out Reader) return Long_Long_Integer is (Read_Unsigned (S, R, 1));
   function Read_U16 (S : in out Session; R : in out Reader) return Long_Long_Integer is (Read_Unsigned (S, R, 2));
   function Read_U32 (S : in out Session; R : in out Reader) return Long_Long_Integer is (Read_Unsigned (S, R, 4));

   function Read_S8 (S : in out Session; R : in out Reader) return Integer is
      Value : constant Long_Long_Integer := Read_Unsigned (S, R, 1);
   begin
      return Integer (if Value >= 128 then Value - 256 else Value);
   end Read_S8;

   function Read_S32 (S : in out Session; R : in out Reader) return Long_Long_Integer is
      Value : constant Long_Long_Integer := Read_Unsigned (S, R, 4);
   begin
      return (if Value >= 2 ** 31 then Value - 2 ** 32 else Value);
   end Read_S32;

   function Read_Bits (S : in out Session; R : in out Reader; Count : Natural) return Long_Long_Integer is
      Value : Long_Long_Integer := 0;
   begin
      for K in 1 .. Count loop
         if R.Next > R.Last then
            Fail (S, Errors.Source_Unexpected_EOI, "data.truncated", Long_Long_Integer (R.Next));
         end if;
         Value := Value * 2
           + Long_Long_Integer (Interfaces.Shift_Right (Interfaces.Unsigned_8 (R.Data (R.Next)), 7 - R.Bits) and 1);
         if R.Bits = 7 then
            R.Bits := 0;
            R.Next := R.Next + 1;
         else
            R.Bits := R.Bits + 1;
         end if;
      end loop;
      return Value;
   end Read_Bits;

   procedure Skip (S : in out Session; R : in out Reader; Count : Long_Long_Integer) is
   begin
      Align (R);
      if Count < 0 or else Count > Long_Long_Integer (Remaining (R)) then
         Fail (S, Errors.Source_Unexpected_EOI, "data.truncated", Count);
      end if;
      R.Next := R.Next + Natural (Count);
   end Skip;

   function Ceiling_Log2 (Count : Long_Long_Integer) return Natural is
      Result : Natural := 0;
   begin
      while Result < 62 and then 2 ** Result < Count loop
         Result := Result + 1;
      end loop;
      return Result;
   end Ceiling_Log2;

   overriding procedure Finalize (S : in out Session) is
   begin
      for Index in S.Store.First_Index .. S.Store.Last_Index loop
         declare
            Item : Streams.Byte_Array_Access := S.Store (Index);
         begin
            if Item /= null then
               Free (Item);
            end if;
         end;
      end loop;
      S.Store.Clear;
   end Finalize;

end Jpeglib.Internal.JBIG2_Support;
