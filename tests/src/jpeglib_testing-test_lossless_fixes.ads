with AUnit.Test_Cases;

--  Lossless coding against ITU-T T.81 Annex H and ffmpeg: the prediction reset at restarts and the
--  restart interval rule, the arithmetic right shift of predictors 5 and 6, the output point
--  transform, the two-dimensional arithmetic model with shared statistics, the sample order of
--  non-interleaved scans and the padding samples of interleaved ones.
package Jpeglib_Testing.Test_Lossless_Fixes is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_Lossless_Fixes;
