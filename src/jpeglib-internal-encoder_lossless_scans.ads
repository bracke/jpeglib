with Jpeglib.Images;
with Jpeglib.Internal.Huffman;
with Jpeglib.Results;
with Jpeglib.Streams;

--  @summary
--  The entropy-coded data of lossless (T.81 Annex H) scans, Huffman and arithmetic.
--  @description
--  Each function writes the entropy-coded segment of one interleaved lossless scan of an 8-bit image, or
--  with Encode_Sample_Scan of samples of any precision P = 2 .. 16; the caller writes the SOS header
--  before and the next marker after. Samples are taken in raster order, all components of a pixel
--  together (one pixel is one MCU), each divided by 2 ** Point_Transform. Each is predicted as
--  Lossless_Coding describes (T.81 H.1.2.1): with the selected predictor of Table H.1 inside the image
--  (5 and 6 halve with an arithmetic right shift), Ra on the first row of the scan and of each restart
--  interval, Rb at the start of every other row, and 2 ** (P - Point_Transform - 1) for the first sample
--  of the scan and of each restart interval. The difference, modulo 2 ** 16, is coded as a Huffman DC
--  difference (with byte stuffing and 1-bit padding at the end; 32768 is SSSS = 16 without extra bits,
--  T.81 Table H.2) or, in the arithmetic functions, with the two-dimensional statistical model of T.81
--  H.1.2.3 (Lossless_Coding.Encode_Difference) and the conditioning value 16#A5# the headers write in
--  DAC; all components use table 0 and so share its statistics area (T.81 B.2.3). Restart markers
--  follow every Restart pixels and reset the prediction and, for arithmetic coding, the statistics;
--  T.81 H.1.1 requires Restart to be a multiple of the image width.
--
--  Errors: Restart_Invalid_State when Restart is not 0 or a multiple of the image width (nothing is
--  written), or when the restart bookkeeping breaks; Huffman_Invalid_Definition when DC_Definition
--  does not compile or lacks a code a difference needs; Coefficient_Invalid_Encoding when a
--  difference cannot be coded; the write failure (the failure Output reports, or
--  Output_Limit_Exceeded for a short write); or Internal_Invariant_Failed on an unexpected
--  Constraint_Error, such as Input.Storage being shorter than its descriptor says or a sample above
--  2 ** P - 1.
package Jpeglib.Internal.Encoder_Lossless_Scans is
   pragma Preelaborate;

   --  Lossless scans of samples of any precision, read through the generic formal Sample.
   generic
      with function Sample (Component : Component_Index; Column, Row : Natural) return Natural;
   package Sample_Scans is
      --  @summary
      --  Lossless scans of samples of any precision that a generic formal function supplies.
      --  @formal Sample The sample of a component (1 .. Components) at Column, Row (from 0), in
      --  0 .. 2 ** Precision - 1; values outside fail with Internal_Invariant_Failed.

      --  Write, or with Count_Only only count the symbols of, the entropy-coded segment of one interleaved
      --  lossless scan at any precision: Components components, every one Width x Height (sampled 1x1), whose
      --  samples Sample returns; as the package description says, with 2 ** (Precision - Point_Transform - 1)
      --  predicting the first sample of the scan and of each restart interval. Huffman coding with
      --  DC_Definition when Use_Arithmetic is False, arithmetic coding otherwise. Sample is called for each
      --  sample and its neighbours in raster order, all components of a pixel together.
      --  @param Output Receives the entropy-coded segment; untouched when Count_Only.
      --  @param Width Pixels a row.
      --  @param Height Rows.
      --  @param Components Components a pixel, 1 .. 4.
      --  @param Precision The sample precision P.
      --  @param Use_Arithmetic True for arithmetic coding, False for Huffman coding.
      --  @param DC_Definition The Huffman table for the differences; ignored for arithmetic coding and when
      --  Count_Only.
      --  @param Restart Pixels between restart markers; 0 for none. No marker follows the last pixel.
      --  @param Predictor_Selection The predictor, 1 .. 7.
      --  @param Point_Transform Low bits dropped from every sample; below Precision.
      --  @param Count_Only True to add the Huffman category of every difference (0 .. 16, T.81 Table H.2) to
      --  Frequencies and write nothing.
      --  @param Frequencies The category counts, incremented when Count_Only, otherwise unchanged.
      --  @return Success, or a failure listed in the package description.
      function Encode_Sample_Scan
        (Output : in out Streams.Destination'Class;
         Width : Image_Width;
         Height : Image_Height;
         Components : Component_Index;
         Precision : Sample_Precision;
         Use_Arithmetic : Boolean;
         DC_Definition : Huffman.Huffman_Definition;
         Restart : Restart_Interval;
         Predictor_Selection : Lossless_Predictor_Selection;
         Point_Transform : Lossless_Point_Transform_Value;
         Count_Only : Boolean;
         Frequencies : in out Huffman.Symbol_Frequencies) return Results.Result
        with Pre => Natural (Point_Transform) < Natural (Precision) and then Components <= 4;
   end Sample_Scans;

   --  Write a Huffman lossless scan of one grey component, read directly as one byte a pixel.
   --  @param Output Receives the entropy-coded segment.
   --  @param Input The image; must be Gray_8, since its bytes are read as one sample a pixel.
   --  @param DC_Definition The Huffman table for the differences.
   --  @param Restart Pixels between restart markers; 0 for none. No marker follows the last pixel.
   --  @param Predictor_Selection The predictor, 1 .. 7.
   --  @param Point_Transform Low bits dropped from every sample, 0 .. 7 (the image is 8-bit).
   --  @return Success, or a failure listed in the package description.
   function Encode_Lossless_Gray_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      DC_Definition : Huffman.Huffman_Definition;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value) return Results.Result;

   --  Write a Huffman lossless scan of three components R, G and B, all coded with DC_Definition.
   --  @param Output Receives the entropy-coded segment.
   --  @param Input The image; each pixel is read as RGB (grey replicated, alpha dropped, CMYK and YCCK
   --  converted).
   --  @param DC_Definition The Huffman table for the differences of all three components.
   --  @param Restart Pixels between restart markers; 0 for none. No marker follows the last pixel.
   --  @param Predictor_Selection The predictor, 1 .. 7.
   --  @param Point_Transform Low bits dropped from every sample, 0 .. 7 (the image is 8-bit).
   --  @return Success, or a failure listed in the package description.
   function Encode_Lossless_RGB_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      DC_Definition : Huffman.Huffman_Definition;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value) return Results.Result;

   --  Write a Huffman lossless scan of four components, all coded with DC_Definition.
   --  @param Output Receives the entropy-coded segment.
   --  @param Input The image; CMYK_32 and YCCK_32 pixels are read as stored, others as inverted RGB
   --  with K = 0.
   --  @param DC_Definition The Huffman table for the differences of all four components.
   --  @param Restart Pixels between restart markers; 0 for none. No marker follows the last pixel.
   --  @param Predictor_Selection The predictor, 1 .. 7.
   --  @param Point_Transform Low bits dropped from every sample, 0 .. 7 (the image is 8-bit).
   --  @return Success, or a failure listed in the package description.
   function Encode_Lossless_CMYK_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      DC_Definition : Huffman.Huffman_Definition;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value) return Results.Result;

   --  Write a Huffman lossless scan of two components, grey and alpha, read directly as two bytes a
   --  pixel and both coded with DC_Definition.
   --  @param Output Receives the entropy-coded segment.
   --  @param Input The image; must be Gray_Alpha_16, since its bytes are read as grey, alpha pairs.
   --  @param DC_Definition The Huffman table for the differences of both components.
   --  @param Restart Pixels between restart markers; 0 for none. No marker follows the last pixel.
   --  @param Predictor_Selection The predictor, 1 .. 7.
   --  @param Point_Transform Low bits dropped from every sample, 0 .. 7 (the image is 8-bit).
   --  @return Success, or a failure listed in the package description.
   function Encode_Lossless_Gray_Alpha_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      DC_Definition : Huffman.Huffman_Definition;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value) return Results.Result;

   --  Write an arithmetic-coded lossless scan of one grey component, read directly as one byte a pixel.
   --  @param Output Receives the entropy-coded segment, terminated by the arithmetic coder's flush.
   --  @param Input The image; must be Gray_8, since its bytes are read as one sample a pixel.
   --  @param Restart Pixels between restart markers; 0 for none. No marker follows the last pixel.
   --  @param Predictor_Selection The predictor, 1 .. 7.
   --  @param Point_Transform Low bits dropped from every sample, 0 .. 7 (the image is 8-bit).
   --  @return Success, or a failure listed in the package description.
   function Encode_Arithmetic_Lossless_Gray_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value) return Results.Result;

   --  Write an arithmetic-coded lossless scan of three components R, G and B.
   --  @param Output Receives the entropy-coded segment, terminated by the arithmetic coder's flush.
   --  @param Input The image; each pixel is read as RGB (grey replicated, alpha dropped, CMYK and YCCK
   --  converted).
   --  @param Restart Pixels between restart markers; 0 for none. No marker follows the last pixel.
   --  @param Predictor_Selection The predictor, 1 .. 7.
   --  @param Point_Transform Low bits dropped from every sample, 0 .. 7 (the image is 8-bit).
   --  @return Success, or a failure listed in the package description.
   function Encode_Arithmetic_Lossless_RGB_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value) return Results.Result;

   --  Write an arithmetic-coded lossless scan of four components.
   --  @param Output Receives the entropy-coded segment, terminated by the arithmetic coder's flush.
   --  @param Input The image; CMYK_32 and YCCK_32 pixels are read as stored, others as inverted RGB
   --  with K = 0.
   --  @param Restart Pixels between restart markers; 0 for none. No marker follows the last pixel.
   --  @param Predictor_Selection The predictor, 1 .. 7.
   --  @param Point_Transform Low bits dropped from every sample, 0 .. 7 (the image is 8-bit).
   --  @return Success, or a failure listed in the package description.
   function Encode_Arithmetic_Lossless_CMYK_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value) return Results.Result;

   --  Write an arithmetic-coded lossless scan of two components, grey and alpha, read directly as two
   --  bytes a pixel.
   --  @param Output Receives the entropy-coded segment, terminated by the arithmetic coder's flush.
   --  @param Input The image; must be Gray_Alpha_16, since its bytes are read as grey, alpha pairs.
   --  @param Restart Pixels between restart markers; 0 for none. No marker follows the last pixel.
   --  @param Predictor_Selection The predictor, 1 .. 7.
   --  @param Point_Transform Low bits dropped from every sample, 0 .. 7 (the image is 8-bit).
   --  @return Success, or a failure listed in the package description.
   function Encode_Arithmetic_Lossless_Gray_Alpha_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value) return Results.Result;

   --  Write a Huffman scan in which every difference of every component is 0, for a differential
   --  (SOF7) frame that leaves the previous frame of a hierarchical sequence unchanged.
   --  @param Output Receives the entropy-coded segment.
   --  @param DC_Definition The Huffman table; must have a code for category 0.
   --  @param Restart Pixels between restart markers; 0 for none. No marker follows the last pixel.
   --  @param Width Pixels a row.
   --  @param Height Rows.
   --  @param Components Components a pixel; Components zero differences are coded for each of the
   --  Width x Height pixels.
   --  @return Success, or a failure listed in the package description.
   function Encode_Huffman_Zero_Residual_Scan
     (Output : in out Streams.Destination'Class;
      DC_Definition : Huffman.Huffman_Definition;
      Restart : Restart_Interval;
      Width : Image_Width;
      Height : Image_Height;
      Components : Component_Index) return Results.Result;

   --  Write an arithmetic-coded scan in which every difference of every component is 0, for a
   --  differential (SOF15) frame that leaves the previous frame of a hierarchical sequence unchanged.
   --  @param Output Receives the entropy-coded segment, terminated by the arithmetic coder's flush.
   --  @param Restart Pixels between restart markers; 0 for none. No marker follows the last pixel.
   --  @param Width Pixels a row.
   --  @param Height Rows.
   --  @param Components Components a pixel; Components zero differences are coded for each of the
   --  Width x Height pixels.
   --  @return Success, or a failure listed in the package description.
   function Encode_Arithmetic_Zero_Residual_Scan
     (Output : in out Streams.Destination'Class;
      Restart : Restart_Interval;
      Width : Image_Width;
      Height : Image_Height;
      Components : Component_Index) return Results.Result;
end Jpeglib.Internal.Encoder_Lossless_Scans;
