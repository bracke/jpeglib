with Interfaces;
with Jpeglib.Streams;

--  The MQ arithmetic decoder shared by JPEG 2000 (ISO/IEC 15444-1 Annex C)
--  and JBIG2 (ITU-T T.88 Annex E), which define the same coder: the
--  47-state probability table, INITDEC, BYTEIN with the 0xFF stuffing rule,
--  DECODE and RENORMD. Reading past the end of the data supplies 0xFF bytes,
--  as both standards require of a terminated segment.
package Jpeglib.Internal.MQ is
   pragma Preelaborate;

   --  A probability state index (Qe table row).
   subtype State_Index is Natural range 0 .. 46;

   --  One adaptive context: its state and its more probable symbol.
   type Context is record
      Index : State_Index := 0;
      MPS   : Natural range 0 .. 1 := 0;
   end record;

   type Context_Array is array (Natural range <>) of Context;

   --  Resets every context to state Index with MPS 0.
   procedure Reset (Contexts : in out Context_Array; Index : State_Index := 0);

   type Decoder is limited private;

   --  Starts decoding Data (First .. Last); Last < First is empty data.
   procedure Initialize
     (Object : out Decoder;
      Data   : not null Streams.Const_Byte_Array_Access;
      First  : Positive;
      Last   : Natural);

   --  Decodes one binary decision in Item.
   procedure Decode (Object : in out Decoder; Item : in out Context; Bit : out Natural)
   with Post => Bit in 0 .. 1;

   --  Bytes consumed so far (for bounds and the JBIG2 end-of-segment rules).
   function Position (Object : Decoder) return Natural;

private

   type Decoder is limited record
      Data  : Streams.Const_Byte_Array_Access;
      Next  : Positive := 1;      --  BP: the current byte
      Last  : Natural := 0;
      C     : Interfaces.Unsigned_32 := 0;
      A     : Interfaces.Unsigned_32 := 0;
      CT    : Natural := 0;
   end record;

end Jpeglib.Internal.MQ;
