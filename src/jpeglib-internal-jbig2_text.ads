with Jpeglib.Internal.JBIG2_Arith;
with Jpeglib.Internal.JBIG2_Generic;
with Jpeglib.Internal.JBIG2_Huffman;
with Jpeglib.Internal.JBIG2_Support;

package Jpeglib.Internal.JBIG2_Text is
   --  @summary
   --  The text region decoding procedure of T.88 6.4.
   --  @description
   --  Arithmetic and Huffman coded, with every reference corner,
   --  transposition, strip size, delta-S offset, combination operator and
   --  default pixel, and symbol instance refinement. A symbol dictionary uses
   --  it for aggregate coding (6.5.8.2).

   package Support renames Jpeglib.Internal.JBIG2_Support;
   package Arith renames Jpeglib.Internal.JBIG2_Arith;
   package Huffman renames Jpeglib.Internal.JBIG2_Huffman;
   package Generic_Region renames Jpeglib.Internal.JBIG2_Generic;

   --  REFCORNER, in the order of its codes (7.4.3.1.1).
   --  @enum Bottom_Left Code 0: instances are placed by their bottom left corner.
   --  @enum Top_Left Code 1: by their top left corner.
   --  @enum Bottom_Right Code 2: by their bottom right corner.
   --  @enum Top_Right Code 3: by their top right corner.
   type Corner is (Bottom_Left, Top_Left, Bottom_Right, Top_Right);

   --  SBHUFFFS, SBHUFFDS, SBHUFFDT, SBHUFFRDW, SBHUFFRDH, SBHUFFRDX,
   --  SBHUFFRDY and SBHUFFRSIZE.
   --  @field FS The table of first symbol S coordinates.
   --  @field DS The table of S coordinate deltas.
   --  @field DT The table of strip T deltas.
   --  @field RDW The table of refinement width deltas.
   --  @field RDH The table of refinement height deltas.
   --  @field RDX The table of refinement X offsets.
   --  @field RDY The table of refinement Y offsets.
   --  @field RSIZE The table of refinement data sizes.
   type Table_Set is record
      FS, DS, DT, RDW, RDH, RDX, RDY, RSIZE : Huffman.Table;
   end record;

   --  The parameters of a text region (T.88 Table 9).
   --  @field Huffman_Coded SBHUFF: Huffman coding instead of arithmetic coding.
   --  @field Refine SBREFINE: instances may be refinements of their symbols.
   --  @field Instances SBNUMINSTANCES: the number of symbol instances to place.
   --  @field Log_Strips LOGSBSTRIPS: the strip size is 2 ** Log_Strips.
   --  @field Default_Pixel SBDEFPIXEL; not read by Decode, whose caller fills Result with it.
   --  @field Operator SBCOMBOP: how instances combine with the region.
   --  @field Transposed TRANSPOSED: S runs down and T across.
   --  @field Reference REFCORNER: the instance corner placed at the decoded coordinates.
   --  @field DS_Offset SBDSOFFSET: added to every S coordinate delta.
   --  @field R_Template SBRTEMPLATE: the refinement template.
   --  @field R_Pixels SBRAT: the refinement adaptive template pixels.
   --  @field Fixed_Codes Huffman coding with the fixed-length symbol codes of 6.5.8.2.3
   --  (Fixed_Code_Length bits) instead of a symbol ID code table.
   --  @field Fixed_Code_Length The length in bits of those fixed symbol codes.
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
      Fixed_Codes       : Boolean := False;
      Fixed_Code_Length : Natural := 0;
   end record;

   --  Decodes the region into Result, which holds SBW x SBH pixels of
   --  SBDEFPIXEL. Symbols are SBSYMS. An arithmetic region reads through C
   --  (started by the caller); a Huffman region reads R, and decodes each
   --  refinement through C over the bytes its size field gives. Malformed or
   --  over-limit data fails through Support.Fail (Decode_Failure).
   --  @param S The decoding session: limits, allocation and the first error.
   --  @param P The region's parameters.
   --  @param Symbols SBSYMS, indexed by symbol ID from 0.
   --  @param Tables The Huffman tables of a Huffman region.
   --  @param Codes The symbol ID code table of a Huffman region without Fixed_Codes.
   --  @param C The arithmetic decoder.
   --  @param R The segment data reader.
   --  @param Result The region bitmap the instances are combined into.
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
   --  @param Value The dividend.
   --  @return Value / 2 rounded towards minus infinity.
   function Half (Value : Long_Long_Integer) return Long_Long_Integer is
     (if Value >= 0 then Value / 2 else (Value - 1) / 2);

   --  Decodes the refinement of Reference into a new Width x Height bitmap,
   --  through C over Data (First .. First + Size - 1) when Size >= 0 (the
   --  Huffman variants), else through C as it stands.
   --  @param S The decoding session.
   --  @param C The arithmetic decoder; started or restarted on the next Size bytes of R when Size >= 0.
   --  @param R The segment data reader; advanced past those Size bytes.
   --  @param Size The byte length of the refinement data, or negative for an arithmetic region.
   --  @param Template The refinement template.
   --  @param Pixels The refinement adaptive template pixels.
   --  @param Reference The symbol being refined.
   --  @param Width The width of the refined bitmap; negative fails.
   --  @param Height The height of the refined bitmap; negative fails.
   --  @param DX The reference's horizontal offset in the refined bitmap.
   --  @param DY The reference's vertical offset in the refined bitmap.
   --  @return The refined bitmap, allocated in S.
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
