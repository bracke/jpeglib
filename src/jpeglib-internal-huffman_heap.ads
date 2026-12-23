with Ada.Finalization;
with Jpeglib.Internal.Huffman;

--  @summary
--  A scan's compiled Huffman tables, one for each component, kept on the heap
--  rather than the stack.
--  @description
--  A lossless scan holds one compiled table for each of up to four
--  components in its frame. A table's lookup data (about four kilobytes) is
--  itself on the heap (Jpeglib.Internal.Heap_Values), and the array of
--  tables is kept here too, so neither takes room on the caller's stack. Held
--  here, they are allocated when the holder is elaborated and given back
--  when it goes out of scope.
package Jpeglib.Internal.Huffman_Heap is
   pragma Preelaborate;

   --  Compiled Huffman tables, one per component of the scan.
   type Compiled_Array is array (Component_Index range <>) of Jpeglib.Internal.Huffman.Compiled_Huffman;
   --  Heap storage of a Compiled_Array, owned by a Holder.
   type Compiled_Array_Access is access Compiled_Array;

   --  Owns Count compiled tables on the heap for the holder's lifetime.
   --  @field Count How many tables.
   --  @field Data The tables, numbered from one.
   type Holder (Count : Natural) is new Ada.Finalization.Limited_Controlled with record
      Data : Compiled_Array_Access := null;
   end record;

   --  Allocates Data with tables 1 .. Count.
   --  @param Item The holder being elaborated.
   overriding procedure Initialize (Item : in out Holder);
   --  Deallocates Data and sets it to null.
   --  @param Item The holder going out of scope.
   overriding procedure Finalize (Item : in out Holder);

end Jpeglib.Internal.Huffman_Heap;
