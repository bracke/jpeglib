with Jpeglib.Errors;
with Jpeglib.Images;
with Jpeglib.Limits;
with Jpeglib.Metadata;
with Jpeglib.Results;
with Jpeglib.Streams;

--  @summary
--  JPEG (ITU-T T.81) encoding of an image, of raw 12-bit components or of raw
--  lossless components of 2 .. 16 bits to a caller-supplied destination.
--  @description
--  An Encoder is bound to a destination by Initialize. The caller may fix
--  the image geometry with Define_Image and add APPn or COM segments with
--  Add_Metadata_Segment, then writes the whole JPEG stream with one call of
--  Encode_Image or one of the Encode_Raw_* functions; Finish then confirms
--  the encode completed. After an encode the encoder is Completed or
--  Failed and needs Reset before it encodes again. Failures are returned as
--  a failed Results.Result; the first error is also kept for Last_Error.
package Jpeglib.Encoding is
   pragma Preelaborate;

   --  The life cycle of an Encoder.
   --  @enum Uninitialized Not yet bound to a destination by Initialize.
   --  @enum Initialized Bound to a destination; nothing defined or written yet.
   --  @enum Image_Defined Define_Image fixed the image geometry.
   --  @enum Accepting_Metadata At least one metadata segment was added.
   --  @enum Writing_Scans An encode is in progress.
   --  @enum Completed An encode wrote a complete JPEG stream.
   --  @enum Cancelled Cancel was called.
   --  @enum Failed An operation failed; Last_Error tells why.
   --  @enum Finalized Finalize was called; the destination is no longer referenced.
   type Encoder_State is
     (Uninitialized,
      Initialized,
      Image_Defined,
      Accepting_Metadata,
      Writing_Scans,
      Completed,
      Cancelled,
      Failed,
      Finalized);

   --  The chroma subsampling of a colour image encoded as YCbCr from an RGB-family input.
   --  @enum Subsampling_444 No subsampling.
   --  @enum Subsampling_422 Chroma at half the horizontal resolution.
   --  @enum Subsampling_420 Chroma at half the horizontal and half the vertical resolution.
   --  @enum Subsampling_411 Chroma at a quarter of the horizontal resolution.
   type Chroma_Subsampling is (Subsampling_444, Subsampling_422, Subsampling_420, Subsampling_411);
   --  The scan script of a DCT encode.
   --  @enum No_Progressive One sequential scan per frame.
   --  @enum Balanced_Progressive Progressive scans with successive-approximation refinement scans.
   --  @enum Fast_Preview_Progressive Progressive scans by spectral selection only, without refinement.
   type Progressive_Script is (No_Progressive, Balanced_Progressive, Fast_Preview_Progressive);
   --  A set of option values Initialize applies over the caller's.
   --  @enum Default_Preset The options as given.
   --  @enum Photo_Preset Quality 90, Balanced_Progressive, 4:2:0, optimised Huffman tables.
   --  @enum Graphic_Preset Quality 92, sequential, 4:4:4, optimised Huffman tables.
   --  @enum Small_File_Preset Quality 55, Fast_Preview_Progressive, 4:2:0, optimised Huffman tables.
   type Encoding_Preset is (Default_Preset, Photo_Preset, Graphic_Preset, Small_File_Preset);
   --  Byte order of the two-byte samples of a raw component view.
   --  @enum Most_Significant_Byte_First Big-endian: the high byte first.
   --  @enum Least_Significant_Byte_First Little-endian: the low byte first.
   type Raw_Sample_Byte_Order is
     (Most_Significant_Byte_First,
      Least_Significant_Byte_First);
   --  The coding process. A differential frame occurs only in a hierarchical process, after DHP and a
   --  non-differential frame (T.81 Annex J), so differential and hierarchical modes all write DHP, a
   --  non-differential frame, then a differential frame of zero residuals: sequential (SOF5, SOF13),
   --  progressive with the script's progression (SOF6, SOF14, T.81 J.1) or lossless (SOF7, SOF15); a
   --  non-differential hierarchical mode with a progressive script writes the progressive frame alone.
   --  @enum Sequential_DCT Huffman-coded DCT (baseline, extended or, with a Progressive script, progressive).
   --  @enum Arithmetic_Sequential_DCT Arithmetic-coded DCT (sequential or, with a Progressive script,
   --  progressive).
   --  @enum Differential_Sequential_DCT Huffman-coded DCT in a differential frame.
   --  @enum Arithmetic_Differential_Sequential_DCT Arithmetic-coded DCT in a differential frame.
   --  @enum Hierarchical_Sequential_DCT Huffman-coded DCT in a hierarchical stream.
   --  @enum Hierarchical_Arithmetic_Sequential_DCT Arithmetic-coded DCT in a hierarchical stream.
   --  @enum Hierarchical_Differential_Sequential_DCT Huffman-coded DCT, differential frame, hierarchical
   --  stream.
   --  @enum Hierarchical_Arithmetic_Differential_Sequential_DCT Arithmetic-coded DCT, differential frame,
   --  hierarchical stream.
   --  @enum Lossless_Huffman Huffman-coded lossless.
   --  @enum Arithmetic_Lossless Arithmetic-coded lossless.
   --  @enum Differential_Lossless_Huffman Huffman-coded lossless in a differential frame.
   --  @enum Arithmetic_Differential_Lossless Arithmetic-coded lossless in a differential frame.
   --  @enum Hierarchical_Lossless_Huffman Huffman-coded lossless in a hierarchical stream.
   --  @enum Hierarchical_Arithmetic_Lossless Arithmetic-coded lossless in a hierarchical stream.
   --  @enum Hierarchical_Differential_Lossless_Huffman Huffman-coded lossless, differential frame,
   --  hierarchical stream.
   --  @enum Hierarchical_Arithmetic_Differential_Lossless Arithmetic-coded lossless, differential frame,
   --  hierarchical stream.
   type Encoding_Mode is
     (Sequential_DCT,
      Arithmetic_Sequential_DCT,
      Differential_Sequential_DCT,
      Arithmetic_Differential_Sequential_DCT,
      Hierarchical_Sequential_DCT,
      Hierarchical_Arithmetic_Sequential_DCT,
      Hierarchical_Differential_Sequential_DCT,
      Hierarchical_Arithmetic_Differential_Sequential_DCT,
      Lossless_Huffman,
      Arithmetic_Lossless,
      Differential_Lossless_Huffman,
      Arithmetic_Differential_Lossless,
      Hierarchical_Lossless_Huffman,
      Hierarchical_Arithmetic_Lossless,
      Hierarchical_Differential_Lossless_Huffman,
      Hierarchical_Arithmetic_Differential_Lossless);

   --  Encoding options; Initialize applies Preset over them.
   --  @field Quality The quality factor (1 .. 100) that scales the standard quantisation tables.
   --  @field Mode The coding process. Lossless modes need No_Progressive; the Encode_Raw_*_Twelve_Bit
   --  functions need Sequential_DCT, Encode_Raw_Lossless Lossless_Huffman or Arithmetic_Lossless.
   --  @field Progressive The scan script of a DCT encode.
   --  @field Preset Option values that replace Quality, Progressive, Subsampling and Optimize_Huffman.
   --  @field Optimize_Huffman Compute Huffman tables for the image instead of using the standard ones, in
   --  the Huffman DCT modes for every input format (grey, grey+alpha, RGB family and CMYK family,
   --  sequential and progressive); arithmetic and lossless encodes write no DCT Huffman tables and ignore it.
   --  @field Target_Bytes An approximate output size for a DCT encode, 0 for none: from the bytes per
   --  pixel it allows, the encoder lowers Quality and may switch to 4:2:0 and progressive coding; the
   --  size is not guaranteed.
   --  @field Lossless_Predictor The predictor of a lossless encode.
   --  @field Lossless_Point_Transform The point transform Pt of a lossless encode; below the precision, so
   --  0 .. 7 for Encode_Image (otherwise Scan_Invalid_Definition).
   --  @field Subsampling The chroma subsampling for RGB-family input in a DCT encode.
   --  @field Restart The restart interval in MCUs; 0 writes no restart markers. In a lossless encode one
   --  pixel is one MCU and the interval must be a multiple of the image width (T.81 H.1.1), or
   --  Encode_Image fails with Restart_Invalid_State.
   type Options is record
      Quality : Positive range 1 .. 100 := 75;
      Mode : Encoding_Mode := Sequential_DCT;
      Progressive : Progressive_Script := No_Progressive;
      Preset : Encoding_Preset := Default_Preset;
      Optimize_Huffman : Boolean := False;
      Target_Bytes : Byte_Count := 0;
      Lossless_Predictor : Lossless_Predictor_Selection := 1;
      Lossless_Point_Transform : Lossless_Point_Transform_Value := 0;
      Subsampling : Chroma_Subsampling := Subsampling_420;
      Restart : Restart_Interval := 0;
   end record;

   --  A JPEG encoder bound to one destination at a time.
   type Encoder is limited private;

   --  Caller storage holding one component of samples, two bytes each: Height rows of Width samples, row R
   --  starting Stride * R bytes after Storage'First. The Encode_Raw_*_Twelve_Bit functions refuse sample
   --  values above 4095, Encode_Raw_Lossless values above 2 ** Precision - 1.
   --  @field Width Samples per row; at least 1.
   --  @field Height Number of rows; at least 1.
   --  @field Stride Bytes from the start of one row to the start of the next; at least 2 * Width.
   --  @field Accessible_Bytes Bytes of Storage the encoder may read; at least Stride * (Height - 1) + 2 * Width.
   --  @field Storage The caller-owned bytes, at least Accessible_Bytes long.
   type Raw_Component_View is record
      Width : Natural := 0;
      Height : Natural := 0;
      Stride : Row_Stride := 0;
      Accessible_Bytes : Byte_Count := 0;
      Storage : Streams.Byte_Array_Access := null;
   end record;
   --  The views of a multi-component raw encode, indexed from 1 in component order.
   type Raw_Component_View_Array is array (Component_Index range <>) of Raw_Component_View;

   --  Bind Object to Output with the given options (Preset applied) and limits, clear any image,
   --  metadata and error, and make it Initialized.
   --  @param Object The encoder.
   --  @param Output The destination; the encoder keeps a reference, so it must outlive the encoder's use.
   --  @param Encode_Options The encoding options.
   --  @param Encode_Limits The resource limits.
   procedure Initialize
     (Object : in out Encoder;
      Output : not null access Streams.Destination'Class;
      Encode_Options : Options := (others => <>);
      Encode_Limits : Limits.Limit_Set := Limits.Default_Limits);

   --  Bind Object to a new destination, keeping its options and limits; clears the image, metadata
   --  and any error and makes it Initialized.
   --  @param Object The encoder.
   --  @param Output The new destination; it must outlive the encoder's use of it.
   procedure Reset (Object : in out Encoder; Output : not null access Streams.Destination'Class);
   --  The encoder's current state.
   --  @param Object The encoder.
   --  @return The state.
   function State (Object : Encoder) return Encoder_State;
   --  Fix the image geometry that the encode must match; allowed only when Initialized.
   --  @param Object The encoder; Image_Defined on success, Failed on failure.
   --  @param Descriptor The geometry, checked against the limits and for a consistent stride and size.
   --  @return Success, or the first error.
   function Define_Image (Object : in out Encoder; Descriptor : Images.Image_Descriptor) return Results.Result;
   --  Add a segment to write after SOI and the application header (JFIF APP0 for grayscale and YCbCr,
   --  Adobe APP14 for RGB lossless and four-component streams, none for gray-alpha), before the tables;
   --  segments keep the order they were added in. Allowed before the encode.
   --  @param Object The encoder; Accepting_Metadata on success, Failed on failure.
   --  @param Marker An APPn or COM marker code, otherwise Marker_Unexpected.
   --  @param Payload The segment payload, non-empty; referenced, not copied, so it must stay
   --  unchanged until the encode. The segment count and byte limits apply (Metadata_Limit_Exceeded).
   --  @return Success, or the first error.
   function Add_Metadata_Segment
     (Object : in out Encoder;
      Marker : Marker_Code;
      Payload : not null Streams.Const_Byte_Array_Access) return Results.Result;
   --  Encode one component of 12-bit samples as a 12-bit greyscale DCT JPEG (Mode Sequential_DCT).
   --  @param Object The encoder; Completed on success, Failed on failure.
   --  @param Input The samples; at most 65535 by 65535, matching a defined Gray_8 image if any.
   --  @param Byte_Order The byte order of the samples.
   --  @return Success, or the first error.
   function Encode_Raw_Grayscale_Twelve_Bit
     (Object : in out Encoder;
      Input : Raw_Component_View;
      Byte_Order : Raw_Sample_Byte_Order := Most_Significant_Byte_First) return Results.Result;
   --  Encode three components of 12-bit Y, Cb and Cr samples, unsubsampled, as a 12-bit DCT JPEG
   --  (Mode Sequential_DCT).
   --  @param Object The encoder; Completed on success, Failed on failure.
   --  @param Components Exactly three views, indexed 1 .. 3, of equal size, at most 65535 by 65535,
   --  matching a defined RGB_24 image if any.
   --  @param Byte_Order The byte order of the samples.
   --  @return Success, or the first error.
   function Encode_Raw_YCbCr_Twelve_Bit
     (Object : in out Encoder;
      Components : Raw_Component_View_Array;
      Byte_Order : Raw_Sample_Byte_Order := Most_Significant_Byte_First) return Results.Result;
   --  Encode four components of 12-bit C, M, Y and K samples as a 12-bit DCT JPEG (Mode Sequential_DCT).
   --  @param Object The encoder; Completed on success, Failed on failure.
   --  @param Components Exactly four views, indexed 1 .. 4, of equal size, at most 65535 by 65535,
   --  matching a defined CMYK_32 image if any.
   --  @param Byte_Order The byte order of the samples.
   --  @return Success, or the first error.
   function Encode_Raw_CMYK_Twelve_Bit
     (Object : in out Encoder;
      Components : Raw_Component_View_Array;
      Byte_Order : Raw_Sample_Byte_Order := Most_Significant_Byte_First) return Results.Result;
   --  Encode four components of 12-bit Y, Cb, Cr and K samples as a 12-bit YCCK DCT JPEG
   --  (Mode Sequential_DCT).
   --  @param Object The encoder; Completed on success, Failed on failure.
   --  @param Components Exactly four views, indexed 1 .. 4, of equal size, at most 65535 by 65535,
   --  matching a defined YCCK_32 image if any.
   --  @param Byte_Order The byte order of the samples.
   --  @return Success, or the first error.
   function Encode_Raw_YCCK_Twelve_Bit
     (Object : in out Encoder;
      Components : Raw_Component_View_Array;
      Byte_Order : Raw_Sample_Byte_Order := Most_Significant_Byte_First) return Results.Result;
   --  Encode one to four components of P-bit samples, P = 2 .. 16 (T.81 Table B.2), as a lossless JPEG of
   --  precision P: SOF3 with a Huffman table optimised for the image when Mode is Lossless_Huffman, SOF11
   --  when Mode is Arithmetic_Lossless; other modes fail with Unsupported_Feature. The components get
   --  identifiers 1 .. N, are sampled 1x1 and are coded in one interleaved scan with the options'
   --  Lossless_Predictor, Lossless_Point_Transform and Restart. No JFIF or Adobe segment is written, so the
   --  stream names no colour model; Add_Metadata_Segment can add one.
   --  @param Object The encoder; Completed on success, Failed on failure.
   --  @param Components One to four views, indexed from 1, of equal size, at most 65535 by 65535, matching
   --  a defined image if any (Gray_8, Gray_Alpha_16, RGB_24 or CMYK_32 for one to four components); every
   --  sample at most 2 ** Precision - 1, otherwise Coefficient_Invalid_Encoding (with the sample as detail)
   --  and nothing is written.
   --  @param Precision The sample precision P. Lossless_Point_Transform must be below it, otherwise
   --  Scan_Invalid_Definition; Restart must be 0 or a multiple of the width, otherwise Restart_Invalid_State.
   --  @param Byte_Order The byte order of the samples.
   --  @return Success, or the first error.
   function Encode_Raw_Lossless
     (Object : in out Encoder;
      Components : Raw_Component_View_Array;
      Precision : Sample_Precision;
      Byte_Order : Raw_Sample_Byte_Order := Most_Significant_Byte_First) return Results.Result;
   --  Encode an 8-bit image (Gray_8, Gray_Alpha_16, the RGB family, CMYK_32 or YCCK_32) as a JPEG
   --  stream in the options' mode; other formats or mode and script combinations fail with
   --  Unsupported_Feature.
   --  @param Object The encoder; Completed on success, Failed on failure.
   --  @param Input A valid view within the limits, with the defined descriptor if Define_Image was called.
   --  @return Success, or the first error.
   function Encode_Image (Object : in out Encoder; Input : Images.Image_View) return Results.Result;
   --  Confirm that an encode completed.
   --  @param Object The encoder; Failed with Invalid_State unless Completed.
   --  @return Success when Completed, otherwise Invalid_State.
   function Finish (Object : in out Encoder) return Results.Result;
   --  The first error the encoder recorded.
   --  @param Object The encoder.
   --  @return That error, or No_Error.
   function Last_Error (Object : Encoder) return Errors.Error;
   --  Make the encoder Cancelled, recording Operation_Cancelled unless an error is already recorded.
   --  @param Object The encoder.
   procedure Cancel (Object : in out Encoder);
   --  Drop the reference to the destination and make the encoder Finalized.
   --  @param Object The encoder.
   procedure Finalize (Object : in out Encoder);

private
   --  A reference to the caller's destination.
   type Destination_Access is access all Streams.Destination'Class;

   --  A JPEG encoder bound to one destination at a time.
   --  @field Current_State The life-cycle state.
   --  @field Output The destination; null before Initialize and after Finalize.
   --  @field Encode_Options The options, with Preset applied and, during an encode, Target_Bytes.
   --  @field Encode_Limits The limits given to Initialize.
   --  @field First_Error The first error recorded, reported by Last_Error.
   --  @field Image_Is_Defined True once Descriptor holds the image geometry.
   --  @field Metadata_Segment_Count Number of valid entries in Metadata_Segments.
   --  @field Metadata_Segments The segments added by Add_Metadata_Segment, in order.
   --  @field Metadata_Bytes Total payload bytes of those segments.
   --  @field Descriptor The image geometry, from Define_Image or the encode; meaningful when Image_Is_Defined.
   type Encoder is limited record
      Current_State : Encoder_State := Uninitialized;
      Output : Destination_Access := null;
      Encode_Options : Options := (others => <>);
      Encode_Limits : Limits.Limit_Set := Limits.Default_Limits;
      First_Error : Errors.Error := Errors.Make (Errors.No_Error);
      Image_Is_Defined : Boolean := False;
      Metadata_Segment_Count : Natural range 0 .. Metadata.Max_Header_Summaries := 0;
      Metadata_Segments : Metadata.Encode_Segment_Array (1 .. Metadata.Max_Header_Summaries) :=
        [others => (others => <>)];
      Metadata_Bytes : Byte_Count := 0;
      Descriptor : Images.Image_Descriptor :=
        (Width => 1,
         Height => 1,
         Format => Images.Gray_8,
         Stride => 1,
         Accessible_Bytes => 1);
   end record;
end Jpeglib.Encoding;
