with Jpeglib.Internal.JBIG2_Arith;
with Jpeglib.Internal.JBIG2_Generic;
with Jpeglib.Internal.JBIG2_Huffman;
with Jpeglib.Internal.JBIG2_Support;

--  The text region decoding procedure of T.88 6.4, arithmetic and Huffman
--  coded, with every reference corner, transposition, strip size, delta-S
--  offset, combination operator and default pixel, and symbol instance
--  refinement. A symbol dictionary uses it for aggregate coding (6.5.8.2).
package Jpeglib.Internal.JBIG2_Text is

   package Support renames Jpeglib.Internal.JBIG2_Support;
   package Arith renames Jpeglib.Internal.JBIG2_Arith;
   package Huffman renames Jpeglib.Internal.JBIG2_Huffman;
   package Generic_Region renames Jpeglib.Internal.JBIG2_Generic;

   --  REFCORNER, in the order of its codes (7.4.3.1.1).
   type Corner is (Bottom_Left, Top_Left, Bottom_Right, Top_Right);

   --  SBHUFFFS, SBHUFFDS, SBHUFFDT, SBHUFFRDW, SBHUFFRDH, SBHUFFRDX,
   --  SBHUFFRDY and SBHUFFRSIZE.
   type Table_Set is record
      FS, DS, DT, RDW, RDH, RDX, RDY, RSIZE : Huffman.Table;
   end record;

   type Parameters is record
      Huffman_Coded : Boolean := False;
      Refine        : Boolean := False;
      Instances     : Long_Long_Integer := 0;
      Log_Strips    : Natural range 0 .. 3 := 0;
      Default_Pixel : Support.Bit := 0;
      Operator      : Support.Combination_Operator := Support.Op_Or;
      Transposed    : Boolean := False;
      Reference     : Corner := Top_Left;
      DS_Offset     : Integer := 0;
      R_Template    : Generic_Region.Refinement_Template := 0;
      R_Pixels      : Generic_Region.AT_Pixels := Generic_Region.Refinement_Nominal;
      --  Huffman coding with the fixed-length symbol codes of 6.5.8.2.3
      --  (Fixed_Code_Length bits) instead of a symbol ID code table.
      Fixed_Codes       : Boolean := False;
      Fixed_Code_Length : Natural := 0;
   end record;

   --  Decodes the region into Result, which holds SBW x SBH pixels of
   --  SBDEFPIXEL. Symbols are SBSYMS. An arithmetic region reads through C
   --  (started by the caller); a Huffman region reads R, and decodes each
   --  refinement through C over the bytes its size field gives.
   procedure Decode
     (S       : in out Support.Session;
      P       : Parameters;
      Symbols : Support.Bitmap_Vectors.Vector;
      Tables  : Table_Set;
      Codes   : Huffman.Table;
      C       : in out Arith.Coder;
      R       : in out Support.Reader;
      Result  : Support.Bitmap);

   --  floor (Value / 2).
   function Half (Value : Long_Long_Integer) return Long_Long_Integer is
     (if Value >= 0 then Value / 2 else (Value - 1) / 2);

   --  Decodes the refinement of Reference into a new Width x Height bitmap,
   --  through C over Data (First .. First + Size - 1) when Size >= 0 (the
   --  Huffman variants), else through C as it stands.
   function Refine_Symbol
     (S         : in out Support.Session;
      C         : in out Arith.Coder;
      R         : in out Support.Reader;
      Size      : Long_Long_Integer;
      Template  : Generic_Region.Refinement_Template;
      Pixels    : Generic_Region.AT_Pixels;
      Reference : Support.Bitmap;
      Width     : Long_Long_Integer;
      Height    : Long_Long_Integer;
      DX        : Long_Long_Integer;
      DY        : Long_Long_Integer) return Support.Bitmap;

end Jpeglib.Internal.JBIG2_Text;
