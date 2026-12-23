with AUnit.Test_Cases;

--  Hierarchical coding against ITU-T T.81 Annex J, on streams built by hand and checked against values
--  computed by hand: the EXP upsampling filter (J.1.1.2), differential frames added modulo 2 ** 16 to
--  the reference (J.2.1), DC and lossless differences decoded without prediction (J.2.3), the point
--  transform of differential lossless output (J.2.3.2), several scans and several differential frames,
--  separate scans and padding samples, the restart interval rule, the scan header of differential
--  lossless frames (Ss = 0, J.1.3.2) and the encoder's differential progressive frames.
package Jpeglib_Testing.Test_Hierarchical_Fixes is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_Hierarchical_Fixes;
