with Jpeglib.Internal.Segments;
with Jpeglib.Internal.Bit_Streams;
with Jpeglib.Internal.Heap_Values;
with Jpeglib.Results;

--  @summary
--  JPEG Huffman tables: the DHT parser, the Annex K tables, optimized tables, decoding and encoding.
package Jpeglib.Internal.Huffman is
   pragma Preelaborate;

   --  The table class (Tc).
   --  @enum DC A DC (or lossless) table, Tc 0.
   --  @enum AC An AC table, Tc 1.
   type Huffman_Class is (DC, AC);
   --  A code length in bits.
   type Code_Length is range 1 .. 16;
   --  A number of symbols in a table.
   type Symbol_Count is range 0 .. 256;
   --  A position in a table's symbol list, from 1.
   type Symbol_Index is range 1 .. 256;
   --  The symbols of a table in code order (HUFFVAL).
   type Symbol_Array is array (Symbol_Index) of Byte;
   --  The number of codes of each length (BITS).
   type Length_Counts is array (Code_Length) of Symbol_Count;
   --  How often a symbol occurs.
   type Symbol_Frequency is range 0 .. Long_Long_Integer'Last;
   --  The frequency of every symbol.
   type Symbol_Frequencies is array (Byte) of Symbol_Frequency;

   --  A table as DHT defines it: the code counts per length and the symbols.
   type Huffman_Definition is private;
   --  A table ready for decoding and encoding.
   type Compiled_Huffman is private;
   --  The tables defined so far in a decode.
   type Huffman_State is private;

   --  Whether a DHT segment has defined a table.
   --  @param State The defined tables.
   --  @param Class The table class.
   --  @param Index The table destination (Th).
   --  @return True once a table has been defined there.
   function Has_Table
     (State : Huffman_State;
      Class : Huffman_Class;
      Index : Huffman_Table_Index) return Boolean;

   --  A defined table.
   --  @param State The defined tables.
   --  @param Class The table class.
   --  @param Index The table destination (Th).
   --  @return The most recently defined table there.
   function Definition
     (State : Huffman_State;
      Class : Huffman_Class;
      Index : Huffman_Table_Index) return Huffman_Definition
     with Pre => Has_Table (State, Class, Index);

   --  The number of codes of each length.
   --  @param Definition The table.
   --  @return BITS.
   function Counts (Definition : Huffman_Definition) return Length_Counts;
   --  The number of symbols.
   --  @param Definition The table.
   --  @return The sum of the code counts.
   function Symbol_Total (Definition : Huffman_Definition) return Symbol_Count;
   --  One symbol in code order.
   --  @param Definition The table.
   --  @param Index The position, 1 .. Symbol_Total (Definition).
   --  @return The symbol.
   function Symbol (Definition : Huffman_Definition; Index : Symbol_Index) return Byte
     with Pre => Natural (Index) <= Natural (Symbol_Total (Definition));

   --  The luminance DC table of ITU-T T.81 Table K.3.
   --  @return The table.
   function Standard_Luminance_DC return Huffman_Definition;
   --  The luminance AC table of ITU-T T.81 Table K.5.
   --  @return The table.
   function Standard_Luminance_AC return Huffman_Definition;
   --  The chrominance DC table of ITU-T T.81 Table K.4.
   --  @return The table.
   function Standard_Chrominance_DC return Huffman_Definition;
   --  The chrominance AC table of ITU-T T.81 Table K.6.
   --  @return The table.
   function Standard_Chrominance_AC return Huffman_Definition;
   --  A Huffman code built from symbol frequencies, for an encoder's optimized tables.
   --  As T.81 K.2, a reserved code point of frequency 1 takes part in the construction and is then left
   --  unassigned, so no code consists of all 1 bits.
   --  @param Frequencies How often each symbol occurs; symbols of frequency 0 get no code, except that a code
   --  always has at least two symbols (padded with unused ones).
   --  @return The table; when a code would exceed 16 bits, every symbol gets the same, shortest length that
   --  leaves a code of that length unused.
   function Optimized_Definition (Frequencies : Symbol_Frequencies) return Huffman_Definition;

   --  Parses every table of a DHT segment payload and stores each in State as it is read.
   --  @param State The defined tables; tables read before a failure stay defined.
   --  @param Segment The DHT segment, read to its end on success.
   --  @return Success, Huffman_Invalid_Definition for a class above 1, a destination above 3, more than 256
   --  symbols, no symbols or code counts no prefix code can have, or the failure of reading the segment.
   function Parse_DHT
     (State : in out Huffman_State;
      Segment : in out Segments.Segment_Reader) return Results.Result;

   --  A compiled table, or the reason there is none.
   --  @field Outcome Success, or Huffman_Invalid_Definition.
   --  @field Table The compiled table; empty on failure.
   type Compile_Result is record
      Outcome : Results.Result := Results.Success;
      Table : Compiled_Huffman;
   end record;

   --  One symbol decoded, or the reason there is none.
   --  @field Outcome Success, or the failure Bit_Streams reports.
   --  @field Source The source offset of the byte holding the code's last bit, or where the read failed.
   --  @field Symbol The symbol; 0 on failure.
   type Decode_Result is record
      Outcome : Results.Result := Results.Success;
      Source : Source_Offset := 0;
      Symbol : Byte := 0;
   end record;

   --  Assigns the canonical codes (T.81 Annex C) and builds the lookahead table.
   --  @param Definition The table.
   --  @return The compiled table, or Huffman_Invalid_Definition for a table without symbols or whose counts
   --  overflow a code length.
   function Compile (Definition : Huffman_Definition) return Compile_Result;
   --  Decodes one symbol.
   --  @param Table The compiled table.
   --  @param Bits The bit reader.
   --  @return The symbol, or the failure: the bit reader's, or Huffman_Invalid_Definition for a code of
   --  sixteen bits no entry has.
   function Decode
     (Table : Compiled_Huffman;
      Bits : in out Bit_Streams.Bit_Reader) return Decode_Result;
   --  Decode one symbol through the table's eight-bit lookahead, without a
   --  result record: what Decode reads and reports, on the fast path.
   --  @param Table The compiled table.
   --  @param Bits The bit reader.
   --  @param Symbol The symbol decoded.
   --  @param Status Read_Ok, or Read_Failed with Bit_Streams.Failure set.
   procedure Decode_Symbol
     (Table : Compiled_Huffman;
      Bits : in out Bit_Streams.Bit_Reader;
      Symbol : out Byte;
      Status : out Bit_Streams.Read_Status)
   with Inline;
   --  Writes the code of a symbol.
   --  @param Table The compiled table.
   --  @param Bits The bit writer.
   --  @param Symbol The symbol.
   --  @return Success, Huffman_Invalid_Definition when the table has no code for Symbol, or the writer's
   --  failure.
   function Encode
     (Table : Compiled_Huffman;
      Bits : in out Bit_Streams.Bit_Writer;
      Symbol : Byte) return Results.Result;

