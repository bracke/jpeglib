with Ada.Containers.Vectors;
with Ada.Strings.Unbounded;
with Jpeglib_Testing.JBIG2_Encoder;

--  Known-answer JBIG2 streams made by the test encoder: each case is an
--  embedded-organisation page stream, its globals stream and the page
--  bitmap the decoding procedures of T.88 give. The AUnit suite decodes them
--  with Jpeglib.JBIG2, and jpeglib_jbig2_oracle decodes the same streams with
--  Poppler (inside a PDF, /JBIG2Decode) so that the encoder and the decoder
--  are checked against an independent implementation.
package Jpeglib_Testing.JBIG2_Cases is

   package Enc renames Jpeglib_Testing.JBIG2_Encoder;

   --  Poppler_Note and MuPDF_Note are empty when that oracle must decode
   --  the case to Expected; otherwise they name the known defect of that
   --  decoder (Poppler 24.02, MuPDF 1.23.10 with its jbig2dec) for which it
   --  must give a different bitmap: jpeglib_jbig2_oracle pins both outcomes.
   type Case_Item is record
      Name         : Ada.Strings.Unbounded.Unbounded_String;
      Data         : Enc.Bytes;
      Globals      : Enc.Bytes;
      Expected     : Enc.Image;
      Poppler_Note : Ada.Strings.Unbounded.Unbounded_String;
      MuPDF_Note   : Ada.Strings.Unbounded.Unbounded_String;
   end record;

   package Case_Vectors is new Ada.Containers.Vectors (Positive, Case_Item);

   --  Every case, in a fixed order.
   function All_Cases return Case_Vectors.Vector;

   --  A page stream: page information (segment 10, page 1), the given
   --  segments and an end of page segment (segment 99).
   function Page_Stream
     (Width, Height : Natural;
      Segments      : Enc.Bytes;
      Default_Pixel : Enc.Bit := 0;
      Height_Field  : Long_Long_Integer := -1;
      Striped       : Boolean := False;
      Max_Stripe    : Natural := 0) return Enc.Bytes;

end Jpeglib_Testing.JBIG2_Cases;
