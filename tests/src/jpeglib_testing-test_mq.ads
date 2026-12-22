with AUnit.Test_Cases;

--  The MQ arithmetic decoder shared by JPEG 2000 and JBIG2.
package Jpeglib_Testing.Test_MQ is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_MQ;
