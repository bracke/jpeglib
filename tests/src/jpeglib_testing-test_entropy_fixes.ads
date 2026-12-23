with AUnit.Test_Cases;

--  The DCT entropy coders and their Huffman table optimizer: restart intervals in the optimizer,
--  per-component DC prediction in the grey-alpha scan, the blocks of non-interleaved progressive
--  scans, refinement scans and optimized tables, hierarchical zero-residual frames, arithmetic
--  conditioning and range checks, AC magnitude category 16, and the CMYK plane split.
package Jpeglib_Testing.Test_Entropy_Fixes is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_Entropy_Fixes;
