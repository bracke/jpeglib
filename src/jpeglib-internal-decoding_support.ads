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

   --  Infers the colour model of a read header in the order of IJG libjpeg 9 (jdapimin.c,
   --  default_decompress_parms), which looks at the component identifiers before the JFIF and Adobe markers
   --  so that files carrying both JFIF APP0 and identifiers 'R', 'G', 'B' keep decoding as RGB.
   --  @param Header_Result The header read by the decoder.
   --  @return Grayscale for one component. For three, the first rule that applies: identifiers 1, 2, 3 give
   --  YCbCr; identifiers 'R', 'G', 'B' give RGB; a JFIF APP0 segment gives YCbCr; an Adobe APP14 segment gives
   --  RGB for transform 0 and YCbCr for any other transform; otherwise YCbCr. For four: CMYK when no Adobe
   --  APP14 segment was read or its transform is 0, YCCK for any other transform (2 names YCCK; libjpeg also
   --  assumes YCCK for the undefined values). Unknown for two components and for more than four.
   function Infer_Color_Model (Header_Result : Decoder.Header_Result) return Encoded_Color_Model;

   --  A lossless frame's sample count, or the reason there is none.
   --  @field Outcome Success, or the failure that stopped the count.
   --  @field Samples The count when Outcome succeeded; 0 otherwise.
   type Sample_Count_Result is record
      Outcome : Results.Result := Results.Success;
      Samples : Block_Count := 0;
   end record;

   --  Counts the samples of a lossless frame: the sum over its components of Component_Width times
   --  Component_Height. A lossless frame needs one coefficient slot per sample.
   --  @param Frame The frame header.
   --  @return The total sample count; Internal_Invariant_Failed when the frame's height is not yet defined
   --  (its component heights are then not derived), or Integer_Overflow when the sum exceeds Block_Count'Last.
   function Lossless_Sample_Count (Frame : Frames.Frame) return Sample_Count_Result;
end Jpeglib.Internal.Decoding_Support;
