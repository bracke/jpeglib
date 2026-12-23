with Ada.Finalization;
with Jpeglib.Internal.Decoder_Continuations;

--  @summary
--  The reconstructed samples of a lossless decode, kept on the heap rather than the stack.
--  @description
--  A lossless decode reconstructs every sample of every component before it writes any output: four
--  bytes a sample, 64 MiB for a 4096 by 4096 grey picture, more than a thread's stack holds (8 MiB by
--  default for the main task on Linux). Held here, the samples are allocated zeroed when the holder is
--  elaborated and given back when it goes out of scope, whichever way the scope is left. The decoder
--  checks the size, and charges it against Limits.Limit_Set.Max_Allocation_Bytes, before it declares
--  a holder. The lossless scan writer (Encoder_Lossless_Scans) keeps its two rows of differences, up to
--  1 MiB each at 65535 columns of four components, in holders too. They are not charged to any limit:
--  Max_Allocation_Bytes is a decode limit, the encoder's planes are not charged to one either, and the
--  rows are bounded by the largest width.
package Jpeglib.Internal.Lossless_Heap is
   pragma Preelaborate;

   --  Heap storage of reconstructed samples, owned by a Sample_Holder.
   type Sample_Array_Access is access Internal.Decoder_Continuations.Lossless_Sample_Array;

   --  Bytes one element of a Lossless_Sample_Array occupies.
   Sample_Bytes : constant Byte_Count :=
     Byte_Count (Internal.Decoder_Continuations.Lossless_Sample_Array'Component_Size / 8);

   --  Owns zeroed samples 1 .. Components by 1 .. Count on the heap for its lifetime.
   --  @field Components How many components (the first dimension).
   --  @field Count How many samples each component has room for (the second dimension).
   --  @field Data The samples, all nought to begin with.
   type Sample_Holder (Components : Component_Index; Count : Natural) is
     new Ada.Finalization.Limited_Controlled with record
      Data : Sample_Array_Access := null;
   end record;

   --  Allocates Item.Data and sets every sample to 0.
   --  @param Item The holder being elaborated.
   overriding procedure Initialize (Item : in out Sample_Holder);
   --  Gives the samples back; Item.Data becomes null.
   --  @param Item The holder going out of scope.
   overriding procedure Finalize (Item : in out Sample_Holder);

end Jpeglib.Internal.Lossless_Heap;
