with Interfaces;
with Jpeglib.Internal.Markers;
with Jpeglib.Results;
with Jpeglib.Streams;

package Jpeglib.Internal.Bit_Streams is
   pragma Preelaborate;

   type Entropy_Category is range 0 .. 16;
   type Entropy_Bits is new Interfaces.Unsigned_32;
   type Entropy_Value is new Interfaces.Integer_32;
   type Bit_Value is range 0 .. 1;

   type Sign_Extend_Result is record
      Outcome : Results.Result := Results.Success;
      Value : Entropy_Value := 0;
   end record;

   --  Sign extend.
   --  @param Category See package contract for this parameter.
   --  @param Bits See package contract for this parameter.
   --  @return Operation result.
   function Sign_Extend (Category : Entropy_Category; Bits : Entropy_Bits) return Sign_Extend_Result;

   type Entropy_Byte_Kind is
     (Entropy_Data,
      Restart_Marker,
      Scan_Ending_Marker,
      Physical_End_Of_Input);

   type Entropy_Read_Result is record
      Outcome : Results.Result := Results.Success;
      Kind : Entropy_Byte_Kind := Entropy_Data;
      Source : Source_Offset := 0;
      Value : Byte := 0;
      Marker : Marker_Code := 0;
   end record;

   type Entropy_Reader (Input : not null access Streams.Source'Class) is limited private;

   --  Read byte.
   --  @param Reader See package contract for this parameter.
   --  @return Operation result.
   function Read_Byte (Reader : in out Entropy_Reader) return Entropy_Read_Result;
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
   --  Has pending marker.
   --  @param Reader See package contract for this parameter.
   --  @return Operation result.
   function Has_Pending_Marker (Reader : Entropy_Reader) return Boolean;
   --  Put back marker.
   --  @param Reader See package contract for this parameter.
   --  @param Source See package contract for this parameter.
   --  @param Marker See package contract for this parameter.
   procedure Put_Back_Marker
     (Reader : in out Entropy_Reader;
      Source : Source_Offset;
      Marker : Marker_Code);
   --  Take pending marker.
   --  @param Reader See package contract for this parameter.
   --  @return Operation result.
   function Take_Pending_Marker (Reader : in out Entropy_Reader) return Markers.Marker_Result
     with Pre => Has_Pending_Marker (Reader);

   type Bit_Result is record
      Outcome : Results.Result := Results.Success;
      Source : Source_Offset := 0;
      Value : Bit_Value := 0;
   end record;

   type Bit_Reader (Entropy : not null access Entropy_Reader) is limited private;

   --  Read bit.
   --  @param Reader See package contract for this parameter.
   --  @return Operation result.
   function Read_Bit (Reader : in out Bit_Reader) return Bit_Result;
   --  Byte align.
   --  @param Reader See package contract for this parameter.
   procedure Byte_Align (Reader : in out Bit_Reader);

   --  Whether a fast-path read below delivered its bits. On Read_Failed,
   --  Failure says why, exactly as Read_Bit would have.
   type Read_Status is (Read_Ok, Read_Failed);

   --  A Huffman table as the fast decoder reads it: a 256-entry lookahead
   --  table for the codes of up to eight bits, and libjpeg's per-length
   --  largest code and symbol offset for the longer ones.
   type Lookahead_Table is private;

   type Code_Counts is array (1 .. 16) of Natural;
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

   type Bit_Writer (Output : not null access Streams.Destination'Class) is limited private;

   --  Write bits.
   --  @param Writer See package contract for this parameter.
   --  @param Width See package contract for this parameter.
   --  @param Bits See package contract for this parameter.
   --  @return Operation result.
   function Write_Bits
     (Writer : in out Bit_Writer;
      Width : Entropy_Category;
      Bits : Entropy_Bits) return Results.Result;

   --  Flush byte.
   --  @param Writer See package contract for this parameter.
   --  @param Pad See package contract for this parameter.
   --  @return Operation result.
   function Flush_Byte
     (Writer : in out Bit_Writer;
      Pad : Bit_Value := 1) return Results.Result;

   --  Write restart marker.
   --  @param Writer See package contract for this parameter.
   --  @param Marker See package contract for this parameter.
   --  @return Operation result.
   function Write_Restart_Marker
     (Writer : in out Bit_Writer;
      Marker : Marker_Code) return Results.Result
     with Pre => Markers.Is_Restart (Marker);

private
   type Lookup_Entries is array (Natural range 0 .. 255) of Interfaces.Unsigned_16;
   type Max_Codes is array (Natural range 1 .. 17) of Integer;
   type Value_Offsets is array (Natural range 1 .. 16) of Integer;
   type Symbol_Values is array (Natural range 0 .. 255) of Byte;

   type Lookahead_Table is record
      --  The entry for the eight bits that follow: code length * 256 +
      --  symbol, or 0 when no code of up to eight bits starts them.
      Lookup : Lookup_Entries := [others => 0];
      --  The largest code of each length, -1 for a length with none; the
      --  17th is a sentinel.
      Max_Code : Max_Codes := [others => -1];
      --  The symbol of code C of length L is Symbols (Value_Offset (L) + C).
      Value_Offset : Value_Offsets := [others => 0];
      Symbols : Symbol_Values := [others => 0];
   end record;

   type Byte_Position is mod 8;
   type Source_Ring is array (Byte_Position) of Source_Offset;

   --  The entropy reader reads ahead of the bits it hands out: up to eight
   --  whole entropy-coded data bytes wait in Bits, the oldest in the high
   --  bits, so a Huffman code can be looked up a byte at a time. It never
   --  reads past a marker: the read that meets one is held in Held and
   --  handed out, in stream order, once the data bytes before it are.
   type Entropy_Reader (Input : not null access Streams.Source'Class) is limited record
      Pending : Boolean := False;
      Pending_Source : Source_Offset := 0;
      Pending_Marker : Marker_Code := 0;
      --  The unread bits are the low Count bits of Bits.
      Bits : Interfaces.Unsigned_64 := 0;
      Count : Natural range 0 .. 64 := 0;
      --  The source offset of each byte read into Bits; the latest at
      --  Loaded - 1.
      Sources : Source_Ring := [others => 0];
      Loaded : Byte_Position := 0;
      Has_Held : Boolean := False;
      Held : Entropy_Read_Result;
   end record;

   type Bit_Reader (Entropy : not null access Entropy_Reader) is limited record
      Failure : Results.Result := Results.Success;
      Failure_Source : Source_Offset := 0;
   end record;

   type Bit_Writer (Output : not null access Streams.Destination'Class) is limited record
      Buffered_Byte : Byte := 0;
      Bits_Filled : Natural range 0 .. 8 := 0;
   end record;
end Jpeglib.Internal.Bit_Streams;
