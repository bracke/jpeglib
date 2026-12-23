with AUnit.Test_Cases;

--  JPEG 2000 tile output and working memory: Decode_Tiles against Decode
--  for every fixture and reduction (each sample exactly once, tiles in
--  order), Working_Bytes_Needed as the exact working-memory peak, the
--  choice of 32-bit or 64-bit tile planes and the soundness of its bounds,
--  hostile quantization and region-of-interest parameters, and Sink
--  cancellation and exceptions.
package Jpeglib_Testing.Test_JPEG2000_Tiles is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_JPEG2000_Tiles;
