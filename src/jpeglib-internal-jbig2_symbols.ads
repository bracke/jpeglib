with Jpeglib.Internal.JBIG2_Arith;
with Jpeglib.Internal.JBIG2_Generic;
with Jpeglib.Internal.JBIG2_Huffman;
with Jpeglib.Internal.JBIG2_Support;

--  The symbol dictionary decoding procedure of T.88 6.5: height classes,
--  direct (generic) coding, refinement/aggregate coding through the text
--  region decoding procedure, Huffman collective bitmaps (uncompressed or
--  MMR) and the export flags.
package Jpeglib.Internal.JBIG2_Symbols is

   package Support renames Jpeglib.Internal.JBIG2_Support;
   package Arith renames Jpeglib.Internal.JBIG2_Arith;
   package Huffman renames Jpeglib.Internal.JBIG2_Huffman;
   package Generic_Region renames Jpeglib.Internal.JBIG2_Generic;

   type Parameters is record
      Huffman_Coded : Boolean := False;
      Ref_Agg       : Boolean := False;
      Template      : Generic_Region.Template_Number := 0;
      Pixels        : Generic_Region.AT_Pixels := Generic_Region.Nominal (0);
      R_Template    : Generic_Region.Refinement_Template := 0;
      R_Pixels      : Generic_Region.AT_Pixels := Generic_Region.Refinement_Nominal;
      New_Symbols   : Long_Long_Integer := 0;
      Exported      : Long_Long_Integer := 0;
      DH, DW, BMSIZE, AGGINST : Huffman.Table;
   end record;

   --  Decodes the dictionary whose input symbols are Inputs, reading R (the
   --  Huffman variant) or C (the arithmetic variant, started by the caller
   --  on the coded data), and returns the exported symbols.
   procedure Decode
     (S        : in out Support.Session;
      P        : Parameters;
      Inputs   : Support.Bitmap_Vectors.Vector;
      C        : in out Arith.Coder;
      R        : in out Support.Reader;
      Exported : out Support.Bitmap_Vectors.Vector);

end Jpeglib.Internal.JBIG2_Symbols;
