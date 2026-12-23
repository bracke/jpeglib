with Ada.Finalization;
with Jpeglib.Streams;

--  @summary
--  A plane of samples kept on the heap rather than the stack.
--  @description
--  A picture's component planes are a byte a sample, eight megabytes each for a 3840 by
--  2160 picture, and several are live at once. Allocated filled with Fill
--  when the holder is elaborated, given back when it goes out of scope.
package Jpeglib.Internal.Plane_Heap is
   pragma Preelaborate;

   --  Owning reference to a holder's samples.
   type Plane_Access is access Jpeglib.Streams.Byte_Array;

   --  A heap plane, allocated on elaboration and freed on finalization.
   --  @field Count How many samples.
   --  @field Fill What every sample holds to begin with.
   --  @field Data The samples, numbered from one.
   type Holder (Count : Natural; Fill : Jpeglib.Byte) is
     new Ada.Finalization.Limited_Controlled with record
      Data : Plane_Access := null;
   end record;

   --  Allocates Item.Count samples, numbered from one, each set to Item.Fill.
   --  @param Item The holder being elaborated.
   overriding procedure Initialize (Item : in out Holder);
   --  Frees the samples; Item.Data becomes null.
   --  @param Item The holder going out of scope.
   overriding procedure Finalize (Item : in out Holder);

end Jpeglib.Internal.Plane_Heap;
