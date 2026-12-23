with Interfaces;
with Jpeglib.Results;
with Jpeglib.Streams;

--  @summary
--  JPEG 2000 Part 1 decoding (ISO/IEC 15444-1, ITU-T T.800) of raw
--  codestreams, JP2 files and the first codestream of JPX files.
--  @description
--  Decoding is two-phase and caller-owned. Read_Header parses the container
--  and the codestream headers and reports the image area, the output
--  channels and the colour specification; the caller then provides a
--  Sample_Array of Required_Length (Info) samples and calls Decode, which
--  parses the input again, checks that the storage is large enough before
--  writing anything, and writes every output channel. Decode_Tiles instead
--  passes each decoded tile to a caller procedure and needs no output
--  storage; Working_Bytes_Needed reports the exact working memory a decode
--  will hold, so that a caller can reserve it beforehand.
--
--  Output layout: the channel planes follow one another in channel order;
--  channel K's plane starts at Output'First + Channel_Offset (Info, K) and
--  holds Info.Channel (K).Width * Info.Channel (K).Height samples in
--  row-major order (row 0 first, left to right). A channel's sample grid is
--  its component's grid on the reference canvas: with sub-sampling factors
--  XR and YR and image area X0 .. X1 - 1, Y0 .. Y1 - 1 (canvas coordinates),
--  its width is ceil (X1 / XR) - ceil (X0 / XR) and its height
--  ceil (Y1 / YR) - ceil (Y0 / YR). Samples keep their native precision:
--  unsigned channels lie in 0 .. 2 ** Precision - 1, signed channels in
--  -2 ** (Precision - 1) .. 2 ** (Precision - 1) - 1. Decode writes 32-bit
--  samples and refuses (Unsupported_Feature) a channel that does not fit
--  them (unsigned precision above 31, signed above 32); Decode_Wide writes
--  64-bit samples and accepts every Part 1 precision (1 .. 38).
--
--  Output channels: in a JP2 file with a palette (pclr) and component
--  mapping (cmap), the channels are the cmap entries, each either a
--  component taken directly or a palette column indexed by a component
--  (the index is clamped to the palette); a palette channel has the
--  palette column's precision and signedness. Otherwise the channels are
--  the codestream components in order. The channel definition box (cdef)
--  is reported per channel (type and association) and does not reorder
--  the output.
--
--  Failures are values: malformed, truncated or unsupported input, an
--  exceeded limit, too little caller storage or a cancelled decode returns
--  a failed Results.Result and never raises. Error codes used:
--  Marker_Expected, Marker_Unexpected, Segment_Invalid_Length and
--  Segment_Boundary_Exceeded (structure), Frame_Invalid_Definition (SIZ,
--  ihdr), Scan_Invalid_Definition (COD, COC, POC, SOT), Table_Invalid_Definition
--  (QCD, QCC, RGN, pclr, cmap, cdef), Coefficient_Invalid_Encoding (packet
--  headers, code-block data), Source_Unexpected_EOI (truncation),
--  Unsupported_Feature (JPX/Part 2 or Part 15 features, precision beyond
--  the output type), Pixel_Count_Exceeded (a sample, component, tile,
--  layer, precinct, code-block or packet limit), Output_Limit_Exceeded
--  (working memory limit, caller storage too small), Metadata_Limit_Exceeded
--  (box nesting), Integer_Overflow, Operation_Cancelled, and
--  Internal_Invariant_Failed, which reports a defect in the decoder itself
--  (a check that failed where the decoder's own validation should have
--  prevented it) rather than a property of the input.
--
--  Resolution reduction: with Options.Reduce = N > 0, Decode discards the N
--  highest resolution levels of every tile-component and writes the image
--  at resolution NL - N (ISO/IEC 15444-1 B.5, B.6: a tile-component
--  tcx0 .. tcx1 - 1 becomes ceil (tcx0 / 2 ** N) .. ceil (tcx1 / 2 ** N) - 1,
--  equation B-15), like OpenJPEG's reduce parameter: a channel's grid is
--  ceil (ceil (X1 / XR) / 2 ** N) - ceil (ceil (X0 / XR) / 2 ** N) wide (and
--  likewise high), possibly 0. The discarded subbands' packets are parsed,
--  as the packet headers require, but their code-blocks are neither kept
--  nor decoded. N may not exceed the smallest number of decomposition levels
--  of any tile-component (Header_Info.Levels as Read_Reduced_Header reports
--  it); a larger N fails with Invalid_State and writes nothing. Read_Header
--  ignores Options.Reduce and reports the full geometry; Read_Reduced_Header
--  reports the geometry Decode writes, which Required_Length and
--  Channel_Offset then use.
--
--  JPX files (ISO/IEC 15444-2 Annex M, ITU-T T.801 (06/2021); clause
--  numbers below are of that text): a file whose File Type box has brand
--  'jpx ', or that lists 'jpx ' or 'jpxb' as compatible without brand
--  'jp2 ', is read by the JPX rules (M.2.1, M.8; Header_Info.JPX); one with
--  brand 'jp2 ' by the JP2 rules. The first codestream (M.5.1.3: the first
--  Contiguous Codestream or Fragment Table box at the top level) is decoded
--  as compositing layer 0. Its header is the jp2h box (which may lie
--  anywhere at the top level, or be absent) overridden, as M.5.2.1, M.11.6
--  and M.11.7 say, by the first Codestream Header box (ihdr, pclr, cmap) and
--  the first Compositing Layer Header box (a Colour Group box replacing the
--  jp2h colr boxes, cdef, opct, pxfm). Of several colr boxes (M.3.1,
--  M.11.7.2) the one with method 1 (enumerated), 2 (restricted ICC) or 3
--  (any ICC) and the highest PREC is used, ties going to the lower APPROX
--  (1 .. 4; 0 last), then to the first; methods 4 (vendor), 5
--  (parameterized) and reserved ones are skipped, and when none is usable
--  Colour is Other_Method. EnumCS is reported raw (Table M.25 constants
--  below) with the CIELab and CIEJab EP words (M.11.7.4), all of them or
--  none; samples are never converted between colour spaces. The Opacity box
--  (M.11.7.6) is reported as Header_Info.Opacity: Otyp 0 and 1 set the
--  channel types (last channel opacity), Otyp 2 the per-channel chroma key.
--  A Fragment Table box (M.4, M.11.3) is assembled into working memory
--  (counted against Max_Working_Bytes) from fragments in this file (data
--  reference 0) that lie within it; a fragment in another resource (a
--  Data Reference box URL) is Unsupported_Feature and is never fetched.
--  The Reader Requirements box (M.11.1) is checked for consistency when
--  present and not required. Refused with Unsupported_Feature: a first
--  compositing layer made of other or several codestreams (creg, M.11.7.7),
--  a Cross-Reference box standing for a header box (M.11.4), header boxes
--  only in Compositing Layer Extensions boxes (M.11.21), a first
--  codestream in a Multiple Codestream box (M.11.23), and non-integer pixel
--  formats (pxfm, M.11.7.8). Composition, animation and other codestreams
--  are not read; other boxes are skipped (M.12).
--
--  Not decoded: Part 2 codestream extensions (arbitrary wavelets, multiple
--  component transforms, non-linear transforms, ...) and Part 15 (HTJ2K).
package Jpeglib.JPEG2000 is
   pragma Preelaborate;

   --  The most channels (and codestream components) this package handles.
   Max_Channels : constant := 256;

   --  A number of output channels.
   type Channel_Count is range 0 .. Max_Channels;
   --  An output channel, 1 .. Info.Channels.
   subtype Channel_Index is Channel_Count range 1 .. Max_Channels;

   --  A sample count or index into a Sample_Array.
   type Sample_Count is range 0 .. 2 ** 62;
   --  An index into a Sample_Array.
   subtype Sample_Index is Sample_Count range 1 .. Sample_Count'Last;
   --  Caller storage for Decode.
   type Sample_Array is array (Sample_Index range <>) of Interfaces.Integer_32;
   --  Caller storage for Decode_Wide.
   type Wide_Sample_Array is array (Sample_Index range <>) of Interfaces.Integer_64;

   --  A canvas or grid dimension.
   type Dimension is range 0 .. 2 ** 32 - 1;
   --  A sample precision in bits.
   type Precision_Bits is range 1 .. 38;
   --  A component sub-sampling factor (XRsiz, YRsiz).
   type Subsampling_Factor is range 1 .. 255;

   --  A caller's answer to "go on decoding?"; see Options.Continue.
   --  @return True to go on, False to cancel.
   type Continue_Function is access function return Boolean;

   --  Resource limits and cancellation. Every limit is checked before the
   --  memory or work it bounds is committed.
   --  @field Max_Components Most codestream components (Csiz) accepted;
   --  at most Max_Channels.
   --  @field Max_Samples Most output samples, summed over all channels.
   --  @field Max_Tiles Most tiles in the tile grid.
   --  @field Max_Layers Most quality layers of a tile.
   --  @field Max_Code_Blocks Most code-blocks of one tile.
   --  @field Max_Precincts Most precincts of one tile.
   --  @field Max_Packets Most packet positions a tile's progression visits,
   --  counting positions already decoded that a progression order change
   --  revisits.
   --  @field Max_Working_Bytes Most bytes of working memory held at once
   --  (one tile's coefficients, code-block state and data, and the
   --  packed packet headers; planes take 4 bytes per sample when their
   --  values provably fit 32 bits, else 8). Working_Bytes_Needed reports
   --  the exact need.
   --  @field Max_Box_Depth Deepest nesting of JP2 superboxes walked.
   --  @field Continue Called at least once per 4,096 bytes of input
   --  examined, per code-block decoded and per output row written (per tile
   --  for Decode_Tiles); when it
   --  returns False the operation stops and fails with Operation_Cancelled,
   --  and it is not called again during that operation. Null never cancels.
   --  @field Reduce Resolution levels to discard (see the package
   --  description); 0 decodes the full resolution. Used by
   --  Read_Reduced_Header, Decode and Decode_Wide.
   type Options is record
      Max_Components    : Positive := Max_Channels;
      Max_Samples       : Sample_Count := 2 ** 28;
      Max_Tiles         : Positive := 65_535;
      Max_Layers        : Positive := 65_535;
      Max_Code_Blocks   : Positive := 1_048_576;
      Max_Precincts     : Positive := 1_048_576;
      Max_Packets       : Positive := 2 ** 26;
      Max_Working_Bytes : Byte_Count := 2 ** 30;
      Max_Box_Depth     : Natural := 8;
      Continue          : Continue_Function := null;
      Reduce            : Natural := 0;
   end record;

   --  The input form.
   --  @enum Raw_Codestream A bare codestream (SOC .. EOC).
   --  @enum JP2_File A JP2 (or JPX) file holding a codestream box.
   type Container_Kind is (Raw_Codestream, JP2_File);

   --  The colour specification method of the JP2 colr box (METH).
   --  @enum No_Colour_Specification A raw codestream, or no colr box.
   --  @enum Enumerated Method 1: an enumerated colour space.
   --  @enum Restricted_ICC Method 2: a restricted ICC profile.
   --  @enum Any_ICC Method 3 (JPX): any ICC profile.
   --  @enum Other_Method Another method (JPX vendor colour, parameterized
   --  or reserved), and in a JPX file no box with method 1, 2 or 3; not
   --  interpreted.
   type Colour_Method is (No_Colour_Specification, Enumerated, Restricted_ICC, Any_ICC, Other_Method);

   --  Enumerated colour spaces (EnumCS) of ISO/IEC 15444-1 and -2; other
   --  codes may appear in Header_Info.Colour_Space. The JPX values are those
   --  of ISO/IEC 15444-2 Table M.25; this package reports them and does not
   --  convert samples between colour spaces.
   --  EnumCS 0: bi-level, 1 = black (JPX).
   Colour_Space_Bilevel   : constant := 0;
   --  EnumCS 1: YCbCr(1), BT.709 video range (JPX).
   Colour_Space_YCbCr_1   : constant := 1;
   --  EnumCS 3: YCbCr(2), BT.601 full range (JPX).
   Colour_Space_YCbCr_2   : constant := 3;
   --  EnumCS 4: YCbCr(3), BT.601 video range (JPX).
   Colour_Space_YCbCr_3   : constant := 4;
   --  EnumCS 9: PhotoYCC (JPX).
   Colour_Space_PhotoYCC  : constant := 9;
   --  EnumCS 11: CMY (JPX).
   Colour_Space_CMY       : constant := 11;
   --  EnumCS 12: CMYK.
   Colour_Space_CMYK      : constant := 12;
   --  EnumCS 13: YCCK (JPX).
   Colour_Space_YCCK      : constant := 13;
   --  EnumCS 14: CIELab (JPX); its EP parameters are reported in
   --  Header_Info.Colour_Parameters.
   Colour_Space_CIELab    : constant := 14;
   --  EnumCS 15: bi-level(2), 1 = white (JPX).
   Colour_Space_Bilevel_2 : constant := 15;
   --  EnumCS 16: sRGB.
   Colour_Space_SRGB      : constant := 16;
   --  EnumCS 17: greyscale.
   Colour_Space_Greyscale : constant := 17;
   --  EnumCS 18: sYCC.
   Colour_Space_SYCC      : constant := 18;
   --  EnumCS 20: e-sRGB (JPX).
   Colour_Space_ESRGB     : constant := 20;
   --  EnumCS 21: ROMM-RGB (JPX).
   Colour_Space_ROMM_RGB  : constant := 21;
   --  EnumCS 19: CIEJab (JPX); its EP parameters are reported in
   --  Header_Info.Colour_Parameters.
   Colour_Space_CIEJab    : constant := 19;
   --  EnumCS 22: YPbPr(1125/60) (JPX).
   Colour_Space_YPbPr_1125_60 : constant := 22;
   --  EnumCS 23: YPbPr(1250/50) (JPX).
   Colour_Space_YPbPr_1250_50 : constant := 23;
   --  EnumCS 24: e-sYCC (JPX).
   Colour_Space_ESYCC     : constant := 24;
   --  EnumCS 25: scRGB (JPX).
   Colour_Space_SCRGB     : constant := 25;
   --  EnumCS 26: scRGB grey scale (JPX).
   Colour_Space_SCRGB_Grey : constant := 26;

   --  The EP field of an enumerated JPX colr box (ISO/IEC 15444-2
   --  M.11.7.4), as stored: for CIELab RL, OL, RA, OA, RB, OB, IL; for
   --  CIEJab RJ, OJ, RA, OA, RB, OB.
   type Colour_Parameter_Array is array (1 .. 7) of Interfaces.Unsigned_32;

   --  The opacity of a JPX compositing layer's Opacity box (ISO/IEC
   --  15444-2 M.11.7.6, Otyp).
   --  @enum No_Opacity_Box No Opacity box applies (opacity, if any, comes
   --  from the channel definition box).
   --  @enum Last_Channel_Opacity Otyp 0: the last channel is opacity, the
   --  others colour channels 1 .. n - 1.
   --  @enum Last_Channel_Premultiplied Otyp 1: likewise, premultiplied.
   --  @enum Chroma_Key Otyp 2: samples equal to every channel's
   --  Channel_Info.Chroma_Key are fully transparent.
   type Opacity_Kind is (No_Opacity_Box, Last_Channel_Opacity, Last_Channel_Premultiplied, Chroma_Key);

   --  A channel's type from the channel definition box (cdef Typ).
   --  @enum Colour_Channel A colour channel (Typ 0).
   --  @enum Opacity_Channel Opacity (Typ 1).
   --  @enum Premultiplied_Opacity_Channel Premultiplied opacity (Typ 2).
   --  @enum Unspecified_Channel Typ 65535, another value, or no cdef entry.
   type Channel_Type is (Colour_Channel, Opacity_Channel, Premultiplied_Opacity_Channel, Unspecified_Channel);

   --  The cdef association meaning "the whole image".
   Association_Whole_Image : constant := 0;
   --  The cdef association meaning "no association" (also without cdef).
   Association_None : constant := 65_535;

   --  One output channel.
   --  @field Width Columns of the channel's sample grid.
   --  @field Height Rows of the channel's sample grid.
   --  @field Precision Bits per sample.
   --  @field Signed Whether samples are two's complement signed.
   --  @field X_Subsampling Horizontal sub-sampling factor of the component.
   --  @field Y_Subsampling Vertical sub-sampling factor of the component.
   --  @field Component The codestream component (1-based) the channel comes
   --  from.
   --  @field From_Palette Whether the channel is a palette column.
   --  @field Palette_Column The palette column (1-based) when From_Palette.
   --  @field Kind The cdef channel type.
   --  @field Association The cdef association: Association_Whole_Image, a
   --  colour number 1 .. n, or Association_None.
   --  @field Chroma_Key The channel's chroma-key value when the Opacity box
   --  gives one (Header_Info.Opacity = Chroma_Key), else 0.
   type Channel_Info is record
      Width          : Dimension := 0;
      Height         : Dimension := 0;
      Precision      : Precision_Bits := 8;
      Signed         : Boolean := False;
      X_Subsampling  : Subsampling_Factor := 1;
      Y_Subsampling  : Subsampling_Factor := 1;
      Component      : Positive := 1;
      From_Palette   : Boolean := False;
      Palette_Column : Positive := 1;
      Kind           : Channel_Type := Unspecified_Channel;
      Association    : Natural := Association_None;
      Chroma_Key     : Interfaces.Integer_64 := 0;
   end record;

   --  Per-channel information.
   type Channel_Info_Array is array (Channel_Index) of Channel_Info;

   --  What Read_Header reports.
   --  @field Container Raw codestream or JP2 file.
   --  @field Width Columns of the image area (Xsiz - XOsiz); with Reduce
   --  N > 0, ceil (Xsiz / 2 ** N) - ceil (XOsiz / 2 ** N).
   --  @field Height Rows of the image area (Ysiz - YOsiz), reduced likewise.
   --  @field X_Offset Left edge of the image area on the canvas (XOsiz),
   --  reduced likewise (ceil (XOsiz / 2 ** N)).
   --  @field Y_Offset Top edge of the image area on the canvas (YOsiz),
   --  reduced likewise.
   --  @field Components Codestream components (Csiz).
   --  @field Profile The codestream capabilities (Rsiz).
   --  @field Tiles Tiles in the tile grid.
   --  @field Channels Output channels; Channel (1 .. Channels) describe them.
   --  @field Channel Per-channel information.
   --  @field Colour The colr method; No_Colour_Specification for a raw
   --  codestream.
   --  @field Colour_Space EnumCS when Colour = Enumerated, else 0.
   --  @field ICC_Length Bytes of the ICC profile when Colour is
   --  Restricted_ICC or Any_ICC, else 0.
   --  @field Has_Palette Whether a palette maps components to channels.
   --  @field Palette_Entries Entries of the palette (0 without one).
   --  @field Reduce The resolution levels discarded from the geometry above
   --  and the channels': 0 from Read_Header, Options.Reduce from
   --  Read_Reduced_Header, Decode and Decode_Wide.
   --  @field Levels The smallest number of decomposition levels of any
   --  component: from Read_Header, as the main header's COD and COC say; from
   --  Read_Reduced_Header, Decode and Decode_Wide, over every tile-component,
   --  tile-part headers included. The largest Options.Reduce accepted.
   --  @field JPX Whether the file was read by the JPX rules (ISO/IEC 15444-2
   --  Annex M): its brand is 'jpx ', or it is not 'jp2 ' and 'jpx ' or
   --  'jpxb' is listed as compatible.
   --  @field Fragmented Whether the codestream was assembled from a JPX
   --  fragment table.
   --  @field Colour_Precedence PREC of the colr box used (0 in JP2 files).
   --  @field Colour_Approximation APPROX of the colr box used.
   --  @field Colour_Parameter_Count Words of Colour_Parameters given: 7 for
   --  CIELab, 6 for CIEJab when the box carries EP, else 0 (the colour
   --  space's defaults of M.11.7.4 then apply).
   --  @field Colour_Parameters The EP words, Colour_Parameter_Count of them.
   --  @field Opacity The JPX Opacity box of the first compositing layer.
   type Header_Info is record
      Container       : Container_Kind := Raw_Codestream;
      Width           : Dimension := 0;
      Height          : Dimension := 0;
      X_Offset        : Dimension := 0;
      Y_Offset        : Dimension := 0;
      Components      : Natural := 0;
      Profile         : Natural := 0;
      Tiles           : Natural := 0;
      Channels        : Channel_Count := 0;
      Channel         : Channel_Info_Array;
      Colour          : Colour_Method := No_Colour_Specification;
      Colour_Space    : Interfaces.Unsigned_32 := 0;
      ICC_Length      : Byte_Count := 0;
      Has_Palette     : Boolean := False;
      Palette_Entries : Natural := 0;
      Reduce          : Natural := 0;
      Levels          : Natural := 0;
      JPX             : Boolean := False;
      Fragmented      : Boolean := False;
      Colour_Precedence      : Integer range -128 .. 127 := 0;
      Colour_Approximation   : Natural range 0 .. 255 := 0;
      Colour_Parameter_Count : Natural range 0 .. 7 := 0;
      Colour_Parameters      : Colour_Parameter_Array := [others => 0];
      Opacity                : Opacity_Kind := No_Opacity_Box;
   end record;

   --  Parses the container and codestream headers.
   --  @param Data The whole JP2 file or codestream.
   --  @param Opts Limits and cancellation.
   --  @param Info The header, valid when Result succeeds.
   --  @param Result Success, or the first failure.
   procedure Read_Header
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Info   : out Header_Info;
      Result : out Results.Result);

   --  Parses the container, the main header and every tile-part header,
   --  checks Opts.Reduce against the decomposition levels of every
   --  tile-component, and reports the geometry Decode writes with
   --  Opts.Reduce levels discarded. With Opts.Reduce = 0 it reports what
   --  Read_Header reports, Levels taken over the tile-part headers too.
   --  @param Data The whole JP2 file or codestream.
   --  @param Opts Limits, cancellation and Reduce.
   --  @param Info The reduced header, valid when Result succeeds.
   --  @param Result Success; Invalid_State (Detail: the largest reduction
   --  accepted) when Opts.Reduce exceeds it; or another failure.
   procedure Read_Reduced_Header
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Info   : out Header_Info;
      Result : out Results.Result);

   --  Copies the colr box's ICC profile (Info.ICC_Length bytes) to the
   --  start of Profile. Fails with Output_Limit_Exceeded, writing nothing,
   --  when Profile is shorter, and with Invalid_State when the input holds
   --  no ICC profile.
   --  @param Data The whole JP2 file.
   --  @param Opts Limits and cancellation.
   --  @param Profile Caller storage for the profile.
   --  @param Length Bytes written.
   --  @param Result Success, or the first failure.
   procedure Copy_ICC_Profile
     (Data    : Streams.Byte_Array;
      Opts    : Options;
      Profile : out Streams.Byte_Array;
      Length  : out Byte_Count;
      Result  : out Results.Result);

   --  Samples Decode writes for Info: the sum of the channel planes.
   --  @param Info A header from Read_Header or Read_Reduced_Header.
   --  @return The required Sample_Array length.
   function Required_Length (Info : Header_Info) return Sample_Count;

   --  Where channel K's plane starts, counted from the first output sample.
   --  @param Info A header from Read_Header or Read_Reduced_Header.
   --  @param Channel A channel, 1 .. Info.Channels.
   --  @return The number of samples before the channel's plane.
   function Channel_Offset (Info : Header_Info; Channel : Channel_Index) return Sample_Count
   with Pre => Channel <= Info.Channels;

   --  Decodes every channel into Output (layout in the package description),
   --  with Opts.Reduce resolution levels discarded. Output must hold at least
   --  Required_Length samples of the header Read_Reduced_Header reports (that
   --  of Read_Header when Opts.Reduce is 0), which is checked before anything
   --  is written; samples past that are left unchanged.
   --  @param Data The whole JP2 file or codestream.
   --  @param Opts Limits, cancellation and Reduce.
   --  @param Output Caller storage for the samples.
   --  @param Info The header of the decoded image.
   --  @param Result Success, or the first failure; on failure Output may
   --  hold partial samples.
   procedure Decode
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Output : in out Sample_Array;
      Info   : out Header_Info;
      Result : out Results.Result);

   --  Decode with 64-bit samples, for any precision up to 38 bits.
   --  @param Data The whole JP2 file or codestream.
   --  @param Opts Limits, cancellation and Reduce.
   --  @param Output Caller storage for the samples.
   --  @param Info The header of the decoded image.
   --  @param Result Success, or the first failure.
   procedure Decode_Wide
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Output : in out Wide_Sample_Array;
      Info   : out Header_Info;
      Result : out Results.Result);

   --  A decoded tile, valid only during the Sink call that receives it.
   type Tile_View (<>) is limited private;

   --  The output channels, as Header_Info.Channels.
   --  @param View The tile.
   --  @return The number of channels.
   function Channels (View : Tile_View) return Channel_Count;

   --  The tile's index in the tile grid (0-based, row by row).
   --  @param View The tile.
   --  @return The tile index.
   function Tile_Index (View : Tile_View) return Natural;

   --  The first sample column of Channel this tile covers, in the same
   --  per-channel coordinates Decode uses for Output (0-based within the
   --  channel's Width x Height grid as reported in Header_Info).
   --  @param View The tile.
   --  @param Channel A channel, 1 .. Channels (View).
   --  @return The first column.
   function First_X (View : Tile_View; Channel : Channel_Index) return Natural
   with Pre => Channel <= Channels (View);

   --  The first sample row of Channel this tile covers.
   --  @param View The tile.
   --  @param Channel A channel, 1 .. Channels (View).
   --  @return The first row.
   function First_Y (View : Tile_View; Channel : Channel_Index) return Natural
   with Pre => Channel <= Channels (View);

   --  One past the last sample column of Channel this tile covers; equal to
   --  First_X when the tile holds no samples of Channel.
   --  @param View The tile.
   --  @param Channel A channel, 1 .. Channels (View).
   --  @return The column after the last.
   function Last_X (View : Tile_View; Channel : Channel_Index) return Natural
   with Pre => Channel <= Channels (View);

   --  One past the last sample row of Channel this tile covers; equal to
   --  First_Y when the tile holds no samples of Channel.
   --  @param View The tile.
   --  @param Channel A channel, 1 .. Channels (View).
   --  @return The row after the last.
   function Last_Y (View : Tile_View; Channel : Channel_Index) return Natural
   with Pre => Channel <= Channels (View);

   --  The sample Decode would have written at (X, Y) of Channel, read from
   --  the tile's planes (palette, clamping and rounding as Decode applies
   --  them).
   --  @param View The tile.
   --  @param Channel A channel, 1 .. Channels (View).
   --  @param X A column, First_X .. Last_X - 1.
   --  @param Y A row, First_Y .. Last_Y - 1.
   --  @return The sample.
   function Sample (View : Tile_View; Channel : Channel_Index; X, Y : Natural) return Interfaces.Integer_32
   with Pre => Channel <= Channels (View)
               and then X in First_X (View, Channel) .. Last_X (View, Channel) - 1
               and then Y in First_Y (View, Channel) .. Last_Y (View, Channel) - 1;

   --  Receives each decoded tile.
   --  @param View The tile, valid during the call only.
   --  @param Continue False to stop decoding (Operation_Cancelled).
   type Tile_Sink is access procedure (View : Tile_View; Continue : out Boolean);

   --  Decodes tile by tile, without output storage: each tile, in
   --  increasing tile index, is passed to Sink while its planes are held,
   --  and released when Sink returns. Across all Sink calls every sample of
   --  every channel is delivered exactly once, with the values, channels and
   --  Opts.Reduce handling of Decode (the tiles partition each channel's
   --  grid). Only the working memory of one tile (plus the decode's shared
   --  structures) is held, counted against Opts.Max_Working_Bytes;
   --  Working_Bytes_Needed reports it. A channel that does not fit 32-bit
   --  samples fails with Unsupported_Feature before any tile is decoded.
   --  When Sink sets Continue to False, decoding stops with
   --  Operation_Cancelled (Detail: the tile index); an exception Sink
   --  propagates stops decoding and is re-raised from Decode_Tiles once its
   --  memory is released.
   --  @param Data The whole JP2 file or codestream.
   --  @param Opts Limits, cancellation and Reduce.
   --  @param Info The header of the decoded image (Read_Reduced_Header's),
   --  valid when Result succeeds.
   --  @param Sink Called once per tile.
   --  @param Result Success, or the first failure; tiles already passed to
   --  Sink stay delivered.
   procedure Decode_Tiles
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Info   : out Header_Info;
      Sink   : not null Tile_Sink;
      Result : out Results.Result);

   --  The most working memory Decode, Decode_Wide or Decode_Tiles hold at
   --  once for Data and Opts (Opts.Reduce and the plane width each
   --  tile-component gets included): decoding with Opts.Max_Working_Bytes
   --  set to Bytes, or more, never fails with Output_Limit_Exceeded, and with
   --  less it does. It parses every packet header (no code-block is
   --  decoded and no sample plane allocated), so it costs a fraction of a
   --  decode; the memory it holds meanwhile is less than Bytes and is
   --  itself limited by Opts.Max_Working_Bytes: when the need exceeds that,
   --  it fails with Output_Limit_Exceeded. A stream whose code-block data is
   --  corrupt may still be measured and then fail to decode.
   --  @param Data The whole JP2 file or codestream.
   --  @param Opts Limits, cancellation and Reduce, as they will be decoded.
   --  @param Bytes The peak working memory, 0 on failure.
   --  @param Result Success, or the first failure.
   procedure Working_Bytes_Needed
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Bytes  : out Byte_Count;
      Result : out Results.Result);

private

   --  The decoder's state behind a view, defined in the body.
   type View_State;

   --  A decoded tile, valid only during the Sink call that receives it.
   --  @field State The decoder's state for the tile being delivered.
   type Tile_View (State : not null access constant View_State) is limited null record;

end Jpeglib.JPEG2000;
