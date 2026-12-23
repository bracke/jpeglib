with Ada.Containers.Vectors;
with Ada.Finalization;
with Jpeglib.Errors;
with Jpeglib.JBIG2;
with Jpeglib.Streams;

package Jpeglib.Internal.JBIG2_Support is
   --  @summary
   --  The state every JBIG2 decoding procedure shares.
   --  @description
   --  The limits and the cancellation callback, the first error, the budgets of
   --  working memory and pixel operations, the store that owns every bitmap, and
   --  the bitmap and byte reading primitives.
   --
   --  A procedure that meets malformed, unsupported or over-limit input calls
   --  Fail, which records the error in the session and raises Decode_Failure;
   --  the public entry points catch it and return the recorded error. Every
   --  allocation goes through the session, so finalising it frees everything a
   --  failed decode left behind.

   --  Raised by Fail once the error is recorded in the session.
   Decode_Failure : exception;

   --  One pixel: 1 is black (foreground), 0 white.
   subtype Bit is Natural range 0 .. 1;

   --  The widest or tallest bitmap any decode handles, whatever the limits:
   --  coordinates and offsets then stay well inside Integer.
   Max_Dimension : constant := 2 ** 30 - 1;

   --  The combination operators of T.88 4.3 in the order of their codes.
   --  @enum Op_Or Code 0: old or new.
   --  @enum Op_And Code 1: old and new.
   --  @enum Op_Xor Code 2: old xor new.
   --  @enum Op_Xnor Code 3: not (old xor new).
   --  @enum Op_Replace Code 4: the new pixel.
   type Combination_Operator is (Op_Or, Op_And, Op_Xor, Op_Xnor, Op_Replace);

   --  A bitmap: Height rows of Stride bytes, most significant bit first, owned
   --  by a session. An empty bitmap (Width or Height 0) has no storage.
   --  @field Width Pixels per row.
   --  @field Height Number of rows.
   --  @field Stride Bytes per row: ceil (Width / 8).
   --  @field Slot The storage's index in the session's store; 0 for an empty bitmap.
   --  @field Data The rows, indexed from 1; null for an empty bitmap. Padding bits are 0 after Fill.
   type Bitmap is record
      Width  : Natural := 0;
      Height : Natural := 0;
      Stride : Natural := 0;
      Slot   : Natural := 0;
      Data   : Streams.Byte_Array_Access := null;
   end record;

   --  Vectors of bitmaps, such as the symbols of a dictionary or the patterns of a pattern dictionary.
   package Bitmap_Vectors is new Ada.Containers.Vectors (Natural, Bitmap);

   --  The state of one decode; finalising it frees every bitmap and input copy it allocated.
   type Session is limited private;

   --  Starts a session with the caller's options.
   --  @param S The session; its error is cleared and its counters reset.
   --  @param Opts The limits and the cancellation callback.
   procedure Start (S : in out Session; Opts : JBIG2.Options);

   --  The options the session was started with.
   --  @param S The session.
   --  @return The options given to Start.
   function Options_Of (S : Session) return JBIG2.Options;

   --  The error a failed decode recorded.
   --  @param S The session.
   --  @return The first error recorded; No_Error if none was.
   function Error_Of (S : Session) return Errors.Error;

   --  Records the error and raises Decode_Failure.
   --  Only the first error of a session is kept.
   --  @param S The session.
   --  @param Code The error code.
   --  @param Identifier The identifier's suffix; the error's identifier is "jbig2." & Identifier, truncated to
   --  96 characters.
   --  @param Detail A value stored in the error's context, such as the offending count.
   procedure Fail
     (S          : in out Session;
      Code       : Errors.Error_Code;
      Identifier : String;
      Detail     : Long_Long_Integer := 0)
   with No_Return;

   --  Records an error caught outside Fail (a check that should not fail).
   --  The code is Internal_Invariant_Failed; nothing is recorded if an error already is. Does not raise.
   --  @param S The session.
   --  @param Identifier The identifier's suffix, as for Fail.
   procedure Record_Internal (S : in out Session; Identifier : String);

   --  Asks Options.Continue whether to go on; fails with Operation_Cancelled.
   --  @param S The session; its decision count restarts at 0.
   procedure Poll (S : in out Session);

   --  Counts one entropy decision (an arithmetic decision, Huffman or MMR
   --  code), polling every 2,048.
   --  @param S The session.
   procedure Tick (S : in out Session) with Inline;

   --  Charges Count pixel operations against Max_Pixel_Operations.
   --  Fails with Output_Limit_Exceeded when the total would exceed the limit.
   --  @param S The session.
   --  @param Count The number of operations.
   procedure Charge (S : in out Session; Count : Long_Long_Integer);

   --  Reserves working memory against Max_Working_Bytes.
   --  Fails with Output_Limit_Exceeded when Bytes is negative or the total would exceed the limit.
   --  @param S The session.
   --  @param Bytes The number of bytes.
   procedure Reserve (S : in out Session; Bytes : Long_Long_Integer);
   --  Returns working memory reserved earlier; the total never drops below 0.
   --  @param S The session.
   --  @param Bytes The number of bytes.
   procedure Unreserve (S : in out Session; Bytes : Long_Long_Integer);

   --  Counts Count more symbols against Max_Symbols (all dictionaries).
   --  Fails with Metadata_Limit_Exceeded when the total would exceed the limit.
   --  @param S The session.
   --  @param Count The number of new symbols.
   procedure Count_Symbols (S : in out Session; Count : Long_Long_Integer);

   --  Requires Width x Height to be within Max_Region_Pixels.
   --  Fails with Frame_Invalid_Definition for a negative size and with Pixel_Count_Exceeded for a dimension
   --  above Max_Dimension or too many pixels.
   --  @param S The session.
   --  @param Width The region width.
   --  @param Height The region height.
   --  @param What The identifier prefix of a size failure (What & ".size").
   procedure Check_Region (S : in out Session; Width, Height : Long_Long_Integer; What : String);

   --  A new bitmap filled with Value; Width x Height is checked against
   --  Max_Region_Pixels and its bytes against Max_Working_Bytes first.
   --  @param S The session, which owns the storage.
   --  @param Width Pixels per row.
   --  @param Height Number of rows.
   --  @param Value The initial value of every pixel.
   --  @return The bitmap; empty (without storage) when Width or Height is 0.
   function New_Bitmap
     (S      : in out Session;
      Width  : Long_Long_Integer;
      Height : Long_Long_Integer;
      Value  : Bit := 0) return Bitmap;

   --  Like New_Bitmap, but the page's size is checked against
   --  Max_Page_Pixels instead.
   --  @param S The session, which owns the storage.
   --  @param Width Pixels per row.
   --  @param Height Number of rows.
   --  @param Value The initial value of every pixel (the page's default pixel).
   --  @return The page bitmap; empty when Width or Height is 0.
   function New_Page (S : in out Session; Width, Height : Long_Long_Integer; Value : Bit) return Bitmap;

   --  Frees a bitmap's storage; B becomes empty.
   --  Its bytes are returned to the working memory budget.
   --  @param S The session that allocated the bitmap.
   --  @param B The bitmap.
   procedure Release (S : in out Session; B : in out Bitmap);

   --  The pixel at (X, Y); 0 outside the bitmap.
   --  @param B The bitmap.
   --  @param X The column, 0 at the left.
   --  @param Y The row, 0 at the top.
   --  @return The pixel.
   function Get (B : Bitmap; X, Y : Integer) return Bit with Inline;

   --  Sets the pixel at (X, Y), which must lie in the bitmap.
   --  @param B The bitmap; its storage is written through the access value.
   --  @param X The column, 0 at the left.
   --  @param Y The row, 0 at the top.
   --  @param Value The new pixel.
   procedure Set (B : Bitmap; X, Y : Natural; Value : Bit) with Inline;

   --  Sets every pixel (and the padding bits to 0).
   --  @param B The bitmap; nothing happens when it is empty.
   --  @param Value The new value of every pixel.
   procedure Fill (B : Bitmap; Value : Bit);

   --  Combines Src into Dst with Src's top left pixel at (X, Y) of Dst; the
   --  part of Src outside Dst is ignored.
   --  The pixels combined are charged as pixel operations.
   --  @param S The session.
   --  @param Dst The bitmap written.
   --  @param Src The bitmap combined into Dst.
   --  @param X The column of Dst where Src's left column goes; may be negative.
   --  @param Y The row of Dst where Src's top row goes; may be negative.
   --  @param Op How each Src pixel combines with the Dst pixel.
   procedure Compose
     (S   : in out Session;
      Dst : Bitmap;
      Src : Bitmap;
      X   : Long_Long_Integer;
      Y   : Long_Long_Integer;
      Op  : Combination_Operator);

   --  A new Width x Height bitmap holding Src's pixels from (X, Y) on, 0
   --  where that lies outside Src.
   --  @param S The session, which owns the new bitmap.
   --  @param Src The bitmap read.
   --  @param X The column of Src that becomes column 0; may be negative.
   --  @param Y The row of Src that becomes row 0; may be negative.
   --  @param Width Pixels per row of the result.
   --  @param Height Rows of the result.
   --  @return The new bitmap.
   function Extract
     (S      : in out Session;
      Src    : Bitmap;
      X      : Long_Long_Integer;
      Y      : Long_Long_Integer;
      Width  : Long_Long_Integer;
      Height : Long_Long_Integer) return Bitmap;

   --  A copy of Src's data, owned by the session, so that the MQ decoder can
   --  read it through an access value.
   --  @param S The session; the copy's bytes are reserved as working memory.
   --  @param Src The data.
   --  @return The copy, indexed 1 .. Src'Length + 1, with a 0 byte appended so that it is never empty.
   function Copy_Input (S : in out Session; Src : Streams.Byte_Array) return Streams.Const_Byte_Array_Access;

   --  A cursor over Data (First .. Last) reading big-endian integers and bits
   --  (most significant first).
   --  @field Data The bytes read; not owned by the reader.
   --  @field Next The index of the next byte (partly read when Bits > 0).
   --  @field Last The index of the last byte the reader may read.
   --  @field Bits Bits of Data (Next) already read.
   type Reader is record
      Data : Streams.Const_Byte_Array_Access := null;
      Next : Positive := 1;
      Last : Natural := 0;
      Bits : Natural range 0 .. 7 := 0;
   end record;

   --  A reader positioned at the start of Data (First .. Last).
   --  @param Data The bytes.
   --  @param First The index of the first byte to read.
   --  @param Last The index of the last byte to read.
   --  @return The reader, byte-aligned.
   function Make_Reader (Data : Streams.Const_Byte_Array_Access; First : Positive; Last : Natural) return Reader;

   --  Bytes left from the current (aligned) position.
   --  @param R The reader.
   --  @return The whole bytes after a partly read byte, or from Next when aligned.
   function Remaining (R : Reader) return Natural;

   --  Discards the rest of a partly read byte.
   --  @param R The reader.
   procedure Align (R : in out Reader);

   --  Reads an unsigned byte after aligning; fails with Source_Unexpected_EOI at the end of the data.
   --  @param S The session.
   --  @param R The reader.
   --  @return The value, 0 .. 255.
   function Read_U8 (S : in out Session; R : in out Reader) return Long_Long_Integer;
   --  Reads a big-endian unsigned 16-bit integer after aligning; fails with Source_Unexpected_EOI if truncated.
   --  @param S The session.
   --  @param R The reader.
   --  @return The value, 0 .. 65_535.
   function Read_U16 (S : in out Session; R : in out Reader) return Long_Long_Integer;
   --  Reads a big-endian unsigned 32-bit integer after aligning; fails with Source_Unexpected_EOI if truncated.
   --  @param S The session.
   --  @param R The reader.
   --  @return The value, 0 .. 2 ** 32 - 1.
   function Read_U32 (S : in out Session; R : in out Reader) return Long_Long_Integer;
   --  Reads a two's complement byte after aligning; fails with Source_Unexpected_EOI at the end of the data.
   --  @param S The session.
   --  @param R The reader.
   --  @return The value, -128 .. 127.
   function Read_S8 (S : in out Session; R : in out Reader) return Integer;
   --  Reads a big-endian two's complement 32-bit integer after aligning; fails with Source_Unexpected_EOI if
   --  truncated.
   --  @param S The session.
   --  @param R The reader.
   --  @return The value, -2 ** 31 .. 2 ** 31 - 1.
   function Read_S32 (S : in out Session; R : in out Reader) return Long_Long_Integer;

   --  Reads Count (0 .. 32) bits.
   --  Bits are read from the current bit position, most significant first; fails with Source_Unexpected_EOI
   --  at the end of the data.
   --  @param S The session.
   --  @param R The reader.
   --  @param Count The number of bits.
   --  @return The bits as an unsigned value, the first bit read most significant.
   function Read_Bits (S : in out Session; R : in out Reader; Count : Natural) return Long_Long_Integer;

   --  Skips Count whole bytes (after aligning).
   --  Fails with Source_Unexpected_EOI when Count is negative or more than Remaining.
   --  @param S The session.
   --  @param R The reader.
   --  @param Count The number of bytes.
   procedure Skip (S : in out Session; R : in out Reader; Count : Long_Long_Integer);

   --  The number of bits needed for Count distinct values: ceil (log2 Count),
   --  0 for Count <= 1.
   --  @param Count The number of values.
   --  @return ceil (log2 Count), at most 62.
   function Ceiling_Log2 (Count : Long_Long_Integer) return Natural;

private

   --  The storage blocks a session owns; a released block's entry is null.
   package Storage_Vectors is new Ada.Containers.Vectors (Positive, Streams.Byte_Array_Access, Streams."=");

   --  The state of one decode.
   --  @field Opts The limits and the cancellation callback.
   --  @field Error The first error recorded, No_Error until then.
   --  @field Working The working bytes currently reserved.
   --  @field Operations The pixel operations charged so far.
   --  @field Ticks Entropy decisions since the last poll.
   --  @field Symbols The symbols counted so far, over all dictionaries.
   --  @field Store Every bitmap and input copy allocated, freed on finalisation.
   --  @field Free_Slots Not used: released entries of Store are set to null and not reused.
   type Session is new Ada.Finalization.Limited_Controlled with record
      Opts       : JBIG2.Options;
      Error      : Errors.Error;
      Working    : Long_Long_Integer := 0;
      Operations : Long_Long_Integer := 0;
      Ticks      : Natural := 0;
      Symbols    : Long_Long_Integer := 0;
      Store      : Storage_Vectors.Vector;
      Free_Slots : Natural := 0;
   end record;

   --  Frees every storage block in the store.
   --  @param S The session going out of scope.
   overriding procedure Finalize (S : in out Session);

end Jpeglib.Internal.JBIG2_Support;
