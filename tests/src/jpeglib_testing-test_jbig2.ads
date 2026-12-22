with AUnit.Test_Cases;

--  The JBIG2 decoder: known-answer streams from the test encoder, the
--  organisations, malformed input, limits and cancellation.
package Jpeglib_Testing.Test_JBIG2 is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_JBIG2;
