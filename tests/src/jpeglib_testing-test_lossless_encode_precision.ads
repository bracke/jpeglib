with AUnit.Test_Cases;

--  Lossless JPEG encoding at every precision P = 2 .. 16 of T.81 Table B.2 through
--  Encoding.Encode_Raw_Lossless: Huffman (SOF3) and arithmetic (SOF11) streams of one to four
--  components, every predictor, point transforms 0 .. P - 1 and restart intervals, round-tripped through
--  jpeglib's decoder and, for Huffman streams with P /= 8, decoded by ffmpeg; the difference 32768 coded
--  as SSSS = 16 without extra bits (Table H.2); and the refusal of samples above 2 ** P - 1 and of other
--  invalid requests.
package Jpeglib_Testing.Test_Lossless_Encode_Precision is
   type Test is new AUnit.Test_Cases.Test_Case with null record;

   overriding function Name (T : Test) return AUnit.Message_String;
   overriding procedure Register_Tests (T : in out Test);
end Jpeglib_Testing.Test_Lossless_Encode_Precision;
