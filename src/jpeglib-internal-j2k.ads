with Interfaces;
with Jpeglib.Errors;
with Jpeglib.JPEG2000;
with Jpeglib.Streams;

--  @summary
--  Shared state of the JPEG 2000 decoder: the session (limits, the first
--  failure, cooperative cancellation) and checked arithmetic on 64-bit
--  canvas values.
--  @description
--  Malformed input is reported by Fail, which records the error in the
--  session and raises Decode_Failure; Jpeglib.JPEG2000 catches it at the
--  public boundary and returns the recorded failure. The exception never
--  leaves the library.
package Jpeglib.Internal.J2K is
   pragma Preelaborate;

   --  The integer type of canvas coordinates, offsets and sizes.
   subtype Int64 is Interfaces.Integer_64;
   use type Int64;
   use type Errors.Error_Code;
   use type JPEG2000.Continue_Function;

   --  Raised by Fail after the session has recorded the error.
   Decode_Failure : exception;

   --  Poll interval in input bytes.
   Poll_Bytes : constant := 4_096;

   --  The state of one decode.
   --  @field Opts The caller's options: limits and the Continue callback.
   --  @field Error The first failure recorded; No_Error until then.
   --  @field Cancelled Whether Continue has returned False; later polls fail without asking again.
   type Session is limited record
      Opts      : JPEG2000.Options;
      Error     : Errors.Error := Errors.Make (Errors.No_Error);
      Pending   : Int64 := 0;      --  bytes examined since the last poll
      Cancelled : Boolean := False;
      Working   : Int64 := 0;      --  working bytes currently committed
      Peak      : Int64 := 0;      --  the largest Working reached
      Symbol_Mismatches : Natural := 0;   --  segmentation symbols other than 1010
   end record;

   --  Records Code (with the input offset, when known) and raises Decode_Failure.
   --  Only the first failure of a session is recorded; later calls just raise.
   --  @param S The session.
   --  @param Code The error.
   --  @param Offset Input offset of the problem; 0 when unknown, negative values are recorded as 0.
   --  @param Detail A diagnostic value, such as the offending field or amount.
   procedure Fail (S : in out Session; Code : Errors.Error_Code; Offset : Int64 := 0; Detail : Int64 := 0)
   with No_Return;

   --  Asks Continue once; fails with Operation_Cancelled on False.
   --  @param S The session.
   procedure Poll (S : in out Session);

   --  Accounts Bytes of examined input, polling once per Poll_Bytes.
   --  @param S The session.
   --  @param Bytes The input bytes examined; negative values count as 0.
   procedure Advance (S : in out Session; Bytes : Int64);

   --  Commits Bytes of working memory, failing with Output_Limit_Exceeded
   --  past Opts.Max_Working_Bytes, and records the peak; Release returns them.
   --  A negative Bytes also fails with Output_Limit_Exceeded.
   --  @param S The session.
   --  @param Bytes The working bytes to commit.
   procedure Reserve (S : in out Session; Bytes : Int64);
   --  Returns working memory committed by Reserve; the committed total does not drop below 0.
   --  @param S The session.
   --  @param Bytes The working bytes to return.
   procedure Release (S : in out Session; Bytes : Int64);

   --  Checked arithmetic: overflow fails with Integer_Overflow.
   --  @param S The session, which records the failure.
   --  @param Left The first operand.
   --  @param Right The second operand.
   --  @return Left + Right.
   function Add (S : in out Session; Left, Right : Int64) return Int64;
   --  Checked multiplication of non-negative values: overflow or a negative operand fails with
   --  Integer_Overflow.
   --  @param S The session, which records the failure.
   --  @param Left The first operand.
   --  @param Right The second operand.
   --  @return Left * Right.
   function Mul (S : in out Session; Left, Right : Int64) return Int64;

   --  Ceiling of A / B for B > 0.
   --  @param A The dividend, of either sign.
   --  @param B The divisor.
   --  @return The smallest integer not below A / B.
   function Ceil_Div (A, B : Int64) return Int64
   with Pre => B > 0;
   --  Floor of A / B for B > 0.
   --  @param A The dividend, of either sign.
   --  @param B The divisor.
   --  @return The largest integer not above A / B.
   function Floor_Div (A, B : Int64) return Int64
   with Pre => B > 0;

   --  2 ** N for N in 0 .. 62.
   --  @param N The exponent.
   --  @return 2 ** N.
   function Pow2 (N : Natural) return Int64
   with Pre => N <= 62;

   --  Big-endian reads at Data (Pos ..); reading past Last fails with
   --  Source_Unexpected_EOI.
   --  @param S The session, which records the failure.
   --  @param Data The input.
   --  @param Pos Index in Data of the byte.
   --  @param Last Index of the last byte that may be read (the end of the enclosing box or segment).
   --  @return The unsigned byte value.
   function U8 (S : in out Session; Data : Streams.Byte_Array; Pos : Int64; Last : Int64) return Int64;
   --  Reads a big-endian 16-bit value at Data (Pos .. Pos + 1), as U8 reads a byte.
   --  @param S The session, which records the failure.
   --  @param Data The input.
   --  @param Pos Index in Data of the first byte.
   --  @param Last Index of the last byte that may be read.
   --  @return The unsigned value.
   function U16 (S : in out Session; Data : Streams.Byte_Array; Pos : Int64; Last : Int64) return Int64;
   --  Reads a big-endian 32-bit value at Data (Pos .. Pos + 3), as U8 reads a byte.
   --  @param S The session, which records the failure.
   --  @param Data The input.
   --  @param Pos Index in Data of the first byte.
   --  @param Last Index of the last byte that may be read.
   --  @return The unsigned value.
   function U32 (S : in out Session; Data : Streams.Byte_Array; Pos : Int64; Last : Int64) return Int64;

end Jpeglib.Internal.J2K;
