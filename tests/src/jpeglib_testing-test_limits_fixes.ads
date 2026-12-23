with AUnit.Test_Cases;

--  Decode limits that are enforced (width, height, scans, output format), grey output of colour
--  images, the order of encoded metadata, raw sample reads and JBIG2 context memory.
package Jpeglib_Testing.Test_Limits_Fixes is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_Limits_Fixes;
