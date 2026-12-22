with AUnit.Test_Cases;

--  Cooperative cancellation through Decoding.Options.Continue.
package Jpeglib_Testing.Test_Continue is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_Continue;
