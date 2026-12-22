with Ada.Containers.Vectors;
with Ada.Finalization;
with Jpeglib.Errors;
with Jpeglib.JBIG2;
with Jpeglib.Streams;

--  The state every JBIG2 decoding procedure shares: the limits and the
--  cancellation callback, the first error, the budgets of working memory and
--  pixel operations, the store that owns every bitmap, and the bitmap and
--  byte reading primitives.
--
--  A procedure that meets malformed, unsupported or over-limit input calls
--  Fail, which records the error in the session and raises Decode_Failure;
--  the public entry points catch it and return the recorded error. Every
--  allocation goes through the session, so finalising it frees everything a
--  failed decode left behind.
package Jpeglib.Internal.JBIG2_Support is

   --  Raised by Fail once the error is recorded in the session.
   Decode_Failure : exception;

   subtype Bit is Natural range 0 .. 1;

   --  The widest or tallest bitmap any decode handles, whatever the limits:
   --  coordinates and offsets then stay well inside Integer.
   Max_Dimension : constant := 2 ** 30 - 1;

   --  The combination operators of T.88 4.3 in the order of their codes.
   type Combination_Operator is (Op_Or, Op_And, Op_Xor, Op_Xnor, Op_Replace);

   --  A bitmap: Height rows of Stride bytes, most significant bit first, owned
   --  by a session. An empty bitmap (Width or Height 0) has no storage.
   type Bitmap is record
      Width  : Natural := 0;
      Height : Natural := 0;
      Stride : Natural := 0;
      Slot   : Natural := 0;
      Data   : Streams.Byte_Array_Access := null;
   end record;

   package Bitmap_Vectors is new Ada.Containers.Vectors (Natural, Bitmap);

   type Session is limited private;

   --  Starts a session with the caller's options.
   procedure Start (S : in out Session; Opts : JBIG2.Options);

   function Options_Of (S : Session) return JBIG2.Options;

   --  The error a failed decode recorded.
   function Error_Of (S : Session) return Errors.Error;

   --  Records the error and raises Decode_Failure.
   procedure Fail
     (S          : in out Session;
      Code       : Errors.Error_Code;
      Identifier : String;
      Detail     : Long_Long_Integer := 0)
   with No_Return;

   --  Records an error caught outside Fail (a check that should not fail).
   procedure Record_Internal (S : in out Session; Identifier : String);

   --  Asks Options.Continue whether to go on; fails with Operation_Cancelled.
   procedure Poll (S : in out Session);

   --  Counts one entropy decision (an arithmetic decision, Huffman or MMR
   --  code), polling every 2,048.
   procedure Tick (S : in out Session) with Inline;

   --  Charges Count pixel operations against Max_Pixel_Operations.
   procedure Charge (S : in out Session; Count : Long_Long_Integer);

   --  Reserves and returns working memory against Max_Working_Bytes.
   procedure Reserve (S : in out Session; Bytes : Long_Long_Integer);
   procedure Unreserve (S : in out Session; Bytes : Long_Long_Integer);

   --  Counts Count more symbols against Max_Symbols (all dictionaries).
   procedure Count_Symbols (S : in out Session; Count : Long_Long_Integer);

   --  Requires Width x Height to be within Max_Region_Pixels.
   procedure Check_Region (S : in out Session; Width, Height : Long_Long_Integer; What : String);

   --  A new bitmap filled with Value; Width x Height is checked against
   --  Max_Region_Pixels and its bytes against Max_Working_Bytes first.
   function New_Bitmap
     (S      : in out Session;
      Width  : Long_Long_Integer;
      Height : Long_Long_Integer;
      Value  : Bit := 0) return Bitmap;

   --  Like New_Bitmap, but the page's size is checked against
   --  Max_Page_Pixels instead.
   function New_Page (S : in out Session; Width, Height : Long_Long_Integer; Value : Bit) return Bitmap;

   --  Frees a bitmap's storage; B becomes empty.
   procedure Release (S : in out Session; B : in out Bitmap);

   --  The pixel at (X, Y); 0 outside the bitmap.
   function Get (B : Bitmap; X, Y : Integer) return Bit with Inline;

   --  Sets the pixel at (X, Y), which must lie in the bitmap.
   procedure Set (B : Bitmap; X, Y : Natural; Value : Bit) with Inline;

   --  Sets every pixel (and the padding bits to 0).
   procedure Fill (B : Bitmap; Value : Bit);

   --  Combines Src into Dst with Src's top left pixel at (X, Y) of Dst; the
   --  part of Src outside Dst is ignored.
   procedure Compose
     (S   : in out Session;
      Dst : Bitmap;
      Src : Bitmap;
      X   : Long_Long_Integer;
      Y   : Long_Long_Integer;
      Op  : Combination_Operator);

   --  A new Width x Height bitmap holding Src's pixels from (X, Y) on, 0
   --  where that lies outside Src.
   function Extract
     (S      : in out Session;
      Src    : Bitmap;
      X      : Long_Long_Integer;
      Y      : Long_Long_Integer;
      Width  : Long_Long_Integer;
      Height : Long_Long_Integer) return Bitmap;

   --  A copy of Src's data, owned by the session, so that the MQ decoder can
   --  read it through an access value.
   function Copy_Input (S : in out Session; Src : Streams.Byte_Array) return Streams.Const_Byte_Array_Access;

   --  A cursor over Data (First .. Last) reading big-endian integers and bits
   --  (most significant first).
   type Reader is record
      Data : Streams.Const_Byte_Array_Access := null;
      Next : Positive := 1;
      Last : Natural := 0;
      Bits : Natural range 0 .. 7 := 0;   --  bits of Data (Next) already read
   end record;

   function Make_Reader (Data : Streams.Const_Byte_Array_Access; First : Positive; Last : Natural) return Reader;

   --  Bytes left from the current (aligned) position.
   function Remaining (R : Reader) return Natural;

   procedure Align (R : in out Reader);

   function Read_U8 (S : in out Session; R : in out Reader) return Long_Long_Integer;
   function Read_U16 (S : in out Session; R : in out Reader) return Long_Long_Integer;
   function Read_U32 (S : in out Session; R : in out Reader) return Long_Long_Integer;
   function Read_S8 (S : in out Session; R : in out Reader) return Integer;
   function Read_S32 (S : in out Session; R : in out Reader) return Long_Long_Integer;

   --  Reads Count (0 .. 32) bits.
   function Read_Bits (S : in out Session; R : in out Reader; Count : Natural) return Long_Long_Integer;

   --  Skips Count whole bytes (after aligning).
   procedure Skip (S : in out Session; R : in out Reader; Count : Long_Long_Integer);

   --  The number of bits needed for Count distinct values: ceil (log2 Count),
   --  0 for Count <= 1.
   function Ceiling_Log2 (Count : Long_Long_Integer) return Natural;

private

   package Storage_Vectors is new Ada.Containers.Vectors (Positive, Streams.Byte_Array_Access, Streams."=");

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

   overriding procedure Finalize (S : in out Session);

end Jpeglib.Internal.JBIG2_Support;
