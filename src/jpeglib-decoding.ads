with Jpeglib.Errors;
with Jpeglib.Coefficients;
with Jpeglib.Images;
with Jpeglib.Internal.Decoder;
with Jpeglib.Limits;
with Jpeglib.Metadata;
with Jpeglib.Results;
with Jpeglib.Streams;

--  @summary
--  JPEG (ITU-T T.81) decoding: header, DCT coefficients, raw component
--  samples or a converted image, from a caller-supplied source.
--  @description
--  A Decoder is bound to a source by Initialize, reads the frame header
--  with Read_Header and then performs one decode: Decode_Image (pixels in
--  the output view's format), Decode_Raw_Components (each component's
--  samples at its own resolution) or Decode_Coefficients (quantised DCT
--  blocks). Each decode reads the header first when Read_Header was not
--  called. After a decode the decoder is Completed, Failed or Cancelled and
--  needs Reset before it decodes again. Failures are returned as a failed
--  Results.Result; the first error is also kept for Last_Error.
package Jpeglib.Decoding is
   pragma Preelaborate;

   --  The life cycle of a Decoder.
   --  @enum Uninitialized Not yet bound to a source by Initialize.
   --  @enum Initialized Bound to a source; the header has not been read.
   --  @enum Header_Reading Read_Header is in progress.
   --  @enum Header_Ready The header was read; one decode may follow.
   --  @enum Decoding A decode is in progress.
   --  @enum Completed A decode succeeded.
   --  @enum Cancelled Cancel was called or Options.Continue answered False.
   --  @enum Failed A header read or decode failed; Last_Error tells why.
   --  @enum Finalized Finalize was called; the source is no longer referenced.
   type Decoder_State is
     (Uninitialized,
      Initialized,
      Header_Reading,
      Header_Ready,
      Decoding,
      Completed,
      Cancelled,
      Failed,
      Finalized);

   --  The size Decode_Image decodes at. Reduced, a grey or three-component
   --  picture is decoded at that size itself (each block's inverse
   --  transform taken over its lowest frequencies only, a subsampled
   --  component's over as many more as bring it to the picture's reduced
   --  size), which is the picture averaged down at a fraction of the work;
   --  other pictures are decoded whole and every second, fourth or eighth
   --  pixel kept. The output view is the size rounded up.
   --  @enum Full_Size The picture's own size.
   --  @enum Half_Size Half the width and height, rounded up.
   --  @enum Quarter_Size A quarter of the width and height, rounded up.
   --  @enum Eighth_Size An eighth of the width and height, rounded up.
   type IDCT_Scaling_Mode is (Full_Size, Half_Size, Quarter_Size, Eighth_Size);
   --  How Decode_Image brings a subsampled component up to the picture's
   --  resolution.
   --  @enum Fancy_Upsampling libjpeg's default (do_fancy_upsampling):
   --  a triangle filter for components at half the horizontal rate, half
   --  both rates or half the vertical rate, so a subsampled picture decodes
   --  as libjpeg decodes it.
   --  @enum Replicate_Samples Repeats each sample, the
   --  cheaper method libjpeg uses when fancy upsampling is turned off.
   type Upsampling_Method is (Fancy_Upsampling, Replicate_Samples);

   --  A caller's answer to "go on decoding?"; see Options.Continue.
   --  @return True to go on, False to cancel the decode.
   type Continue_Function is access function return Boolean;
   --  Raw component output precision handling. Byte-oriented image decode always
   --  returns public image formats, but Decode_Raw_Components can either scale,
   --  clamp, preserve, or reject source/output precision mismatches.
   --  @enum Scale_To_Output_Precision Rescale each sample from the source range to the
   --  Raw_Output_Precision range, rounding to nearest.
   --  @enum Clamp_To_Output_Precision Keep the sample value, clamped to the Raw_Output_Precision range.
   --  @enum Preserve_Source_Precision Write samples at the source precision; Raw_Output_Precision is ignored.
   --  @enum Reject_Precision_Mismatch Fail with Unsupported_Feature when the source precision is not
   --  Raw_Output_Precision.
   type Raw_Precision_Policy is
     (Scale_To_Output_Precision,
      Clamp_To_Output_Precision,
      Preserve_Source_Precision,
      Reject_Precision_Mismatch);
   --  Byte order used for two-byte raw component samples. One-byte output is
   --  unaffected by this setting.
   --  @enum Most_Significant_Byte_First Big-endian: the high byte first.
   --  @enum Least_Significant_Byte_First Little-endian: the low byte first.
   type Raw_Sample_Byte_Order is
     (Most_Significant_Byte_First,
      Least_Significant_Byte_First);

   --  Decoding options, fixed by Initialize.
   --  @field Metadata How APPn and COM segments are handled: parsed, retained in Metadata_Buffer or streamed.
   --  @field Selected_Metadata The metadata kinds retained under Metadata.Preserve_Selected.
   --  @field Metadata_Callback The procedure that receives metadata under Metadata.Stream_To_Callback.
   --  @field Metadata_Buffer Caller storage for retained metadata payloads; a segment that does not fit
   --  fails the header read with a metadata limit error.
   --  @field Apply_Exif_Orientation When True and the header has an Exif orientation, Decode_Image writes
   --  the picture in that orientation (width and height swapped for the transposing orientations).
   --  @field Color_Model The colour model Decode_Image converts from. Unknown infers it, as a
   --  JPEG reader must, from the component identifiers and the JFIF and Adobe
   --  markers (see Image_Info.Color_Model). A container that knows better -- TIFF says in its own tags
   --  whether a three-component stream is YCbCr or RGB -- names it: a model
   --  with the frame's component count (Grayscale 1; YCbCr, RGB 3; CMYK,
   --  YCCK 4) overrides the inference, any other is ignored. Header still
   --  reports the inferred model.
   --  @field IDCT_Scaling The size Decode_Image decodes at.
   --  @field Upsampling The upsampling of subsampled components in Decode_Image. Raw
   --  component and coefficient decode are not upsampled.
   --  @field Output_Format The pixel format Decode_Image writes; the output view's descriptor must have this
   --  format, else Decode_Image fails with Invalid_State.
   --  @field Alpha_Fill The value Decode_Image writes to the alpha byte of formats that have one.
   --  @field Raw_Output_Precision Requested raw output precision when Raw_Precision does not preserve
   --  the source precision. A precision of 8 bits or fewer uses one byte per raw sample; a wider
   --  one (up to 16) uses two bytes per raw sample.
   --  @field Raw_Precision Policy applied by Decode_Raw_Components when source precision and
   --  Raw_Output_Precision differ. Decode_Image ignores it and Raw_Output_Precision: it rescales
   --  lossless samples of any precision to its 8-bit formats (Scale_To_Output_Precision to 8 bits).
   --  @field Raw_Byte_Order Byte order for two-byte raw component samples written by
   --  Decode_Raw_Components and read by the options-based raw sample helpers.
   --  @field Continue Cooperative cancellation. When set, Decode_Image, Decode_Coefficients
   --  and Decode_Raw_Components call it at least once per 4,096 bytes of
   --  input read and, in Decode_Image, once per MCU row and output row of
   --  reconstruction. On False the call ends with Operation_Cancelled, the
   --  decoder is Cancelled, and the output's contents are unspecified. It
   --  runs on the decoding task and must not call this decoder.
   type Options is record
      Metadata : Jpeglib.Metadata.Metadata_Policy := Jpeglib.Metadata.Parse_Known_Without_Retention;
      Selected_Metadata : Jpeglib.Metadata.Kind_Set := [others => False];
      Metadata_Callback : Jpeglib.Metadata.Callback_Access := null;
      Metadata_Buffer : Streams.Byte_Array_Access := null;
      Apply_Exif_Orientation : Boolean := False;
      Color_Model : Encoded_Color_Model := Unknown;
      IDCT_Scaling : IDCT_Scaling_Mode := Full_Size;
      Upsampling : Upsampling_Method := Fancy_Upsampling;
      Output_Format : Images.Pixel_Format := Images.RGB_24;
      Alpha_Fill : Byte := 255;
      Raw_Output_Precision : Sample_Precision := 8;
      Raw_Precision : Raw_Precision_Policy := Scale_To_Output_Precision;
      Raw_Byte_Order : Raw_Sample_Byte_Order := Most_Significant_Byte_First;
      Continue : Continue_Function := null;
   end record;

   --  What Read_Header learnt from the frame header and the segments before the first scan.
   --  @field Width Picture width in samples, from the frame header.
   --  @field Height Picture height in lines; meaningful only when Height_Defined.
   --  @field Height_Defined False when the frame header gives height 0 and the height is still to come
   --  from a DNL marker.
   --  @field Precision Sample precision in bits.
   --  @field Mode The coding process of the frame.
   --  @field Entropy Huffman or arithmetic entropy coding.
   --  @field Components Number of components in the frame.
   --  @field Progressive True for a progressive DCT frame, hierarchical or not.
   --  @field Hierarchical True when the stream is hierarchical (DHP marker).
   --  @field Lossless_Predictor The first scan's predictor for a lossless frame; 1 otherwise.
   --  @field Lossless_Point_Transform The first scan's point transform for a lossless frame; 0 otherwise.
   --  @field Color_Model The colour model inferred from the component identifiers and the JFIF and Adobe APP14
   --  markers, in the order of IJG libjpeg 9: for three components, identifiers 1, 2, 3 give YCbCr and 'R',
   --  'G', 'B' give RGB; otherwise a JFIF APP0 gives YCbCr, an Adobe APP14 gives RGB for transform 0 and YCbCr
   --  for any other, and YCbCr is assumed without either. Four components are YCCK under an Adobe APP14 with a
   --  transform other than 0 and CMYK otherwise. Unknown for two components and for more than four.
   --  @field Restart The restart interval in MCUs in force at the first scan; 0 for none.
   --  @field Coefficient_Blocks The number of blocks Decode_Coefficients needs (one per sample for a
   --  lossless frame); 0 while the height is not defined.
   --  @field Metadata_Segments Number of APPn and COM segments read.
   --  @field Metadata_Bytes Total payload bytes of those segments.
   --  @field Retained_Metadata_Bytes Bytes written to Options.Metadata_Buffer.
   --  @field ICC_Profile_Bytes Total ICC profile bytes in the APP2 ICC fragments read.
   --  @field ICC_Profile_Fragments Number of ICC profile fragments read.
   --  @field ICC_Profile_Fragment_Count The fragment count the ICC fragments declare; 0 when there are none.
   --  @field Has_Exif_Orientation True when an Exif segment gave an orientation.
   --  @field Exif_Orientation That orientation; Orientation_Normal when there is none.
   --  @field Retained_Metadata_Summaries Number of valid entries in Metadata_Summaries.
   --  @field Metadata_Summaries Summaries of the first retained metadata segments, in stream order.
   type Image_Info is record
      Width : Image_Width := Image_Width'First;
      Height : Image_Height := Image_Height'First;
      Height_Defined : Boolean := True;
      Precision : Sample_Precision := 8;
      Mode : Frame_Mode := Unsupported_Frame;
      Entropy : Entropy_Mode := Huffman;
      Components : Component_Count := 1;
      Progressive : Boolean := False;
      Hierarchical : Boolean := False;
      Lossless_Predictor : Lossless_Predictor_Selection := 1;
      Lossless_Point_Transform : Successive_Approximation_Value := 0;
      Color_Model : Encoded_Color_Model := Unknown;
      Restart : Restart_Interval := 0;
      Coefficient_Blocks : Block_Count := 0;
      Metadata_Segments : Natural := 0;
      Metadata_Bytes : Byte_Count := 0;
      Retained_Metadata_Bytes : Byte_Count := 0;
      ICC_Profile_Bytes : Byte_Count := 0;
      ICC_Profile_Fragments : Natural := 0;
      ICC_Profile_Fragment_Count : Natural := 0;
      Has_Exif_Orientation : Boolean := False;
      Exif_Orientation : Metadata.Exif_Orientation := Metadata.Orientation_Normal;
      Retained_Metadata_Summaries : Natural range 0 .. Metadata.Max_Header_Summaries := 0;
      Metadata_Summaries : Metadata.Segment_Summary_Array := [others => (others => <>)];
   end record;

   --  Caller storage for one component's raw samples: Height rows of Width samples, row R starting
   --  Stride * R bytes after Storage'First, each sample one or two bytes (see Raw_Bytes_Per_Sample).
   --  @field Width Samples per row; must equal the component's width at its own sampling.
   --  @field Height Number of rows; must equal the component's height at its own sampling.
   --  @field Stride Bytes from the start of one row to the start of the next; at least one row's bytes.
   --  @field Accessible_Bytes Bytes of Storage the decoder may use; at least Raw_Accessible_Bytes.
   --  @field Storage The caller-owned bytes, at least Accessible_Bytes long.
   type Raw_Component_View is record
      Width : Natural := 0;
      Height : Natural := 0;
      Stride : Row_Stride := 0;
      Accessible_Bytes : Byte_Count := 0;
      Storage : Streams.Byte_Array_Access := null;
   end record;
   --  Decoded raw component sample value after reading the caller buffer: up to 16 bits, the widest
   --  lossless precision (T.81 Table B.2).
   subtype Raw_Sample_Value is Natural range 0 .. 65_535;
   --  Non-raising raw sample read result.
   --  @field Outcome Success, or Output_Limit_Exceeded for a position outside the view.
   --  @field Sample The sample read; zero when Outcome is a failure.
   type Raw_Sample_Result is record
      Outcome : Results.Result := Results.Success;
      Sample : Raw_Sample_Value := 0;
   end record;

   --  One view per frame component, indexed by component position in the frame (1 first).
   type Raw_Component_View_Array is array (Component_Index range <>) of Raw_Component_View;

   --  Return the precision Decode_Raw_Components will write for a source image.
   --  @param Decode_Options The decoding options.
   --  @param Source_Precision The frame's sample precision.
   --  @return Source_Precision under Preserve_Source_Precision, otherwise Decode_Options.Raw_Output_Precision.
   function Effective_Raw_Output_Precision
     (Decode_Options : Options;
      Source_Precision : Sample_Precision) return Sample_Precision;

   --  The size of one raw sample.
   --  @param Output_Precision The raw output precision.
   --  @return 1 for raw output of 8 bits or fewer and 2 for wider raw output (up to 16 bits).
   function Raw_Bytes_Per_Sample (Output_Precision : Sample_Precision) return Byte_Count;

   --  Minimum bytes required for one raw component row under Decode_Options.
   --  @param Width Samples per row.
   --  @param Decode_Options The decoding options.
   --  @param Source_Precision The frame's sample precision.
   --  @return Width times the effective sample size, or Byte_Count'Last if the row cannot be represented.
   function Raw_Minimum_Row_Bytes
     (Width : Natural;
      Decode_Options : Options;
      Source_Precision : Sample_Precision) return Byte_Count;

   --  Minimum accessible bytes required for a raw component view.
   --  @param Width Samples per row.
   --  @param Height Number of rows.
   --  @param Stride Bytes from one row's start to the next.
   --  @param Decode_Options The decoding options.
   --  @param Source_Precision The frame's sample precision.
   --  @return Stride * (Height - 1) plus one row's bytes; 0 when Height is 0; Byte_Count'Last for
   --  impossible dimensions.
   function Raw_Accessible_Bytes
     (Width : Natural;
      Height : Natural;
      Stride : Row_Stride;
      Decode_Options : Options;
      Source_Precision : Sample_Precision) return Byte_Count;

   --  Check the same raw component width, height, stride, accessible byte, and
   --  storage-length contract enforced by Decode_Raw_Components.
   --  @param View The view to check.
   --  @param Expected_Width The component's width in samples.
   --  @param Expected_Height The component's height in rows.
   --  @param Decode_Options The decoding options.
   --  @param Source_Precision The frame's sample precision.
   --  @return True when Decode_Raw_Components would accept View for that component.
   function Raw_Component_View_Is_Valid
     (View : Raw_Component_View;
      Expected_Width : Natural;
      Expected_Height : Natural;
      Decode_Options : Options;
      Source_Precision : Sample_Precision) return Boolean;

   --  Check whether a packed raw sample can be read at Row and Column without
   --  exceeding View.Accessible_Bytes or View.Storage'Length.
   --  @param View The raw component view.
   --  @param Row Row index, 0 first.
   --  @param Column Column index, 0 first.
   --  @param Output_Precision The precision the samples were written at.
   --  @return True when the position lies within the view and its storage.
   function Raw_Sample_Position_Is_Valid
     (View : Raw_Component_View;
      Row : Natural;
      Column : Natural;
      Output_Precision : Sample_Precision) return Boolean;
   --  Check whether a packed raw sample can be read at Row and Column without
   --  exceeding View.Accessible_Bytes or View.Storage'Length.
   --  @param View The raw component view.
   --  @param Row Row index, 0 first.
   --  @param Column Column index, 0 first.
   --  @param Decode_Options The options the samples were decoded with.
   --  @param Source_Precision The frame's sample precision.
   --  @return True when the position lies within the view and its storage.
   function Raw_Sample_Position_Is_Valid
     (View : Raw_Component_View;
      Row : Natural;
      Column : Natural;
      Decode_Options : Options;
      Source_Precision : Sample_Precision) return Boolean;

   --  Read a packed raw sample, returning Output_Limit_Exceeded instead of
   --  raising or indexing invalid caller storage, and Invalid_State for a stored
   --  value above 2 ** Output_Precision - 1.
   --  @param View The raw component view.
   --  @param Row Row index, 0 first.
   --  @param Column Column index, 0 first.
   --  @param Output_Precision The precision the samples were written at.
   --  @param Byte_Order The byte order of two-byte samples.
   --  @return The sample, or a failed outcome for an invalid position.
   function Try_Raw_Sample_At
     (View : Raw_Component_View;
      Row : Natural;
      Column : Natural;
      Output_Precision : Sample_Precision;
      Byte_Order : Raw_Sample_Byte_Order := Most_Significant_Byte_First) return Raw_Sample_Result;
   --  Read a packed raw sample, returning Output_Limit_Exceeded instead of
   --  raising or indexing invalid caller storage, and Invalid_State for a stored
   --  value above 2 ** Output_Precision - 1.
   --  @param View The raw component view.
   --  @param Row Row index, 0 first.
   --  @param Column Column index, 0 first.
   --  @param Decode_Options The options the samples were decoded with (precision policy and byte order).
   --  @param Source_Precision The frame's sample precision.
   --  @return The sample, or a failed outcome for an invalid position.
   function Try_Raw_Sample_At
     (View : Raw_Component_View;
      Row : Natural;
      Column : Natural;
      Decode_Options : Options;
      Source_Precision : Sample_Precision) return Raw_Sample_Result;

   --  Read a packed raw sample from a valid view. Invalid positions, and stored values above 2 ** Output_Precision - 1
   --  (which no decode writes), return zero; callers that need an error should use Try_Raw_Sample_At.
   --  @param View The raw component view.
   --  @param Row Row index, 0 first.
   --  @param Column Column index, 0 first.
   --  @param Output_Precision The precision the samples were written at.
   --  @param Byte_Order The byte order of two-byte samples.
   --  @return The sample, or zero for an invalid position.
   function Raw_Sample_At
     (View : Raw_Component_View;
      Row : Natural;
      Column : Natural;
      Output_Precision : Sample_Precision;
      Byte_Order : Raw_Sample_Byte_Order := Most_Significant_Byte_First) return Raw_Sample_Value;
   --  Read a packed raw sample from a valid view. Invalid positions, and stored values above 2 ** Output_Precision - 1
   --  (which no decode writes), return zero; callers that need an error should use Try_Raw_Sample_At.
   --  @param View The raw component view.
   --  @param Row Row index, 0 first.
   --  @param Column Column index, 0 first.
   --  @param Decode_Options The options the samples were decoded with (precision policy and byte order).
   --  @param Source_Precision The frame's sample precision.
   --  @return The sample, or zero for an invalid position.
   function Raw_Sample_At
     (View : Raw_Component_View;
      Row : Natural;
      Column : Natural;
      Decode_Options : Options;
      Source_Precision : Sample_Precision) return Raw_Sample_Value;

   --  A JPEG decoder bound to one source at a time.
   type Decoder is limited private;

   --  Bind Object to Input with the given options and limits, clear any error and make it Initialized.
   --  @param Object The decoder.
   --  @param Input The source; the decoder keeps a reference, so it must outlive the decoder's use of it.
   --  @param Decode_Options The decoding options.
   --  @param Decode_Limits The resource limits.
   procedure Initialize
     (Object : in out Decoder;
      Input : not null access Streams.Source'Class;
      Decode_Options : Options := (others => <>);
      Decode_Limits : Limits.Limit_Set := Limits.Default_Limits);

   --  Bind Object to a new source, keeping its options and limits; clears the header and any error and
   --  makes it Initialized.
   --  @param Object The decoder.
   --  @param Input The new source; it must outlive the decoder's use of it.
   procedure Reset (Object : in out Decoder; Input : not null access Streams.Source'Class);
   --  The decoder's current state.
   --  @param Object The decoder.
   --  @return The state.
   function State (Object : Decoder) return Decoder_State;
   --  Read the markers up to the first scan and record the header; allowed when Initialized or
   --  Header_Ready, otherwise Invalid_State.
   --  @param Object The decoder; Header_Ready on success, Failed on failure.
   --  @return Success, or the first error.
   function Read_Header (Object : in out Decoder) return Results.Result;
   --  The header read by Read_Header, updated by Decode_Coefficients (for example by a DNL height).
   --  @param Object The decoder.
   --  @return The header; default values before a successful Read_Header.
   function Header (Object : Decoder) return Image_Info;
   --  Decode the quantised DCT coefficients of every component (for a lossless frame, one sample per
   --  block), reading the header first when Initialized. A sequential frame's blocks come MCU by MCU when
   --  its first scan is interleaved, otherwise component after component in frame order, whatever order
   --  and grouping its scans give the components (T.81 B.2.3); a progressive frame's, and a lossless
   --  frame's samples, component after component.
   --  @param Object The decoder; Completed on success.
   --  @param Blocks Caller storage for at least Header.Coefficient_Blocks blocks, otherwise
   --  Output_Limit_Exceeded. Its contents on entry do not matter: every coefficient of the frame's blocks
   --  is written, those a progressive frame's scans do not code as zero (T.81 G.1.1).
   --  @param Blocks_Decoded The number of blocks written; 0 on failure.
   --  @return Success, or the first error.
   function Decode_Coefficients
     (Object : in out Decoder;
      Blocks : in out Jpeglib.Coefficients.DCT_Block_Array;
      Blocks_Decoded : out Block_Count) return Results.Result;
   --  Decode every component's samples at its own resolution, without upsampling or colour
   --  conversion, reading the header first when Initialized.
   --  @param Object The decoder; Completed on success.
   --  @param Components One valid view (Raw_Component_View_Is_Valid) per frame component, otherwise
   --  Output_Limit_Exceeded.
   --  @return Success, or the first error.
   function Decode_Raw_Components
     (Object : in out Decoder;
      Components : in out Raw_Component_View_Array) return Results.Result;
   --  Decode the picture, upsample and convert it into Output's pixel format, reading the header first
   --  when Initialized.
   --  @param Object The decoder; Completed on success.
   --  @param Output A valid view whose width and height are the picture's after IDCT_Scaling and any
   --  applied Exif orientation, otherwise Output_Limit_Exceeded.
   --  @return Success, or the first error.
   function Decode_Image (Object : in out Decoder; Output : in out Images.Mutable_Image_View) return Results.Result;
   --  The first error the decoder recorded.
   --  @param Object The decoder.
   --  @return That error, or No_Error.
   function Last_Error (Object : Decoder) return Errors.Error;
   --  Make the decoder Cancelled, recording Operation_Cancelled unless an error is already recorded.
   --  @param Object The decoder.
   procedure Cancel (Object : in out Decoder);
   --  Drop the reference to the source and make the decoder Finalized.
   --  @param Object The decoder.
   procedure Finalize (Object : in out Decoder);

private
   --  A reference to the caller's source.
   type Source_Access is access all Streams.Source'Class;

   --  A JPEG decoder bound to one source at a time.
   --  @field Current_State The life-cycle state.
   --  @field Input The source; null before Initialize and after Finalize.
   --  @field Decode_Options The options given to Initialize.
   --  @field Decode_Limits The limits given to Initialize.
   --  @field Header_Info The public header reported by Header.
   --  @field Saved_Header The internal header state the decodes continue from.
   --  @field First_Error The first error recorded, reported by Last_Error.
   --  @field Halted Options.Continue answered False during the current Decode_Image.
   type Decoder is limited record
      Current_State : Decoder_State := Uninitialized;
      Input : Source_Access := null;
      Decode_Options : Options := (others => <>);
      Decode_Limits : Limits.Limit_Set := Limits.Default_Limits;
      Header_Info : Image_Info;
      Saved_Header : Internal.Decoder.Header_Result;
      First_Error : Errors.Error := Errors.Make (Errors.No_Error);
      Halted : Boolean := False;
   end record;
end Jpeglib.Decoding;
