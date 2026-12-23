with AUnit.Test_Cases;

--  The JPX file format (ISO/IEC 15444-2 Annex M) as far as the first
--  codestream needs it: files built here around the codestreams and header
--  boxes of existing fixtures, which must decode exactly as the fixtures
--  do, with brands, several colr boxes, Codestream and Compositing Layer
--  Header boxes, Opacity boxes, fragment tables, reader requirements,
--  malformed boxes and limits.
package Jpeglib_Testing.Test_JPX is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_JPX;
