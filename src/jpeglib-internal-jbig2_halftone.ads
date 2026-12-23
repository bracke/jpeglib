with Jpeglib.Internal.JBIG2_Arith;
with Jpeglib.Internal.JBIG2_Generic;
with Jpeglib.Internal.JBIG2_Support;

package Jpeglib.Internal.JBIG2_Halftone is
   --  @summary
   --  JBIG2 pattern dictionaries and halftone regions.
   --  @description
   --  The pattern dictionary decoding procedure (T.88 6.7) and the halftone
   --  region decoding procedure (6.6) with the grey-scale image decoding
   --  procedure of Annex C: MMR or arithmetic bitplanes, Gray coded, skipped
   --  grid cells, grid vectors and the five combination operators.

   --  Sessions, readers and bitmaps.
   package Support renames Jpeglib.Internal.JBIG2_Support;
   --  The JBIG2 arithmetic decoder.
   package Arith renames Jpeglib.Internal.JBIG2_Arith;
   --  Generic region decoding, used for the patterns and the grey-scale bitplanes.
   package Generic_Region renames Jpeglib.Internal.JBIG2_Generic;

   --  Decodes GRAYMAX + 1 patterns of Width x Height from R (MMR) or C
   --  (arithmetic, started by the caller).
   --  @param S The decoding session; failures (too many patterns, limits, cancellation, bad data)
   --  are recorded in it and raise Decode_Failure.
   --  @param MMR HDMMR: the collective bitmap is MMR coded rather than arithmetic coded.
   --  @param Template HDTEMPLATE: the generic region template for arithmetic decoding.
   --  @param Width HDPW: the width of each pattern in pixels.
   --  @param Height HDPH: the height of each pattern in pixels.
   --  @param Gray_Max GRAYMAX: the largest grey-scale value, one less than the pattern count.
   --  @param C The arithmetic decoder, used when MMR is False.
   --  @param R The segment data reader, used when MMR is True.
   --  @param Patterns The decoded patterns, pattern G at index G.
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

   --  The halftone region segment's parameters (T.88 7.4.5.1).
   --  @field MMR HMMR: the grey-scale bitplanes are MMR coded.
   --  @field Template HTEMPLATE: the generic region template for arithmetic bitplanes.
   --  @field Enable_Skip HENABLESKIP: grid cells whose pattern lies wholly outside the region are skipped.
   --  @field Operator HCOMBOP: how each pattern is combined with the region.
   --  @field Default_Pixel HDEFPIXEL: the region's initial pixel value.
   --  @field Grid_Width HGW: grid cells across.
   --  @field Grid_Height HGH: grid cells down.
   --  @field Grid_X HGX: the grid origin's X, in 1/256 pixel.
   --  @field Grid_Y HGY: the grid origin's Y, in 1/256 pixel.
   --  @field Step_X HRX: the grid vector's X, in 1/256 pixel.
   --  @field Step_Y HRY: the grid vector's Y, in 1/256 pixel.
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
   --  @param S The decoding session; failures (no patterns, a grey value without a pattern, limits,
   --  cancellation, bad data) are recorded in it and raise Decode_Failure.
   --  @param P The region segment's parameters.
   --  @param Patterns The referenced pattern dictionary's patterns, all of one size.
   --  @param C The arithmetic decoder, used when P.MMR is False.
   --  @param R The segment data reader, used when P.MMR is True.
   --  @param Result The region bitmap the patterns are drawn into; its storage is updated in place.
   procedure Decode_Region
     (S        : in out Support.Session;
      P        : Parameters;
      Patterns : Support.Bitmap_Vectors.Vector;
      C        : in out Arith.Coder;
      R        : in out Support.Reader;
      Result   : Support.Bitmap);

end Jpeglib.Internal.JBIG2_Halftone;
