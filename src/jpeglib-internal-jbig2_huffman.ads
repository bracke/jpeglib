with Ada.Containers.Vectors;
with Jpeglib.Internal.JBIG2_Support;

package Jpeglib.Internal.JBIG2_Huffman is
   --  JBIG2 Huffman tables (T.88 Annex B): the standard tables B.1 to B.15,
   --  user-supplied tables (tables segments, B.2), the prefix code assignment of
   --  B.3 with a check that the lengths form a prefix code, value decoding with
   --  out-of-band, lower and upper range lines (B.4), and the run-length coded
   --  symbol ID code tables of text regions (7.4.3.1.7).

   --  The shared JBIG2 session, bitmap and reader primitives.
   package Support renames Jpeglib.Internal.JBIG2_Support;

   --  What a table line decodes to.
   --  @enum Normal Range_Low + the range bits.
   --  @enum Lower The lower range line: Range_Low - the range bits.
   --  @enum Upper The upper range line: Range_Low + the range bits.
   --  @enum Out_Of_Band The out-of-band value (OOB).
   type Line_Kind is (Normal, Lower, Upper, Out_Of_Band);

   --  A table line. Prefix_Length 0 means the line has no code.
   --  @field Prefix_Length The length of the line's prefix code (PREFLEN).
   --  @field Range_Length The number of range bits after the prefix (RANGELEN).
   --  @field Range_Low The first value of the range (RANGELOW); for a Lower line,
   --  the value the range bits are subtracted from.
   --  @field Kind What the line decodes to.
   type Line is record
      Prefix_Length : Natural := 0;
      Range_Length  : Natural := 0;
      Range_Low     : Long_Long_Integer := 0;
      Kind          : Line_Kind := Normal;
   end record;

   --  Table lines in line order.
   package Line_Vectors is new Ada.Containers.Vectors (Natural, Line);
   --  Line indices.
   package Index_Vectors is new Ada.Containers.Vectors (Natural, Natural);

   --  The longest prefix code a table may use.
   Max_Code_Length : constant := 32;

   --  Per code length: a count or a first code.
   type Length_Counts is array (0 .. Max_Code_Length) of Long_Long_Integer;
   --  Per code length: a position in Table.Order.
   type Length_Starts is array (0 .. Max_Code_Length) of Natural;

   --  A Huffman table and its code assignment.
   --  @field Lines The table lines.
   --  @field Has_OOB Whether the table has an out-of-band line.
   --  @field Max_Length The longest prefix length in use.
   --  @field First_Code The first code of each length (FIRSTCODE of B.3).
   --  @field Count The number of lines with each prefix length (LENCOUNT).
   --  @field Start Where each length's lines start in Order.
   --  @field Order Line indices by code length, then by line order.
   type Table is record
      Lines      : Line_Vectors.Vector;
      Has_OOB    : Boolean := False;
      Max_Length : Natural := 0;
      First_Code : Length_Counts := [others => 0];
      Count      : Length_Counts := [others => 0];
      Start      : Length_Starts := [others => 0];
      Order      : Index_Vectors.Vector;   --  line indices by code length, then by line order
   end record;

   --  Assigns the codes of B.3 to T.Lines and fails if the prefix lengths
   --  over-subscribe some length (do not form a prefix code).
   --  @param S The session; failures (Huffman_Invalid_Definition, also for a
   --  prefix or range length above 32) go through Support.Fail.
   --  @param T The table; every field but Lines is computed.
   procedure Build (S : in out Support.Session; T : in out Table);

   --  The number of a standard table, B.1 .. B.15.
   subtype Standard_Index is Positive range 1 .. 15;

   --  Standard table B.<Index>.
   --  @param S The session.
   --  @param Index The table number.
   --  @return The built table.
   function Standard (S : in out Support.Session; Index : Standard_Index) return Table;

   --  Reads a tables segment's data (B.2) from R.
   --  @param S The session; malformed data fails with Huffman_Invalid_Definition
   --  and more than Max_Table_Lines lines with Metadata_Limit_Exceeded.
   --  @param R The reader, at the segment data.
   --  @param T The built table.
   procedure Read_Table_Segment (S : in out Support.Session; R : in out Support.Reader; T : out Table);

   --  A decoded value, or out-of-band.
   --  @field OOB Whether the out-of-band line was decoded.
   --  @field Value The value; 0 when OOB.
   type Value is record
      OOB   : Boolean := False;
      Value : Long_Long_Integer := 0;
   end record;

   --  Decodes one value with T (B.4).
   --  @param S The session; a code that matches no line fails with
   --  Huffman_Invalid_Definition.
   --  @param R The reader, advanced past the code and its range bits.
   --  @param T A built table.
   --  @return The value or OOB.
   function Decode (S : in out Support.Session; R : in out Support.Reader; T : Table) return Value;

   --  Decodes one value that must not be OOB.
   --  @param S The session; OOB fails with Huffman_Invalid_Definition.
   --  @param R The reader.
   --  @param T A built table.
   --  @return The value.
   function Decode_Number (S : in out Support.Session; R : in out Support.Reader; T : Table) return Long_Long_Integer;

   --  Reads a text region's symbol ID code table for Symbols symbols
   --  (7.4.3.1.7) and aligns R to the next byte. Decode returns the symbol ID.
   --  @param S The session; malformed run codes fail with
   --  Huffman_Invalid_Definition.
   --  @param R The reader, at the run code lengths.
   --  @param Symbols The number of symbols (SBNUMSYMS).
   --  @param T The built table: line I codes symbol ID I.
   procedure Read_Symbol_Code_Table
     (S       : in out Support.Session;
      R       : in out Support.Reader;
      Symbols : Natural;
      T       : out Table);

end Jpeglib.Internal.JBIG2_Huffman;
