with Jpeglib.Internal.Bit_Streams;
with Jpeglib.Internal.Decoder;
with Jpeglib.Results;
with Jpeglib.Streams;

package Jpeglib.Internal.Decoder_Continuations is
   --  Decoding of the differential lossless frames that follow the first frame
   --  of a hierarchical lossless JPEG image (ITU-T T.81 Annex J).

   pragma Preelaborate;

   --  Reconstructed lossless samples of a frame: per component, the samples
   --  in row-major order of the component's grid, starting at the second
   --  dimension's first index.
   type Lossless_Sample_Array is array (Component_Index range <>, Positive range <>) of Integer;

   --  Decodes what follows the first frame of a hierarchical lossless image, up
   --  to EOI: differential lossless frames of the same size, precision and
   --  components, and their scans, whose residuals are added to Samples; any
   --  other frame fails with Unsupported_Feature. Header's frame, scan, entropy
   --  coding and restart interval are restored to the first frame's on return.
   --  @param Header The decoded header of the first frame; its Outcome records
   --  the first failure.
   --  @param Input The source, positioned after the marker Ending reports.
   --  @param Ending How the first frame's last scan ended: its outcome and the
   --  marker that followed.
   --  @param Samples The first frame's reconstructed samples, updated in place; when
   --  null, only all-zero residuals are accepted (others fail with
   --  Unsupported_Feature).
   --  @return Success at EOI, or the first failure.
   function Decode_Hierarchical_Lossless_Continuation
     (Header : in out Internal.Decoder.Header_Result;
      Input : not null access Streams.Source'Class;
      Ending : Internal.Bit_Streams.Entropy_Read_Result;
      Samples : access Lossless_Sample_Array := null) return Results.Result;
end Jpeglib.Internal.Decoder_Continuations;
