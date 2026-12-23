with Jpeglib.Results;
with Jpeglib.Streams;

package Jpeglib.Internal.Bytes is
   --  Byte and big-endian 16-bit reads from a source, with failures as values.

   pragma Preelaborate;

   --  The outcome of reading one byte.
   --  @field Outcome Success, or the failure: the source's fatal error,
   --  Source_Unexpected_EOI at end of input or Source_Zero_Progress.
   --  @field Source The source offset the byte was read at.
   --  @field Value The byte read; 0 on failure.
   --  @field End_Of_Input Whether the source reported end of input (only on
   --  failure).
   type Read_Byte_Result is record
      Outcome : Results.Result := Results.Success;
      Source : Source_Offset := 0;
      Value : Byte := 0;
      End_Of_Input : Boolean := False;
   end record;

   --  The outcome of reading a big-endian 16-bit value.
   --  @field Outcome Success, or the failure of the first byte that could not
   --  be read.
   --  @field Source The source offset of the first (high) byte.
   --  @field Value The value read; 0 on failure.
   --  @field End_Of_Input Whether the failed byte read reported end of input.
   type Read_U16_Result is record
      Outcome : Results.Result := Results.Success;
      Source : Source_Offset := 0;
      Value : Natural range 0 .. 65_535 := 0;
      End_Of_Input : Boolean := False;
   end record;

   --  Reads one byte from Input.
   --  @param Input The source; advanced by the byte read.
   --  @return The byte and its offset, or the failure: the source's fatal error,
   --  Source_Unexpected_EOI or Source_Zero_Progress.
   function Read_Byte (Input : in out Streams.Source'Class) return Read_Byte_Result;
   --  The result Read_Byte gives for a one-byte read of a source.
   --  @param Read_Result What the source's Read returned.
   --  @param Start The source's offset before the read.
   --  @param Value The byte read, when one was.
   --  @return The byte, or the read's failure: its fatal error, Source_Unexpected_EOI
   --  or Source_Zero_Progress.
   function Classify_Read
     (Read_Result : Streams.Source_Result;
      Start : Source_Offset;
      Value : Byte) return Read_Byte_Result;
   --  Reads a big-endian 16-bit value (high byte first) from Input.
   --  @param Input The source; advanced by the bytes read.
   --  @return The value, or the failure of the first byte that could not be read.
   function Read_Big_Endian_U16 (Input : in out Streams.Source'Class) return Read_U16_Result;
end Jpeglib.Internal.Bytes;
