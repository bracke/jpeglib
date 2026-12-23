with Jpeglib.Internal.Frames;
with Jpeglib.Streams;

--  @summary
--  Component upsampling: a decoded component plane to the picture's rows.
--  @description
--  The fancy method is libjpeg's default (jdsample.c): a triangle filter for
--  a component sampled at half the picture's horizontal rate (h2v1), at
--  half both rates (h2v2) or at half the vertical rate (h1v2), each output
--  sample 3/4 of the nearer input sample and 1/4 of the further one. Any
--  other ratio, and the replicate method, repeat each sample.
package Jpeglib.Internal.Upsampling is
   pragma Preelaborate;

   --  The upsampling method a caller asks for.
   --  @enum Fancy libjpeg's triangle filter where the ratio allows it, replication otherwise.
   --  @enum Replicate Repeat each sample.
   type Method is (Fancy, Replicate);

   --  The filter a component's rows are upsampled with.
   --  @enum Copy The component is sampled at the picture's rate; samples are copied.
   --  @enum Fancy_H2V1 Triangle filter across, for a component at half the horizontal rate.
   --  @enum Fancy_H2V2 Triangle filter across and down, for a component at half both rates.
   --  @enum Fancy_H1V2 Triangle filter down, for a component at half the vertical rate.
   --  @enum Replicate_Samples Each sample is repeated to cover the picture positions it maps to.
   type Kernel is (Copy, Fancy_H2V1, Fancy_H2V2, Fancy_H1V2, Replicate_Samples);

   --  How one component's plane maps onto the picture.
   --  @field Plane_Width Samples in a plane row (at least 1).
   --  @field Plane_Height Rows in the plane (at least 1).
   --  @field Horizontal_Sampling The component's horizontal sampling factor.
   --  @field Vertical_Sampling The component's vertical sampling factor.
   --  @field Maximum_Horizontal The largest horizontal sampling factor of the frame.
   --  @field Maximum_Vertical The largest vertical sampling factor of the frame.
   --  @field Filter The filter Upsample_Row applies.
   type Component_Geometry is record
      Plane_Width : Positive := 1;
      Plane_Height : Positive := 1;
      Horizontal_Sampling : Positive := 1;
      Vertical_Sampling : Positive := 1;
      Maximum_Horizontal : Positive := 1;
      Maximum_Vertical : Positive := 1;
      Filter : Kernel := Copy;
   end record;

   --  The geometry and filter of a frame component.
   --  @param Frame The frame.
   --  @param Component The component, 1-based.
   --  @param Requested The method the caller asked for.
   --  @return The component's geometry.
   function Geometry
     (Frame : Frames.Frame;
      Component : Component_Index;
      Requested : Method) return Component_Geometry;

   --  Upsample the component samples for one picture row.
   --  @param Item The component's geometry.
   --  @param Plane The component plane, Plane_Width samples a row.
   --  @param Image_Row The picture row, 0-based.
   --  @param Output The picture row's samples, one for each picture column.
   procedure Upsample_Row
     (Item : Component_Geometry;
      Plane : Streams.Byte_Array;
      Image_Row : Natural;
      Output : out Streams.Byte_Array)
   with Pre => Plane'Length >= Item.Plane_Width * Item.Plane_Height and then Output'Length > 0;
end Jpeglib.Internal.Upsampling;
