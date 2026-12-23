with Jpeglib.Results;

--  @summary
--  Byte count arithmetic that reports overflow as a failure instead of raising.
package Jpeglib.Internal.Checked_Arithmetic is
   pragma Preelaborate;
   pragma SPARK_Mode (On);

   --  A computed byte count, or the reason there is none.
   --  @field Outcome Success, or an Integer_Overflow failure.
   --  @field Count The result when Outcome succeeded; 0 otherwise.
   type Count_Result is record
      Outcome : Results.Result := Results.Success;
      Count : Byte_Count := 0;
   end record;

   --  Adds two counts.
   --  @param Left First addend.
   --  @param Right Second addend.
   --  @return Left + Right, or Integer_Overflow if the sum exceeds Byte_Count'Last.
   function Add (Left, Right : Byte_Count) return Count_Result;
   --  Multiplies two counts.
   --  @param Left First factor.
   --  @param Right Second factor.
   --  @return Left * Right, or Integer_Overflow if the product exceeds Byte_Count'Last.
   function Multiply (Left, Right : Byte_Count) return Count_Result;
   --  Divides, rounding up.
   --  @param Dividend The value divided.
   --  @param Divisor The value divided by.
   --  @return ceil (Dividend / Divisor), or Integer_Overflow if Divisor is 0.
   function Ceiling_Divide (Dividend, Divisor : Byte_Count) return Count_Result;
   --  Rounds up to a multiple.
   --  @param Value The value rounded.
   --  @param Alignment The multiple.
   --  @return The least multiple of Alignment not below Value, or Integer_Overflow if Alignment is 0 or the
   --  result exceeds Byte_Count'Last.
   function Align_Up (Value, Alignment : Byte_Count) return Count_Result;
end Jpeglib.Internal.Checked_Arithmetic;
