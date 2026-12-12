with Jpeglib.Internal.Frames;
with Jpeglib.Streams;

--  Component upsampling: a decoded component plane to the picture's rows.
--  The fancy method is libjpeg's default (jdsample.c): a triangle filter for
--  a component sampled at half the picture's horizontal rate (h2v1), at
--  half both rates (h2v2) or at half the vertical rate (h1v2), each output
--  sample 3/4 of the nearer input sample and 1/4 of the further one. Any
--  other ratio, and the replicate method, repeat each sample.
package Jpeglib.Internal.Upsampling is
   pragma Preelaborate;

   type Method is (Fancy, Replicate);

   --  The filter a component's rows are upsampled with.
   type Kernel is (Copy, Fancy_H2V1, Fancy_H2V2, Fancy_H1V2, Replicate_Samples);

   --  How one component's plane maps onto the picture.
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
