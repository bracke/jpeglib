with AUnit.Test_Cases;

--  Whole pictures decoded against the pixels libjpeg decodes them to:
--  libjpeg-turbo's defaults through Pillow, the accurate integer IDCT and
--  fancy upsampling, kept next to each JPEG in tests/fixtures/libjpeg.
package Jpeglib_Testing.Test_Libjpeg_Parity is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_Libjpeg_Parity;
