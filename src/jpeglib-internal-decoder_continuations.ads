with Ada.Finalization;

with Jpeglib.Coefficients;
with Jpeglib.Internal.Bit_Streams;
with Jpeglib.Internal.Decoder;
with Jpeglib.Internal.Frames;
with Jpeglib.Internal.Markers;
with Jpeglib.Internal.Quantization;
with Jpeglib.Internal.Sampling;
with Jpeglib.Internal.Transforms;
with Jpeglib.Limits;
with Jpeglib.Results;
with Jpeglib.Streams;

--  @summary
--  The frames after the first of a hierarchical JPEG image (ITU-T T.81 Annex J), composed with the
--  reconstruction of the frames before them.
--  @description
--  In the hierarchical mode "each component is encoded or decoded in a non-differential frame followed
--  by a sequence of differential frames" (Annex J). A differential frame codes the two's complement
--  differences between the image and the reference components, the reconstruction of the frames before
--  it, upsampled when an EXP segment precedes the frame (J.1.1.2, B.3.3). The differential components
--  "shall be added, modulo 2 ** 16, to the upsampled reference components in the Reconstruct_components
--  procedure. This creates a new set of reference components which shall be used when required in
--  subsequent frames" (J.2.1). So a Reconstruction holds the samples of every component, and
--  Decode_Continuation refines it frame by frame:
--
--  * EXP doubles the line length (Eh = 1), the number of lines (Ev = 1) or both, horizontally first;
--    the interpolated sample is Px = (Ra + Rb) / 2, truncated, the right column and bottom line
--    replicated (J.1.1.2). Each component of the frame must then have twice the reference's columns
--    (or rows), or one fewer, of which the first are used; without expansion it must have as many.
--  * A differential DCT frame (SOF5, SOF6, SOF13, SOF14) may have any number of scans, sequential or
--    progressive; its DC coefficients are decoded without prediction (J.2.3.1, done by
--    Internal.Coefficients), and its inverse DCT is taken without the level shift (J.2.3.1). The
--    differences are added modulo 2 ** 16 and, as the inverse level shift of A.3.1 clamps the samples of a
--    DCT frame "to the range 0, 2 ** P - 1", the sum, read as a 16-bit two's complement value, is clamped
--    to that range.
--  * A differential lossless frame (SOF7, SOF15) codes "the difference ... directly - without
--    prediction" (J.2.3.2), with Ss = 0 (Table B.3, note b); "if the point transformation parameter
--    in the scan header is not zero, the point transform, defined in Annex A, shall be applied to the
--    differential output", so the difference is multiplied by 2 ** Pt. The sum, modulo 2 ** 16, must be a
--    sample of P bits. Its scans follow the non-differential lossless ones: a scan of one component is
--    read in raster order over the component (A.2.2), an interleaved scan MCU by MCU including the
--    padding samples of the MCUs at the right and bottom edges, which are decoded and dropped (A.2.4),
--    and a restart interval is a whole number of MCU rows (H.1.1, H.2.1).
--
--  The frames of an image keep the rules of Annex J and B.3: a lossless first frame is followed by
--  differential lossless frames only; after a DCT first frame only the final frame may be a
--  differential lossless one; all frames use the same entropy coding, except that a baseline first frame
--  may be followed by arithmetic-coded frames; every frame has the precision and the components and
--  sampling factors of the DHP segment and no more samples per line or lines; the last frame completes
--  the DHP size. A frame, its scans and its working memory are held to the decode limits like the first.
--  Not implemented, and refused with Unsupported_Feature: a second non-differential frame (a hierarchical
--  sequence coding groups of components in separate frames), a differential frame whose height a DNL
--  marker defines, and expansion when the DHP segment gives no height.
package Jpeglib.Internal.Decoder_Continuations is
   pragma Preelaborate;

   --  Reconstructed lossless samples of a frame: per component, the samples
   --  in row-major order of the component's grid, starting at the second
   --  dimension's first index.
   type Lossless_Sample_Array is array (Component_Index range <>, Positive range <>) of Integer;

   --  The samples of one component in row-major order, from index 0.
   type Sample_Values is array (Natural range <>) of Integer;
   --  Heap storage of one component's samples, owned by a Reconstruction.
   type Sample_Values_Access is access Sample_Values;

   --  One reconstructed component.
   --  @field Width The component's columns.
   --  @field Height The component's rows.
   --  @field Data Width x Height samples, row by row; null before the component is set.
   type Component_Plane is record
      Width : Natural := 0;
      Height : Natural := 0;
      Data : Sample_Values_Access := null;
   end record;

   --  The reconstructed components, in frame order.
   type Component_Plane_Array is array (Component_Index range <>) of Component_Plane;

   --  Heap storage of the components, owned by a Reconstruction.
   type Component_Plane_Array_Access is access Component_Plane_Array;

   --  The reconstructed components of a hierarchical image (the reference components of T.81 J.2.1),
   --  on the heap, given back when the object goes out of scope.
   --  @field Planes The components 1 .. the image's component count; null before the first frame is set.
   type Reconstruction is new Ada.Finalization.Limited_Controlled with record
      Planes : Component_Plane_Array_Access := null;
   end record;

   --  Gives back the planes' storage.
   --  @param Item The reconstruction; its Planes are null afterwards.
   overriding procedure Finalize (Item : in out Reconstruction);

   --  The bytes the samples of Item occupy.
   --  @param Item The reconstruction.
   --  @return The sum, over the components, of Width x Height x the bytes of an Integer.
   function Plane_Bytes (Item : Reconstruction) return Byte_Count;

   --  Whether every component of a frame was latched with a quantization table at its scans
   --  (Quantization.Has_Component_Table), as dequantizing it needs.
   --  @param Frame The frame.
   --  @param Tables The tables its components were latched with.
   --  @return Success, or Table_Invalid_Definition with the first component without a table and its
   --  destination Tqi as detail.
   function Missing_Table
     (Frame : Frames.Frame;
      Tables : Quantization.Frame_Tables) return Results.Result;

   --  Sets Item to the reconstruction of a non-differential DCT frame: the inverse DCT of every block,
   --  level-shifted and clamped (T.81 A.3.1), at the samples it covers inside its component.
   --  @param Item The reconstruction.
   --  @param Frame The frame.
   --  @param Frame_Tables The quantization tables the frame's components were latched with at their scans.
   --  @param Blocks The frame's quantized coefficients, as the coefficient decoders store them.
   --  @param Separate_Order True when the blocks are stored component by component, in raster order of
   --  each component (a progressive frame, or a frame whose first scan has one component).
   --  @param Padded_Order True when, in Separate_Order, each component's rows and columns of blocks are
   --  padded to whole MCUs (an arithmetic-coded progressive frame).
   --  @param Available_Bytes The bytes the samples may occupy.
   --  @return Success; Output_Limit_Exceeded when the samples need more than Available_Bytes or Blocks is
   --  short; Table_Invalid_Definition for a missing quantization table; Coefficient_Invalid_Encoding when
   --  a dequantized coefficient overflows.
   function Set_From_Blocks
     (Item : in out Reconstruction;
      Frame : Frames.Frame;
      Frame_Tables : Quantization.Frame_Tables;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Separate_Order : Boolean;
      Padded_Order : Boolean;
      Available_Bytes : Byte_Count) return Results.Result;

   --  Sets Item to the reconstruction of a non-differential lossless frame.
   --  @param Item The reconstruction.
   --  @param Frame The frame.
   --  @param Samples The frame's samples, as Lossless_Sample_Array describes them.
   --  @param Available_Bytes The bytes the samples may occupy.
   --  @return Success, or Output_Limit_Exceeded when the samples need more than Available_Bytes.
   function Set_From_Lossless
     (Item : in out Reconstruction;
      Frame : Frames.Frame;
      Samples : Lossless_Sample_Array;
      Available_Bytes : Byte_Count) return Results.Result;

   --  One reconstructed sample.
   --  @param Item The reconstruction.
   --  @param Component The component.
   --  @param Column The column, below the component's width.
   --  @param Row The row, below the component's height.
   --  @return The sample.
   function Sample
     (Item : Reconstruction;
      Component : Component_Index;
      Column : Natural;
      Row : Natural) return Integer
   with Pre => Item.Planes /= null
               and then Component <= Item.Planes'Last
               and then Item.Planes (Component).Data /= null
               and then Column < Item.Planes (Component).Width
               and then Row < Item.Planes (Component).Height;

   --  The samples a block of a DCT image covers, at native precision.
   --  @param Item The reconstruction, of samples in 0 .. 4095.
   --  @param Component The block's component.
   --  @param Placement The block's place in the component.
   --  @return Sample (X, Y) of the block at Y * 8 + X for its visible samples; 0 elsewhere.
   function Block_Sample_Values
     (Item : Reconstruction;
      Component : Component_Index;
      Placement : Sampling.Block_Placement) return Transforms.Sample_Value_Block;

   --  The samples a block of a DCT image covers, as 8-bit output samples.
   --  @param Item The reconstruction, of samples in 0 .. 2 ** Precision - 1.
   --  @param Component The block's component.
   --  @param Placement The block's place in the component.
   --  @param Precision The image's sample precision, 8 or 12.
   --  @return The samples, scaled as Transforms.To_Output_Byte scales them, at Y * 8 + X for the visible
   --  samples; 0 elsewhere.
   function Block_Samples
     (Item : Reconstruction;
      Component : Component_Index;
      Placement : Sampling.Block_Placement;
      Precision : Sample_Precision) return Transforms.Sample_Block;

   --  The block at a reduced size, as Transforms.Reconstruct_Reduced gives it for a block of coefficients:
   --  each sample the rounded mean of the visible samples of its 8 / Columns x 8 / Rows part of the block.
   --  @param Item The reconstruction, of samples in 0 .. 2 ** Precision - 1.
   --  @param Component The block's component.
   --  @param Placement The block's place in the component.
   --  @param Columns The samples wanted across: 8, 4, 2 or 1.
   --  @param Rows The samples wanted down: 8, 4, 2 or 1.
   --  @param Precision The image's sample precision, 8 or 12.
   --  @return The samples in the top left Columns x Rows of the block (sample (X, Y) at Y * 8 + X), as
   --  8-bit output samples; the others are zero.
   function Reduced_Block_Samples
     (Item : Reconstruction;
      Component : Component_Index;
      Placement : Sampling.Block_Placement;
      Columns : Transforms.Reduced_Side;
      Rows : Transforms.Reduced_Side;
      Precision : Sample_Precision) return Transforms.Sample_Block;

   --  Decodes what follows the first frame of an image, up to EOI: for a hierarchical image, the
   --  differential frames, composed into Planes as the package description says; for any other image,
   --  nothing but EOI.
   --  @param Header The header after the first frame's last scan: its frame (with the scans counted),
   --  tables and restart interval. Tables defined later are added; the frame, scan, entropy coding and
   --  restart interval are the first frame's again on return.
   --  @param Input The source, positioned after the marker Ending names.
   --  @param Ending The marker after the first frame's last scan (EOI, the next frame's SOF, or the
   --  tables, EXP and other segments before it) and its outcome.
   --  @param Decode_Limits The limits; Max_Coefficient_Bytes bounds the coefficients of each
   --  differential DCT frame, and Max_Allocation_Bytes those coefficients, Held_Bytes and the samples.
   --  @param Held_Bytes The bytes the caller holds for the image meanwhile.
   --  @param Planes The reconstruction of the frames before, refined in place; when null (a caller that
   --  can only use the first frame's own data), every difference must be zero and no EXP may occur, or
   --  the decode fails with Unsupported_Feature.
   --  @return Success at EOI once the image is complete; Marker_Unexpected for a marker out of place;
   --  Frame_Invalid_Definition for a frame, EXP segment or frame sequence Annex J and B.3 do not allow, or
   --  a last frame smaller than the DHP size; Segment_Invalid_Length for an EXP segment not of 3 bytes;
   --  Scan_Invalid_Definition, Restart_Invalid_State or Coefficient_Invalid_Encoding for invalid scans
   --  and data; the limits' failures; Unsupported_Feature for what the package description lists;
   --  or the failure of reading the data.
   function Decode_Continuation
     (Header : in out Internal.Decoder.Header_Result;
      Input : not null access Streams.Source'Class;
      Ending : Internal.Markers.Marker_Result;
      Decode_Limits : Limits.Limit_Set;
      Held_Bytes : Byte_Count;
      Planes : access Reconstruction'Class) return Results.Result;

   --  Decode_Continuation after the last scan of a lossless first frame, whose entropy-coded data ends
   --  at Ending: a DNL segment there must give the frame's own height, then the next marker is passed on.
   --  @param Header As for Decode_Continuation.
   --  @param Input The source, positioned after the marker Ending reports.
   --  @param Ending How the first frame's last scan ended: its outcome and the marker that followed.
   --  @param Decode_Limits As for Decode_Continuation.
   --  @param Held_Bytes As for Decode_Continuation.
   --  @param Planes As for Decode_Continuation; the first frame's samples for a hierarchical image.
   --  @return As for Decode_Continuation; Marker_Unexpected when the scan did not end at a marker.
   function Decode_Lossless_Continuation
     (Header : in out Internal.Decoder.Header_Result;
      Input : not null access Streams.Source'Class;
      Ending : Internal.Bit_Streams.Entropy_Read_Result;
      Decode_Limits : Limits.Limit_Set;
      Held_Bytes : Byte_Count;
      Planes : access Reconstruction'Class) return Results.Result;
end Jpeglib.Internal.Decoder_Continuations;