private
   --  A code value, right-aligned.
   type Huffman_Code is range 0 .. 65_535;

   --  A table as DHT defines it.
   --  @field Lengths The number of codes of each length (BITS).
   --  @field Symbols The symbols in code order (HUFFVAL); the first Total are used.
   --  @field Total The number of symbols.
   type Huffman_Definition is record
      Lengths : Length_Counts := [others => 0];
      Symbols : Symbol_Array := [others => 0];
      Total : Symbol_Count := 0;
   end record;

   --  One code of a compiled table.
   --  @field Length The code length in bits.
   --  @field Code The code value.
   --  @field Symbol The symbol it codes.
   type Compiled_Entry is record
      Length : Code_Length := Code_Length'First;
      Code : Huffman_Code := 0;
      Symbol : Byte := 0;
   end record;

   --  The codes of a compiled table in code order.
   type Compiled_Entries is array (Symbol_Index) of Compiled_Entry;

   --  A value for each code length.
   type Per_Length is array (Code_Length) of Natural;

   --  Canonical codes of one length are consecutive and their entries adjacent, so a code is found from its
   --  length's first code, first entry and count without searching.
   --  @field Entries The codes in code order; the first Total are used.
   --  @field Total The number of codes.
   --  @field First_Code The first code of each length.
   --  @field First_Position The position in Entries of the first code of each length.
   --  @field Count The number of codes of each length.
   --  @field Fast The lookahead table the fast decoder uses.
   type Compiled_Table is record
      Entries : Compiled_Entries := [others => (others => <>)];
      Total : Symbol_Count := 0;
      First_Code : Per_Length := [others => 0];
      First_Position : Per_Length := [others => 1];
      Count : Per_Length := [others => 0];
      Fast : Bit_Streams.Lookahead_Table;
   end record;

   --  Compiled tables on the heap: one is four kilobytes, and a scan keeps two for each component.
   package Compiled_Values is new Heap_Values (Compiled_Table);

   --  A compiled table, held on the heap.
   --  @field Data The table; empty until compiled.
   type Compiled_Huffman is record
      Data : Compiled_Values.Value;
   end record;

   --  Whether each destination of one class is defined.
   type Presence_By_Index is array (Huffman_Table_Index) of Boolean;
   --  The table at each destination of one class.
   type Definition_By_Index is array (Huffman_Table_Index) of Huffman_Definition;
   --  Presence per class and destination.
   type Presence_By_Class is array (Huffman_Class) of Presence_By_Index;
   --  The tables per class and destination.
   type Definition_By_Class is array (Huffman_Class) of Definition_By_Index;

   --  The tables per class and destination.
   --  @field Items Each class and destination's table; empty until defined.
   type Definition_Store is record
      Items : Definition_By_Class := [others => [others => (others => <>)]];
   end record;
   --  The tables of a Huffman_State on the heap: eight definitions are over two kilobytes.
   package Definition_Values is new Heap_Values (Definition_Store);

   --  The defined tables.
   --  @field Present Whether each class and destination has been defined.
   --  @field Tables Each class and destination's table; empty until defined.
   type Huffman_State is record
      Present : Presence_By_Class := [others => [others => False]];
      Tables : Definition_Values.Value;
   end record;
end Jpeglib.Internal.Huffman;
