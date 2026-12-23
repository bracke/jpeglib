with AUnit.Test_Cases;

--  The colour model the decoder infers from component identifiers and the JFIF and Adobe APP14 markers, and
--  the lossless sample count, which fails instead of reporting zero.
package Jpeglib_Testing.Test_Decoder_Fixes is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_Decoder_Fixes;
