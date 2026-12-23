with Ada.Unchecked_Deallocation;

package body Jpeglib.Internal.Heap_Arrays is

   procedure Free is new Ada.Unchecked_Deallocation (Element_Array, Element_Array_Access);

   overriding procedure Initialize (Item : in out Holder) is
   begin
      Item.Data := new Element_Array (Item.First .. Item.Last);
      for Value of Item.Data.all loop
         Value := Fill;
      end loop;
   end Initialize;

   overriding procedure Finalize (Item : in out Holder) is
   begin
      Free (Item.Data);
   end Finalize;

end Jpeglib.Internal.Heap_Arrays;
