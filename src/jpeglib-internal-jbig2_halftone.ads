with Jpeglib.Internal.JBIG2_Arith;
with Jpeglib.Internal.JBIG2_Generic;
with Jpeglib.Internal.JBIG2_Support;

--  The pattern dictionary decoding procedure (T.88 6.7) and the halftone
--  region decoding procedure (6.6) with the grey-scale image decoding
--  procedure of Annex C: MMR or arithmetic bitplanes, Gray coded, skipped
--  grid cells, grid vectors and the five combination operators.
package Jpeglib.Internal.JBIG2_Halftone is

   package Support renames Jpeglib.Internal.JBIG2_Support;
   package Arith renames Jpeglib.Internal.JBIG2_Arith;
   package Generic_Region renames Jpeglib.Internal.JBIG2_Generic;

   --  Decodes GRAYMAX + 1 patterns of Width x Height from R (MMR) or C
   --  (arithmetic, started by the caller).
   procedure Decode_Patterns
     (S        : in out Support.Session;
      MMR      : Boolean;
      Template : Generic_Region.Template_Number;
      Width    : Natural;
      Height   : Natural;
      Gray_Max : Long_Long_Integer;
      C        : in out Arith.Coder;
      R        : in out Support.Reader;
      Patterns : out Support.Bitmap_Vectors.Vector);

   type Parameters is record
      MMR           : Boolean := False;
      Template      : Generic_Region.Template_Number := 0;
      Enable_Skip   : Boolean := False;
      Operator      : Support.Combination_Operator := Support.Op_Or;
      Default_Pixel : Support.Bit := 0;
      Grid_Width    : Long_Long_Integer := 0;
      Grid_Height   : Long_Long_Integer := 0;
      Grid_X        : Long_Long_Integer := 0;
      Grid_Y        : Long_Long_Integer := 0;
      Step_X        : Long_Long_Integer := 0;
      Step_Y        : Long_Long_Integer := 0;
   end record;

   --  Decodes the halftone region into Result, which holds HBW x HBH pixels of
   --  HDEFPIXEL.
   procedure Decode_Region
     (S        : in out Support.Session;
      P        : Parameters;
      Patterns : Support.Bitmap_Vectors.Vector;
      C        : in out Arith.Coder;
      R        : in out Support.Reader;
      Result   : Support.Bitmap);

end Jpeglib.Internal.JBIG2_Halftone;
