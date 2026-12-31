with Ada.Tags;
with Jpeglib.Errors;
with Jpeglib.Internal.Bytes;
with Jpeglib.Internal.Polling_Sources;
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
   --  Loads the data bytes up to the next marker, stuffed FF bytes included, a look at Memory's storage at a time
   --  and with no result record. Takes at most Limit bytes of it; Total is how many.
   procedure Fill_From_Memory
     (Reader : in out Entropy_Reader;
      Memory : in out Streams.Memory_Source;
      Limit : Natural;
      Total : out Natural)
   is
      Ahead : Streams.Byte_Array (1 .. 8);
      Available : Natural;
      Taken : Natural;
      First_Source : Source_Offset;
   begin
      Total := 0;
      while Limit - Total >= Ahead'Length loop
         First_Source := Streams.Offset (Memory);
         Streams.Peek (Memory, Ahead, Available);
         Taken := 0;
         while Taken < Available and then Reader.Count <= 56 loop
            if Ahead (Taken + 1) /= 16#FF# then
               Push (Reader, Ahead (Taken + 1), First_Source + Source_Offset (Taken));
               Taken := Taken + 1;
            elsif Taken + 2 <= Available and then Ahead (Taken + 2) = 0 then
               --  A stuffed FF, whose source is that of its first byte.
               Push (Reader, 16#FF#, First_Source + Source_Offset (Taken));
               Taken := Taken + 2;
            else
               exit;
            end if;
         end loop;

         Streams.Advance (Memory, Taken);
         Total := Total + Taken;
         exit when Taken = 0 or else Reader.Count > 56;
      end loop;
   end Fill_From_Memory;

   procedure Fill (Reader : in out Entropy_Reader) is
      Buffer : Streams.Byte_Array (1 .. 1) := [others => 0];
      Start : Source_Offset;
      Read_Result : Streams.Source_Result;
      Item : Entropy_Read_Result;
      Total : Natural;
   begin
      --  A memory source, also one read through a polling source, hands over
      --  its data bytes directly. Anything else is left to the loop below: so
      --  are the bytes at which the polling source has to ask its caller.
      if not Reader.Pending and then not Reader.Has_Held and then Reader.Count <= 56 then
         if Reader.Input.all'Tag = Streams.Memory_Source'Tag then
            Fill_From_Memory (Reader, Streams.Memory_Source (Reader.Input.all), Natural'Last, Total);
         elsif Reader.Input.all'Tag = Polling_Sources.Polling_Source'Tag then
            declare
               Polled : Polling_Sources.Polling_Source renames
                 Polling_Sources.Polling_Source (Reader.Input.all);
            begin
               if Polled.Inner.all'Tag = Streams.Memory_Source'Tag then
                  Fill_From_Memory
                    (Reader, Streams.Memory_Source (Polled.Inner.all), Polling_Sources.Direct_Bytes (Polled), Total);
                  Polling_Sources.Count_Direct (Polled, Total);
               end if;
            end;
         end if;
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

   function Read_Scan_Ending (Reader : in out Entropy_Reader) return Entropy_Read_Result is
      Ending : Entropy_Read_Result;
   begin
      loop
         Ending := Read_Byte (Reader);
         exit when not Results.Succeeded (Ending.Outcome) or else Ending.Kind /= Entropy_Data;
      end loop;
      return Ending;
   end Read_Scan_Ending;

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
