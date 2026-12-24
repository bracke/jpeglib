with AUnit.Test_Cases;

--  The stack a decode or encode needs: in a task with a 64 KiB stack, every image fixture decodes through
--  Decode_Image and Decode_Raw_Components, every coefficient fixture through Decode_Coefficients, every
--  JBIG2 known-answer case through Read_Page_Info and Decode, and every JPEG 2000 fixture through Decode,
--  Decode_Tiles, Working_Bytes_Needed, Copy_ICC_Profile, and Read_Reduced_Header with Decode_Wide at up to
--  two discarded levels; a small image encodes through Encode_Image in every mode and progressive script
--  for four input formats, and through Encode_Raw_Lossless. Large records (frame headers, table sets, scan
--  state, codestream headers) live on the heap or are passed by reference, so a caller's task needs no
--  large stack. The inputs are allocated before each task starts. Each case runs in a 1 MiB task whose stack
--  is filled with a pattern first, and the test measures how much of it the case used, so a case over the
--  budget fails with its measured use instead of overflowing. With the environment variable
--  JPEGLIB_STACK_PROBE set, each case's use is also printed.
package Jpeglib_Testing.Test_Stack_Budget is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_Stack_Budget;
