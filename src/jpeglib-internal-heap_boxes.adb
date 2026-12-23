with Ada.Unchecked_Deallocation;

package body Jpeglib.Internal.Heap_Boxes is

   procedure Free is new Ada.Unchecked_Deallocation (Element, Element_Access);

   overriding procedure Initialize (Item : in out Holder) is
   begin
      Item.Item := new Element;
   end Initialize;

   overriding procedure Finalize (Item : in out Holder) is
   begin
      Free (Item.Item);
   end Finalize;

end Jpeglib.Internal.Heap_Boxes;
