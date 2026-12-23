--  @summary
--  Resource limits for JPEG decoding and encoding.
package Jpeglib.Limits is
   pragma Preelaborate;

   --  Limits a JPEG decode or encode is held to; an exceeded limit fails the
   --  operation.
   --  @field Max_Width Widest image a decoded frame or an encoded image may be.
   --  @field Max_Height Tallest image a decoded frame (including a height a DNL marker defines) or an
   --  encoded image may be.
   --  @field Max_Pixels Most pixels (width x height) of a decoded frame or an
   --  encoded image.
   --  @field Max_Components Most frame components a decoded frame may have.
   --  @field Max_Scans Most scans a decode reads, over every frame of a hierarchical image
   --  (Metadata_Limit_Exceeded).
   --  @field Max_Metadata_Segments Most metadata segments read by a decode or
   --  written by an encode.
   --  @field Max_Metadata_Bytes Most metadata payload bytes, summed over the
   --  segments.
   --  @field Max_Metadata_Segment_Bytes Largest payload of one metadata segment.
   --  @field Max_ICC_Profile_Bytes Most ICC profile bytes, summed over the
   --  APP2 ICC chunks of a decode.
   --  @field Max_Coefficient_Bytes Most bytes of quantized coefficient storage.
   --  @field Max_Output_Bytes Most bytes of the decoded output image; when
   --  encoding pixels, of the source image buffer; when encoding coefficient
   --  blocks (Jpeglib.Coefficients.Encoding), of the JPEG stream written.
   --  @field Max_Allocation_Bytes Most bytes a decode sets aside for
   --  coefficients and component planes together.
   --  @field Max_MCUs Most MCUs of a decoded frame.
   --  @field Max_Metadata_Callbacks Most calls of the decoder's metadata
   --  callback.
   type Limit_Set is record
      Max_Width : Image_Width := 65_535;
      Max_Height : Image_Height := 65_535;
      Max_Pixels : Pixel_Count := 268_435_456;
      Max_Components : Component_Count := 4;
      Max_Scans : Scan_Number := 4_096;
      Max_Metadata_Segments : Natural := 65_536;
      Max_Metadata_Bytes : Byte_Count := 64 * 1024 * 1024;
      Max_Metadata_Segment_Bytes : Byte_Count := 65_533;
      Max_ICC_Profile_Bytes : Byte_Count := 64 * 1024 * 1024;
      Max_Coefficient_Bytes : Byte_Count := 512 * 1024 * 1024;
      Max_Output_Bytes : Byte_Count := 1024 * 1024 * 1024;
      Max_Allocation_Bytes : Byte_Count := 1024 * 1024 * 1024;
      Max_MCUs : MCU_Count := 2 ** 31 - 1;
      Max_Metadata_Callbacks : Natural := 65_536;
   end record;

   --  The default limits.
   Default_Limits : constant Limit_Set := (others => <>);
end Jpeglib.Limits;
