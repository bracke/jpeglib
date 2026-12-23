with Jpeglib.Streams;

--  @summary
--  Interleaved 8-bit pixel formats and caller-owned image buffers.
--  @description
--  An image is Height rows of Width pixels; row R starts Stride * R bytes
--  after the start of the storage and holds Minimum_Row_Bytes bytes, each
--  pixel's samples in the order the format's name gives, one byte each.
package Jpeglib.Images is
   pragma Preelaborate;

   --  The layout of one pixel; every sample is one byte.
   --  @enum Gray_8 One gray sample.
   --  @enum Gray_Alpha_16 Gray, then alpha.
   --  @enum RGB_24 Red, green, blue.
   --  @enum BGR_24 Blue, green, red.
   --  @enum RGBA_32 Red, green, blue, alpha.
   --  @enum BGRA_32 Blue, green, red, alpha.
   --  @enum CMYK_32 Cyan, magenta, yellow, black.
   --  @enum YCCK_32 Y, Cb, Cr, black.
   type Pixel_Format is
     (Gray_8,
      Gray_Alpha_16,
      RGB_24,
      BGR_24,
      RGBA_32,
      BGRA_32,
      CMYK_32,
      YCCK_32);

   --  The size of one pixel.
   --  @param Format The pixel format.
   --  @return The number of bytes (samples) per pixel, 1 .. 4.
   function Bytes_Per_Pixel (Format : Pixel_Format) return Byte_Count
      with SPARK_Mode => On,
           Post => Bytes_Per_Pixel'Result in 1 .. 4;

   --  The geometry of an image buffer.
   --  @field Width Pixels per row.
   --  @field Height Number of rows.
   --  @field Format The pixel format.
   --  @field Stride Bytes from the start of one row to the start of the next; at least Minimum_Row_Bytes.
   --  @field Accessible_Bytes Bytes of the storage the image may use, counted from its start.
   type Image_Descriptor is record
      Width : Image_Width;
      Height : Image_Height;
      Format : Pixel_Format;
      Stride : Row_Stride;
      Accessible_Bytes : Byte_Count;
   end record;

   --  A read-only view of caller-owned image storage.
   --  @field Descriptor The image geometry.
   --  @field Storage The pixel bytes; not owned by the view.
   type Image_View is record
      Descriptor : Image_Descriptor;
      Storage : access constant Streams.Byte_Array;
   end record;

   --  A writable view of caller-owned image storage.
   --  @field Descriptor The image geometry.
   --  @field Storage The pixel bytes; not owned by the view.
   type Mutable_Image_View is record
      Descriptor : Image_Descriptor;
      Storage : access Streams.Byte_Array;
   end record;

   --  The bytes one row of pixels occupies.
   --  @param Width Pixels per row.
   --  @param Format The pixel format.
   --  @return Width * Bytes_Per_Pixel (Format).
   function Minimum_Row_Bytes (Width : Image_Width; Format : Pixel_Format) return Byte_Count
      with SPARK_Mode => On;
   --  Whether a descriptor fits storage of a given length.
   --  @param Descriptor The image geometry.
   --  @param Storage_Length The length of the storage in bytes.
   --  @return True when Stride is at least the row size, the last row ends within Accessible_Bytes (without
   --  overflow) and Accessible_Bytes does not exceed Storage_Length.
   function Descriptor_Is_Valid
     (Descriptor : Image_Descriptor;
      Storage_Length : Natural) return Boolean
      with SPARK_Mode => On;
   --  Whether a read-only view is usable.
   --  @param View The view.
   --  @return True when the storage is present and the descriptor is valid for it.
   function Is_Valid (View : Image_View) return Boolean
      with SPARK_Mode => Off;
   --  Whether a writable view is usable.
   --  @param View The view.
   --  @return True when the storage is present and the descriptor is valid for it.
   function Is_Valid (View : Mutable_Image_View) return Boolean
      with SPARK_Mode => Off;
end Jpeglib.Images;
