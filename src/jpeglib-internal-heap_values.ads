with Ada.Finalization;

generic
   type Element is private with Preelaborable_Initialization;
package Jpeglib.Internal.Heap_Values is
   --  @summary
   --  A value of a large definite type kept on the heap, with value semantics: assignment copies it.
   --  @description
   --  The decoder's bookkeeping records (a frame header's 255 components, the Huffman tables defined and
   --  compiled, the quantization tables latched for a frame, a progressive frame's approximation state)
   --  are several kilobytes each, and the records that carry them (the header state, a scan's result) are
   --  copied and returned by value. Held directly, every copy and every function result is a frame of stack;
   --  a few nested together overflow a task's stack of 64 KiB. Held in a Value, a record is a pointer on the
   --  stack and its element on the heap: a Value that has never been written holds no element and reads as
   --  a default-initialized Element; Write allocates the element, default-initialized, on first use;
   --  assignment gives the target its own copy (Adjust); finalization gives the element back, on every exit
   --  path, exception or not.
   --  The elements are bounded by their types: fixed-size bookkeeping, not data whose size the input
   --  chooses, so they are not charged to Limits.Limit_Set.Max_Allocation_Bytes. Allocation failure raises
   --  Storage_Error, as running out of stack does; copying in an assignment statement reports it as
   --  Program_Error (RM 7.6.1).
   --  @formal Element The type held; its default initialization is what a Value that has never been written
   --  holds.

   pragma Preelaborate;

   --  Read access to an element.
   type Constant_Access is access constant Element;
   --  Write access to an element.
   type Variable_Access is access all Element;

   --  An Element on the heap, default-initialized until written.
   type Value is private;

   --  The element held, for reading.
   --  @param Item The value.
   --  @return The element; a default-initialized one when Item has never been written.
   function Read (Item : Value) return not null Constant_Access
   with Inline;

   --  The element held, for writing; allocates it, default-initialized, when Item has none yet.
   --  @param Item The value.
   --  @return The element, valid until Item is next assigned or finalized.
   function Write (Item : in out Value) return not null Variable_Access
   with Inline;

   --  Whether two values hold equal elements.
   --  @param Left The first value.
   --  @param Right The second value.
   --  @return Read (Left).all = Read (Right).all.
   overriding function "=" (Left, Right : Value) return Boolean;

private
   --  Heap storage of an element, owned by one Value.
   type Element_Access is access Element;

   --  Owns Data, or nothing while it reads as a default-initialized element.
   --  @field Data The element on the heap; null for a default-initialized one.
   type Value is new Ada.Finalization.Controlled with record
      Data : Element_Access := null;
   end record;

   --  Gives the target of an assignment its own copy of the element.
   --  @param Item The target, holding the source's pointer.
   overriding procedure Adjust (Item : in out Value);
   --  Gives the element back; Item.Data becomes null.
   --  @param Item The value going out of scope or being overwritten.
   overriding procedure Finalize (Item : in out Value);
end Jpeglib.Internal.Heap_Values;
