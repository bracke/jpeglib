with Jpeglib.Images;
with Jpeglib.Streams;

--  @summary
--  Colour conversion between image pixel formats and component sample planes.
--  @description
--  The encoder reads image pixels into component planes (RGB to YCbCr with
--  the JFIF equations, RGB to CMY by inversion) and the decoder writes
--  component samples into image pixels in any pixel format. CMYK is
--  converted to RGB subtractively (each channel 255 - min (255, ink + K)).
--  Greyscale output formats take the red channel of an RGB value. The row
--  procedures check their arguments and report 0 pixels written instead of
--  raising; the single-pixel subprograms do not check the position, so a
--  position outside the view raises Constraint_Error.
package Jpeglib.Internal.Colors is
   pragma Preelaborate;

   --  One RGB pixel.
   --  @field R Red.
   --  @field G Green.
   --  @field B Blue.
   type RGB_Sample is record
      R : Byte;
      G : Byte;
      B : Byte;
   end record;

   --  One YCbCr pixel (JFIF: Cb and Cr centred on 128).
   --  @field Y Luminance.
   --  @field Cb Blue colour difference.
   --  @field Cr Red colour difference.
   type YCbCr_Sample is record
      Y : Byte;
      Cb : Byte;
      Cr : Byte;
   end record;

   --  One four-component pixel: CMYK, or YCCK with Y, Cb, Cr in C, M, Y.
   --  @field C Cyan (or Y).
   --  @field M Magenta (or Cb).
   --  @field Y Yellow (or Cr).
   --  @field K Black.
   type CMYK_Sample is record
      C : Byte;
      M : Byte;
      Y : Byte;
      K : Byte;
   end record;

   --  How the conversion loops are executed.
   --  @enum Scalar_Reference Plain scalar loops.
   --  @enum Compiler_Vectorized_SIMD Loops the compiler vectorises (pragma Loop_Optimize (Vector)).
   type Acceleration_Profile is (Scalar_Reference, Compiler_Vectorized_SIMD);

   --  The acceleration this build uses.
   --  @return Compiler_Vectorized_SIMD.
   function Active_Acceleration return Acceleration_Profile;
   --  A short name of the acceleration backend, for reports.
   --  @return "compiler-vectorized".
   function Active_Acceleration_Backend return String;
   --  A one-line description of the acceleration, for reports.
   --  @return The description.
   function Active_Acceleration_Detail return String;

   --  Read one pixel as RGB: grey is replicated, alpha dropped, CMYK and YCCK converted.
   --  @param Input The image.
   --  @param Column The pixel's column, 0 first.
   --  @param Row The pixel's row, 0 first.
   --  @return The pixel's RGB value.
   function Read_RGB
     (Input : Images.Image_View;
      Column : Natural;
      Row : Natural) return RGB_Sample;

   --  Convert RGB to YCbCr with the JFIF equations, rounded and clamped.
   --  @param Sample The RGB value.
   --  @return The YCbCr value.
   function Convert_RGB_To_YCbCr (Sample : RGB_Sample) return YCbCr_Sample;

   --  Split the first Pixels pixels of a Gray_Alpha_16 row into a grey and an alpha plane.
   --  @param Input The image; any other format writes nothing.
   --  @param Row The row, 0 first.
   --  @param Gray_Plane Receives the grey bytes from Gray_Plane'First + Output_Offset.
   --  @param Alpha_Plane Receives the alpha bytes from Alpha_Plane'First + Output_Offset.
   --  @param Output_Offset The offset of the first byte written in each plane.
   --  @param Pixels The number of pixels to convert.
   --  @param Written Pixels on success; 0 when the arguments are out of range.
   procedure Convert_Gray_Alpha_Row_To_Planes
     (Input : Images.Image_View;
      Row : Natural;
      Gray_Plane : in out Streams.Byte_Array;
      Alpha_Plane : in out Streams.Byte_Array;
      Output_Offset : Natural;
      Pixels : Natural;
      Written : out Natural);

   --  Convert the first Pixels pixels of a row to Y, Cb and Cr planes (through Read_RGB for
   --  non-RGB formats).
   --  @param Input The image.
   --  @param Row The row, 0 first.
   --  @param Y_Plane Receives Y from Y_Plane'First + Output_Offset.
   --  @param Cb_Plane Receives Cb from Cb_Plane'First + Output_Offset.
   --  @param Cr_Plane Receives Cr from Cr_Plane'First + Output_Offset.
   --  @param Output_Offset The offset of the first byte written in each plane.
   --  @param Pixels The number of pixels to convert.
   --  @param Written Pixels on success; 0 when the arguments are out of range.
   procedure Convert_RGB_Row_To_YCbCr_Planes
     (Input : Images.Image_View;
      Row : Natural;
      Y_Plane : in out Streams.Byte_Array;
      Cb_Plane : in out Streams.Byte_Array;
      Cr_Plane : in out Streams.Byte_Array;
      Output_Offset : Natural;
      Pixels : Natural;
      Written : out Natural);

   --  Read one pixel as four components: CMYK_32 and YCCK_32 as stored, other formats as the
   --  inverted RGB value with K = 0.
   --  @param Input The image.
   --  @param Column The pixel's column, 0 first.
   --  @param Row The pixel's row, 0 first.
   --  @return The four components.
   function Read_CMYK
     (Input : Images.Image_View;
      Column : Natural;
      Row : Natural) return CMYK_Sample;

   --  The same as Read_CMYK.
   --  @param Input The image.
   --  @param Column The pixel's column, 0 first.
   --  @param Row The pixel's row, 0 first.
   --  @return The four components.
   function Read_YCCK
     (Input : Images.Image_View;
      Column : Natural;
      Row : Natural) return CMYK_Sample;

   --  Split the first Pixels pixels of a row into four component planes: CMYK_32 and YCCK_32 as
   --  stored, RGB-family formats inverted with K = 0, others through Read_CMYK.
   --  @param Input The image.
   --  @param Row The row, 0 first.
   --  @param C_Plane Receives the first component from C_Plane'First + Output_Offset.
   --  @param M_Plane Receives the second component from M_Plane'First + Output_Offset.
   --  @param Y_Plane Receives the third component from Y_Plane'First + Output_Offset.
   --  @param K_Plane Receives the fourth component from K_Plane'First + Output_Offset.
   --  @param Output_Offset The offset of the first byte written in each plane.
   --  @param Pixels The number of pixels to convert.
   --  @param YCCK Read through Read_YCCK instead of Read_CMYK (the results are the same).
   --  @param Written Pixels on success; 0 when the arguments are out of range.
   procedure Convert_CMYK_Row_To_CMYK_Planes
     (Input : Images.Image_View;
      Row : Natural;
      C_Plane : in out Streams.Byte_Array;
      M_Plane : in out Streams.Byte_Array;
      Y_Plane : in out Streams.Byte_Array;
      K_Plane : in out Streams.Byte_Array;
      Output_Offset : Natural;
      Pixels : Natural;
      YCCK : Boolean := False;
      Written : out Natural);

   --  Write one grey pixel in the output's format (as RGB Gray, Gray, Gray).
   --  @param Output The image.
   --  @param Column The pixel's column, 0 first.
   --  @param Row The pixel's row, 0 first.
   --  @param Gray The grey value.
   --  @param Alpha The alpha of formats that have one.
   procedure Write_Gray
     (Output : in out Images.Mutable_Image_View;
      Column : Natural;
      Row : Natural;
      Gray : Byte;
      Alpha : Byte := Byte'Last);

   --  Write one grey pixel with its alpha in the output's format.
   --  @param Output The image.
   --  @param Column The pixel's column, 0 first.
   --  @param Row The pixel's row, 0 first.
   --  @param Gray The grey value.
   --  @param Alpha The alpha of formats that have one.
   procedure Write_Gray_Alpha
     (Output : in out Images.Mutable_Image_View;
      Column : Natural;
      Row : Natural;
      Gray : Byte;
      Alpha : Byte);

   --  Write the first Pixels pixels of an output row from a grey plane.
   --  @param Output The image.
   --  @param Row The row, 0 first.
   --  @param Gray_Plane The grey samples, read from Gray_Plane'First + Input_Offset.
   --  @param Input_Offset The offset of the first sample read.
   --  @param Pixels The number of pixels to write; at most the image width.
   --  @param Alpha The alpha of formats that have one.
   --  @param Written Pixels on success; 0 when the arguments are out of range.
   procedure Write_Gray_Row
     (Output : in out Images.Mutable_Image_View;
      Row : Natural;
      Gray_Plane : Streams.Byte_Array;
      Input_Offset : Natural;
      Pixels : Natural;
      Alpha : Byte := Byte'Last;
      Written : out Natural);

   --  Write the first Pixels pixels of an output row from a grey and an alpha plane.
   --  @param Output The image.
   --  @param Row The row, 0 first.
   --  @param Gray_Plane The grey samples, read from Gray_Plane'First + Input_Offset.
   --  @param Alpha_Plane The alpha samples, read from Alpha_Plane'First + Input_Offset.
   --  @param Input_Offset The offset of the first sample read in each plane.
   --  @param Pixels The number of pixels to write; at most the image width.
   --  @param Written Pixels on success; 0 when the arguments are out of range.
   procedure Write_Gray_Alpha_Row
     (Output : in out Images.Mutable_Image_View;
      Row : Natural;
      Gray_Plane : Streams.Byte_Array;
      Alpha_Plane : Streams.Byte_Array;
      Input_Offset : Natural;
      Pixels : Natural;
      Written : out Natural);

   --  Write one YCbCr pixel, converted to RGB with the JFIF equations, in the output's format.
   --  @param Output The image.
   --  @param Column The pixel's column, 0 first.
   --  @param Row The pixel's row, 0 first.
   --  @param Y Luminance.
   --  @param Cb Blue colour difference.
   --  @param Cr Red colour difference.
   --  @param Alpha The alpha of formats that have one.
   procedure Write_YCbCr
     (Output : in out Images.Mutable_Image_View;
      Column : Natural;
      Row : Natural;
      Y : Byte;
      Cb : Byte;
      Cr : Byte;
      Alpha : Byte := Byte'Last);

   --  Write the first Pixels pixels of an output row from Y, Cb and Cr planes, as Write_YCbCr.
   --  @param Output The image.
   --  @param Row The row, 0 first.
   --  @param Y_Plane The Y samples, read from Y_Plane'First + Input_Offset.
   --  @param Cb_Plane The Cb samples, read from Cb_Plane'First + Input_Offset.
   --  @param Cr_Plane The Cr samples, read from Cr_Plane'First + Input_Offset.
   --  @param Input_Offset The offset of the first sample read in each plane.
   --  @param Pixels The number of pixels to write; at most the image width.
   --  @param Alpha The alpha of formats that have one.
   --  @param Written Pixels on success; 0 when the arguments are out of range.
   procedure Write_YCbCr_Row
     (Output : in out Images.Mutable_Image_View;
      Row : Natural;
      Y_Plane : Streams.Byte_Array;
      Cb_Plane : Streams.Byte_Array;
      Cr_Plane : Streams.Byte_Array;
      Input_Offset : Natural;
      Pixels : Natural;
      Alpha : Byte := Byte'Last;
      Written : out Natural);

   --  Write one RGB pixel in the output's format (CMYK_32 inverted with K = 0, YCCK_32 as YCbCr
   --  with K = 0).
   --  @param Output The image.
   --  @param Column The pixel's column, 0 first.
   --  @param Row The pixel's row, 0 first.
   --  @param R Red.
   --  @param G Green.
   --  @param B Blue.
   --  @param Alpha The alpha of formats that have one.
   procedure Write_RGB
     (Output : in out Images.Mutable_Image_View;
      Column : Natural;
      Row : Natural;
      R : Byte;
      G : Byte;
      B : Byte;
      Alpha : Byte := Byte'Last);

   --  Write the first Pixels pixels of an output row from R, G and B planes, as Write_RGB.
   --  @param Output The image.
   --  @param Row The row, 0 first.
   --  @param R_Plane The red samples, read from R_Plane'First + Input_Offset.
   --  @param G_Plane The green samples, read from G_Plane'First + Input_Offset.
   --  @param B_Plane The blue samples, read from B_Plane'First + Input_Offset.
   --  @param Input_Offset The offset of the first sample read in each plane.
   --  @param Pixels The number of pixels to write; at most the image width.
   --  @param Alpha The alpha of formats that have one.
   --  @param Written Pixels on success; 0 when the arguments are out of range.
   procedure Write_RGB_Row
     (Output : in out Images.Mutable_Image_View;
      Row : Natural;
      R_Plane : Streams.Byte_Array;
      G_Plane : Streams.Byte_Array;
      B_Plane : Streams.Byte_Array;
      Input_Offset : Natural;
      Pixels : Natural;
      Alpha : Byte := Byte'Last;
      Written : out Natural);

   --  Write one CMYK pixel: as stored in CMYK_32, converted subtractively to RGB otherwise (and from
   --  that RGB to YCbCr, with K kept, in YCCK_32).
   --  @param Output The image.
   --  @param Column The pixel's column, 0 first.
   --  @param Row The pixel's row, 0 first.
   --  @param C Cyan.
   --  @param M Magenta.
   --  @param Y Yellow.
   --  @param K Black.
   --  @param Alpha The alpha of formats that have one.
   procedure Write_CMYK
     (Output : in out Images.Mutable_Image_View;
      Column : Natural;
      Row : Natural;
      C : Byte;
      M : Byte;
      Y : Byte;
      K : Byte;
      Alpha : Byte := Byte'Last);

   --  Write the first Pixels pixels of an output row from C, M, Y and K planes, as Write_CMYK.
   --  @param Output The image.
   --  @param Row The row, 0 first.
   --  @param C_Plane The cyan samples, read from C_Plane'First + Input_Offset.
   --  @param M_Plane The magenta samples, read from M_Plane'First + Input_Offset.
   --  @param Y_Plane The yellow samples, read from Y_Plane'First + Input_Offset.
   --  @param K_Plane The black samples, read from K_Plane'First + Input_Offset.
   --  @param Input_Offset The offset of the first sample read in each plane.
   --  @param Pixels The number of pixels to write; at most the image width.
   --  @param Alpha The alpha of formats that have one.
   --  @param Written Pixels on success; 0 when the arguments are out of range.
   procedure Write_CMYK_Row
     (Output : in out Images.Mutable_Image_View;
      Row : Natural;
      C_Plane : Streams.Byte_Array;
      M_Plane : Streams.Byte_Array;
      Y_Plane : Streams.Byte_Array;
      K_Plane : Streams.Byte_Array;
      Input_Offset : Natural;
      Pixels : Natural;
      Alpha : Byte := Byte'Last;
      Written : out Natural);

   --  Write one YCCK pixel: as stored in YCCK_32; otherwise Y, Cb, Cr converted to RGB, inverted to
   --  C, M, Y and written with K as Write_CMYK.
   --  @param Output The image.
   --  @param Column The pixel's column, 0 first.
   --  @param Row The pixel's row, 0 first.
   --  @param Y Luminance.
   --  @param Cb Blue colour difference.
   --  @param Cr Red colour difference.
   --  @param K Black.
   --  @param Alpha The alpha of formats that have one.
   procedure Write_YCCK
     (Output : in out Images.Mutable_Image_View;
      Column : Natural;
      Row : Natural;
      Y : Byte;
      Cb : Byte;
      Cr : Byte;
      K : Byte;
      Alpha : Byte := Byte'Last);

   --  Write the first Pixels pixels of an output row from Y, Cb, Cr and K planes, as Write_YCCK.
   --  @param Output The image.
   --  @param Row The row, 0 first.
   --  @param Y_Plane The Y samples, read from Y_Plane'First + Input_Offset.
   --  @param Cb_Plane The Cb samples, read from Cb_Plane'First + Input_Offset.
   --  @param Cr_Plane The Cr samples, read from Cr_Plane'First + Input_Offset.
   --  @param K_Plane The black samples, read from K_Plane'First + Input_Offset.
   --  @param Input_Offset The offset of the first sample read in each plane.
   --  @param Pixels The number of pixels to write; at most the image width.
   --  @param Alpha The alpha of formats that have one.
   --  @param Written Pixels on success; 0 when the arguments are out of range.
   procedure Write_YCCK_Row
     (Output : in out Images.Mutable_Image_View;
      Row : Natural;
      Y_Plane : Streams.Byte_Array;
      Cb_Plane : Streams.Byte_Array;
      Cr_Plane : Streams.Byte_Array;
      K_Plane : Streams.Byte_Array;
      Input_Offset : Natural;
      Pixels : Natural;
      Alpha : Byte := Byte'Last;
      Written : out Natural);
end Jpeglib.Internal.Colors;
