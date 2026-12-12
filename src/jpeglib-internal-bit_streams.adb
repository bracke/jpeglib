with Ada.Tags;
with Jpeglib.Errors;
with Jpeglib.Internal.Bytes;
with Jpeglib.Internal.Writers;

package body Jpeglib.Internal.Bit_Streams is
   use type Ada.Tags.Tag;
   use Interfaces;

   function Sign_Extend (Category : Entropy_Category; Bits : Entropy_Bits) return Sign_Extend_Result is
      Width : constant Natural := Natural (Category);
      Limit : Entropy_Bits;
      Sign_Bit : Entropy_Bits;
      Raw : Natural;
   begin
      if Width = 0 then
         if Bits = 0 then
            return (Outcome => Results.Success, Value => 0);
         else
            return
              (Outcome =>
                 Results.Failure
                   (Errors.Make (Errors.Entropy_Invalid_Category, (Detail => Long_Long_Integer (Bits), others => <>))),
               Value => 0);
         end if;
      end if;

      Limit := Entropy_Bits (2 ** Width);
      if Bits >= Limit then
         return
           (Outcome =>
              Results.Failure
                (Errors.Make (Errors.Entropy_Invalid_Category, (Detail => Long_Long_Integer (Bits), others => <>))),
            Value => 0);
      end if;

      Sign_Bit := Entropy_Bits (2 ** (Width - 1));
      Raw := Natural (Bits);
      if Bits >= Sign_Bit then
         return (Outcome => Results.Success, Value => Entropy_Value (Raw));
      else
         return
           (Outcome => Results.Success,
            Value => Entropy_Value (Integer (Raw) + 1 - Integer (Limit)));
      end if;
   end Sign_Extend;

   --  The rest of a read whose first byte came back as First: a data byte,
   --  a stuffed FF, a restart marker or a marker that ends the scan.
   function Classify
     (Reader : in out Entropy_Reader;
      First : Bytes.Read_Byte_Result) return Entropy_Read_Result
   is
      Next : Bytes.Read_Byte_Result;
      Marker_Source : Source_Offset := 0;
   begin
      if not Results.Succeeded (First.Outcome) then
         if First.End_Of_Input then
            return
              (Outcome => Results.Success,
               Kind => Physical_End_Of_Input,
               Source => First.Source,
               Value => 0,
               Marker => 0);
         end if;

         return
           (Outcome => First.Outcome,
            Kind => Entropy_Data,
            Source => First.Source,
            Value => 0,
            Marker => 0);
      elsif First.Value /= 16#FF# then
         return
           (Outcome => Results.Success,
            Kind => Entropy_Data,
            Source => First.Source,
            Value => First.Value,
            Marker => 0);
      end if;

      Marker_Source := First.Source;
      loop
         Next := Bytes.Read_Byte (Reader.Input.all);
         if not Results.Succeeded (Next.Outcome) then
            if Next.End_Of_Input then
               return
                 (Outcome => Results.Success,
                  Kind => Physical_End_Of_Input,
                  Source => Marker_Source,
                  Value => 0,
                  Marker => 0);
            end if;

            return
              (Outcome => Next.Outcome,
               Kind => Entropy_Data,
               Source => Marker_Source,
               Value => 0,
               Marker => 0);
         elsif Next.Value = 16#FF# then
            null;
         elsif Next.Value = 0 then
            return
              (Outcome => Results.Success,
               Kind => Entropy_Data,
               Source => Marker_Source,
               Value => 16#FF#,
               Marker => 0);
         elsif Markers.Is_Restart (Marker_Code (Next.Value)) then
            return
              (Outcome => Results.Success,
               Kind => Restart_Marker,
               Source => Marker_Source,
               Value => 0,
               Marker => Marker_Code (Next.Value));
         else
            Reader.Pending := True;
            Reader.Pending_Source := Marker_Source;
            Reader.Pending_Marker := Marker_Code (Next.Value);
            return
              (Outcome => Results.Success,
               Kind => Scan_Ending_Marker,
               Source => Marker_Source,
               Value => 0,
               Marker => Marker_Code (Next.Value));
         end if;
      end loop;
   end Classify;

   --  The next entropy byte from the source itself, past anything read
   --  ahead.
   function Read_Stream_Byte (Reader : in out Entropy_Reader) return Entropy_Read_Result is
   begin
      if Reader.Pending then
         if Markers.Is_Restart (Reader.Pending_Marker) then
            Reader.Pending := False;
            return
              (Outcome => Results.Success,
               Kind => Restart_Marker,
               Source => Reader.Pending_Source,
               Value => 0,
               Marker => Reader.Pending_Marker);
         end if;

         return
           (Outcome => Results.Success,
            Kind => Scan_Ending_Marker,
            Source => Reader.Pending_Source,
            Value => 0,
            Marker => Reader.Pending_Marker);
      end if;

      return Classify (Reader, Bytes.Read_Byte (Reader.Input.all));
   end Read_Stream_Byte;

   procedure Push (Reader : in out Entropy_Reader; Value : Byte; Source : Source_Offset)
   with Inline, Pre => Reader.Count <= 56
   is
   begin
      Reader.Bits := Shift_Left (Reader.Bits, 8) or Unsigned_64 (Value);
      Reader.Count := Reader.Count + 8;
      Reader.Sources (Reader.Loaded) := Source;
      Reader.Loaded := Reader.Loaded + 1;
   end Push;

   --  Read data bytes ahead until eight wait or a read meets something
   --  other than a data byte, which is held. A plain data byte costs one
   --  read of the source and builds no result record.
   procedure Fill (Reader : in out Entropy_Reader) is
      Buffer : Streams.Byte_Array (1 .. 1) := [others => 0];
      Start : Source_Offset;
      Read_Result : Streams.Source_Result;
      Item : Entropy_Read_Result;
   begin
      --  A memory source hands over every data byte up to the next FF in
      --  one step: a look at its storage and one Skip.
      if not Reader.Pending
        and then not Reader.Has_Held
        and then Reader.Count <= 56
        and then Reader.Input.all'Tag = Streams.Memory_Source'Tag
      then
         declare
            Memory : Streams.Memory_Source renames Streams.Memory_Source (Reader.Input.all);
            Ahead : Streams.Byte_Array (1 .. 8);
            Available : Natural;
            Taken : Natural := 0;
            First_Source : constant Source_Offset := Streams.Offset (Memory);
            Skipped : Streams.Source_Result;
         begin
            Streams.Peek (Memory, Ahead (1 .. (64 - Reader.Count) / 8), Available);
            while Taken < Available and then Ahead (Taken + 1) /= 16#FF# loop
               Push (Reader, Ahead (Taken + 1), First_Source + Source_Offset (Taken));
               Taken := Taken + 1;
            end loop;

            if Taken > 0 then
               Skipped := Streams.Skip (Memory, Byte_Count (Taken));
               if Skipped.Count /= Byte_Count (Taken) then
                  --  Not reached: the bytes were there a moment ago.
                  Reader.Held :=
                    (Outcome =>
                       Results.Failure
                         (Errors.Make (Errors.Internal_Invariant_Failed, (Source => First_Source, others => <>))),
                     Kind => Entropy_Data,
                     Source => First_Source,
                     Value => 0,
                     Marker => 0);
                  Reader.Has_Held := True;
               end if;
            end if;
         end;
      end if;

      while Reader.Count <= 56 and then not Reader.Has_Held loop
         if Reader.Pending then
            Item := Read_Stream_Byte (Reader);
         else
            Start := Streams.Offset (Reader.Input.all);
            Read_Result := Streams.Read (Reader.Input.all, Buffer);
            if Read_Result.Count = 1
              and then not Errors.Is_Fatal (Read_Result.Result)
              and then Buffer (1) /= 16#FF#
            then
               Push (Reader, Buffer (1), Start);
               goto Next_Byte;
            end if;

            Item := Classify (Reader, Bytes.Classify_Read (Read_Result, Start, Buffer (1)));
         end if;

         if Item.Kind = Entropy_Data and then Results.Succeeded (Item.Outcome) then
            Push (Reader, Item.Value, Item.Source);
         else
            Reader.Held := Item;
            Reader.Has_Held := True;
         end if;

         <<Next_Byte>>
      end loop;
   end Fill;

   function Read_Byte (Reader : in out Entropy_Reader) return Entropy_Read_Result is
      Position : Byte_Position;
   begin
      --  The bits left of a byte partly read are dropped, as they were when
      --  bits were read from the stream one byte at a time.
      Reader.Count := Reader.Count - Reader.Count mod 8;
      if Reader.Count >= 8 then
         Position := Reader.Loaded - Byte_Position ((Reader.Count / 8) mod 8);
         Reader.Count := Reader.Count - 8;
         return
           (Outcome => Results.Success,
            Kind => Entropy_Data,
            Source => Reader.Sources (Position),
            Value => Byte (Shift_Right (Reader.Bits, Reader.Count) and 16#FF#),
            Marker => 0);
      elsif Reader.Has_Held then
         Reader.Has_Held := False;
         return Reader.Held;
      end if;

      return Read_Stream_Byte (Reader);
   end Read_Byte;

   procedure Take_Data_Byte
     (Reader : in out Entropy_Reader;
      Value : out Byte;
      Source : out Source_Offset;
      Taken : out Boolean)
   is
      Position : Byte_Position;
   begin
      --  As in Read_Byte, the bits left of a byte partly read are dropped.
      Reader.Count := Reader.Count - Reader.Count mod 8;
      if Reader.Count < 8 and then not Reader.Has_Held then
         Fill (Reader);
      end if;

      if Reader.Count >= 8 then
         Position := Reader.Loaded - Byte_Position ((Reader.Count / 8) mod 8);
         Reader.Count := Reader.Count - 8;
         Value := Byte (Shift_Right (Reader.Bits, Reader.Count) and 16#FF#);
         Source := Reader.Sources (Position);
         Taken := True;
      else
         Value := 0;
         Source := 0;
         Taken := False;
      end if;
   end Take_Data_Byte;

   function Has_Pending_Marker (Reader : Entropy_Reader) return Boolean is
   begin
      return Reader.Pending;
   end Has_Pending_Marker;

   procedure Put_Back_Marker
     (Reader : in out Entropy_Reader;
      Source : Source_Offset;
      Marker : Marker_Code) is
   begin
      Reader.Pending := True;
      Reader.Pending_Source := Source;
      Reader.Pending_Marker := Marker;
   end Put_Back_Marker;

   function Take_Pending_Marker (Reader : in out Entropy_Reader) return Markers.Marker_Result is
   begin
      Reader.Pending := False;
      return
        (Outcome => Results.Success,
         Source => Reader.Pending_Source,
         Marker => Reader.Pending_Marker);
   end Take_Pending_Marker;

   function Unexpected_Marker (Item : Entropy_Read_Result) return Results.Result is
   begin
      return
        Results.Failure
          (Errors.Make
             (Errors.Entropy_Unexpected_Marker,
              (Source => Item.Source, Marker => Item.Marker, others => <>)));
   end Unexpected_Marker;

   --  The source offset of the byte holding the bit read last.
   function Last_Bit_Source (Reader : Entropy_Reader) return Source_Offset is
     (Reader.Sources (Reader.Loaded - 1 - Byte_Position ((Reader.Count / 8) mod 8)));

   function Last_Source (Reader : Bit_Reader) return Source_Offset is
     (Last_Bit_Source (Reader.Entropy.all));

   function Failure (Reader : Bit_Reader) return Results.Result is
     (Reader.Failure);

   procedure Set_Failure (Reader : in out Bit_Reader; Outcome : Results.Result) is
   begin
      Reader.Failure := Outcome;
   end Set_Failure;

   function Failure_Source (Reader : Bit_Reader) return Source_Offset is
     (Reader.Failure_Source);

   --  A read needs more bits than the data before the next marker or the
   --  end of the input holds: fail as reading the next byte for them does.
   procedure Fail_For_Missing_Bits (Reader : in out Bit_Reader; Source : out Source_Offset) is
      Entropy_Result : Entropy_Read_Result;
   begin
      Reader.Entropy.Count := 0;
      Entropy_Result := Read_Byte (Reader.Entropy.all);
      Source := Entropy_Result.Source;
      Reader.Failure_Source := Source;
      if not Results.Succeeded (Entropy_Result.Outcome) then
         Reader.Failure := Entropy_Result.Outcome;
      elsif Entropy_Result.Kind /= Entropy_Data then
         Reader.Failure := Unexpected_Marker (Entropy_Result);
      else
         --  Not reached: the reader holds a byte back only when it is not
         --  data. Fail rather than lose it silently.
         Reader.Failure :=
           Results.Failure
             (Errors.Make (Errors.Internal_Invariant_Failed, (Source => Entropy_Result.Source, others => <>)));
      end if;
   end Fail_For_Missing_Bits;

   function Read_Bit (Reader : in out Bit_Reader) return Bit_Result is
      Entropy : Entropy_Reader renames Reader.Entropy.all;
      Source : Source_Offset;
   begin
      if Entropy.Count = 0 then
         Fill (Entropy);
         if Entropy.Count = 0 then
            Fail_For_Missing_Bits (Reader, Source);
            return (Outcome => Reader.Failure, Source => Source, Value => 0);
         end if;
      end if;

      Entropy.Count := Entropy.Count - 1;
      return
        (Outcome => Results.Success,
         Source => Last_Bit_Source (Entropy),
         Value => Bit_Value (Shift_Right (Entropy.Bits, Entropy.Count) and 1));
   end Read_Bit;

   procedure Byte_Align (Reader : in out Bit_Reader) is
      Entropy : Entropy_Reader renames Reader.Entropy.all;
   begin
      Entropy.Count := Entropy.Count - Entropy.Count mod 8;
   end Byte_Align;

   procedure Build_Lookahead
     (Table : out Lookahead_Table;
      Counts : Code_Counts;
      Symbols : Code_Symbols)
   is
      Code : Natural := 0;
      Position : Natural := 0;
      Span : Natural;
   begin
      Table := (others => <>);
      for Length in Code_Counts'Range loop
         if Counts (Length) > 0 then
            Table.Value_Offset (Length) := Position - Code;
            for Offset in 1 .. Counts (Length) loop
               Table.Symbols (Position) := Symbols (Position + 1);
               if Length <= 8 then
                  Span := 2 ** (8 - Length);
                  for Index in Code * Span .. Code * Span + Span - 1 loop
                     Table.Lookup (Index) := Unsigned_16 (Length * 256 + Natural (Symbols (Position + 1)));
                  end loop;
               end if;

               Position := Position + 1;
               Code := Code + 1;
            end loop;
            Table.Max_Code (Length) := Code - 1;
         end if;

         Code := Code * 2;
      end loop;
      Table.Max_Code (17) := Integer'Last;
   end Build_Lookahead;

   procedure Decode_Symbol
     (Reader : in out Bit_Reader;
      Table : Lookahead_Table;
      Symbol : out Byte;
      Status : out Read_Status)
   is
      Entropy : Entropy_Reader renames Reader.Entropy.all;
      Entry_Value : Unsigned_16;
      Code : Integer := 0;
      Source : Source_Offset;
   begin
      Symbol := 0;
      if Entropy.Count < 16 then
         Fill (Entropy);
      end if;

      if Entropy.Count >= 8 then
         Entry_Value := Unsigned_16 (Shift_Right (Entropy.Bits, Entropy.Count - 8) and 16#FF#);
         Entry_Value := Table.Lookup (Natural (Entry_Value));
         if Entry_Value /= 0 then
            Entropy.Count := Entropy.Count - Natural (Entry_Value / 256);
            Symbol := Byte (Entry_Value mod 256);
            Status := Read_Ok;
            return;
         end if;
      end if;

      --  A code longer than eight bits, or too few bits left to look one
      --  up: a bit at a time, as Huffman.Decode reads.
      for Length in 1 .. 16 loop
         if Entropy.Count = 0 then
            Fail_For_Missing_Bits (Reader, Source);
            Status := Read_Failed;
            return;
         end if;

         Entropy.Count := Entropy.Count - 1;
         Code := Code * 2 + Integer (Shift_Right (Entropy.Bits, Entropy.Count) and 1);
         if Code <= Table.Max_Code (Length) then
            Symbol := Table.Symbols (Table.Value_Offset (Length) + Code);
            Status := Read_Ok;
            return;
         end if;
      end loop;

      Reader.Failure_Source := Last_Bit_Source (Entropy);
      Reader.Failure :=
        Results.Failure
          (Errors.Make (Errors.Huffman_Invalid_Definition, (Source => Reader.Failure_Source, others => <>)));
      Status := Read_Failed;
   end Decode_Symbol;

   procedure Receive_Extend
     (Reader : in out Bit_Reader;
      Size : Entropy_Category;
      Value : out Entropy_Value;
      Status : out Read_Status)
   is
      Entropy : Entropy_Reader renames Reader.Entropy.all;
      Width : constant Natural := Natural (Size);
      Raw : Natural;
      Source : Source_Offset;
   begin
      Value := 0;
      Status := Read_Ok;
      if Width = 0 then
         return;
      elsif Entropy.Count < Width then
         Fill (Entropy);
         if Entropy.Count < Width then
            Fail_For_Missing_Bits (Reader, Source);
            Status := Read_Failed;
            return;
         end if;
      end if;

      Entropy.Count := Entropy.Count - Width;
      Raw := Natural (Shift_Right (Entropy.Bits, Entropy.Count) and (Shift_Left (1, Width) - 1));
      if Raw < 2 ** (Width - 1) then
         Value := Entropy_Value (Raw + 1 - 2 ** Width);
      else
         Value := Entropy_Value (Raw);
      end if;
   end Receive_Extend;

   procedure Get_Bits
     (Reader : in out Bit_Reader;
      Count : Entropy_Category;
      Value : out Natural;
      Status : out Read_Status)
   is
      Entropy : Entropy_Reader renames Reader.Entropy.all;
      Width : constant Natural := Natural (Count);
      Source : Source_Offset;
   begin
      Value := 0;
      Status := Read_Ok;
      if Width = 0 then
         return;
      elsif Entropy.Count < Width then
         Fill (Entropy);
         if Entropy.Count < Width then
            Fail_For_Missing_Bits (Reader, Source);
            Status := Read_Failed;
            return;
         end if;
      end if;

      Entropy.Count := Entropy.Count - Width;
      Value := Natural (Shift_Right (Entropy.Bits, Entropy.Count) and (Shift_Left (1, Width) - 1));
   end Get_Bits;

   function Emit_Buffered_Byte (Writer : in out Bit_Writer) return Results.Result is
      Outcome : constant Results.Result :=
        Writers.Write_Entropy_Byte (Writer.Output.all, Writer.Buffered_Byte);
   begin
      if Results.Succeeded (Outcome) then
         Writer.Buffered_Byte := 0;
         Writer.Bits_Filled := 0;
      end if;

      return Outcome;
   end Emit_Buffered_Byte;

   function Write_Bits
     (Writer : in out Bit_Writer;
      Width : Entropy_Category;
      Bits : Entropy_Bits) return Results.Result
   is
      Count : constant Natural := Natural (Width);
      Limit : Entropy_Bits;
      Shift : Natural;
      Bit : Natural;
      Outcome : Results.Result;
   begin
      if Count = 0 then
         if Bits = 0 then
            return Results.Success;
         end if;

         return
           Results.Failure
             (Errors.Make (Errors.Entropy_Invalid_Category, (Detail => Long_Long_Integer (Bits), others => <>)));
      end if;

      Limit := Entropy_Bits (2 ** Count);
      if Bits >= Limit then
         return
           Results.Failure
             (Errors.Make (Errors.Entropy_Invalid_Category, (Detail => Long_Long_Integer (Bits), others => <>)));
      end if;

      for Offset in reverse 0 .. Count - 1 loop
         Shift := Offset;
         Bit := Natural (Bits / Entropy_Bits (2 ** Shift)) mod 2;
         Writer.Buffered_Byte :=
           Byte (Natural (Writer.Buffered_Byte) * 2 + Bit);
         Writer.Bits_Filled := Writer.Bits_Filled + 1;

         if Writer.Bits_Filled = 8 then
            Outcome := Emit_Buffered_Byte (Writer);
            if not Results.Succeeded (Outcome) then
               return Outcome;
            end if;
         end if;
      end loop;

      return Results.Success;
   end Write_Bits;

   function Flush_Byte
     (Writer : in out Bit_Writer;
      Pad : Bit_Value := 1) return Results.Result
   is
   begin
      if Writer.Bits_Filled = 0 then
         return Results.Success;
      end if;

      while Writer.Bits_Filled < 8 loop
         Writer.Buffered_Byte :=
           Byte (Natural (Writer.Buffered_Byte) * 2 + Natural (Pad));
         Writer.Bits_Filled := Writer.Bits_Filled + 1;
      end loop;

      return Emit_Buffered_Byte (Writer);
   end Flush_Byte;

   function Write_Restart_Marker
     (Writer : in out Bit_Writer;
      Marker : Marker_Code) return Results.Result
   is
      Outcome : Results.Result;
   begin
      Outcome := Flush_Byte (Writer);
      if not Results.Succeeded (Outcome) then
         return Outcome;
      end if;

      return Writers.Write_Marker (Writer.Output.all, Marker);
   end Write_Restart_Marker;
end Jpeglib.Internal.Bit_Streams;
