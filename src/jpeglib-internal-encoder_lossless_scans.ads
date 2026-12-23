with Jpeglib.Images;
with Jpeglib.Internal.Huffman;
with Jpeglib.Results;
with Jpeglib.Streams;

--  @summary
--  The entropy-coded data of lossless (T.81 Annex H) scans, Huffman and arithmetic.
--  @description
--  Each function writes the entropy-coded segment of one interleaved lossless scan of an 8-bit image;
--  the caller writes the SOS header before and the next marker after. Samples are taken in raster
--  order, all components of a pixel together (one pixel is one MCU), each divided by
--  2 ** Point_Transform. Each is predicted from its neighbours with the selected predictor
--  (1 Ra, 2 Rb, 3 Rc, 4 Ra + Rb - Rc, 5 Ra + (Rb - Rc) / 2, 6 Rb + (Ra - Rc) / 2, 7 (Ra + Rb) / 2,
--  with Ra left, Rb above, Rc above-left); the first row uses Ra, the first column Rb, and the first
--  sample of the scan and of each restart interval 2 ** (7 - Point_Transform). The difference is
--  coded as a Huffman DC difference (with byte stuffing and 1-bit padding at the end) or, in the
--  arithmetic functions, with the DC difference model (T.81 F.1.4.1) and conditioning value 16#A5#,
--  one set of statistics a component. Restart markers follow every Restart pixels and reset the
--  prediction and, for arithmetic coding, the statistics.
--
--  Errors: Huffman_Invalid_Definition when DC_Definition does not compile or lacks a code a
--  difference needs; Coefficient_Invalid_Encoding when a difference cannot be coded;
--  Restart_Invalid_State when the restart bookkeeping breaks; the write failure (the failure Output
--  reports, or Output_Limit_Exceeded for a short write); or Internal_Invariant_Failed on an
--  unexpected Constraint_Error, such as Input.Storage being shorter than its descriptor says.
package Jpeglib.Internal.Encoder_Lossless_Scans is
   pragma Preelaborate;

   --  Write a Huffman lossless scan of one grey component, read directly as one byte a pixel.
   --  @param Output Receives the entropy-coded segment.
   --  @param Input The image; must be Gray_8, since its bytes are read as one sample a pixel.
   --  @param DC_Definition The Huffman table for the differences.
   --  @param Restart Pixels between restart markers; 0 for none. No marker follows the last pixel.
   --  @param Predictor_Selection The predictor, 1 .. 7.
   --  @param Point_Transform Low bits dropped from every sample, 0 .. 7.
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
   --  @param Point_Transform Low bits dropped from every sample, 0 .. 7.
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
   --  @param Point_Transform Low bits dropped from every sample, 0 .. 7.
   --  @param YCCK Selects Colors.Read_YCCK instead of Colors.Read_CMYK to read the pixels; the two
   --  return the same samples, so the coded data does not depend on it.
   --  @return Success, or a failure listed in the package description.
   function Encode_Lossless_CMYK_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      DC_Definition : Huffman.Huffman_Definition;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value;
      YCCK : Boolean) return Results.Result;

   --  Write a Huffman lossless scan of two components, grey and alpha, read directly as two bytes a
   --  pixel and both coded with DC_Definition.
   --  @param Output Receives the entropy-coded segment.
   --  @param Input The image; must be Gray_Alpha_16, since its bytes are read as grey, alpha pairs.
   --  @param DC_Definition The Huffman table for the differences of both components.
   --  @param Restart Pixels between restart markers; 0 for none. No marker follows the last pixel.
   --  @param Predictor_Selection The predictor, 1 .. 7.
   --  @param Point_Transform Low bits dropped from every sample, 0 .. 7.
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
   --  @param Point_Transform Low bits dropped from every sample, 0 .. 7.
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
   --  @param Point_Transform Low bits dropped from every sample, 0 .. 7.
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
   --  @param Point_Transform Low bits dropped from every sample, 0 .. 7.
   --  @param YCCK Selects Colors.Read_YCCK instead of Colors.Read_CMYK to read the pixels; the two
   --  return the same samples, so the coded data does not depend on it.
   --  @return Success, or a failure listed in the package description.
   function Encode_Arithmetic_Lossless_CMYK_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value;
      YCCK : Boolean) return Results.Result;

   --  Write an arithmetic-coded lossless scan of two components, grey and alpha, read directly as two
   --  bytes a pixel.
   --  @param Output Receives the entropy-coded segment, terminated by the arithmetic coder's flush.
   --  @param Input The image; must be Gray_Alpha_16, since its bytes are read as grey, alpha pairs.
   --  @param Restart Pixels between restart markers; 0 for none. No marker follows the last pixel.
   --  @param Predictor_Selection The predictor, 1 .. 7.
   --  @param Point_Transform Low bits dropped from every sample, 0 .. 7.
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
