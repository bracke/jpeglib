with Jpeglib.Results;
with Jpeglib.Streams;
with Jpeglib.Internal.Arithmetic;
with Jpeglib.Internal.Huffman;
with Jpeglib.Internal.Quantization;

package Jpeglib.Internal.Writers is
   --  @summary Byte-exact writers for the JPEG markers and marker segments the encoder emits.
   --  @description Each function appends one marker, one segment or one entropy-coded byte to a destination.
   --  A write fails with the destination's own error, or with Output_Limit_Exceeded when the destination
   --  accepts fewer bytes than given; a failure may leave a partial marker or segment in the destination.
   --  Frame headers (SOFn) write 8-bit sample precision and reject a width or height above 65535 with
   --  Frame_Invalid_Definition before writing anything. Component identifiers are 1, 2, 3 (grey, alpha;
   --  Y, Cb, Cr) or the letters 'R', 'G', 'B' and 'C', 'M', 'Y', 'K'. Scan headers (SOS) do not validate
   --  their spectral selection, successive approximation or predictor values.

   pragma Preelaborate;

   --  Writes a marker: the bytes 0xFF and Marker.
   --  @param Output The destination the two bytes are appended to.
   --  @param Marker The marker code (the second byte).
   --  @return Success, or the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_Marker
     (Output : in out Streams.Destination'Class;
      Marker : Marker_Code) return Results.Result;

   --  Writes a marker segment: 0xFF, Marker, the big-endian length (payload length plus 2), then Payload.
   --  @param Output The destination the segment is appended to.
   --  @param Marker The marker code; it must be one that carries a length (Markers.Has_Length).
   --  @param Payload The segment payload, at most 65533 bytes.
   --  @return Success; Marker_Unexpected when Marker carries no length, Segment_Invalid_Length when Payload
   --  is longer than 65533 bytes (both before writing anything); otherwise the destination's error, or
   --  Output_Limit_Exceeded on a short write.
   function Write_Segment
     (Output : in out Streams.Destination'Class;
      Marker : Marker_Code;
      Payload : Streams.Byte_Array) return Results.Result;

   --  Writes a JFIF 1.01 APP0 segment with no density units, a 1:1 pixel aspect ratio and no thumbnail.
   --  @param Output The destination the segment is appended to.
   --  @return Success, or the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_JFIF_APP0 (Output : in out Streams.Destination'Class) return Results.Result;

   --  Writes an Adobe APP14 segment: identifier "Adobe", version 100, both flag words 0, then Transform.
   --  @param Output The destination the segment is appended to.
   --  @param Transform The colour transform byte (0 none, 1 YCbCr, 2 YCCK); written as given.
   --  @return Success, or the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_Adobe_APP14
     (Output : in out Streams.Destination'Class;
      Transform : Byte) return Results.Result;

   --  Writes a DQT segment defining one 8-bit quantization table, its values in zigzag order.
   --  @param Output The destination the segment is appended to.
   --  @param Table_Index The destination table slot (Tq); the precision nibble Pq is 0.
   --  @param Table The table in natural (row-major) order; every value must be at most 255.
   --  @return Success; Table_Invalid_Definition, before writing anything, when a value exceeds 255;
   --  otherwise the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_DQT
     (Output : in out Streams.Destination'Class;
      Table_Index : Quantization_Table_Index;
      Table : Quantization.Quantization_Table) return Results.Result;

   --  Writes a DHT segment defining one Huffman table: class and slot, the 16 code-length counts, then the
   --  symbols.
   --  @param Output The destination the segment is appended to.
   --  @param Class DC (Tc = 0) or AC (Tc = 1).
   --  @param Table_Index The destination table slot (Th).
   --  @param Definition The code-length counts and symbols; it must compile (Huffman.Compile).
   --  @return Success; the Huffman.Compile failure (Huffman_Invalid_Definition), before writing anything,
   --  when the definition does not compile; otherwise the destination's error, or Output_Limit_Exceeded
   --  on a short write.
   function Write_DHT
     (Output : in out Streams.Destination'Class;
      Class : Huffman.Huffman_Class;
      Table_Index : Huffman_Table_Index;
      Definition : Huffman.Huffman_Definition) return Results.Result;

   --  Writes a DAC segment defining one arithmetic conditioning table.
   --  @param Output The destination the segment is appended to.
   --  @param Class DC (Tc = 0) or AC (Tc = 1).
   --  @param Index The destination table slot (Tb).
   --  @param Conditioning The Cs byte, written as given: L and U nibbles for DC, Kx for AC.
   --  @return Success, or the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_DAC
     (Output : in out Streams.Destination'Class;
      Class : Arithmetic.Conditioning_Class;
      Index : Table_Index;
      Conditioning : Arithmetic.Conditioning_Value) return Results.Result;

   --  Writes a DRI segment.
   --  @param Output The destination the segment is appended to.
   --  @param Restart The restart interval in MCUs, written big-endian; 0 disables restarts.
   --  @return Success, or the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_DRI
     (Output : in out Streams.Destination'Class;
      Restart : Restart_Interval) return Results.Result;

   --  Writes a baseline (SOF0) frame header for one grey component, identifier 1, sampling 1x1.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @param Quantization_Table The component's quantization table slot.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF0_Grayscale
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Quantization_Table : Quantization_Table_Index := 0) return Results.Result;

   --  Writes a baseline (SOF0) frame header for grey and alpha, identifiers 1 and 2, both sampled 1x1.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @param Quantization_Table The quantization table slot of both components.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF0_Gray_Alpha
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Quantization_Table : Quantization_Table_Index := 0) return Results.Result;

   --  Writes a progressive Huffman (SOF2) frame header for one grey component, identifier 1, sampling 1x1.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @param Quantization_Table The component's quantization table slot.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF2_Grayscale
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Quantization_Table : Quantization_Table_Index := 0) return Results.Result;

   --  Writes a progressive Huffman (SOF2) frame header for grey and alpha, identifiers 1 and 2, both 1x1.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @param Quantization_Table The quantization table slot of both components.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF2_Gray_Alpha
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Quantization_Table : Quantization_Table_Index := 0) return Results.Result;

   --  Writes an extended sequential arithmetic (SOF9) frame header for one grey component, identifier 1,
   --  sampling 1x1.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @param Quantization_Table The component's quantization table slot.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF9_Grayscale
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Quantization_Table : Quantization_Table_Index := 0) return Results.Result;

   --  Writes an extended sequential arithmetic (SOF9) frame header for grey and alpha, identifiers 1 and 2,
   --  both sampled 1x1.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @param Quantization_Table The quantization table slot of both components.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF9_Gray_Alpha
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Quantization_Table : Quantization_Table_Index := 0) return Results.Result;

   --  Writes a progressive arithmetic (SOF10) frame header for one grey component, identifier 1,
   --  sampling 1x1.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @param Quantization_Table The component's quantization table slot.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF10_Grayscale
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Quantization_Table : Quantization_Table_Index := 0) return Results.Result;

   --  Writes a progressive arithmetic (SOF10) frame header for grey and alpha, identifiers 1 and 2, both
   --  sampled 1x1.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @param Quantization_Table The quantization table slot of both components.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF10_Gray_Alpha
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Quantization_Table : Quantization_Table_Index := 0) return Results.Result;

   --  Writes a lossless Huffman (SOF3) frame header for one grey component, identifier 1, sampling 1x1,
   --  quantization slot 0.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF3_Grayscale
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height) return Results.Result;

   --  Writes a differential lossless Huffman (SOF7) frame header for one grey component, identifier 1,
   --  sampling 1x1, quantization slot 0.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF7_Grayscale
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height) return Results.Result;

   --  Writes a lossless Huffman (SOF3) frame header for grey and alpha, identifiers 1 and 2, both sampled
   --  1x1, quantization slot 0.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF3_Gray_Alpha
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height) return Results.Result;

   --  Writes a differential lossless Huffman (SOF7) frame header for grey and alpha, identifiers 1 and 2,
   --  both sampled 1x1, quantization slot 0.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF7_Gray_Alpha
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height) return Results.Result;

   --  Writes a lossless arithmetic (SOF11) frame header for one grey component, identifier 1, sampling 1x1,
   --  quantization slot 0.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF11_Grayscale
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height) return Results.Result;

   --  Writes a differential lossless arithmetic (SOF15) frame header for one grey component, identifier 1,
   --  sampling 1x1, quantization slot 0.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF15_Grayscale
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height) return Results.Result;

   --  Writes a lossless arithmetic (SOF11) frame header for grey and alpha, identifiers 1 and 2, both
   --  sampled 1x1, quantization slot 0.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF11_Gray_Alpha
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height) return Results.Result;

   --  Writes a differential lossless arithmetic (SOF15) frame header for grey and alpha, identifiers 1 and
   --  2, both sampled 1x1, quantization slot 0.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF15_Gray_Alpha
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height) return Results.Result;

   --  Writes a lossless Huffman (SOF3) frame header for components 'R', 'G', 'B', each sampled 1x1,
   --  quantization slot 0.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF3_RGB
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height) return Results.Result;

   --  Writes a differential lossless Huffman (SOF7) frame header for components 'R', 'G', 'B', each sampled
   --  1x1, quantization slot 0.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF7_RGB
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height) return Results.Result;

   --  Writes a lossless arithmetic (SOF11) frame header for components 'R', 'G', 'B', each sampled 1x1,
   --  quantization slot 0.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF11_RGB
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height) return Results.Result;

   --  Writes a differential lossless arithmetic (SOF15) frame header for components 'R', 'G', 'B', each
   --  sampled 1x1, quantization slot 0.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF15_RGB
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height) return Results.Result;

   --  Writes a lossless Huffman (SOF3) frame header for components 'C', 'M', 'Y', 'K', each sampled 1x1,
   --  quantization slot 0.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF3_CMYK
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height) return Results.Result;

   --  Writes a differential lossless Huffman (SOF7) frame header for components 'C', 'M', 'Y', 'K', each
   --  sampled 1x1, quantization slot 0.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF7_CMYK
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height) return Results.Result;

   --  Writes a lossless arithmetic (SOF11) frame header for components 'C', 'M', 'Y', 'K', each sampled 1x1,
   --  quantization slot 0.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF11_CMYK
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height) return Results.Result;

   --  Writes a differential lossless arithmetic (SOF15) frame header for components 'C', 'M', 'Y', 'K',
   --  each sampled 1x1, quantization slot 0.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535; otherwise the
   --  destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF15_CMYK
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height) return Results.Result;

   --  Writes a baseline (SOF0) frame header for Y, Cb, Cr (identifiers 1, 2, 3); the chroma components are
   --  sampled 1x1.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @param Luma_Horizontal_Sampling The Y component's horizontal sampling factor, 1 .. 4.
   --  @param Luma_Vertical_Sampling The Y component's vertical sampling factor, 1 .. 4.
   --  @param Luma_Quantization_Table The Y component's quantization table slot.
   --  @param Chroma_Quantization_Table The quantization table slot of Cb and Cr.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535 or a luma sampling factor
   --  exceeds 4; otherwise the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF0_YCbCr
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Luma_Horizontal_Sampling : Positive;
      Luma_Vertical_Sampling : Positive;
      Luma_Quantization_Table : Quantization_Table_Index := 0;
      Chroma_Quantization_Table : Quantization_Table_Index := 1) return Results.Result;

   --  Writes a progressive Huffman (SOF2) frame header for Y, Cb, Cr (identifiers 1, 2, 3); the chroma
   --  components are sampled 1x1.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @param Luma_Horizontal_Sampling The Y component's horizontal sampling factor, 1 .. 4.
   --  @param Luma_Vertical_Sampling The Y component's vertical sampling factor, 1 .. 4.
   --  @param Luma_Quantization_Table The Y component's quantization table slot.
   --  @param Chroma_Quantization_Table The quantization table slot of Cb and Cr.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535 or a luma sampling factor
   --  exceeds 4; otherwise the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF2_YCbCr
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Luma_Horizontal_Sampling : Positive;
      Luma_Vertical_Sampling : Positive;
      Luma_Quantization_Table : Quantization_Table_Index := 0;
      Chroma_Quantization_Table : Quantization_Table_Index := 1) return Results.Result;

   --  Writes an extended sequential arithmetic (SOF9) frame header for Y, Cb, Cr (identifiers 1, 2, 3); the
   --  chroma components are sampled 1x1.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @param Luma_Horizontal_Sampling The Y component's horizontal sampling factor, 1 .. 4.
   --  @param Luma_Vertical_Sampling The Y component's vertical sampling factor, 1 .. 4.
   --  @param Luma_Quantization_Table The Y component's quantization table slot.
   --  @param Chroma_Quantization_Table The quantization table slot of Cb and Cr.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535 or a luma sampling factor
   --  exceeds 4; otherwise the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF9_YCbCr
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Luma_Horizontal_Sampling : Positive;
      Luma_Vertical_Sampling : Positive;
      Luma_Quantization_Table : Quantization_Table_Index := 0;
      Chroma_Quantization_Table : Quantization_Table_Index := 1) return Results.Result;

   --  Writes a progressive arithmetic (SOF10) frame header for Y, Cb, Cr (identifiers 1, 2, 3); the chroma
   --  components are sampled 1x1.
   --  @param Output The destination the segment is appended to.
   --  @param Width The image width in pixels, at most 65535.
   --  @param Height The image height in lines, at most 65535.
   --  @param Luma_Horizontal_Sampling The Y component's horizontal sampling factor, 1 .. 4.
   --  @param Luma_Vertical_Sampling The Y component's vertical sampling factor, 1 .. 4.
   --  @param Luma_Quantization_Table The Y component's quantization table slot.
   --  @param Chroma_Quantization_Table The quantization table slot of Cb and Cr.
   --  @return Success; Frame_Invalid_Definition when Width or Height exceeds 65535 or a luma sampling factor
   --  exceeds 4; otherwise the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOF10_YCbCr
     (Output : in out Streams.Destination'Class;
      Width : Image_Width;
      Height : Image_Height;
      Luma_Horizontal_Sampling : Positive;
      Luma_Vertical_Sampling : Positive;
      Luma_Quantization_Table : Quantization_Table_Index := 0;
      Chroma_Quantization_Table : Quantization_Table_Index := 1) return Results.Result;

   --  Writes a sequential scan header for component 1 alone: Ss = 0, Se = 63, Ah = Al = 0.
   --  @param Output The destination the segment is appended to.
   --  @param DC_Table The component's DC entropy table slot (Td).
   --  @param AC_Table The component's AC entropy table slot (Ta).
   --  @return Success, or the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOS_Grayscale
     (Output : in out Streams.Destination'Class;
      DC_Table : Huffman_Table_Index := 0;
      AC_Table : Huffman_Table_Index := 0) return Results.Result;

   --  Writes a sequential interleaved scan header for components 1 and 2: Ss = 0, Se = 63, Ah = Al = 0.
   --  @param Output The destination the segment is appended to.
   --  @param DC_Table The DC entropy table slot of both components.
   --  @param AC_Table The AC entropy table slot of both components.
   --  @return Success, or the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOS_Gray_Alpha
     (Output : in out Streams.Destination'Class;
      DC_Table : Huffman_Table_Index := 0;
      AC_Table : Huffman_Table_Index := 0) return Results.Result;

   --  Writes a lossless scan header for component 1 alone: Ss = Predictor, Se = 0, Ah = 0, Al =
   --  Point_Transform.
   --  @param Output The destination the segment is appended to.
   --  @param Predictor The predictor selection, written as given (valid lossless values are 1 .. 7).
   --  @param Point_Transform The point transform, written as given.
   --  @param DC_Table The component's entropy table slot (Td); Ta is 0.
   --  @return Success, or the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOS_Lossless_Grayscale
     (Output : in out Streams.Destination'Class;
      Predictor : Spectral_Selection_Index := 1;
      Point_Transform : Successive_Approximation_Value := 0;
      DC_Table : Huffman_Table_Index := 0) return Results.Result;

   --  Writes a lossless interleaved scan header for components 1 and 2: Ss = Predictor, Se = 0, Ah = 0,
   --  Al = Point_Transform.
   --  @param Output The destination the segment is appended to.
   --  @param Predictor The predictor selection, written as given (valid lossless values are 1 .. 7).
   --  @param Point_Transform The point transform, written as given.
   --  @param DC_Table The entropy table slot (Td) of both components; Ta is 0.
   --  @return Success, or the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOS_Lossless_Gray_Alpha
     (Output : in out Streams.Destination'Class;
      Predictor : Spectral_Selection_Index := 1;
      Point_Transform : Successive_Approximation_Value := 0;
      DC_Table : Huffman_Table_Index := 0) return Results.Result;

   --  Writes a lossless interleaved scan header for components 'R', 'G', 'B': Ss = Predictor, Se = 0,
   --  Ah = 0, Al = Point_Transform.
   --  @param Output The destination the segment is appended to.
   --  @param Predictor The predictor selection, written as given (valid lossless values are 1 .. 7).
   --  @param Point_Transform The point transform, written as given.
   --  @param DC_Table The entropy table slot (Td) of all three components; Ta is 0.
   --  @return Success, or the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOS_Lossless_RGB
     (Output : in out Streams.Destination'Class;
      Predictor : Spectral_Selection_Index := 1;
      Point_Transform : Successive_Approximation_Value := 0;
      DC_Table : Huffman_Table_Index := 0) return Results.Result;

   --  Writes a lossless interleaved scan header for components 'C', 'M', 'Y', 'K': Ss = Predictor, Se = 0,
   --  Ah = 0, Al = Point_Transform.
   --  @param Output The destination the segment is appended to.
   --  @param Predictor The predictor selection, written as given (valid lossless values are 1 .. 7).
   --  @param Point_Transform The point transform, written as given.
   --  @param DC_Table The entropy table slot (Td) of all four components; Ta is 0.
   --  @return Success, or the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOS_Lossless_CMYK
     (Output : in out Streams.Destination'Class;
      Predictor : Spectral_Selection_Index := 1;
      Point_Transform : Successive_Approximation_Value := 0;
      DC_Table : Huffman_Table_Index := 0) return Results.Result;

   --  Writes a progressive scan header for component 1 alone; the parameters are written as given.
   --  @param Output The destination the segment is appended to.
   --  @param Spectral_Start Ss, the first zigzag coefficient of the band.
   --  @param Spectral_End Se, the last zigzag coefficient of the band.
   --  @param Ah The previous successive approximation bit position (0 for a first scan).
   --  @param Al The successive approximation bit position (point transform) of this scan.
   --  @param DC_Table The component's DC entropy table slot (Td).
   --  @param AC_Table The component's AC entropy table slot (Ta).
   --  @return Success, or the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOS_Grayscale_Progressive
     (Output : in out Streams.Destination'Class;
      Spectral_Start : Spectral_Selection_Index;
      Spectral_End : Spectral_Selection_Index;
      Ah : Successive_Approximation_Value := 0;
      Al : Successive_Approximation_Value := 0;
      DC_Table : Huffman_Table_Index := 0;
      AC_Table : Huffman_Table_Index := 0) return Results.Result;

   --  Writes a sequential interleaved scan header for Y, Cb, Cr (identifiers 1, 2, 3): Ss = 0, Se = 63,
   --  Ah = Al = 0.
   --  @param Output The destination the segment is appended to.
   --  @param Luma_DC_Table The Y component's DC entropy table slot.
   --  @param Luma_AC_Table The Y component's AC entropy table slot.
   --  @param Chroma_DC_Table The DC entropy table slot of Cb and Cr.
   --  @param Chroma_AC_Table The AC entropy table slot of Cb and Cr.
   --  @return Success, or the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOS_YCbCr
     (Output : in out Streams.Destination'Class;
      Luma_DC_Table : Huffman_Table_Index := 0;
      Luma_AC_Table : Huffman_Table_Index := 0;
      Chroma_DC_Table : Huffman_Table_Index := 1;
      Chroma_AC_Table : Huffman_Table_Index := 1) return Results.Result;

   --  Writes a progressive interleaved scan header for Y, Cb, Cr (identifiers 1, 2, 3) with AC table slots
   --  0, meant for a DC scan; the parameters are written as given.
   --  @param Output The destination the segment is appended to.
   --  @param Spectral_Start Ss; 0 for a DC scan.
   --  @param Spectral_End Se; 0 for a DC scan.
   --  @param Ah The previous successive approximation bit position (0 for a first scan).
   --  @param Al The successive approximation bit position (point transform) of this scan.
   --  @param Luma_DC_Table The Y component's DC entropy table slot.
   --  @param Chroma_DC_Table The DC entropy table slot of Cb and Cr.
   --  @return Success, or the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOS_YCbCr_Progressive_DC
     (Output : in out Streams.Destination'Class;
      Spectral_Start : Spectral_Selection_Index := 0;
      Spectral_End : Spectral_Selection_Index := 0;
      Ah : Successive_Approximation_Value := 0;
      Al : Successive_Approximation_Value := 0;
      Luma_DC_Table : Huffman_Table_Index := 0;
      Chroma_DC_Table : Huffman_Table_Index := 1) return Results.Result;

   --  Writes a progressive scan header for one component of any identifier; the parameters are written as
   --  given.
   --  @param Output The destination the segment is appended to.
   --  @param Component The component identifier (Cs).
   --  @param Spectral_Start Ss, the first zigzag coefficient of the band.
   --  @param Spectral_End Se, the last zigzag coefficient of the band.
   --  @param Ah The previous successive approximation bit position (0 for a first scan).
   --  @param Al The successive approximation bit position (point transform) of this scan.
   --  @param DC_Table The component's DC entropy table slot (Td).
   --  @param AC_Table The component's AC entropy table slot (Ta).
   --  @return Success, or the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_SOS_Component_Progressive
     (Output : in out Streams.Destination'Class;
      Component : Component_Identifier;
      Spectral_Start : Spectral_Selection_Index;
      Spectral_End : Spectral_Selection_Index;
      Ah : Successive_Approximation_Value := 0;
      Al : Successive_Approximation_Value := 0;
      DC_Table : Huffman_Table_Index := 0;
      AC_Table : Huffman_Table_Index := 0) return Results.Result;

   --  Writes one byte of entropy-coded data, stuffing a 0x00 after a 0xFF byte.
   --  @param Output The destination the byte (or the two bytes 0xFF 0x00) is appended to.
   --  @param Value The entropy-coded byte.
   --  @return Success, or the destination's error, or Output_Limit_Exceeded on a short write.
   function Write_Entropy_Byte
     (Output : in out Streams.Destination'Class;
      Value : Byte) return Results.Result;
end Jpeglib.Internal.Writers;
