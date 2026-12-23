with Ada.Containers.Vectors;
with Interfaces;
with Jpeglib.Streams;

--  A JBIG2 encoder for tests only: it produces T.88 segments from known
--  bitmaps so that every decoding feature has inputs whose answer is known.
--  It is written from T.88 independently of the decoder's internals (its own
--  MQ coder, contexts gathered pixel by pixel, its own Huffman code
--  assignment and MMR coder), and its output is cross-checked against
--  Poppler's JBIG2 decoder by jpeglib_jbig2_oracle, so that the encoder and
--  the decoder cannot share one misunderstanding unnoticed.
package Jpeglib_Testing.JBIG2_Encoder is

   subtype Bit is Natural range 0 .. 1;

   package Bit_Vectors is new Ada.Containers.Vectors (Natural, Bit);
   package Natural_Vectors is new Ada.Containers.Vectors (Natural, Natural);

   --  A test bitmap: Width x Height pixels, row by row.
   type Image is record
      Width  : Natural := 0;
      Height : Natural := 0;
      Pixels : Bit_Vectors.Vector;
   end record;

   function Blank (Width, Height : Natural; Value : Bit := 0) return Image;
   --  The pixel at (X, Y); 0 outside.
   function Get (I : Image; X, Y : Integer) return Bit;
   procedure Set (I : in out Image; X, Y : Integer; Value : Bit);
   --  A deterministic pseudo-random pattern with some structure (text-like
   --  strokes over noise) of the given density in percent.
   function Pattern (Width, Height : Natural; Seed : Positive; Density : Natural := 30) return Image;
   --  Rows of text: '#' or 'X' black, anything else white.
   function From_Text (Rows : String; Width : Positive) return Image;
   --  The packed rows (MSB first, (Width + 7) / 8 bytes per row) of I.
   function Packed (I : Image) return Jpeglib.Streams.Byte_Array;
   --  Draws Src into Dst at (X, Y) with operator Op (0 OR .. 4 REPLACE).
   procedure Draw (Dst : in out Image; Src : Image; X, Y : Integer; Op : Natural);
   function Sub_Image (I : Image; X, Y, Width, Height : Integer) return Image;

   package Byte_Vectors is new Ada.Containers.Vectors (Positive, Jpeglib.Byte, Jpeglib."=");
   subtype Bytes is Byte_Vectors.Vector;

   function To_Array (V : Bytes) return Jpeglib.Streams.Byte_Array;
   procedure Put_U8 (V : in out Bytes; Value : Long_Long_Integer);
   procedure Put_U16 (V : in out Bytes; Value : Long_Long_Integer);
   procedure Put_U32 (V : in out Bytes; Value : Long_Long_Integer);
   procedure Append (V : in out Bytes; Data : Bytes);

   ---------------------------------------------------------------------
   --  MQ arithmetic encoder (T.88 E.2)

   --  One adaptive probability state: the Table E.1 index and the MPS.
   type Context is record
      Index : Interfaces.Unsigned_8 := 0;
      MPS   : Interfaces.Unsigned_8 := 0;
   end record;

   type Context_Array is array (Natural range <>) of Context;

   type MQ_Encoder is record
      A, C   : Interfaces.Unsigned_32 := 0;
      CT     : Natural := 0;
      Output : Bytes;
   end record;

   procedure Init (E : in out MQ_Encoder);
   procedure Encode (E : in out MQ_Encoder; Item : in out Context; D : Bit);
   --  FLUSH with the 0xFF 0xAC marker; returns the coded bytes.
   function Finish (E : in out MQ_Encoder) return Bytes;

   --  The integer arithmetic encoding procedures of Annex A.
   type Integer_Kind is (IAAI, IADH, IADS, IADT, IADW, IAEX, IAFS, IAIT, IARDH, IARDW, IARDX, IARDY, IARI);

   --  An arithmetic coder with every JBIG2 context set (about 290 KB:
   --  allocate it on the heap).
   type Arith is record
      E        : MQ_Encoder;
      GB       : Context_Array (0 .. 65_535);
      GR       : Context_Array (0 .. 8_191);
      Ints     : Context_Array (0 .. 13 * 512 - 1);
      IAID     : Context_Array (0 .. 2 ** 16 - 1);
      Code_Len : Natural range 0 .. 15 := 0;
   end record;

   --  Resets every context and starts a new MQ code stream.
   procedure Start (A : in out Arith; Code_Length : Natural := 0);
   --  Starts a new MQ code stream, keeping the contexts.
   procedure Restart (A : in out Arith);
   --  Resets the IAID contexts for codes of Code_Length bits.
   procedure Set_Code_Length (A : in out Arith; Code_Length : Natural);
   procedure Encode_Integer (A : in out Arith; Kind : Integer_Kind; Value : Long_Long_Integer);
   procedure Encode_OOB (A : in out Arith; Kind : Integer_Kind);
   procedure Encode_ID (A : in out Arith; Value : Natural);

   type AT_Pixel is record
      X, Y : Integer := 0;
   end record;
   type AT_Pixels is array (1 .. 4) of AT_Pixel;

   function Nominal (Template : Natural) return AT_Pixels;
   Refinement_Nominal : constant AT_Pixels := [(-1, -1), (-1, -1), (0, 0), (0, 0)];

   --  Generic region encoding (6.2.5) of I; Skip's 1 pixels are not coded
   --  when Use_Skip.
   procedure Encode_Generic
     (A        : in out Arith;
      I        : Image;
      Template : Natural;
      TPGDON   : Boolean;
      Pixels   : AT_Pixels;
      Use_Skip : Boolean := False;
      Skip     : Image := (others => <>));

   --  The twelve adaptive pixels of the extended template (T.88 Amendment 2:
   --  GBTEMPLATE 0, EXTTEMPLATE 1) and their nominal locations (Table 5).
   type Extended_AT_Pixels is array (1 .. 12) of AT_Pixel;
   Extended_Nominal : constant Extended_AT_Pixels :=
     [(-2, 0), (0, -2), (-2, -1), (-1, -2), (1, -2), (2, -1), (-3, 0), (-4, 0), (2, -2), (3, -1), (-2, -2), (-3, -1)];

   --  Generic region encoding (6.2.5) of I with the extended template of
   --  Figure 3(b), without typical prediction.
   procedure Encode_Generic_Extended (A : in out Arith; I : Image; Pixels : Extended_AT_Pixels);

   --  Generic refinement encoding (6.3.5) of I against Reference.
   procedure Encode_Refinement
     (A         : in out Arith;
      I         : Image;
      Reference : Image;
      DX, DY    : Integer;
      Template  : Natural;
      TPGRON    : Boolean;
      Pixels    : AT_Pixels);

   ---------------------------------------------------------------------
   --  Bits and Huffman tables (Annex B)

   type Bit_Writer is record
      Output : Bytes;
      Count  : Natural := 0;   --  bits used in the last byte, 0 when aligned
   end record;

   procedure Put_Bits (W : in out Bit_Writer; Value : Long_Long_Integer; Count : Natural);
   procedure Align (W : in out Bit_Writer);

   type Line_Kind is (Normal, Lower, Upper, Out_Of_Band);
   type Table_Line is record
      Prefix_Length : Natural := 0;
      Range_Length  : Natural := 0;
      Range_Low     : Long_Long_Integer := 0;
      Kind          : Line_Kind := Normal;
      Code          : Long_Long_Integer := 0;
   end record;
   package Line_Vectors is new Ada.Containers.Vectors (Positive, Table_Line);

   type Table is record
      Lines : Line_Vectors.Vector;
   end record;

   --  Assigns the codes of B.3.
   procedure Assign (T : in out Table);
   --  Standard table B.<N> (1 .. 15).
   function Standard (N : Positive) return Table;
   --  A user table from normal lines (prefix, range length) starting at Low,
   --  with lower/upper range line prefix lengths and an optional OOB line.
   function User_Table
     (Low       : Long_Long_Integer;
      Prefixes  : Jpeglib.Streams.Byte_Array;
      Ranges    : Jpeglib.Streams.Byte_Array;
      Lower_Prefix, Upper_Prefix : Natural;
      OOB_Prefix : Natural := 0) return Table;
   --  The tables segment data (B.2) for a user table made by User_Table.
   function Table_Segment_Data (T : Table; Prefix_Bits, Range_Bits : Positive) return Bytes;
   procedure Put_Value (W : in out Bit_Writer; T : Table; Value : Long_Long_Integer);
   procedure Put_OOB (W : in out Bit_Writer; T : Table);

   ---------------------------------------------------------------------
   --  MMR (T.6) encoding, black = 1

   --  MMR codes for I, padded to a byte, with an EOFB when End_Of_Block.
   function Encode_MMR (I : Image; End_Of_Block : Boolean := True) return Bytes;

   ---------------------------------------------------------------------
   --  Segments

   --  A segment: header (7.2) and data. Page is the page association.
   function Segment
     (Number    : Long_Long_Integer;
      Kind      : Natural;
      Page      : Long_Long_Integer;
      Data      : Bytes;
      Refs      : Jpeglib.Streams.Byte_Array := [1 .. 0 => 0];
      Long_Page : Boolean := False;
      Unknown_Length : Boolean := False) return Bytes;

   --  The header only, with the data length given.
   function Segment_Header
     (Number : Long_Long_Integer;
      Kind   : Natural;
      Page   : Long_Long_Integer;
      Length : Long_Long_Integer;
      Refs   : Jpeglib.Streams.Byte_Array := [1 .. 0 => 0];
      Long_Refs : Boolean := False;
      Long_Page : Boolean := False) return Bytes;

   function Page_Info_Data
     (Width, Height   : Long_Long_Integer;
      Default_Pixel   : Bit := 0;
      Default_Op      : Natural := 0;
      Striped         : Boolean := False;
      Max_Stripe      : Natural := 0;
      Lossless        : Boolean := True;
      Aux_Buffers     : Boolean := False;
      Refinements     : Boolean := False;
      Override        : Boolean := True) return Bytes;

   function Region_Info (Width, Height, X, Y : Long_Long_Integer; Op : Natural := 0) return Bytes;

   --  A generic region segment's data (7.4.6).
   function Generic_Region_Data
     (I        : Image;
      X, Y     : Long_Long_Integer;
      Op       : Natural := 0;
      MMR      : Boolean := False;
      Template : Natural := 0;
      TPGDON   : Boolean := False;
      Pixels   : AT_Pixels := Nominal (0);
      Unknown_Length : Boolean := False;
      EOFB     : Boolean := True) return Bytes;

   --  A generic region segment's data (7.4.6) with EXTTEMPLATE 1: flags
   --  0x10 (plus 0x08 when TPGDON, for which no coding is defined: the coded
   --  data then is that of TPGDON 0), the 24-byte AT flags field of Figure 50.
   function Extended_Generic_Region_Data
     (I      : Image;
      X, Y   : Long_Long_Integer;
      Pixels : Extended_AT_Pixels := Extended_Nominal;
      Op     : Natural := 0;
      TPGDON : Boolean := False;
      Unknown_Length : Boolean := False) return Bytes;

   --  A generic refinement region segment's data (7.4.7).
   function Refinement_Region_Data
     (I         : Image;
      Reference : Image;
      X, Y      : Long_Long_Integer;
      Op        : Natural := 4;
      Template  : Natural := 0;
      TPGRON    : Boolean := False;
      Pixels    : AT_Pixels := Refinement_Nominal) return Bytes;

   package Image_Vectors is new Ada.Containers.Vectors (Natural, Image);

   --  A symbol instance of a text region: the symbol, its placement
   --  coordinates (SI, TI of 6.4.5) and, when Refine, the refinement
   --  deltas and the bitmap the refinement produces.
   type Instance is record
      ID       : Natural := 0;
      S, T     : Integer := 0;
      Refine   : Boolean := False;
      RDW, RDH, RDX, RDY : Integer := 0;
      Refined  : Image;
   end record;
   package Instance_Vectors is new Ada.Containers.Vectors (Positive, Instance);

   type Text_Options is record
      Huffman       : Boolean := False;
      Refine        : Boolean := False;
      Log_Strips    : Natural := 0;
      Corner        : Natural := 1;   --  0 BL, 1 TL, 2 BR, 3 TR
      Transposed    : Boolean := False;
      Op            : Natural := 0;
      Default_Pixel : Bit := 0;
      DS_Offset     : Integer := 0;
      R_Template    : Natural := 0;
      R_Pixels      : AT_Pixels := Refinement_Nominal;
      FS_Sel, DS_Sel, DT_Sel : Natural := 0;
      RDW_Sel, RDH_Sel, RDX_Sel, RDY_Sel, RSIZE_Sel : Natural := 0;
      --  Symbol ID code lengths (Huffman); empty means equal lengths.
      Code_Lengths  : Natural_Vectors.Vector;
   end record;

   --  User tables for the selections that choose 3 (or 1 for RSIZE), in the
   --  order of 7.4.3.1.6.
   package Table_Vectors is new Ada.Containers.Vectors (Positive, Table);

   --  The coded part of a text region (everything after the region
   --  information and flags), which the aggregate coding of a symbol
   --  dictionary reuses: Symbols are SBSYMS. Instances are coded strip by
   --  strip (a stable sort on the strip), each strip's in the given order;
   --  Render_Text draws them in the same order.
   procedure Encode_Text_Body
     (A         : in out Arith;
      W         : in out Bit_Writer;
      O         : Text_Options;
      Symbols   : Image_Vectors.Vector;
      Given     : Instance_Vectors.Vector;
      User      : Table_Vectors.Vector;
      Fixed_Code_Length : Integer := -1);

   --  A text region segment's data (7.4.3).
   function Text_Region_Data
     (Width, Height : Long_Long_Integer;
      X, Y          : Long_Long_Integer;
      Region_Op     : Natural;
      O             : Text_Options;
      Symbols       : Image_Vectors.Vector;
      Instances     : Instance_Vectors.Vector;
      User          : Table_Vectors.Vector := Table_Vectors.Empty_Vector) return Bytes;

   --  A new symbol of a dictionary: its bitmap and, for refinement/
   --  aggregate coding, either one refinement of an earlier symbol or a list
   --  of instances (an aggregation, positions relative to the symbol's top
   --  left, Corner TOPLEFT).
   type New_Symbol is record
      Bitmap     : Image;
      Refine_ID  : Natural := 0;
      RDX, RDY   : Integer := 0;
      Aggregate  : Instance_Vectors.Vector;
   end record;
   package New_Symbol_Vectors is new Ada.Containers.Vectors (Positive, New_Symbol);

   type Dictionary_Options is record
      Huffman      : Boolean := False;
      Ref_Agg      : Boolean := False;
      Template     : Natural := 0;
      Pixels       : AT_Pixels := Nominal (0);
      R_Template   : Natural := 0;
      R_Pixels     : AT_Pixels := Refinement_Nominal;
      DH_Sel, DW_Sel, BMSIZE_Sel, AGGINST_Sel : Natural := 0;
      --  Huffman collective bitmaps: MMR, else uncompressed.
      MMR_Collective : Boolean := True;
      Context_Used, Context_Retained : Boolean := False;
   end record;

   --  A symbol dictionary segment's data (7.4.2). New symbols are coded in
   --  the given order, a new height class whenever the height changes.
   --  Export (I) says whether input-then-new symbol I is exported.
   --  Inputs are SDINSYMS. Arithmetic state is taken from and left in A
   --  (for context reuse); A is restarted unless Context_Used.
   --  The bitmap of an aggregated symbol is replaced by the aggregation's
   --  rendering.
   function Symbol_Dictionary_Data
     (A       : in out Arith;
      O       : Dictionary_Options;
      Inputs  : Image_Vectors.Vector;
      Symbols : in out New_Symbol_Vectors.Vector;
      Export  : Bit_Vectors.Vector;
      User    : Table_Vectors.Vector := Table_Vectors.Empty_Vector) return Bytes;

   --  A pattern dictionary segment's data (7.4.4).
   function Pattern_Dictionary_Data
     (Patterns : Image_Vectors.Vector;
      MMR      : Boolean;
      Template : Natural := 0) return Bytes;

   type Halftone_Options is record
      MMR           : Boolean := False;
      Template      : Natural := 0;
      Enable_Skip   : Boolean := False;
      Op            : Natural := 0;
      Default_Pixel : Bit := 0;
      Grid_Width, Grid_Height : Long_Long_Integer := 0;
      Grid_X, Grid_Y : Long_Long_Integer := 0;
      Step_X, Step_Y : Long_Long_Integer := 0;
   end record;

   --  A halftone region segment's data (7.4.5): Values are the grid's grey
   --  values row by row; Patterns gives the pattern size for HSKIP.
   function Halftone_Region_Data
     (Width, Height : Long_Long_Integer;
      X, Y          : Long_Long_Integer;
      Region_Op     : Natural;
      O             : Halftone_Options;
      Pattern_Count : Natural;
      Pattern_Width, Pattern_Height : Natural;
      Values        : Natural_Vectors.Vector) return Bytes;

   --  The bitmap the halftone decoding procedure gives for these values.
   function Render_Halftone
     (Width, Height : Natural;
      O             : Halftone_Options;
      Patterns      : Image_Vectors.Vector;
      Values        : Natural_Vectors.Vector) return Image;

   --  The bitmap the text region decoding procedure gives.
   function Render_Text
     (Width, Height : Natural;
      O             : Text_Options;
      Symbols       : Image_Vectors.Vector;
      Instances     : Instance_Vectors.Vector) return Image;

   --  The JBIG2 file header (D.4).
   function File_Header (Sequential : Boolean; Pages : Natural) return Bytes;

end Jpeglib_Testing.JBIG2_Encoder;
