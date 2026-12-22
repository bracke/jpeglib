with Ada.Containers.Vectors;
with Jpeglib.Internal.JBIG2_Support;

--  JBIG2 Huffman tables (T.88 Annex B): the standard tables B.1 to B.15,
--  user-supplied tables (tables segments, B.2), the prefix code assignment of
--  B.3 with a check that the lengths form a prefix code, value decoding with
--  out-of-band, lower and upper range lines (B.4), and the run-length coded
--  symbol ID code tables of text regions (7.4.3.1.7).
package Jpeglib.Internal.JBIG2_Huffman is

   package Support renames Jpeglib.Internal.JBIG2_Support;

   type Line_Kind is (Normal, Lower, Upper, Out_Of_Band);

   --  A table line. Prefix_Length 0 means the line has no code.
   type Line is record
      Prefix_Length : Natural := 0;
      Range_Length  : Natural := 0;
      Range_Low     : Long_Long_Integer := 0;
      Kind          : Line_Kind := Normal;
   end record;

   package Line_Vectors is new Ada.Containers.Vectors (Natural, Line);
   package Index_Vectors is new Ada.Containers.Vectors (Natural, Natural);

   Max_Code_Length : constant := 32;

   type Length_Counts is array (0 .. Max_Code_Length) of Long_Long_Integer;
   type Length_Starts is array (0 .. Max_Code_Length) of Natural;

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
   procedure Build (S : in out Support.Session; T : in out Table);

   subtype Standard_Index is Positive range 1 .. 15;

   --  Standard table B.<Index>.
   function Standard (S : in out Support.Session; Index : Standard_Index) return Table;

   --  Reads a tables segment's data (B.2) from R.
   procedure Read_Table_Segment (S : in out Support.Session; R : in out Support.Reader; T : out Table);

   type Value is record
      OOB   : Boolean := False;
      Value : Long_Long_Integer := 0;
   end record;

   --  Decodes one value with T (B.4).
   function Decode (S : in out Support.Session; R : in out Support.Reader; T : Table) return Value;

   --  Decodes one value that must not be OOB.
   function Decode_Number (S : in out Support.Session; R : in out Support.Reader; T : Table) return Long_Long_Integer;

   --  Reads a text region's symbol ID code table for Symbols symbols
   --  (7.4.3.1.7) and aligns R to the next byte. Decode returns the symbol ID.
   procedure Read_Symbol_Code_Table
     (S       : in out Support.Session;
      R       : in out Support.Reader;
      Symbols : Natural;
      T       : out Table);

end Jpeglib.Internal.JBIG2_Huffman;
