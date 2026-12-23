with Ada.Unchecked_Deallocation;

package body Jpeglib.Internal.Heap_Values is

   procedure Free is new Ada.Unchecked_Deallocation (Element, Element_Access);

   --  What a Value that has never been written reads as; never written itself.
   Default_Element : aliased Element;

   function Read (Item : Value) return not null Constant_Access is
   begin
      if Item.Data = null then
         return Default_Element'Access;
      end if;
      return Constant_Access (Item.Data);
   end Read;

   function Write (Item : in out Value) return not null Variable_Access is
   begin
      if Item.Data = null then
         Item.Data := new Element;
      end if;
      return Variable_Access (Item.Data);
   end Write;

   overriding function "=" (Left, Right : Value) return Boolean is
   begin
      return Left.Data = Right.Data or else Read (Left).all = Read (Right).all;
   end "=";

   overriding procedure Adjust (Item : in out Value) is
   begin
      if Item.Data /= null then
         Item.Data := new Element'(Item.Data.all);
      end if;
   end Adjust;

   overriding procedure Finalize (Item : in out Value) is
   begin
      Free (Item.Data);
   end Finalize;

end Jpeglib.Internal.Heap_Values;
