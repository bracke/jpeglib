with Jpeglib.Images;
with Jpeglib.Internal.Huffman;
with Jpeglib.Internal.Image_Blocks;
with Jpeglib.Internal.Quantization;
with Jpeglib.Metadata;
with Jpeglib.Results;
with Jpeglib.Streams;

package Jpeglib.Internal.Encoder_Headers is
   pragma Preelaborate;

   --  The application segment written right after SOI, before the caller's metadata (the order libjpeg
   --  writes). JFIF allows only one (grey) or three (YCbCr) components; an Adobe APP14 segment names the
   --  colour transform of other component sets, and libjpeg reads three components with a JFIF segment
   --  as YCbCr.
   --  @enum JFIF_Header A JFIF APP0 segment: for grey and YCbCr.
   --  @enum Adobe_No_Transform An Adobe APP14 segment with transform 0: for RGB and CMYK.
   --  @enum Adobe_YCCK An Adobe APP14 segment with transform 2: for YCCK.
   --  @enum No_Application_Header No segment: for grey with alpha, which neither JFIF nor Adobe describes.
   type Application_Header is (JFIF_Header, Adobe_No_Transform, Adobe_YCCK, No_Application_Header);

   --  Writes SOI, the application segment Header selects and then the caller's metadata segments in
   --  order, so a JFIF APP0 directly follows SOI as JFIF requires.
   --  @param Output The destination.
   --  @param Header The application segment to write after SOI.
   --  @param Encoded_Metadata The segments added by Add_Metadata_Segment; each payload must be non-null.
   --  @return Success; Internal_Invariant_Failed for a null payload, before writing anything; or the
   --  destination's write failure.
   function Write_SOI_Header_And_Metadata
     (Output : in out Streams.Destination'Class;
      Header : Application_Header;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;

   --  Writes a DHP segment when Hierarchical is True, and nothing otherwise. The payload has the frame
   --  header syntax (T.81 B.3.2): P = Precision, Y = Height, X = Width, Nf = Identifiers'Length, and per
   --  component its identifier, sampling factors 1x1 and Tq = 0. For frames written by the
   --  Write_DCT_SOF_* functions, pass Hierarchical to them instead; they write the DHP from their own
   --  frame header.
   --  @param Output The destination the segment is appended to.
   --  @param Hierarchical True to write the DHP segment.
   --  @param Width The width of the completed image, at most 65535.
   --  @param Height The height of the completed image, at most 65535.
   --  @param Identifiers The component identifiers Ci, in frame order.
   --  @param Precision The sample precision P.
   --  @return Success (also when nothing is written); Frame_Invalid_Definition, before writing
   --  anything, when Width or Height exceeds 65535 or there are no identifiers; or the destination's
   --  write failure.
   function Write_DHP_If_Hierarchical
     (Output : in out Streams.Destination'Class;
      Hierarchical : Boolean;
      Width : Image_Width;
      Height : Image_Height;
      Identifiers : Streams.Byte_Array;
      Precision : Sample_Precision := 8) return Results.Result;

   --  Writes a one-component frame header: Marker with P = Precision, Y = Height, X = Width,
   --  Nf = 1, component 1 with sampling factors 1x1 and quantization table Quantization_Table.
   --  @param Output The destination the segment is appended to.
   --  @param Marker The SOFn marker to write (for example SOF0, SOF1, SOF2, SOF5, SOF9 or SOF13).
   --  @param Width The image width in samples, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @param Precision The sample precision P in bits.
   --  @param Quantization_Table The quantization table selector Tq of the component.
   --  @param Hierarchical True to write, first, the DHP segment of this frame (Tq set to 0).
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535, when the precision
   --  is illegal for Marker (Library_Policy.Frame_Precision_Is_Legal: 8 for SOF0, 8 or 12 for the
   --  other DCT markers) (nothing is
   --  written); or the destination's write failure.
   function Write_DCT_SOF_Grayscale
     (Output : in out Streams.Destination'Class;
      Marker : Marker_Code;
      Width : Image_Width;
      Height : Image_Height;
      Precision : Sample_Precision := 8;
      Quantization_Table : Quantization_Table_Index := 0;
      Hierarchical : Boolean := False) return Results.Result;

   --  Writes a two-component frame header: Marker with P = 8, Y = Height, X = Width, Nf = 2,
   --  components 1 (gray) and 2 (alpha), both with sampling factors 1x1 and quantization table
   --  Quantization_Table.
   --  @param Output The destination the segment is appended to.
   --  @param Marker The SOFn marker to write.
   --  @param Width The image width in samples, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @param Quantization_Table The quantization table selector Tq of both components.
   --  @param Hierarchical True to write, first, the DHP segment of this frame (Tq set to 0).
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535, when the precision
   --  is illegal for Marker (Library_Policy.Frame_Precision_Is_Legal: 8 for SOF0, 8 or 12 for the
   --  other DCT markers) (nothing is
   --  written); or the destination's write failure.
   function Write_DCT_SOF_Gray_Alpha
     (Output : in out Streams.Destination'Class;
      Marker : Marker_Code;
      Width : Image_Width;
      Height : Image_Height;
      Quantization_Table : Quantization_Table_Index := 0;
      Hierarchical : Boolean := False) return Results.Result;

   --  Writes a three-component frame header: Marker with P = Precision, Y = Height, X = Width,
   --  Nf = 3, component 1 (Y) with the given luma sampling factors and Luma_Quantization_Table, and
   --  components 2 (Cb) and 3 (Cr) with sampling factors 1x1 and Chroma_Quantization_Table.
   --  @param Output The destination the segment is appended to.
   --  @param Marker The SOFn marker to write.
   --  @param Width The image width in samples, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @param Luma_Horizontal_Sampling The horizontal sampling factor H of component 1, 1 .. 4.
   --  @param Luma_Vertical_Sampling The vertical sampling factor V of component 1, 1 .. 4.
   --  @param Precision The sample precision P in bits.
   --  @param Luma_Quantization_Table The quantization table selector Tq of component 1.
   --  @param Chroma_Quantization_Table The quantization table selector Tq of components 2 and 3.
   --  @param Hierarchical True to write, first, the DHP segment of this frame (Tq set to 0).
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535, when the precision is illegal for
   --  Marker (Library_Policy.Frame_Precision_Is_Legal: 8 for SOF0, 8 or 12 for the other DCT markers) or when a luma
   --  sampling factor is outside 1 .. 4 (nothing is written); or the destination's write failure.
   function Write_DCT_SOF_YCbCr
     (Output : in out Streams.Destination'Class;
      Marker : Marker_Code;
      Width : Image_Width;
      Height : Image_Height;
      Luma_Horizontal_Sampling : Positive;
      Luma_Vertical_Sampling : Positive;
      Precision : Sample_Precision := 8;
      Luma_Quantization_Table : Quantization_Table_Index := 0;
      Chroma_Quantization_Table : Quantization_Table_Index := 1;
      Hierarchical : Boolean := False) return Results.Result;

   --  Writes a four-component frame header: Marker with P = Precision, Y = Height, X = Width,
   --  Nf = 4, components 'C', 'M', 'Y' and 'K' (their ASCII codes as identifiers), all with
   --  sampling factors 1x1 and quantization table Quantization_Table.
   --  @param Output The destination the segment is appended to.
   --  @param Marker The SOFn marker to write.
   --  @param Width The image width in samples, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @param Precision The sample precision P in bits.
   --  @param Quantization_Table The quantization table selector Tq of all four components.
   --  @param Hierarchical True to write, first, the DHP segment of this frame (Tq set to 0).
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535, when the precision
   --  is illegal for Marker (Library_Policy.Frame_Precision_Is_Legal: 8 for SOF0, 8 or 12 for the
   --  other DCT markers) (nothing is
   --  written); or the destination's write failure.
   function Write_DCT_SOF_CMYK
     (Output : in out Streams.Destination'Class;
      Marker : Marker_Code;
      Width : Image_Width;
      Height : Image_Height;
      Precision : Sample_Precision := 8;
      Quantization_Table : Quantization_Table_Index := 0;
      Hierarchical : Boolean := False) return Results.Result;

   --  Writes the headers of a sequential Huffman grayscale image, up to and including its scan header:
   --  SOI, JFIF APP0 and the metadata segments (Write_SOI_Header_And_Metadata), DQT table 0, DHT DC
   --  table 0, DHT AC table 0, DHP when Hierarchical or Differential, SOF0 with one 8-bit
   --  component, DRI when Restart is nonzero, and the SOS of component 1 (Ss = 0, Se = 63, tables 0).
   --  @param Output The destination the segments are appended to.
   --  @param Input The image; only its width and height are used.
   --  @param DC_Definition The DC Huffman table written as DC table 0.
   --  @param AC_Definition The AC Huffman table written as AC table 0.
   --  @param Luma_Quantization The quantization table written as table 0 (8-bit entries).
   --  @param Restart MCUs per restart interval, written in a DRI segment; 0 writes no DRI.
   --  @param Differential True when the caller writes a differential frame after this one; differential
   --  frames only occur in a hierarchical process after DHP and a non-differential frame (T.81 Annex J,
   --  B.3), so the frame written here stays non-differential and DHP is written as for Hierarchical.
   --  @param Hierarchical True to write a DHP segment, with this frame's header syntax, before the SOF.
   --  @param Encoded_Metadata The metadata segments written after the application segment, in order.
   --  @return Success; Internal_Invariant_Failed for a null metadata payload; Table_Invalid_Definition
   --  for a quantization entry above 255; Huffman_Invalid_Definition for a Huffman table without
   --  symbols or with overflowing counts; Frame_Invalid_Definition when the image is wider or taller
   --  than 65535; Marker_Unexpected or Segment_Invalid_Length for a segment that cannot be framed; or
   --  the destination's write failure. Segments written before a failure stay in Output.
   function Write_Headers
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      DC_Definition : Huffman.Huffman_Definition;
      AC_Definition : Huffman.Huffman_Definition;
      Luma_Quantization : Quantization.Quantization_Table;
      Restart : Restart_Interval;
      Differential : Boolean;
      Hierarchical : Boolean;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
   --  Writes the headers of a sequential Huffman gray and alpha image, up to and including its scan
   --  header: SOI, the metadata segments (no application segment), DQT table 0, DHT DC table 0, DHT AC table 0,
   --  DHP when Hierarchical or Differential, SOF0 with components 1 and 2 (Write_DCT_SOF_Gray_Alpha),
   --  DRI when Restart is nonzero, and an interleaved SOS of components 1 and 2 (Ss = 0, Se = 63,
   --  tables 0).
   --  @param Output The destination the segments are appended to.
   --  @param Input The image; only its width and height are used.
   --  @param DC_Definition The DC Huffman table written as DC table 0, shared by both components.
   --  @param AC_Definition The AC Huffman table written as AC table 0, shared by both components.
   --  @param Luma_Quantization The quantization table written as table 0, used by both components.
   --  @param Restart MCUs per restart interval, written in a DRI segment; 0 writes no DRI.
   --  @param Differential True when the caller writes a differential frame after this one; differential
   --  frames only occur in a hierarchical process after DHP and a non-differential frame (T.81 Annex J,
   --  B.3), so the frame written here stays non-differential and DHP is written as for Hierarchical.
   --  @param Hierarchical True to write a DHP segment, with this frame's header syntax, before the SOF.
   --  @param Encoded_Metadata The metadata segments written after the application segment, in order.
   --  @return Success; Internal_Invariant_Failed for a null metadata payload; Table_Invalid_Definition
   --  for a quantization entry above 255; Huffman_Invalid_Definition for an invalid Huffman table;
   --  Frame_Invalid_Definition when the image is wider or taller than 65535; Marker_Unexpected or
   --  Segment_Invalid_Length for a segment that cannot be framed; or the destination's write failure.
   function Write_Gray_Alpha_Headers
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      DC_Definition : Huffman.Huffman_Definition;
      AC_Definition : Huffman.Huffman_Definition;
      Luma_Quantization : Quantization.Quantization_Table;
      Restart : Restart_Interval;
      Differential : Boolean;
      Hierarchical : Boolean;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
   --  Writes the frame-level headers of a progressive Huffman grayscale image, without any SOS (the
   --  scans write their own): SOI, JFIF APP0 and the metadata segments, DQT table 0, DHT DC table 0,
   --  DHT AC table 0, DHP when Hierarchical or Differential, SOF2 with one 8-bit component,
   --  and DRI when Restart is nonzero.
   --  @param Output The destination the segments are appended to.
   --  @param Input The image; only its width and height are used.
   --  @param DC_Definition The DC Huffman table written as DC table 0.
   --  @param AC_Definition The AC Huffman table written as AC table 0.
   --  @param Luma_Quantization The quantization table written as table 0.
   --  @param Restart MCUs per restart interval, written in a DRI segment; 0 writes no DRI.
   --  @param Differential True when the caller writes a differential frame after this one; differential
   --  frames only occur in a hierarchical process after DHP and a non-differential frame (T.81 Annex J,
   --  B.3), so the frame written here stays non-differential and DHP is written as for Hierarchical.
   --  @param Hierarchical True to write a DHP segment, with this frame's header syntax, before the SOF.
   --  @param Encoded_Metadata The metadata segments written after the application segment, in order.
   --  @return Success; Internal_Invariant_Failed for a null metadata payload; Table_Invalid_Definition
   --  for a quantization entry above 255; Huffman_Invalid_Definition for an invalid Huffman table;
   --  Frame_Invalid_Definition when the image is wider or taller than 65535; Marker_Unexpected or
   --  Segment_Invalid_Length for a segment that cannot be framed; or the destination's write failure.
   function Write_Progressive_Headers
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      DC_Definition : Huffman.Huffman_Definition;
      AC_Definition : Huffman.Huffman_Definition;
      Luma_Quantization : Quantization.Quantization_Table;
      Restart : Restart_Interval;
      Differential : Boolean;
      Hierarchical : Boolean;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
   --  Writes the frame-level headers of a progressive Huffman gray and alpha image, without any SOS: SOI, the metadata
   --  segments (no application segment), DQT table 0, DHT DC table 0, DHT AC table 0, DHP when Hierarchical or
   --  Differential, SOF2 with components 1 and 2, and DRI when Restart is nonzero.
   --  @param Output The destination the segments are appended to.
   --  @param Input The image; only its width and height are used.
   --  @param DC_Definition The DC Huffman table written as DC table 0, shared by both components.
   --  @param AC_Definition The AC Huffman table written as AC table 0, shared by both components.
   --  @param Luma_Quantization The quantization table written as table 0, used by both components.
   --  @param Restart MCUs per restart interval, written in a DRI segment; 0 writes no DRI.
   --  @param Differential True when the caller writes a differential frame after this one; differential
   --  frames only occur in a hierarchical process after DHP and a non-differential frame (T.81 Annex J,
   --  B.3), so the frame written here stays non-differential and DHP is written as for Hierarchical.
   --  @param Hierarchical True to write a DHP segment, with this frame's header syntax, before the SOF.
   --  @param Encoded_Metadata The metadata segments written after the application segment, in order.
   --  @return Success; Internal_Invariant_Failed for a null metadata payload; Table_Invalid_Definition
   --  for a quantization entry above 255; Huffman_Invalid_Definition for an invalid Huffman table;
   --  Frame_Invalid_Definition when the image is wider or taller than 65535; Marker_Unexpected or
   --  Segment_Invalid_Length for a segment that cannot be framed; or the destination's write failure.
   function Write_Progressive_Gray_Alpha_Headers
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      DC_Definition : Huffman.Huffman_Definition;
      AC_Definition : Huffman.Huffman_Definition;
      Luma_Quantization : Quantization.Quantization_Table;
      Restart : Restart_Interval;
      Differential : Boolean;
      Hierarchical : Boolean;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
   --  Writes the headers of a sequential arithmetic grayscale image, up to and including its scan
   --  header: SOI, JFIF APP0 and the metadata segments, DQT table 0, DAC DC table 0 (16#A5#: L = 5,
   --  U = 10), DAC AC table 0 (Kx = 5), DHP when Hierarchical or Differential, SOF9 with one
   --  8-bit component, DRI when Restart is nonzero, and the SOS of component 1 (Ss = 0, Se = 63,
   --  tables 0).
   --  @param Output The destination the segments are appended to.
   --  @param Input The image; only its width and height are used.
   --  @param Luma_Quantization The quantization table written as table 0.
   --  @param Restart MCUs per restart interval, written in a DRI segment; 0 writes no DRI.
   --  @param Differential True when the caller writes a differential frame after this one; differential
   --  frames only occur in a hierarchical process after DHP and a non-differential frame (T.81 Annex J,
   --  B.3), so the frame written here stays non-differential and DHP is written as for Hierarchical.
   --  @param Hierarchical True to write a DHP segment, with this frame's header syntax, before the SOF.
   --  @param Encoded_Metadata The metadata segments written after the application segment, in order.
   --  @return Success; Internal_Invariant_Failed for a null metadata payload; Table_Invalid_Definition
   --  for a quantization entry above 255; Frame_Invalid_Definition when the image is wider or taller
   --  than 65535; Marker_Unexpected or Segment_Invalid_Length for a segment that cannot be framed; or
   --  the destination's write failure. Segments written before a failure stay in Output.
   function Write_Arithmetic_Headers
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Luma_Quantization : Quantization.Quantization_Table;
      Restart : Restart_Interval;
      Differential : Boolean;
      Hierarchical : Boolean;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
   --  Writes the frame-level headers of a sequential arithmetic gray and alpha image, without any SOS (each component's
   --  scan writes its own): SOI, the metadata segments (no application segment), DQT table 0, DAC DC table 0 (16#A5#),
   --  DAC AC table 0 (Kx = 5), DHP when Hierarchical or Differential, SOF9 with components 1 and 2, and DRI when
   --  Restart is nonzero.
   --  @param Output The destination the segments are appended to.
   --  @param Input The image; only its width and height are used.
   --  @param Luma_Quantization The quantization table written as table 0, used by both components.
   --  @param Restart MCUs per restart interval, written in a DRI segment; 0 writes no DRI.
   --  @param Differential True when the caller writes a differential frame after this one; differential
   --  frames only occur in a hierarchical process after DHP and a non-differential frame (T.81 Annex J,
   --  B.3), so the frame written here stays non-differential and DHP is written as for Hierarchical.
   --  @param Hierarchical True to write a DHP segment, with this frame's header syntax, before the SOF.
   --  @param Encoded_Metadata The metadata segments written after the application segment, in order.
   --  @return Success; Internal_Invariant_Failed for a null metadata payload; Table_Invalid_Definition
   --  for a quantization entry above 255; Frame_Invalid_Definition when the image is wider or taller
   --  than 65535; Marker_Unexpected or Segment_Invalid_Length for a segment that cannot be framed; or
   --  the destination's write failure.
   function Write_Arithmetic_Gray_Alpha_Headers
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Luma_Quantization : Quantization.Quantization_Table;
      Restart : Restart_Interval;
      Differential : Boolean;
      Hierarchical : Boolean;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
   --  Writes the frame-level headers of a progressive arithmetic grayscale image, without any SOS:
   --  SOI, JFIF APP0 and the metadata segments, DQT table 0, DAC DC table 0 (16#A5#), DAC AC table 0
   --  (Kx = 5), DHP when Hierarchical or Differential, SOF10 with one 8-bit component, and
   --  DRI when Restart is nonzero.
   --  @param Output The destination the segments are appended to.
   --  @param Input The image; only its width and height are used.
   --  @param Luma_Quantization The quantization table written as table 0.
   --  @param Restart MCUs per restart interval, written in a DRI segment; 0 writes no DRI.
   --  @param Differential True when the caller writes a differential frame after this one; differential
   --  frames only occur in a hierarchical process after DHP and a non-differential frame (T.81 Annex J,
   --  B.3), so the frame written here stays non-differential and DHP is written as for Hierarchical.
   --  @param Hierarchical True to write a DHP segment, with this frame's header syntax, before the SOF.
   --  @param Encoded_Metadata The metadata segments written after the application segment, in order.
   --  @return Success; Internal_Invariant_Failed for a null metadata payload; Table_Invalid_Definition
   --  for a quantization entry above 255; Frame_Invalid_Definition when the image is wider or taller
   --  than 65535; Marker_Unexpected or Segment_Invalid_Length for a segment that cannot be framed; or
   --  the destination's write failure.
   function Write_Arithmetic_Progressive_Headers
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Luma_Quantization : Quantization.Quantization_Table;
      Restart : Restart_Interval;
      Differential : Boolean;
      Hierarchical : Boolean;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
   --  Writes the frame-level headers of a progressive arithmetic gray and alpha image, without any
   --  SOS: SOI, the metadata segments (no application segment), DQT table 0, DAC DC table 0 (16#A5#), DAC AC
   --  table 0 (Kx = 5), DHP when Hierarchical or Differential, SOF10 with components 1 and
   --  2, and DRI when Restart is nonzero.
   --  @param Output The destination the segments are appended to.
   --  @param Input The image; only its width and height are used.
   --  @param Luma_Quantization The quantization table written as table 0, used by both components.
   --  @param Restart MCUs per restart interval, written in a DRI segment; 0 writes no DRI.
   --  @param Differential True when the caller writes a differential frame after this one; differential
   --  frames only occur in a hierarchical process after DHP and a non-differential frame (T.81 Annex J,
   --  B.3), so the frame written here stays non-differential and DHP is written as for Hierarchical.
   --  @param Hierarchical True to write a DHP segment, with this frame's header syntax, before the SOF.
   --  @param Encoded_Metadata The metadata segments written after the application segment, in order.
   --  @return Success; Internal_Invariant_Failed for a null metadata payload; Table_Invalid_Definition
   --  for a quantization entry above 255; Frame_Invalid_Definition when the image is wider or taller
   --  than 65535; Marker_Unexpected or Segment_Invalid_Length for a segment that cannot be framed; or
   --  the destination's write failure.
   function Write_Arithmetic_Progressive_Gray_Alpha_Headers
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Luma_Quantization : Quantization.Quantization_Table;
      Restart : Restart_Interval;
      Differential : Boolean;
      Hierarchical : Boolean;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
   --  Writes the frame-level headers of a sequential arithmetic YCbCr image, without any SOS: SOI, JFIF APP0 and the
   --  metadata segments, DQT tables 0 (luma) and 1 (chroma), DAC DC table 0, DAC AC table 0, DAC DC table 1 and DAC AC
   --  table 1 (DC 16#A5#, AC Kx = 5), DHP when Hierarchical or Differential, SOF9 from Write_DCT_SOF_YCbCr with 8-bit
   --  precision and luma sampling factors equal to the chroma subsampling factors, and DRI when Restart is nonzero.
   --  @param Output The destination the segments are appended to.
   --  @param Input The image; only its width and height are used.
   --  @param Luma_Quantization The quantization table written as table 0 (component 1).
   --  @param Chroma_Quantization The quantization table written as table 1 (components 2 and 3).
   --  @param Layout The chroma subsampling; its factors become the H and V of component 1.
   --  @param Restart MCUs per restart interval, written in a DRI segment; 0 writes no DRI.
   --  @param Differential True when the caller writes a differential frame after this one; differential
   --  frames only occur in a hierarchical process after DHP and a non-differential frame (T.81 Annex J,
   --  B.3), so the frame written here stays non-differential and DHP is written as for Hierarchical.
   --  @param Hierarchical True to write a DHP segment, with this frame's header syntax, before the SOF.
   --  @param Encoded_Metadata The metadata segments written after the application segment, in order.
   --  @return Success; Internal_Invariant_Failed for a null metadata payload; Table_Invalid_Definition
   --  for a quantization entry above 255; Frame_Invalid_Definition when the image is wider or taller
   --  than 65535 or a subsampling factor is outside 1 .. 4; Marker_Unexpected or
   --  Segment_Invalid_Length for a segment that cannot be framed; or the destination's write failure.
   function Write_Arithmetic_Color_Headers
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Luma_Quantization : Quantization.Quantization_Table;
      Chroma_Quantization : Quantization.Quantization_Table;
      Layout : Image_Blocks.Subsampling_Layout;
      Restart : Restart_Interval;
      Differential : Boolean;
      Hierarchical : Boolean;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
   --  Writes the frame-level headers of a progressive arithmetic YCbCr image, without any SOS: SOI, JFIF APP0 and the
   --  metadata segments, DQT tables 0 and 1, DAC DC and AC tables 0 and 1 (DC 16#A5#, AC Kx = 5), DHP when Hierarchical
   --  or Differential, SOF10 from Write_DCT_SOF_YCbCr with luma sampling factors equal to the chroma subsampling
   --  factors, and DRI when Restart is nonzero.
   --  @param Output The destination the segments are appended to.
   --  @param Input The image; only its width and height are used.
   --  @param Luma_Quantization The quantization table written as table 0 (component 1).
   --  @param Chroma_Quantization The quantization table written as table 1 (components 2 and 3).
   --  @param Layout The chroma subsampling; its factors become the H and V of component 1.
   --  @param Restart MCUs per restart interval, written in a DRI segment; 0 writes no DRI.
   --  @param Differential True when the caller writes a differential frame after this one; differential
   --  frames only occur in a hierarchical process after DHP and a non-differential frame (T.81 Annex J,
   --  B.3), so the frame written here stays non-differential and DHP is written as for Hierarchical.
   --  @param Hierarchical True to write a DHP segment, with this frame's header syntax, before the SOF.
   --  @param Encoded_Metadata The metadata segments written after the application segment, in order.
   --  @return Success; Internal_Invariant_Failed for a null metadata payload; Table_Invalid_Definition
   --  for a quantization entry above 255; Frame_Invalid_Definition when the image is wider or taller
   --  than 65535 or a subsampling factor is outside 1 .. 4; Marker_Unexpected or
   --  Segment_Invalid_Length for a segment that cannot be framed; or the destination's write failure.
   function Write_Arithmetic_Progressive_Color_Headers
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Luma_Quantization : Quantization.Quantization_Table;
      Chroma_Quantization : Quantization.Quantization_Table;
      Layout : Image_Blocks.Subsampling_Layout;
      Restart : Restart_Interval;
      Differential : Boolean;
      Hierarchical : Boolean;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
   --  Writes the headers of a sequential Huffman YCbCr image, up to and including its scan header: SOI, JFIF APP0 and
   --  the metadata segments, DQT tables 0 (luma) and 1 (chroma), DHT DC table 0, DHT AC table 0, DHT DC table 1, DHT AC
   --  table 1, DHP when Hierarchical or Differential, SOF0 from Write_DCT_SOF_YCbCr with luma sampling factors equal to
   --  the chroma subsampling factors, DRI when Restart is nonzero, and an interleaved SOS of components 1, 2 and 3 (Ss
   --  = 0, Se = 63; luma tables 0, chroma tables 1).
   --  @param Output The destination the segments are appended to.
   --  @param Input The image; only its width and height are used.
   --  @param Luma_DC_Definition The DC Huffman table written as DC table 0 (component 1).
   --  @param Luma_AC_Definition The AC Huffman table written as AC table 0 (component 1).
   --  @param Chroma_DC_Definition The DC Huffman table written as DC table 1 (components 2 and 3).
   --  @param Chroma_AC_Definition The AC Huffman table written as AC table 1 (components 2 and 3).
   --  @param Luma_Quantization The quantization table written as table 0.
   --  @param Chroma_Quantization The quantization table written as table 1.
   --  @param Layout The chroma subsampling; its factors become the H and V of component 1.
   --  @param Restart MCUs per restart interval, written in a DRI segment; 0 writes no DRI.
   --  @param Differential True when the caller writes a differential frame after this one; differential
   --  frames only occur in a hierarchical process after DHP and a non-differential frame (T.81 Annex J,
   --  B.3), so the frame written here stays non-differential and DHP is written as for Hierarchical.
   --  @param Hierarchical True to write a DHP segment, with this frame's header syntax, before the SOF.
   --  @param Encoded_Metadata The metadata segments written after the application segment, in order.
   --  @return Success; Internal_Invariant_Failed for a null metadata payload; Table_Invalid_Definition
   --  for a quantization entry above 255; Huffman_Invalid_Definition for an invalid Huffman table;
   --  Frame_Invalid_Definition when the image is wider or taller than 65535 or a subsampling factor
   --  is outside 1 .. 4; Marker_Unexpected or Segment_Invalid_Length for a segment that cannot be
   --  framed; or the destination's write failure. Segments written before a failure stay in Output.
   function Write_Color_Headers
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Luma_DC_Definition : Huffman.Huffman_Definition;
      Luma_AC_Definition : Huffman.Huffman_Definition;
      Chroma_DC_Definition : Huffman.Huffman_Definition;
      Chroma_AC_Definition : Huffman.Huffman_Definition;
      Luma_Quantization : Quantization.Quantization_Table;
      Chroma_Quantization : Quantization.Quantization_Table;
      Layout : Image_Blocks.Subsampling_Layout;
      Restart : Restart_Interval;
      Differential : Boolean;
      Hierarchical : Boolean;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
   --  Writes the headers of a sequential Huffman four-component image, up to and including its scan header: SOI, an
   --  Adobe APP14 (transform 2 when YCCK, otherwise 0) and the metadata segments, DQT table 0, DHT DC table 0, DHT AC
   --  table 0, DHP when Hierarchical or Differential, SOF0 with components 'C', 'M', 'Y', 'K' (Write_DCT_SOF_CMYK), DRI
   --  when Restart is nonzero, and an interleaved SOS of the four components (all tables 0, Ss = 0, Se = 63).
   --  @param Output The destination the segments are appended to.
   --  @param Input The image; only its width and height are used.
   --  @param DC_Definition The DC Huffman table written as DC table 0, shared by all components.
   --  @param AC_Definition The AC Huffman table written as AC table 0, shared by all components.
   --  @param Quantization_Table The quantization table written as table 0, used by all components.
   --  @param Restart MCUs per restart interval, written in a DRI segment; 0 writes no DRI.
   --  @param Differential True when the caller writes a differential frame after this one; differential
   --  frames only occur in a hierarchical process after DHP and a non-differential frame (T.81 Annex J,
   --  B.3), so the frame written here stays non-differential and DHP is written as for Hierarchical.
   --  @param Hierarchical True to write a DHP segment, with this frame's header syntax, before the SOF.
   --  @param YCCK True to write the Adobe APP14 transform 2, which marks the components as YCCK; False
   --  writes transform 0 (CMYK).
   --  @param Encoded_Metadata The metadata segments written after the application segment, in order.
   --  @return Success; Internal_Invariant_Failed for a null metadata payload; Table_Invalid_Definition
   --  for a quantization entry above 255; Huffman_Invalid_Definition for an invalid Huffman table;
   --  Frame_Invalid_Definition when the image is wider or taller than 65535; Marker_Unexpected or
   --  Segment_Invalid_Length for a segment that cannot be framed; or the destination's write failure.
   function Write_CMYK_Headers
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      DC_Definition : Huffman.Huffman_Definition;
      AC_Definition : Huffman.Huffman_Definition;
      Quantization_Table : Quantization.Quantization_Table;
      Restart : Restart_Interval;
      Differential : Boolean;
      Hierarchical : Boolean;
      YCCK : Boolean;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
   --  Writes the frame-level headers of a sequential arithmetic four-component image, without any SOS (each component's
   --  scan writes its own): SOI, an Adobe APP14 (transform 2 when YCCK, otherwise 0) and the metadata segments, DQT
   --  table 0, DAC DC table 0 (16#A5#), DAC AC table 0 (Kx = 5), DHP when Hierarchical or Differential, SOF9 with
   --  components 'C', 'M', 'Y', 'K', and DRI when Restart is nonzero.
   --  @param Output The destination the segments are appended to.
   --  @param Input The image; only its width and height are used.
   --  @param Quantization_Table The quantization table written as table 0, used by all components.
   --  @param Restart MCUs per restart interval, written in a DRI segment; 0 writes no DRI.
   --  @param Differential True when the caller writes a differential frame after this one; differential
   --  frames only occur in a hierarchical process after DHP and a non-differential frame (T.81 Annex J,
   --  B.3), so the frame written here stays non-differential and DHP is written as for Hierarchical.
   --  @param Hierarchical True to write a DHP segment, with this frame's header syntax, before the SOF.
   --  @param YCCK True to write the Adobe APP14 transform 2 (YCCK); False writes transform 0 (CMYK).
   --  @param Encoded_Metadata The metadata segments written after the application segment, in order.
   --  @return Success; Internal_Invariant_Failed for a null metadata payload; Table_Invalid_Definition
   --  for a quantization entry above 255; Frame_Invalid_Definition when the image is wider or taller
   --  than 65535; Marker_Unexpected or Segment_Invalid_Length for a segment that cannot be framed; or
   --  the destination's write failure.
   function Write_Arithmetic_CMYK_Headers
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Quantization_Table : Quantization.Quantization_Table;
      Restart : Restart_Interval;
      Differential : Boolean;
      Hierarchical : Boolean;
      YCCK : Boolean;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
   --  Writes the frame-level headers of a progressive Huffman four-component image, without any SOS:
   --  SOI, an Adobe APP14 (transform 2 when YCCK, otherwise 0) and the metadata segments, DQT table
   --  0, DHT DC table 0, DHT AC table 0, DHP when Hierarchical or Differential, SOF2 with
   --  components 'C', 'M', 'Y', 'K', and DRI when Restart is nonzero.
   --  @param Output The destination the segments are appended to.
   --  @param Input The image; only its width and height are used.
   --  @param DC_Definition The DC Huffman table written as DC table 0, shared by all components.
   --  @param AC_Definition The AC Huffman table written as AC table 0, shared by all components.
   --  @param Quantization_Table The quantization table written as table 0, used by all components.
   --  @param Restart MCUs per restart interval, written in a DRI segment; 0 writes no DRI.
   --  @param Differential True when the caller writes a differential frame after this one; differential
   --  frames only occur in a hierarchical process after DHP and a non-differential frame (T.81 Annex J,
   --  B.3), so the frame written here stays non-differential and DHP is written as for Hierarchical.
   --  @param Hierarchical True to write a DHP segment, with this frame's header syntax, before the SOF.
   --  @param YCCK True to write the Adobe APP14 transform 2 (YCCK); False writes transform 0 (CMYK).
   --  @param Encoded_Metadata The metadata segments written after the application segment, in order.
   --  @return Success; Internal_Invariant_Failed for a null metadata payload; Table_Invalid_Definition
   --  for a quantization entry above 255; Huffman_Invalid_Definition for an invalid Huffman table;
   --  Frame_Invalid_Definition when the image is wider or taller than 65535; Marker_Unexpected or
   --  Segment_Invalid_Length for a segment that cannot be framed; or the destination's write failure.
   function Write_Progressive_CMYK_Headers
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      DC_Definition : Huffman.Huffman_Definition;
      AC_Definition : Huffman.Huffman_Definition;
      Quantization_Table : Quantization.Quantization_Table;
      Restart : Restart_Interval;
      Differential : Boolean;
      Hierarchical : Boolean;
      YCCK : Boolean;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
   --  Writes the frame-level headers of a progressive arithmetic four-component image, without any SOS: SOI, an Adobe
   --  APP14 (transform 2 when YCCK, otherwise 0) and the metadata segments, DQT table 0, DAC DC table 0 (16#A5#), DAC
   --  AC table 0 (Kx = 5), DHP when Hierarchical or Differential, SOF10 with components 'C', 'M', 'Y', 'K', and DRI
   --  when Restart is nonzero.
   --  @param Output The destination the segments are appended to.
   --  @param Input The image; only its width and height are used.
   --  @param Quantization_Table The quantization table written as table 0, used by all components.
   --  @param Restart MCUs per restart interval, written in a DRI segment; 0 writes no DRI.
   --  @param Differential True when the caller writes a differential frame after this one; differential
   --  frames only occur in a hierarchical process after DHP and a non-differential frame (T.81 Annex J,
   --  B.3), so the frame written here stays non-differential and DHP is written as for Hierarchical.
   --  @param Hierarchical True to write a DHP segment, with this frame's header syntax, before the SOF.
   --  @param YCCK True to write the Adobe APP14 transform 2 (YCCK); False writes transform 0 (CMYK).
   --  @param Encoded_Metadata The metadata segments written after the application segment, in order.
   --  @return Success; Internal_Invariant_Failed for a null metadata payload; Table_Invalid_Definition
   --  for a quantization entry above 255; Frame_Invalid_Definition when the image is wider or taller
   --  than 65535; Marker_Unexpected or Segment_Invalid_Length for a segment that cannot be framed; or
   --  the destination's write failure.
   function Write_Arithmetic_Progressive_CMYK_Headers
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Quantization_Table : Quantization.Quantization_Table;
      Restart : Restart_Interval;
      Differential : Boolean;
      Hierarchical : Boolean;
      YCCK : Boolean;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
   --  Writes the frame-level headers of a progressive Huffman YCbCr image, without any SOS: SOI, JFIF APP0 and the
   --  metadata segments, DQT tables 0 (luma) and 1 (chroma), DHT DC table 0, DHT AC table 0, DHT DC table 1, DHT AC
   --  table 1, DHP when Hierarchical or Differential, SOF2 from Write_DCT_SOF_YCbCr with luma sampling factors equal to
   --  the chroma subsampling factors, and DRI when Restart is nonzero.
   --  @param Output The destination the segments are appended to.
   --  @param Input The image; only its width and height are used.
   --  @param Luma_DC_Definition The DC Huffman table written as DC table 0.
   --  @param Luma_AC_Definition The AC Huffman table written as AC table 0.
   --  @param Chroma_DC_Definition The DC Huffman table written as DC table 1.
   --  @param Chroma_AC_Definition The AC Huffman table written as AC table 1.
   --  @param Luma_Quantization The quantization table written as table 0 (component 1).
   --  @param Chroma_Quantization The quantization table written as table 1 (components 2 and 3).
   --  @param Layout The chroma subsampling; its factors become the H and V of component 1.
   --  @param Restart MCUs per restart interval, written in a DRI segment; 0 writes no DRI.
   --  @param Differential True when the caller writes a differential frame after this one; differential
   --  frames only occur in a hierarchical process after DHP and a non-differential frame (T.81 Annex J,
   --  B.3), so the frame written here stays non-differential and DHP is written as for Hierarchical.
   --  @param Hierarchical True to write a DHP segment, with this frame's header syntax, before the SOF.
   --  @param Encoded_Metadata The metadata segments written after the application segment, in order.
   --  @return Success; Internal_Invariant_Failed for a null metadata payload; Table_Invalid_Definition
   --  for a quantization entry above 255; Huffman_Invalid_Definition for an invalid Huffman table;
   --  Frame_Invalid_Definition when the image is wider or taller than 65535 or a subsampling factor
   --  is outside 1 .. 4; Marker_Unexpected or Segment_Invalid_Length for a segment that cannot be
   --  framed; or the destination's write failure.
   function Write_Progressive_Color_Headers
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Luma_DC_Definition : Huffman.Huffman_Definition;
      Luma_AC_Definition : Huffman.Huffman_Definition;
      Chroma_DC_Definition : Huffman.Huffman_Definition;
      Chroma_AC_Definition : Huffman.Huffman_Definition;
      Luma_Quantization : Quantization.Quantization_Table;
      Chroma_Quantization : Quantization.Quantization_Table;
      Layout : Image_Blocks.Subsampling_Layout;
      Restart : Restart_Interval;
      Differential : Boolean;
      Hierarchical : Boolean;
      Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
end Jpeglib.Internal.Encoder_Headers;
