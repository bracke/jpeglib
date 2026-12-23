with Ada.Unchecked_Deallocation;

package body Jpeglib.Internal.Lossless_Heap is

   procedure Free is new Ada.Unchecked_Deallocation
     (Internal.Decoder_Continuations.Lossless_Sample_Array, Sample_Array_Access);

   overriding procedure Initialize (Item : in out Sample_Holder) is
   begin
      --  Allocated and then cleared a sample at a time: an aggregate for the whole may be built on the
      --  stack first, which is what this avoids.
      Item.Data := new Internal.Decoder_Continuations.Lossless_Sample_Array (1 .. Item.Components, 1 .. Item.Count);
      for Sample of Item.Data.all loop
         Sample := 0;
      end loop;
   end Initialize;

   overriding procedure Finalize (Item : in out Sample_Holder) is
   begin
      Free (Item.Data);
   end Finalize;

end Jpeglib.Internal.Lossless_Heap;
