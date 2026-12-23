with Jpeglib.Coefficients;
with Jpeglib.Images;
with Jpeglib.Internal.Quantization;
with Jpeglib.Results;
with Jpeglib.Streams;

package Jpeglib.Internal.Image_Blocks is
   --  Encoder support: conversion of an image into 8-bit component planes,
   --  chroma subsampling, and the forward DCT and quantization of planes into
   --  coefficient blocks.

   pragma Preelaborate;

   --  The outcome of encoding blocks.
   --  @field Outcome Success, or the failure.
   --  @field Blocks_Encoded Blocks written to the start of Blocks; 0 on failure.
   type Image_Block_Result is record
      Outcome : Results.Result := Results.Success;
      Blocks_Encoded : Block_Count := 0;
   end record;

   --  The outcome of filling or subsampling planes.
   --  @field Outcome Success, or the failure.
   --  @field Samples_Written Samples written, 0 on failure: one plane's for
   --  Fill_YCbCr_Planes and Downsample_Plane, both planes' for
   --  Fill_Gray_Alpha_Planes and Subsample_Chroma_Planes.
   type Plane_Result is record
      Outcome : Results.Result := Results.Success;
      Samples_Written : Byte_Count := 0;
   end record;

   --  How the chroma planes are subsampled relative to luma.
   --  @field Chroma_Horizontal_Factor Luma columns per chroma column.
   --  @field Chroma_Vertical_Factor Luma rows per chroma row.
   type Subsampling_Layout is record
      Chroma_Horizontal_Factor : Positive range 1 .. 4 := 1;
      Chroma_Vertical_Factor : Positive range 1 .. 4 := 1;
   end record;

   --  4:4:4, no chroma subsampling.
   Subsampling_444 : constant Subsampling_Layout :=
     (Chroma_Horizontal_Factor => 1, Chroma_Vertical_Factor => 1);
   --  4:2:2, chroma halved horizontally.
   Subsampling_422 : constant Subsampling_Layout :=
     (Chroma_Horizontal_Factor => 2, Chroma_Vertical_Factor => 1);
   --  4:2:0, chroma halved horizontally and vertically.
   Subsampling_420 : constant Subsampling_Layout :=
     (Chroma_Horizontal_Factor => 2, Chroma_Vertical_Factor => 2);
   --  4:1:1, chroma quartered horizontally.
   Subsampling_411 : constant Subsampling_Layout :=
     (Chroma_Horizontal_Factor => 4, Chroma_Vertical_Factor => 1);

   --  The 8 x 8 blocks covering an image, without padding to MCUs.
   --  @param Descriptor The image.
   --  @return ceil (Width / 8) * ceil (Height / 8).
   function Required_Block_Count (Descriptor : Images.Image_Descriptor) return Block_Count;

   --  The 8 x 8 blocks covering a Width x Height plane.
   --  @param Width Columns of the plane.
   --  @param Height Rows of the plane.
   --  @return ceil (Width / 8) * ceil (Height / 8).
   function Required_Plane_Block_Count
     (Width : Image_Width;
      Height : Image_Height) return Block_Count;

   --  The width of a chroma plane.
   --  @param Width The luma (image) width.
   --  @param Layout The subsampling.
   --  @return ceil (Width / Layout.Chroma_Horizontal_Factor).
   function Chroma_Width
     (Width : Image_Width;
      Layout : Subsampling_Layout) return Image_Width;

   --  The height of a chroma plane.
   --  @param Height The luma (image) height.
   --  @param Layout The subsampling.
   --  @return ceil (Height / Layout.Chroma_Vertical_Factor).
   function Chroma_Height
     (Height : Image_Height;
      Layout : Subsampling_Layout) return Image_Height;

   --  Which forward transform encodes each block.
   --  @enum DC_Only Only the DC coefficient is computed; every AC coefficient is zero.
   --  @enum Full_Forward The full forward DCT and quantization.
   type Transform_Mode is (DC_Only, Full_Forward);

   --  Transforms and quantizes a Gray_8 image block by block, in row-major block
   --  order; edge blocks repeat the last column and row.
   --  @param Input The image; anything but a valid Gray_8 image fails with
   --  Frame_Invalid_Definition.
   --  @param Table The quantization table.
   --  @param Blocks Storage for the blocks, from Blocks'First; fewer than
   --  Required_Block_Count elements fail with Output_Limit_Exceeded.
   --  @param Mode The transform applied.
   --  @return The blocks encoded, or the failure.
   function Encode_Gray_Blocks
     (Input : Images.Image_View;
      Table : Quantization.Quantization_Table;
      Blocks : in out Jpeglib.Coefficients.DCT_Block_Array;
      Mode : Transform_Mode := Full_Forward) return Image_Block_Result;

   --  Encode_Gray_Blocks with Mode DC_Only.
   --  @param Input The Gray_8 image.
   --  @param Table The quantization table; only its DC entry is used.
   --  @param Blocks Storage for the blocks, from Blocks'First.
   --  @return The blocks encoded, or the failure.
   function Encode_Gray_DC_Blocks
     (Input : Images.Image_View;
      Table : Quantization.Quantization_Table;
      Blocks : in out Jpeglib.Coefficients.DCT_Block_Array) return Image_Block_Result;

   --  Transforms and quantizes an 8-bit plane block by block, in row-major
   --  block order; edge blocks repeat the last column and row.
   --  @param Plane The samples, Width per row, from Plane'First; a shorter plane
   --  fails with Output_Limit_Exceeded.
   --  @param Width Columns of the plane.
   --  @param Height Rows of the plane.
   --  @param Table The quantization table.
   --  @param Blocks Storage for the blocks, from Blocks'First; fewer than
   --  Required_Plane_Block_Count elements fail with Output_Limit_Exceeded.
   --  @param Mode The transform applied.
   --  @return The blocks encoded, or the failure.
   function Encode_Plane_Blocks
     (Plane : Streams.Byte_Array;
      Width : Image_Width;
      Height : Image_Height;
      Table : Quantization.Quantization_Table;
      Blocks : in out Jpeglib.Coefficients.DCT_Block_Array;
      Mode : Transform_Mode := Full_Forward) return Image_Block_Result;

   --  Converts an RGB_24, BGR_24, RGBA_32 or BGRA_32 image to full-size Y, Cb
   --  and Cr planes, Width samples per row.
   --  @param Input The image; an invalid one fails with Frame_Invalid_Definition.
   --  @param Y_Plane Storage for the luma plane, from Y_Plane'First.
   --  @param Cb_Plane Storage for the blue-difference plane, from Cb_Plane'First.
   --  @param Cr_Plane Storage for the red-difference plane, from Cr_Plane'First.
   --  @return The samples of one plane, or the failure; a plane shorter than
   --  Width * Height fails with Output_Limit_Exceeded.
   function Fill_YCbCr_Planes
     (Input : Images.Image_View;
      Y_Plane : in out Streams.Byte_Array;
      Cb_Plane : in out Streams.Byte_Array;
      Cr_Plane : in out Streams.Byte_Array) return Plane_Result;

   --  Splits a Gray_Alpha_16 image into a gray and an alpha plane, Width
   --  samples per row.
   --  @param Input The image; anything but a valid Gray_Alpha_16 image fails
   --  with Frame_Invalid_Definition.
   --  @param Gray_Plane Storage for the gray samples, from Gray_Plane'First.
   --  @param Alpha_Plane Storage for the alpha samples, from Alpha_Plane'First.
   --  @return The samples of both planes, or the failure; a plane shorter than
   --  Width * Height fails with Output_Limit_Exceeded.
   function Fill_Gray_Alpha_Planes
     (Input : Images.Image_View;
      Gray_Plane : in out Streams.Byte_Array;
      Alpha_Plane : in out Streams.Byte_Array) return Plane_Result;

   --  Downsamples a plane: each target sample is the rounded mean of the
   --  source samples in its Horizontal_Factor x Vertical_Factor box (the part
   --  inside the plane).
   --  @param Source The source samples, Source_Width per row.
   --  @param Source_Width Columns of the source.
   --  @param Source_Height Rows of the source.
   --  @param Horizontal_Factor Source columns per target column.
   --  @param Vertical_Factor Source rows per target row.
   --  @param Target Storage for the ceil (Source_Width / Horizontal_Factor) x
   --  ceil (Source_Height / Vertical_Factor) target, from Target'First.
   --  @return The target samples, or Output_Limit_Exceeded when Source or Target
   --  is too short.
   function Downsample_Plane
     (Source : Streams.Byte_Array;
      Source_Width : Image_Width;
      Source_Height : Image_Height;
      Horizontal_Factor : Positive;
      Vertical_Factor : Positive;
      Target : in out Streams.Byte_Array) return Plane_Result
     with Pre => Horizontal_Factor <= 4 and then Vertical_Factor <= 4;

   --  Downsamples the Cb and Cr planes with Downsample_Plane by Layout's factors.
   --  @param Cb_Source The full-size Cb plane.
   --  @param Cr_Source The full-size Cr plane.
   --  @param Source_Width Columns of the full-size planes.
   --  @param Source_Height Rows of the full-size planes.
   --  @param Layout The subsampling.
   --  @param Cb_Target Storage for the subsampled Cb plane.
   --  @param Cr_Target Storage for the subsampled Cr plane.
   --  @return The samples of both targets, or the first failure.
   function Subsample_Chroma_Planes
     (Cb_Source : Streams.Byte_Array;
      Cr_Source : Streams.Byte_Array;
      Source_Width : Image_Width;
      Source_Height : Image_Height;
      Layout : Subsampling_Layout;
      Cb_Target : in out Streams.Byte_Array;
      Cr_Target : in out Streams.Byte_Array) return Plane_Result;
end Jpeglib.Internal.Image_Blocks;
