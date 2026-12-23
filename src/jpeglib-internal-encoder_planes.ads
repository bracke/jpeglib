with Jpeglib.Images;
with Jpeglib.Internal.Image_Blocks;
with Jpeglib.Results;
with Jpeglib.Streams;

package Jpeglib.Internal.Encoder_Planes is
   pragma Preelaborate;

   --  Integer division rounded up, computed as (Dividend + Divisor - 1) / Divisor.
   --  @param Dividend The value to divide.
   --  @param Divisor The divisor; it must be positive (0 raises Constraint_Error).
   --  @return The smallest natural number N with N * Divisor >= Dividend.
   function Ceiling_Divide (Dividend, Divisor : Natural) return Natural;
   --  The number of one-byte samples in a plane of Width by Height samples.
   --  @param Width The plane width in samples.
   --  @param Height The plane height in samples.
   --  @return Width * Height, computed in Byte_Count.
   function Plane_Sample_Count (Width : Image_Width; Height : Image_Height) return Byte_Count;
   --  Whether a sample count can be the length of a 1-based array indexed by Positive.
   --  @param Count The sample count to check.
   --  @return True when Count is in 1 .. Positive'Last; False for 0 and for larger counts.
   function Fits_Positive_Range (Count : Byte_Count) return Boolean;

   --  Copy a row-major plane into a larger row-major plane, filling the extra columns and rows by
   --  repeating the last source column and the last source row (edge replication, as used to pad a
   --  plane to whole MCUs). Target_Width and Target_Height are expected to be at least the source
   --  dimensions; smaller targets copy only the top-left part.
   --  @param Source The source plane, Source_Width * Source_Height samples from Source'First.
   --  @param Source_Width The source width in samples.
   --  @param Source_Height The source height in samples.
   --  @param Target_Width The padded width in samples.
   --  @param Target_Height The padded height in samples.
   --  @param Target Receives Target_Width * Target_Height samples from Target'First; later bytes
   --  are left unchanged, and nothing is written on failure.
   --  @return Success; Output_Limit_Exceeded when Source or Target is shorter than its plane.
   function Pad_Plane
     (Source : Streams.Byte_Array;
      Source_Width : Image_Width;
      Source_Height : Image_Height;
      Target_Width : Image_Width;
      Target_Height : Image_Height;
      Target : in out Streams.Byte_Array) return Results.Result;

   --  Split an image into four full-size row-major component planes, one sample per pixel, through
   --  Colors.Convert_CMYK_Row_To_CMYK_Planes, falling back to per-pixel Colors.Read_CMYK or
   --  Colors.Read_YCCK for a row that the row converter does not write completely. CMYK_32 and
   --  YCCK_32 samples are copied as stored; other formats are converted as those helpers define.
   --  @param Input The image to split.
   --  @param C_Plane Receives the first component, width * height samples from C_Plane'First.
   --  @param M_Plane Receives the second component, width * height samples from M_Plane'First.
   --  @param Y_Plane Receives the third component, width * height samples from Y_Plane'First.
   --  @param K_Plane Receives the fourth component, width * height samples from K_Plane'First.
   --  @param YCCK True to read pixels through Colors.Read_YCCK instead of Colors.Read_CMYK (the
   --  two currently give the same components).
   --  @return Success with Samples_Written = width * height (the count of one plane, not of all
   --  four); Output_Limit_Exceeded with Samples_Written = 0 when any plane is shorter than
   --  width * height, in which case no plane is written.
   function Fill_CMYK_Planes
     (Input : Images.Image_View;
      C_Plane : in out Streams.Byte_Array;
      M_Plane : in out Streams.Byte_Array;
      Y_Plane : in out Streams.Byte_Array;
      K_Plane : in out Streams.Byte_Array;
      YCCK : Boolean) return Image_Blocks.Plane_Result;
end Jpeglib.Internal.Encoder_Planes;
