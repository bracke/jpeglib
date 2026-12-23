with Ada.Finalization;

generic
   type Element is limited private;
package Jpeglib.Internal.Heap_Boxes is
   --  @summary
   --  A working record of a large definite type kept on the heap for the life of a scope.
   --  @description
   --  Declared as a local, a Holder allocates its element, default-initialized, when it is elaborated and
   --  gives it back when the scope is left, by any path; the element is used through a renaming:
   --  Box : Boxes.Holder; Item : Element renames Box.Item.all. It keeps a record of several kilobytes off a
   --  task's stack. The elements are fixed-size bookkeeping and working records, not data whose size the
   --  input chooses, so they are not charged to Limits.Limit_Set.Max_Allocation_Bytes; allocation failure
   --  raises Storage_Error, as running out of stack does.
   --  @formal Element The type held; its default initialization is the element's initial value.

   pragma Preelaborate;

   --  Heap storage of an element, owned by a Holder.
   type Element_Access is access Element;

   --  Owns one default-initialized Element on the heap for its lifetime.
   --  @field Item The element; never null between elaboration and finalization.
   type Holder is new Ada.Finalization.Limited_Controlled with record
      Item : Element_Access := null;
   end record;

   --  Allocates Item.Item.
   --  @param Item The holder being elaborated.
   overriding procedure Initialize (Item : in out Holder);
   --  Gives the element back; Item.Item becomes null.
   --  @param Item The holder going out of scope.
   overriding procedure Finalize (Item : in out Holder);
end Jpeglib.Internal.Heap_Boxes;
