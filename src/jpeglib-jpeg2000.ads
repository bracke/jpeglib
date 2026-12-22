with Interfaces;
with Jpeglib.Results;
with Jpeglib.Streams;

--  @summary
--  JPEG 2000 Part 1 decoding (ISO/IEC 15444-1, ITU-T T.800) of raw
--  codestreams and JP2 files.
--  @description
--  Decoding is two-phase and caller-owned. Read_Header parses the container
--  and the codestream headers and reports the image area, the output
--  channels and the colour specification; the caller then provides a
--  Sample_Array of Required_Length (Info) samples and calls Decode, which
--  parses the input again, checks that the storage is large enough before
--  writing anything, and writes every output channel.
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
--  Not decoded: Part 2 (JPX extensions: arbitrary wavelets, multiple
--  component transforms, non-linear transforms, ...), Part 15 (HTJ2K) and
--  resolution reduction. Of a JPX file only the first codestream is decoded,
--  and only when it uses no Part 2 feature.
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
   --  packed packet headers).
   --  @field Max_Box_Depth Deepest nesting of JP2 superboxes walked.
   --  @field Continue Called at least once per 4,096 bytes of input
   --  examined, per code-block decoded and per output row written; when it
   --  returns False the operation stops and fails with Operation_Cancelled,
   --  and it is not called again during that operation. Null never cancels.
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
   --  @enum Other_Method Another method (JPX vendor colour); not
   --  interpreted.
   type Colour_Method is (No_Colour_Specification, Enumerated, Restricted_ICC, Any_ICC, Other_Method);

   --  Enumerated colour spaces (EnumCS) of ISO/IEC 15444-1 and -2; other
   --  codes may appear in Header_Info.Colour_Space.
   --  EnumCS 12: CMYK.
   Colour_Space_CMYK      : constant := 12;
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
   end record;

   --  Per-channel information.
   type Channel_Info_Array is array (Channel_Index) of Channel_Info;

   --  What Read_Header reports.
   --  @field Container Raw codestream or JP2 file.
   --  @field Width Columns of the image area (Xsiz - XOsiz).
   --  @field Height Rows of the image area (Ysiz - YOsiz).
   --  @field X_Offset Left edge of the image area on the canvas (XOsiz).
   --  @field Y_Offset Top edge of the image area on the canvas (YOsiz).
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
   --  @param Info A header from Read_Header.
   --  @return The required Sample_Array length.
   function Required_Length (Info : Header_Info) return Sample_Count;

   --  Where channel K's plane starts, counted from the first output sample.
   --  @param Info A header from Read_Header.
   --  @param Channel A channel, 1 .. Info.Channels.
   --  @return The number of samples before the channel's plane.
   function Channel_Offset (Info : Header_Info; Channel : Channel_Index) return Sample_Count
   with Pre => Channel <= Info.Channels;

   --  Decodes every channel into Output (layout in the package description).
   --  Output must hold at least Required_Length samples, which is checked
   --  before anything is written; samples past that are left unchanged.
   --  @param Data The whole JP2 file or codestream.
   --  @param Opts Limits and cancellation.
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
   --  @param Opts Limits and cancellation.
   --  @param Output Caller storage for the samples.
   --  @param Info The header of the decoded image.
   --  @param Result Success, or the first failure.
   procedure Decode_Wide
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Output : in out Wide_Sample_Array;
      Info   : out Header_Info;
      Result : out Results.Result);

end Jpeglib.JPEG2000;
