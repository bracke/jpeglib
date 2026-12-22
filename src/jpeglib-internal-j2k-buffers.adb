with Ada.Unchecked_Deallocation;

package body Jpeglib.Internal.J2K.Buffers is

   procedure Free is new Ada.Unchecked_Deallocation (Element_Array, Element_Array_Access);

   procedure Allocate (Object : in out Buffer; First, Last : Int64; Value : Element) is
   begin
      Clear (Object);
      Object.Data := new Element_Array'(First .. Last => Value);
   end Allocate;

   procedure Clear (Object : in out Buffer) is
   begin
      if Object.Data /= null then
         Free (Object.Data);
      end if;
   end Clear;

   overriding procedure Finalize (Object : in out Buffer) is
   begin
      Clear (Object);
   end Finalize;

end Jpeglib.Internal.J2K.Buffers;
