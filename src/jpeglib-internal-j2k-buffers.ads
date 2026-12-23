with Ada.Finalization;

generic
   type Element is private;
   type Element_Array is array (Int64 range <>) of Element;
package Jpeglib.Internal.J2K.Buffers is
   --  @summary
   --  Heap arrays indexed by Int64 that free themselves.
   --  @description
   --  Callers check the working-memory limit (Session.Reserve) before
   --  allocating.
   --  @formal Element The element type.
   --  @formal Element_Array The array type allocated.

   pragma Preelaborate;

   --  A heap-allocated array.
   type Element_Array_Access is access Element_Array;

   --  An owned heap array, freed by Clear, Allocate and finalization.
   --  @field Data The array; null when empty.
   type Buffer is new Ada.Finalization.Limited_Controlled with record
      Data : Element_Array_Access := null;
   end record;

   --  Replaces the contents with First .. Last, every element Value.
   --  @param Object The buffer; its previous contents are freed.
   --  @param First The first index.
   --  @param Last The last index; below First for an empty array.
   --  @param Value The initial value of every element.
   procedure Allocate (Object : in out Buffer; First, Last : Int64; Value : Element);

   --  Frees the contents.
   --  @param Object The buffer; Data is null afterwards.
   procedure Clear (Object : in out Buffer);

   --  Frees the contents when the buffer goes away.
   --  @param Object The buffer.
   overriding procedure Finalize (Object : in out Buffer);

end Jpeglib.Internal.J2K.Buffers;
