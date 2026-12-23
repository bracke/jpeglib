with Jpeglib.Metadata;
with Jpeglib.Results;
with Jpeglib.Streams;

--  @summary
--  Lossless JPEG streams (T.81 Annex H) of caller samples at any precision P = 2 .. 16.
--  @description
--  One frame of 1 .. 4 components with identifiers 1 .. N, every one sampled 1x1, coded in one
--  interleaved scan: SOI, the caller's metadata segments (no JFIF or Adobe segment: the samples carry no
--  colour model), DHT or DAC, SOF3 or SOF11 with P, DRI when restarts are asked for, SOS, the scan
--  (Encoder_Lossless_Scans.Encode_Sample_Scan) and EOI. A Huffman stream uses one DC table, table 0,
--  optimised for the image from the categories of all its differences (Huffman.Optimized_Definition), so
--  every category 0 .. 16 that occurs, 16 being the difference 32768 (T.81 Table H.2), has a code. An
--  arithmetic stream writes the conditioning value 16#A5# for table 0 in DAC.
package Jpeglib.Internal.Encoder_Raw_Lossless is
   pragma Preelaborate;

   --  Lossless streams of samples of any precision, read through the generic formal Sample.
   generic
      with function Sample (Component : Component_Index; Column, Row : Natural) return Natural;
   package Sample_Streams is
      --  @summary
      --  Lossless streams of samples of any precision that a generic formal function supplies.
      --  @formal Sample The sample of a component (1 .. Components) at Column, Row (from 0); the caller has
      --  checked that it is at most 2 ** Precision - 1 (a larger one fails with Internal_Invariant_Failed).

      --  Write a lossless stream of Components components of Width x Height samples at precision Precision.
      --  @param Output Receives the stream, or a partial one after a write failure.
      --  @param Width Pixels a row, at most 65535.
      --  @param Height Rows, at most 65535.
      --  @param Components Components a pixel, 1 .. 4.
      --  @param Precision The sample precision P written in the frame header.
      --  @param Use_Arithmetic True for an arithmetic (SOF11) stream, False for a Huffman (SOF3) one.
      --  @param Restart Pixels between restart markers, written in DRI; 0 for none. Must be a multiple of
      --  Width (T.81 H.1.1).
      --  @param Predictor The T.81 Table H.1 predictor, 1 .. 7.
      --  @param Point_Transform The point transform Pt; below Precision.
      --  @param Encoded_Metadata Segments written in order right after SOI; each payload must be non-null.
      --  @return Success; before anything is written, Frame_Invalid_Definition for a size above 65535 or more
      --  than four components, Scan_Invalid_Definition for Pt >= P and Restart_Invalid_State for a restart
      --  interval that is not a multiple of Width; otherwise a failure of the header writers or of
      --  Encode_Sample_Scan.
      function Encode_Stream
        (Output : in out Streams.Destination'Class;
         Width : Image_Width;
         Height : Image_Height;
         Components : Component_Index;
         Precision : Sample_Precision;
         Use_Arithmetic : Boolean;
         Restart : Restart_Interval;
         Predictor : Lossless_Predictor_Selection;
         Point_Transform : Lossless_Point_Transform_Value;
         Encoded_Metadata : Metadata.Encode_Segment_Array) return Results.Result;
   end Sample_Streams;

end Jpeglib.Internal.Encoder_Raw_Lossless;
