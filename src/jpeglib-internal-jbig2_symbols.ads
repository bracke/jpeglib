with Jpeglib.Internal.JBIG2_Arith;
with Jpeglib.Internal.JBIG2_Generic;
with Jpeglib.Internal.JBIG2_Huffman;
with Jpeglib.Internal.JBIG2_Support;

package Jpeglib.Internal.JBIG2_Symbols is
   --  @summary
   --  The symbol dictionary decoding procedure of T.88 6.5.
   --  @description
   --  Height classes, direct (generic) coding, refinement/aggregate coding
   --  through the text region decoding procedure, Huffman collective bitmaps
   --  (uncompressed or MMR) and the export flags.

   package Support renames Jpeglib.Internal.JBIG2_Support;
   package Arith renames Jpeglib.Internal.JBIG2_Arith;
   package Huffman renames Jpeglib.Internal.JBIG2_Huffman;
   package Generic_Region renames Jpeglib.Internal.JBIG2_Generic;

   --  The parameters of a symbol dictionary (T.88 Table 13), from its segment header.
   --  @field Huffman_Coded SDHUFF: Huffman coding instead of arithmetic coding.
   --  @field Ref_Agg SDREFAGG: symbols are refinement/aggregate coded.
   --  @field Template SDTEMPLATE: the generic region template of directly coded symbols.
   --  @field Pixels SDAT: the adaptive template pixels of directly coded symbols.
   --  @field R_Template SDRTEMPLATE: the refinement template of refinement/aggregate coding.
   --  @field R_Pixels SDRAT: the refinement adaptive template pixels.
   --  @field New_Symbols SDNUMNEWSYMS: the number of symbols the dictionary defines.
   --  @field Exported SDNUMEXSYMS: the number of symbols it exports.
   --  @field DH SDHUFFDH: the Huffman table of height class deltas.
   --  @field DW SDHUFFDW: the Huffman table of symbol width deltas.
   --  @field BMSIZE SDHUFFBMSIZE: the Huffman table of collective bitmap sizes.
   --  @field AGGINST SDHUFFAGGINST: the Huffman table of aggregate instance counts.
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
   --  on the coded data), and returns the exported symbols. Malformed or
   --  over-limit data fails through Support.Fail (Decode_Failure).
   --  @param S The decoding session: limits, allocation and the first error.
   --  @param P The dictionary's parameters.
   --  @param Inputs The symbols of the referred-to dictionaries, in order.
   --  @param C The arithmetic decoder; used only when not P.Huffman_Coded or for refinements.
   --  @param R The segment data reader; used by the Huffman variant.
   --  @param Exported The exported symbols, inputs and new symbols in export-flag order.
   procedure Decode
     (S        : in out Support.Session;
      P        : Parameters;
      Inputs   : Support.Bitmap_Vectors.Vector;
      C        : in out Arith.Coder;
      R        : in out Support.Reader;
      Exported : out Support.Bitmap_Vectors.Vector);

end Jpeglib.Internal.JBIG2_Symbols;
