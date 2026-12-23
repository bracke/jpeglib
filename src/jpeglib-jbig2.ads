with Jpeglib.Decoding;
with Jpeglib.Results;
with Jpeglib.Streams;

package Jpeglib.JBIG2 is

   --  @summary
   --  JBIG2 (ITU-T T.88 | ISO/IEC 14492) bi-level page decoding.
   --  @description
   --  Decodes one page of a JBIG2 data stream with the generic decoding
   --  procedures of T.88: generic regions (arithmetic templates 0-3 with typical
   --  prediction and adaptive template pixels, the extended template of T.88
   --  Amendment 2 with twelve adaptive pixels, and MMR), generic refinement
   --  regions, symbol dictionaries and text regions (arithmetic and Huffman, with
   --  refinement and aggregation), pattern dictionaries and halftone regions,
   --  standard and user-supplied Huffman tables, and page composition with the
   --  five combination operators, striped pages and intermediate regions.
   --
   --  Decoding is two-phase and writes into caller storage: Read_Page_Info
   --  reports the page size, Required_Length says how many bytes Decode needs,
   --  and Decode writes the page as packed rows, most significant bit first,
   --  Row_Stride bytes per row, with 1 for a black (foreground) pixel as T.88
   --  defines it. PDF's /JBIG2Decode filter delivers 0 for black (PDF's 1-bit
   --  DeviceGray convention; Poppler inverts T.88's bits), so a PDF consumer
   --  inverts the bytes.
   --
   --  Every count, length, offset, size and index read from the data is checked
   --  before use, every limit in Options before the memory it bounds is
   --  allocated, and malformed or unsupported input ends with a failed result:
   --  no exception reaches the caller.
   --
   --  The extended template (T.88 (08/2018) 6.2.5.3 Figure 3(b), 7.4.6.2 bit
   --  4 EXTTEMPLATE, the 24-byte AT flags field of 7.4.6.3 Figure 50) is
   --  decoded in immediate, immediate lossless and intermediate generic
   --  regions with GBTEMPLATE 0; with MMR or GBTEMPLATE 1 to 3 the
   --  EXTTEMPLATE bit is unused (Table 2 note e)). It ends with
   --  Unsupported_Feature together with TPGDON, whose SLTP context T.88
   --  defines (Figure 8) for the Figure 3(a) template only. The file header
   --  flag of D.4.2 bit 2 that announces it is not required. The colour
   --  extension of Amendment 3 (the region flag, colour palette segments)
   --  and "necessary" extension segments end with Unsupported_Feature.

   --  How the segments are stored.
   --  @enum Embedded The organisation of T.88 D.3 that PDF uses: segments
   --  (header and data together) one after another, no file header. The page
   --  decoded is the one whose page information segment comes first.
   --  @enum File A .jb2/.jbig2 file (T.88 D.1, D.2): the file header, then the
   --  segments in the sequential or the random-access organisation, as the
   --  header says. The page decoded is Options.Page.
   type Organisation is (Embedded, File);

   --  The resource limits and the cancellation callback of a decode. The
   --  defaults admit any page a scanner or a PDF producer makes in practice
   --  (up to 2^30 pixels, about 64 000 x 16 000) and bound the memory and
   --  the time a hostile stream can take. Every limit is checked before the
   --  work or the memory it bounds.
   --  @field Max_Page_Pixels The largest page, width times height.
   --  @field Max_Region_Pixels The largest region, symbol, pattern collective
   --  bitmap or grey-scale image, width times height.
   --  @field Max_Symbols The most symbols all symbol dictionaries together may
   --  define, and the most a text region or dictionary may draw on.
   --  @field Max_Symbol_Instances The most symbol instances one text region
   --  (or one aggregation) may place.
   --  @field Max_Segments The most segments the data and the globals may hold
   --  together, and the most segments one segment may refer to.
   --  @field Max_Table_Lines The most lines a user-supplied Huffman table (a
   --  tables segment) may have. A text region's symbol ID code table has one
   --  line per symbol and is bounded by Max_Symbols.
   --  @field Max_Patterns The most patterns a pattern dictionary may define.
   --  @field Max_Aggregation_Instances The most symbol instances a symbol
   --  dictionary may aggregate into one symbol. Aggregation does not recurse
   --  (an aggregated symbol is drawn from symbols already decoded), so this
   --  and Max_Symbol_Instances bound its work.
   --  @field Max_Working_Bytes The most memory the decode may hold at once:
   --  the copy of the input, the page buffer, region, symbol and pattern
   --  bitmaps, grey-scale images and arithmetic coding contexts.
   --  @field Max_Pixel_Operations The most pixels the decode may decode, copy
   --  or draw in all; it bounds the time of streams whose regions overlap
   --  without end (a halftone grid of step 0, symbols placed again and again).
   --  @field Page The page a File organisation decodes, counted from 1.
   --  Ignored for Embedded.
   --  @field Continue Cooperative cancellation. When set, the decode calls it
   --  before every segment, for every region row, symbol, symbol instance and
   --  pattern, and at least once per 2,048 arithmetic decisions, MMR codes,
   --  Huffman prefix bits or bytes of Huffman range bits, each of which reads
   --  at most two bytes, so at least once per 4,096 bytes of input. On False
   --  the decode ends with Operation_Cancelled, and the output's contents are
   --  unspecified. It runs on the decoding task
   --  and must not call this package.
   type Options is record
      Max_Page_Pixels           : Pixel_Count := 2 ** 30;
      Max_Region_Pixels         : Pixel_Count := 2 ** 30;
      Max_Symbols               : Natural := 1_000_000;
      Max_Symbol_Instances      : Natural := 1_000_000;
      Max_Segments              : Natural := 100_000;
      Max_Table_Lines           : Natural := 4_096;
      Max_Patterns              : Natural := 65_536;
      Max_Aggregation_Instances : Natural := 65_536;
      Max_Working_Bytes         : Byte_Count := 1_024 * 1_024 * 1_024;
      Max_Pixel_Operations      : Long_Long_Integer := 2 ** 34;
      Page                      : Positive := 1;
      Continue                  : Decoding.Continue_Function := null;
   end record;

   --  A pixel value: 0 white (background), 1 black (foreground).
   subtype Pixel_Value is Natural range 0 .. 1;

   --  What the page information segment (T.88 7.4.8) says about the page.
   --  @field Width The page width in pixels, at least 1.
   --  @field Height The page height in pixels. For a page whose height was
   --  unknown when it was coded (Height_Defined False), the height its last
   --  end of stripe segment gives: the height Decode produces.
   --  @field Height_Defined False when the page information segment gives the
   --  height as unknown (0xFFFFFFFF), the page then being striped.
   --  @field Default_Pixel The value of every pixel before any region is drawn.
   --  @field Striped Whether the page may have end of stripe segments.
   --  @field Max_Stripe_Size The largest stripe the page information allows.
   --  @field X_Resolution Horizontal resolution in pixels per metre, 0 unknown.
   --  @field Y_Resolution Vertical resolution in pixels per metre, 0 unknown.
   --  @field Eventually_Lossless The page information's "page is eventually
   --  lossless" flag.
   --  @field Page_Number The page association of the page decoded.
   type Page_Info is record
      Width               : Natural := 0;
      Height              : Natural := 0;
      Height_Defined      : Boolean := True;
      Default_Pixel       : Pixel_Value := 0;
      Striped             : Boolean := False;
      Max_Stripe_Size     : Natural := 0;
      X_Resolution        : Long_Long_Integer := 0;
      Y_Resolution        : Long_Long_Integer := 0;
      Eventually_Lossless : Boolean := False;
      Page_Number         : Long_Long_Integer := 0;
   end record;

   --  Bytes per row of the page Decode writes: (Width + 7) / 8.
   --  @param Info The page.
   --  @return The row stride in bytes.
   function Row_Stride (Info : Page_Info) return Byte_Count;

   --  Bytes Decode writes: Row_Stride (Info) times Info.Height.
   --  @param Info The page.
   --  @return The length the output buffer must have at least.
   function Required_Length (Info : Page_Info) return Byte_Count;

   --  Reads the page information of the page to decode, without decoding any
   --  region. It parses every segment header of Globals and Data and, for a
   --  page of unknown height, finds the height its last end of stripe
   --  segment gives.
   --  @param Data The page's segments (Embedded) or the whole file (File).
   --  @param Globals Segments shared by pages, with page association 0, such
   --  as PDF's /JBIG2Globals stream; empty when there are none. Always in the
   --  embedded organisation.
   --  @param Opts Limits; the page must not exceed Opts.Max_Page_Pixels.
   --  @param Info The page information.
   --  @param Result Success, or why the page cannot be decoded.
   --  @param Kind How Data stores its segments.
   procedure Read_Page_Info
     (Data    : Streams.Byte_Array;
      Globals : Streams.Byte_Array;
      Opts    : Options;
      Info    : out Page_Info;
      Result  : out Results.Result;
      Kind    : Organisation := Embedded);

   --  Decodes the page into Output (Output'First onwards): Info.Height rows
   --  of Row_Stride (Info) bytes, most significant bit first, 1 for black.
   --  Bits past the page width in a row's last byte are 0. Output beyond
   --  Required_Length (Info) bytes is left as it was.
   --  @param Data The same data given to Read_Page_Info.
   --  @param Globals The same globals given to Read_Page_Info.
   --  @param Opts Limits and cancellation.
   --  @param Info The page information Read_Page_Info returned; a page
   --  information that does not match the data fails with Invalid_State.
   --  @param Output The caller's storage, at least Required_Length (Info)
   --  bytes long, which is checked before anything is written.
   --  @param Height The number of rows written: Info.Height on success, 0
   --  otherwise.
   --  @param Result Success or the first error.
   --  @param Kind How Data stores its segments.
   procedure Decode
     (Data    : Streams.Byte_Array;
      Globals : Streams.Byte_Array;
      Opts    : Options;
      Info    : Page_Info;
      Output  : in out Streams.Byte_Array;
      Height  : out Natural;
      Result  : out Results.Result;
      Kind    : Organisation := Embedded);

end Jpeglib.JBIG2;
