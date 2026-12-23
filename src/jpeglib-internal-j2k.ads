with Interfaces;
with Jpeglib.Errors;
with Jpeglib.JPEG2000;
with Jpeglib.Streams;

--  Shared state of the JPEG 2000 decoder: the session (limits, the first
--  failure, cooperative cancellation) and checked arithmetic on 64-bit
--  canvas values.
--
--  Malformed input is reported by Fail, which records the error in the
--  session and raises Decode_Failure; Jpeglib.JPEG2000 catches it at the
--  public boundary and returns the recorded failure. The exception never
--  leaves the library.
package Jpeglib.Internal.J2K is
   pragma Preelaborate;

   subtype Int64 is Interfaces.Integer_64;
   use type Int64;
   use type Errors.Error_Code;
   use type JPEG2000.Continue_Function;

   --  Raised by Fail after the session has recorded the error.
   Decode_Failure : exception;

   --  Poll interval in input bytes.
   Poll_Bytes : constant := 4_096;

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
   procedure Fail (S : in out Session; Code : Errors.Error_Code; Offset : Int64 := 0; Detail : Int64 := 0)
   with No_Return;

   --  Asks Continue once; fails with Operation_Cancelled on False.
   procedure Poll (S : in out Session);

   --  Accounts Bytes of examined input, polling once per Poll_Bytes.
   procedure Advance (S : in out Session; Bytes : Int64);

   --  Commits Bytes of working memory, failing with Output_Limit_Exceeded
   --  past Opts.Max_Working_Bytes, and records the peak; Release returns them.
   procedure Reserve (S : in out Session; Bytes : Int64);
   procedure Release (S : in out Session; Bytes : Int64);

   --  Checked arithmetic: overflow fails with Integer_Overflow.
   function Add (S : in out Session; Left, Right : Int64) return Int64;
   function Mul (S : in out Session; Left, Right : Int64) return Int64;

   --  Ceiling and floor of A / B for B > 0.
   function Ceil_Div (A, B : Int64) return Int64
   with Pre => B > 0;
   function Floor_Div (A, B : Int64) return Int64
   with Pre => B > 0;

   --  2 ** N for N in 0 .. 62.
   function Pow2 (N : Natural) return Int64
   with Pre => N <= 62;

   --  Big-endian reads at Data (Pos ..); reading past Last fails with
   --  Source_Unexpected_EOI.
   function U8 (S : in out Session; Data : Streams.Byte_Array; Pos : Int64; Last : Int64) return Int64;
   function U16 (S : in out Session; Data : Streams.Byte_Array; Pos : Int64; Last : Int64) return Int64;
   function U32 (S : in out Session; Data : Streams.Byte_Array; Pos : Int64; Last : Int64) return Int64;

end Jpeglib.Internal.J2K;
