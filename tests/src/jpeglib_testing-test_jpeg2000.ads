with AUnit.Test_Cases;

--  The JPEG 2000 Part 1 decoder: external encoder fixtures against their
--  oracles, test-encoder codestreams for features no installed encoder
--  writes, JP2 boxes, malformed input, limits and cancellation.
package Jpeglib_Testing.Test_JPEG2000 is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_JPEG2000;
