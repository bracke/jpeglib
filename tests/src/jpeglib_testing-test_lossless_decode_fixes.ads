with AUnit.Test_Cases;

--  Lossless JPEG decoding (T.81 Annex H, non-hierarchical): the reconstructed samples on the heap and
--  charged against Max_Allocation_Bytes, sample counts checked with precise error codes, every
--  lossless precision P = 2 .. 16 of T.81 Table B.2 with point transforms up to 15 and the difference
--  32768 of SSSS = 16, and the YCCK to CMYK conversion of a four-component frame under an Adobe APP14
--  transform 2.
package Jpeglib_Testing.Test_Lossless_Decode_Fixes is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_Lossless_Decode_Fixes;
