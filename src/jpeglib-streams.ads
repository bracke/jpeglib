with Jpeglib.Errors;

--  @summary
--  Byte arrays, the byte source and destination interfaces, and their in-memory implementations.
--  @description
--  Decoders read through a Source and encoders write through a Destination
--  that the caller implements or takes from this package. Errors are
--  returned in the results, never raised.
package Jpeglib.Streams is
   pragma Preelaborate;

   --  A sequence of bytes.
   type Byte_Array is array (Positive range <>) of Byte;
   --  A reference to caller-owned, writable bytes.
   type Byte_Array_Access is access all Byte_Array;
   --  A reference to caller-owned, read-only bytes.
   type Const_Byte_Array_Access is access constant Byte_Array;

   --  The outcome of a source read or skip.
   --  @field Result No_Error, or why the operation failed.
   --  @field Count The number of bytes read or skipped.
   --  @field End_Of_Input True when the source had no more bytes to give.
   type Source_Result is record
      Result : Errors.Error := Errors.Make (Errors.No_Error);
      Count : Byte_Count := 0;
      End_Of_Input : Boolean := False;
   end record;

   --  The outcome of a destination write.
   --  @field Result No_Error, or why the write failed.
   --  @field Count The number of bytes written.
   type Destination_Result is record
      Result : Errors.Error := Errors.Make (Errors.No_Error);
      Count : Byte_Count := 0;
   end record;

   --  A sequential source of input bytes.
   type Source is limited interface;
   --  Read the next bytes into the start of Buffer.
   --  @param Object The source.
   --  @param Buffer Receives up to Buffer'Length bytes.
   --  @return The count of bytes read (0 with End_Of_Input at the end), or an error.
   function Read (Object : in out Source; Buffer : out Byte_Array) return Source_Result is abstract;
   --  The position of the next byte.
   --  @param Object The source.
   --  @return The number of bytes read or skipped so far.
   function Offset (Object : Source) return Source_Offset is abstract;
   --  Advance past input bytes without returning them.
   --  @param Object The source.
   --  @param Count The number of bytes to skip.
   --  @return The count of bytes skipped (0 with End_Of_Input at the end), or an error.
   function Skip (Object : in out Source; Count : Byte_Count) return Source_Result is abstract;

   --  A sequential sink for output bytes.
   type Destination is limited interface;
   --  Append Buffer to the output.
   --  @param Object The destination.
   --  @param Buffer The bytes to write.
   --  @return The count of bytes written, or an error.
   function Write (Object : in out Destination; Buffer : Byte_Array) return Destination_Result is abstract;
   --  The position of the next byte.
   --  @param Object The destination.
   --  @return The number of bytes written so far.
   function Offset (Object : Destination) return Destination_Offset is abstract;
   --  Push any buffered output to its final place.
   --  @param Object The destination.
   --  @return No_Error, or why flushing failed.
   function Flush (Object : in out Destination) return Errors.Error is abstract;

   --  A Source that reads caller-owned bytes in memory.
   type Memory_Source is limited new Source with private;
   --  Start reading Storage from its first byte.
   --  @param Object The source.
   --  @param Storage The bytes; referenced, not copied, so they must outlive the source's use.
   procedure Open (Object : in out Memory_Source; Storage : not null Const_Byte_Array_Access);
   --  Copy the next bytes of the storage into the start of Buffer.
   --  @param Object The source.
   --  @param Buffer Receives as many bytes as fit and remain.
   --  @return The count copied, with End_Of_Input when it is 0; Source_Read_Failed before Open.
   overriding function Read (Object : in out Memory_Source; Buffer : out Byte_Array) return Source_Result;
   --  The position of the next byte.
   --  @param Object The source.
   --  @return Bytes read or skipped since Open.
   overriding function Offset (Object : Memory_Source) return Source_Offset;
   --  Advance past bytes of the storage.
   --  @param Object The source.
   --  @param Count The number of bytes to skip; at most the remaining bytes are skipped.
   --  @return The count skipped, with End_Of_Input when it is 0; Source_Read_Failed before Open.
   overriding function Skip (Object : in out Memory_Source; Count : Byte_Count) return Source_Result;
   --  Copy the bytes the next Read would return into the start of Buffer,
   --  as many as fit and remain, without consuming them.
   --  @param Object The source.
   --  @param Buffer Where the bytes go.
   --  @param Count How many bytes were copied; 0 at the end of the storage.
   procedure Peek (Object : Memory_Source; Buffer : out Byte_Array; Count : out Natural);
   --  Pass over bytes that Peek has shown, as Skip does but without a result record: entropy decoding does this
   --  for every few bytes of a scan.
   --  @param Object The source; its storage must hold Count more bytes.
   --  @param Count The bytes to pass over.
   procedure Advance (Object : in out Memory_Source; Count : Natural);

   --  A Destination that writes into a caller-owned buffer of fixed size.
   type Fixed_Buffer_Destination is limited new Destination with private;
   --  Start writing at the first byte of Storage.
   --  @param Object The destination.
   --  @param Storage The buffer; referenced, so it must outlive the destination's use.
   procedure Open (Object : in out Fixed_Buffer_Destination; Storage : not null Byte_Array_Access);
   --  Copy Buffer into the storage after the bytes already written.
   --  @param Object The destination.
   --  @param Buffer The bytes to write.
   --  @return The count copied; Output_Limit_Exceeded when not all fit (the prefix that fits is
   --  written), Destination_Write_Failed before Open.
   overriding function Write
     (Object : in out Fixed_Buffer_Destination; Buffer : Byte_Array) return Destination_Result;
   --  The position of the next byte.
   --  @param Object The destination.
   --  @return Bytes written since Open.
   overriding function Offset (Object : Fixed_Buffer_Destination) return Destination_Offset;
   --  Do nothing: the bytes are already in the storage.
   --  @param Object The destination.
   --  @return No_Error.
   overriding function Flush (Object : in out Fixed_Buffer_Destination) return Errors.Error;

private
   --  A Source that reads caller-owned bytes in memory.
   --  @field Storage The bytes given to Open; null before Open.
   --  @field Position Bytes consumed so far.
   type Memory_Source is limited new Source with record
      Storage : Const_Byte_Array_Access := null;
      Position : Natural := 0;
   end record;

   --  A Destination that writes into a caller-owned buffer of fixed size.
   --  @field Storage The buffer given to Open; null before Open.
   --  @field Position Bytes written so far.
   type Fixed_Buffer_Destination is limited new Destination with record
      Storage : Byte_Array_Access := null;
      Position : Natural := 0;
   end record;
end Jpeglib.Streams;
