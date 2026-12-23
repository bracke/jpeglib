with AUnit.Test_Cases;

--  DCT encoder cleanup: Huffman table optimization for the grey+alpha and CMYK image encoders (sequential,
--  progressive and hierarchical), and the explicit sequential and progressive modes of the one-component
--  scan header writers.
package Jpeglib_Testing.Test_Encoder_Cleanup is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_Encoder_Cleanup;
