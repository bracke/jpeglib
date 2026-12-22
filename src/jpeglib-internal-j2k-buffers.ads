with Ada.Finalization;

--  Heap arrays indexed by Int64 that free themselves. Callers check the
--  working-memory limit (Session.Reserve) before allocating.
generic
   type Element is private;
   type Element_Array is array (Int64 range <>) of Element;
package Jpeglib.Internal.J2K.Buffers is
   pragma Preelaborate;

   type Element_Array_Access is access Element_Array;

   type Buffer is new Ada.Finalization.Limited_Controlled with record
      Data : Element_Array_Access := null;
   end record;

   --  Replaces the contents with First .. Last, every element Value.
   procedure Allocate (Object : in out Buffer; First, Last : Int64; Value : Element);

   --  Frees the contents.
   procedure Clear (Object : in out Buffer);

   overriding procedure Finalize (Object : in out Buffer);

end Jpeglib.Internal.J2K.Buffers;
