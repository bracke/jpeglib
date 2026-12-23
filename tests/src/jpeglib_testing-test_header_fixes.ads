with AUnit.Test_Cases;

--  Header writers, marker layout and encode-time validation: DHP syntax, hierarchical sequences for
--  differential frames, application headers per colour model, 16-bit DQT, scan-header and frame
--  precision policy, and the coefficient encoders' limits, ranges and shape checks.
package Jpeglib_Testing.Test_Header_Fixes is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_Header_Fixes;
