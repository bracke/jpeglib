with AUnit.Test_Cases;

--  JPEG 2000 resolution reduction (Options.Reduce): every reduction of
--  several fixtures against OpenJPEG's reduced decode, the reduced
--  geometry Read_Reduced_Header reports, tiles with different numbers of
--  decomposition levels, the refusal of too large a reduction, and that the
--  discarded resolutions' code-block data is not decoded.
package Jpeglib_Testing.Test_JPEG2000_Reduce is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_JPEG2000_Reduce;
