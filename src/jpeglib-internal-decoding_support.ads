with Jpeglib.Internal.Decoder;
with Jpeglib.Internal.Frames;
with Jpeglib.Results;
with Jpeglib.Streams;

package Jpeglib.Internal.Decoding_Support is
   --  @summary Helpers shared by the decoder entry points: DNL checking, colour model inference and the
   --  lossless sample count.
   --  @description Small functions used by Jpeglib.Decoding and Jpeglib.Internal.Decoder_Continuations
   --  that read no decoder state of their own.

   pragma Preelaborate;

   --  Reads a DNL segment met while the frame height is already known and checks that it agrees.
   --  @param Input The source, positioned just after the DNL marker.
   --  @param Marker_Source The source offset of the DNL marker, used for the segment and its diagnostics.
   --  @param Frame The frame whose height (Frames.Height) the DNL line count must equal.
   --  @return Success when the segment has a 2-byte payload whose line count equals the frame height;
   --  otherwise the failure of opening or reading the segment (from Segments.Open and Segments.Read_Byte),
   --  Segment_Invalid_Length when the payload is not 2 bytes, or Frame_Invalid_Definition when the line
   --  count differs from the frame height.
   function Parse_Known_Height_DNL
     (Input : not null access Streams.Source'Class;
      Marker_Source : Source_Offset;
      Frame : Frames.Frame) return Results.Result;

   --  Infers the colour model from the frame's component count and component identifiers alone.
   --  @param Frame The frame header.
   --  @return Grayscale for one component; YCbCr for three components with identifiers 1, 2, 3; RGB for
   --  three with identifiers 'R', 'G', 'B'; CMYK for four with identifiers 'C', 'M', 'Y', 'K'; Unknown
   --  for every other case, including two components.
   function Infer_Color_Model (Frame : Frames.Frame) return Encoded_Color_Model;
   --  Infers the colour model from the frame and the Adobe APP14 segment of a read header.
   --  @param Header_Result The header read by the decoder.
   --  @return YCCK when the frame infers CMYK and an Adobe APP14 segment with transform 2 was read;
   --  otherwise the model inferred from Header_Result.Frame alone.
   function Infer_Color_Model (Header_Result : Decoder.Header_Result) return Encoded_Color_Model;

   --  Counts the samples of a lossless frame: the sum over its components of Component_Width times
   --  Component_Height, one coefficient slot per sample.
   --  @param Frame The frame header; its height must be defined for the count to be meaningful.
   --  @return The total sample count, or 0 when the sum overflows (Constraint_Error is caught).
   function Lossless_Coefficient_Blocks (Frame : Frames.Frame) return Block_Count;
end Jpeglib.Internal.Decoding_Support;
