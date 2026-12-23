with Ada.Finalization;

generic
   type Element is private;
   type Element_Array is array (Natural range <>) of Element;
   Fill : Element;
package Jpeglib.Internal.Heap_Arrays is
   --  @summary
   --  A working array whose length the input chooses (a row of an image, a ring of rows) kept on the heap
   --  for the life of a scope.
   --  @description
   --  Declared as a local, a Holder allocates Data (First .. Last), every element Fill, when it is elaborated
   --  and gives it back when the scope is left, by any path; it is used through a renaming:
   --  Room : Heap.Holder (0, Width - 1); Row : Element_Array renames Room.Data.all. A row of 65535 samples
   --  held on the stack instead would take most of a task's stack, or more than all of it.
   --  @formal Element The type of an element.
   --  @formal Element_Array The array type held.
   --  @formal Fill What every element holds to begin with.

   pragma Preelaborate;

   --  Heap storage of an array, owned by a Holder.
   type Element_Array_Access is access Element_Array;

   --  Owns Data (First .. Last) on the heap for its lifetime.
   --  @field First The first index.
   --  @field Last The last index; below First for an empty array.
   --  @field Data The elements, every one Fill to begin with.
   type Holder (First : Natural; Last : Integer) is new Ada.Finalization.Limited_Controlled with record
      Data : Element_Array_Access := null;
   end record;

   --  Allocates Item.Data and sets every element to Fill.
   --  @param Item The holder being elaborated.
   overriding procedure Initialize (Item : in out Holder);
   --  Gives the elements back; Item.Data becomes null.
   --  @param Item The holder going out of scope.
   overriding procedure Finalize (Item : in out Holder);
end Jpeglib.Internal.Heap_Arrays;
