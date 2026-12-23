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
   --  @field Index The probability state (I (CX)).
   --  @field MPS The more probable symbol (MPS (CX)), 0 or 1.
   type Context is record
      Index : State_Index := 0;
      MPS   : Natural range 0 .. 1 := 0;
   end record;

   --  The contexts of one coding pass or region, indexed by context number.
   type Context_Array is array (Natural range <>) of Context;

   --  Resets every context to state Index with MPS 0.
   --  @param Contexts The contexts to reset.
   --  @param Index The initial probability state.
   procedure Reset (Contexts : in out Context_Array; Index : State_Index := 0);

   --  An MQ decoder over one segment of caller data.
   type Decoder is limited private;

   --  Starts decoding Data (First .. Last); Last < First is empty data.
   --  @param Object The decoder, after INITDEC.
   --  @param Data The data; the decoder keeps the access value, so it must outlive the decoder.
   --  @param First Index of the first byte to decode.
   --  @param Last Index of the last byte; clamped to Data'Last, bytes beyond it read as 0xFF.
   procedure Initialize
     (Object : out Decoder;
      Data   : not null Streams.Const_Byte_Array_Access;
      First  : Positive;
      Last   : Natural);

   --  Decodes one binary decision in Item.
   --  @param Object The decoder.
   --  @param Item The decision's context, adapted by the decision.
   --  @param Bit The decoded decision.
   procedure Decode (Object : in out Decoder; Item : in out Context; Bit : out Natural)
   with Post => Bit in 0 .. 1;

   --  Bytes consumed so far (for bounds and the JBIG2 end-of-segment rules).
   --  @param Object The decoder.
   --  @return The index in Data of the current byte (BP).
   function Position (Object : Decoder) return Natural;

private

   --  The decoder registers of ISO/IEC 15444-1 C.3 and T.88 E.3.
   --  @field Data The data being decoded (not owned).
   --  @field Next BP: the index of the current byte.
   --  @field Last Index of the last data byte.
   --  @field C The code register.
   --  @field A The interval register.
   --  @field CT Bits left in C before the next byte is read.
   type Decoder is limited record
      Data  : Streams.Const_Byte_Array_Access;
      Next  : Positive := 1;
      Last  : Natural := 0;
      C     : Interfaces.Unsigned_32 := 0;
      A     : Interfaces.Unsigned_32 := 0;
      CT    : Natural := 0;
   end record;

end Jpeglib.Internal.MQ;
