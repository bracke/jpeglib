with Interfaces;
with Jpeglib.Internal.Markers;
with Jpeglib.Results;
with Jpeglib.Streams;

--  @summary
--  Reading and writing JPEG entropy-coded data: byte destuffing, markers, bits and fast Huffman decoding.
package Jpeglib.Internal.Bit_Streams is
   pragma Preelaborate;

   --  A magnitude category (SSSS) or bit count, 0 .. 16.
   type Entropy_Category is range 0 .. 16;
   --  Up to 16 raw bits, right-aligned.
   type Entropy_Bits is new Interfaces.Unsigned_32;
   --  A signed value decoded from a category and its bits.
   type Entropy_Value is new Interfaces.Integer_32;
   --  One bit.
   type Bit_Value is range 0 .. 1;

   --  The value Sign_Extend computes, or the reason there is none.
   --  @field Outcome Success, or Entropy_Invalid_Category.
   --  @field Value The extended value; 0 on failure.
   type Sign_Extend_Result is record
      Outcome : Results.Result := Results.Success;
      Value : Entropy_Value := 0;
   end record;

   --  Extends the Category bits of a coded value to a signed value (T.81 F.2.2.1 EXTEND).
   --  @param Category The number of bits, 0 .. 16.
   --  @param Bits The bits, right-aligned.
   --  @return Bits when the top bit is set, Bits + 1 - 2 ** Category otherwise, 0 for category 0;
   --  Entropy_Invalid_Category when Bits does not fit in Category bits.
   function Sign_Extend (Category : Entropy_Category; Bits : Entropy_Bits) return Sign_Extend_Result;

   --  What an entropy byte read found.
   --  @enum Entropy_Data A data byte (FF 00 is destuffed to FF).
   --  @enum Restart_Marker A restart marker RST0 .. RST7.
   --  @enum Scan_Ending_Marker Any other marker, which ends the scan; it stays pending in the reader.
   --  @enum Physical_End_Of_Input The input ended.
   type Entropy_Byte_Kind is
     (Entropy_Data,
      Restart_Marker,
      Scan_Ending_Marker,
      Physical_End_Of_Input);

   --  One item of entropy-coded data.
   --  @field Outcome Success, or the failure of the source read (Kind is then Entropy_Data).
   --  @field Kind What was found.
   --  @field Source The source offset of the byte, or of the marker's first FF.
   --  @field Value The data byte; 0 for other kinds.
   --  @field Marker The marker code for a marker; 0 otherwise.
   type Entropy_Read_Result is record
      Outcome : Results.Result := Results.Success;
      Kind : Entropy_Byte_Kind := Entropy_Data;
      Source : Source_Offset := 0;
      Value : Byte := 0;
      Marker : Marker_Code := 0;
   end record;

   --  Reads the entropy-coded data of a source, destuffing bytes and stopping at markers.
   type Entropy_Reader (Input : not null access Streams.Source'Class) is limited private;

   --  Reads the next item: a data byte, a marker or the end of the input.
   --  Bits left of a byte partly read by a bit reader are dropped.
   --  @param Reader The entropy reader.
   --  @return The item; a pending scan-ending marker is reported again until it is taken.
   function Read_Byte (Reader : in out Entropy_Reader) return Entropy_Read_Result;
   --  Reads what ends a scan whose last MCU is decoded: the next item that is not a data byte. Data bytes
   --  left before it are passed over, as libjpeg does: some scanners pad a scan far past its last MCU.
   --  @param Reader The entropy reader.
   --  @return The marker, the end of the input or the failed read.
   function Read_Scan_Ending (Reader : in out Entropy_Reader) return Entropy_Read_Result;
   --  Take the next entropy-coded data byte as Read_Byte would hand it out,
   --  reading data bytes ahead as the Huffman fast path does, without a
   --  result record. When the next item is not a data byte (a marker, the
   --  end of the input or a failed read) nothing is taken: Read_Byte then
   --  returns that item. The bytes read ahead never go past a marker, and
   --  Read_Byte hands them out first, so a scan that ends with Read_Byte
   --  meets the same items in the same order as one that read byte by byte.
   --  @param Reader The entropy reader.
   --  @param Value The data byte; 0 when none was taken.
   --  @param Source The source offset of the data byte; 0 when none was taken.
   --  @param Taken Whether a data byte was taken.
   procedure Take_Data_Byte
     (Reader : in out Entropy_Reader;
      Value : out Byte;
      Source : out Source_Offset;
      Taken : out Boolean);
   --  Whether a scan-ending marker has been met (or put back) and not yet taken.
   --  @param Reader The entropy reader.
   --  @return True while a marker is pending.
   function Has_Pending_Marker (Reader : Entropy_Reader) return Boolean;
   --  Makes a marker pending, so that the next read reports it (once, for a restart marker).
   --  @param Reader The entropy reader.
   --  @param Source The source offset of the marker's first FF.
   --  @param Marker The marker code.
   procedure Put_Back_Marker
     (Reader : in out Entropy_Reader;
      Source : Source_Offset;
      Marker : Marker_Code);
   --  Takes the pending marker; afterwards none is pending.
   --  @param Reader The entropy reader.
   --  @return The marker and its source offset, always successful.
   function Take_Pending_Marker (Reader : in out Entropy_Reader) return Markers.Marker_Result
     with Pre => Has_Pending_Marker (Reader);

   --  One bit read, or the reason there is none.
   --  @field Outcome Success, the source's failure, or Entropy_Unexpected_Marker at a marker or the end of input.
   --  @field Source The source offset of the byte the bit came from.
   --  @field Value The bit; 0 on failure.
   type Bit_Result is record
      Outcome : Results.Result := Results.Success;
      Source : Source_Offset := 0;
      Value : Bit_Value := 0;
   end record;

   --  Reads bits, most significant first, from the data bytes of an entropy reader.
   type Bit_Reader (Entropy : not null access Entropy_Reader) is limited private;

   --  Reads one bit.
   --  @param Reader The bit reader.
   --  @return The bit; when the data before the next marker or the end of the input is used up, the failure
   --  of reading the next byte (Entropy_Unexpected_Marker for a marker or the end), also kept for Failure.
   function Read_Bit (Reader : in out Bit_Reader) return Bit_Result;
   --  Drops the bits left of the byte partly read.
   --  @param Reader The bit reader.
   procedure Byte_Align (Reader : in out Bit_Reader);

   --  Whether a fast-path read below delivered its bits. On Read_Failed,
   --  Failure says why, exactly as Read_Bit would have.
   --  @enum Read_Ok The value was read.
   --  @enum Read_Failed The read failed; Failure and Failure_Source tell why and where.
   type Read_Status is (Read_Ok, Read_Failed);

   --  A Huffman table as the fast decoder reads it: a 256-entry lookahead
   --  table for the codes of up to eight bits, and libjpeg's per-length
   --  largest code and symbol offset for the longer ones.
   type Lookahead_Table is private
   with Preelaborable_Initialization;

   --  The number of Huffman codes of each length 1 .. 16 (BITS of a DHT table).
   type Code_Counts is array (1 .. 16) of Natural;
   --  The symbols of a Huffman table in code order (HUFFVAL); only the first sum of Code_Counts are used.
   type Code_Symbols is array (1 .. 256) of Byte;

   --  Build a lookahead table from a validated canonical code: Counts (L)
   --  codes of length L, their symbols in code order in Symbols.
   --  @param Table The table built.
   --  @param Counts The number of codes of each length.
   --  @param Symbols The symbols, shortest codes first.
   procedure Build_Lookahead
     (Table : out Lookahead_Table;
      Counts : Code_Counts;
      Symbols : Code_Symbols);

   --  Decode one Huffman symbol, reading eight bits at a time where it can.
   --  It consumes and reports what Huffman.Decode does bit by bit: the
   --  code's bits, and on a code no table entry has, a
   --  Huffman_Invalid_Definition failure after sixteen bits.
   --  @param Reader The bit reader.
   --  @param Table The table to decode with.
   --  @param Symbol The symbol decoded.
   --  @param Status Read_Ok, or Read_Failed with Failure set.
   procedure Decode_Symbol
     (Reader : in out Bit_Reader;
      Table : Lookahead_Table;
      Symbol : out Byte;
      Status : out Read_Status);

   --  Read Size bits and extend them to a signed value, as JPEG codes a
   --  coefficient of that magnitude category: libjpeg's HUFF_EXTEND.
   --  @param Reader The bit reader.
   --  @param Size The category, 0 .. 16; 0 reads nothing and gives 0.
   --  @param Value The extended value.
   --  @param Status Read_Ok, or Read_Failed with Failure set.
   procedure Receive_Extend
     (Reader : in out Bit_Reader;
      Size : Entropy_Category;
      Value : out Entropy_Value;
      Status : out Read_Status);

   --  Read Count bits as an unsigned number, the first bit read the most
   --  significant: what Count calls of Read_Bit give, without a result
   --  record. Count 0 reads nothing and gives 0. When fewer bits remain it
   --  fails as Read_Bit fails for the first bit missing.
   --  @param Reader The bit reader.
   --  @param Count The number of bits, 0 .. 16.
   --  @param Value The bits read.
   --  @param Status Read_Ok, or Read_Failed with Failure set.
   procedure Get_Bits
     (Reader : in out Bit_Reader;
      Count : Entropy_Category;
      Value : out Natural;
      Status : out Read_Status);

   --  Record a failure found above the bit reader, for Failure to report.
   --  @param Reader The bit reader.
   --  @param Outcome The failure.
   procedure Set_Failure (Reader : in out Bit_Reader; Outcome : Results.Result);

   --  The outcome of the last fast-path read that returned Read_Failed.
   --  @param Reader The bit reader.
   --  @return The failure, as Read_Bit or Huffman.Decode reports it.
   function Failure (Reader : Bit_Reader) return Results.Result;

   --  Where the last fast-path read that returned Read_Failed failed: the
   --  Source a Bit_Result or Huffman Decode_Result reports for it.
   --  @param Reader The bit reader.
   --  @return The offset.
   function Failure_Source (Reader : Bit_Reader) return Source_Offset;

   --  The source offset of the byte the last bit read came from.
   --  @param Reader The bit reader.
   --  @return The offset.
   function Last_Source (Reader : Bit_Reader) return Source_Offset;

   --  Writes entropy-coded data, most significant bit first, stuffing a 0 after every FF byte.
   type Bit_Writer (Output : not null access Streams.Destination'Class) is limited private;

   --  Writes the low Width bits of Bits.
   --  @param Writer The bit writer.
   --  @param Width The number of bits, 0 .. 16.
   --  @param Bits The bits, right-aligned.
   --  @return Success, Entropy_Invalid_Category when Bits does not fit in Width bits (nothing is written),
   --  or the destination's failure.
   function Write_Bits
     (Writer : in out Bit_Writer;
      Width : Entropy_Category;
      Bits : Entropy_Bits) return Results.Result;

   --  Completes a partly filled byte with Pad bits and writes it; does nothing when no bits are buffered.
   --  @param Writer The bit writer.
   --  @param Pad The padding bit; T.81 F.1.2.3 pads with 1 bits.
   --  @return Success, or the destination's failure.
   function Flush_Byte
     (Writer : in out Bit_Writer;
      Pad : Bit_Value := 1) return Results.Result;

   --  Flushes the partly filled byte (padded with 1 bits) and writes a restart marker.
   --  @param Writer The bit writer.
   --  @param Marker The marker code, RST0 .. RST7.
   --  @return Success, or the destination's failure.
   function Write_Restart_Marker
     (Writer : in out Bit_Writer;
      Marker : Marker_Code) return Results.Result
     with Pre => Markers.Is_Restart (Marker);

private
   --  Lookahead entries for each value of the next eight bits.
   type Lookup_Entries is array (Natural range 0 .. 255) of Interfaces.Unsigned_16;
   --  The largest code of each length 1 .. 16, and a sentinel.
   type Max_Codes is array (Natural range 1 .. 17) of Integer;
   --  The symbol offset of each code length.
   type Value_Offsets is array (Natural range 1 .. 16) of Integer;
   --  The symbols in code order, from 0.
   type Symbol_Values is array (Natural range 0 .. 255) of Byte;

   --  A Huffman table for the fast decoder.
   --  @field Lookup The entry for the eight bits that follow: code length * 256 +
   --  symbol, or 0 when no code of up to eight bits starts them.
   --  @field Max_Code The largest code of each length, -1 for a length with none; the
   --  17th is a sentinel.
   --  @field Value_Offset The symbol of code C of length L is Symbols (Value_Offset (L) + C).
   --  @field Symbols The symbols in code order.
   type Lookahead_Table is record
      Lookup : Lookup_Entries := [others => 0];
      Max_Code : Max_Codes := [others => -1];
      Value_Offset : Value_Offsets := [others => 0];
      Symbols : Symbol_Values := [others => 0];
   end record;

   --  A position in the ring of bytes read ahead.
   type Byte_Position is mod 8;
   --  The source offsets of the bytes read ahead.
   type Source_Ring is array (Byte_Position) of Source_Offset;

   --  The entropy reader reads ahead of the bits it hands out: up to eight
   --  whole entropy-coded data bytes wait in Bits, the oldest in the high
   --  bits, so a Huffman code can be looked up a byte at a time. It never
   --  reads past a marker: the read that meets one is held in Held and
   --  handed out, in stream order, once the data bytes before it are.
   --  @field Input The source read; not owned by the reader.
   --  @field Pending Whether a marker is pending (met or put back, not yet taken).
   --  @field Pending_Source The source offset of the pending marker's first FF.
   --  @field Pending_Marker The pending marker's code.
   --  @field Bits The bytes read ahead; the unread bits are the low Count bits of Bits.
   --  @field Count The number of unread bits in Bits.
   --  @field Sources The source offset of each byte read into Bits; the latest at
   --  Loaded - 1.
   --  @field Loaded The ring position the next byte read ahead goes to.
   --  @field Has_Held Whether Held holds an item.
   --  @field Held The non-data item (marker, end of input or failure) a read ahead met.
   type Entropy_Reader (Input : not null access Streams.Source'Class) is limited record
      Pending : Boolean := False;
      Pending_Source : Source_Offset := 0;
      Pending_Marker : Marker_Code := 0;
      Bits : Interfaces.Unsigned_64 := 0;
      Count : Natural range 0 .. 64 := 0;
      Sources : Source_Ring := [others => 0];
      Loaded : Byte_Position := 0;
      Has_Held : Boolean := False;
      Held : Entropy_Read_Result;
   end record;

   --  A bit reader.
   --  @field Entropy The entropy reader the bits come from; not owned.
   --  @field Failure The failure of the last read that failed; Success before any.
   --  @field Failure_Source Where that read failed.
   type Bit_Reader (Entropy : not null access Entropy_Reader) is limited record
      Failure : Results.Result := Results.Success;
      Failure_Source : Source_Offset := 0;
   end record;

   --  A bit writer.
   --  @field Output The destination written; not owned.
   --  @field Buffered_Byte The bits of the byte being filled, right-aligned.
   --  @field Bits_Filled How many bits Buffered_Byte holds.
   type Bit_Writer (Output : not null access Streams.Destination'Class) is limited record
      Buffered_Byte : Byte := 0;
      Bits_Filled : Natural range 0 .. 8 := 0;
   end record;
end Jpeglib.Internal.Bit_Streams;
