with Jpeglib.Internal.JBIG2_Support;
with Jpeglib.JBIG2;
with Jpeglib.Streams;

--  JBIG2 control decoding (T.88 clauses 7 and 8): the file header (Annex D),
--  segment headers in the embedded, sequential and random-access
--  organisations, the segment types, the selection of the page, and page
--  composition with intermediate regions, refinements and stripes.
package Jpeglib.Internal.JBIG2_Decoder is

   package Support renames Jpeglib.Internal.JBIG2_Support;

   --  The page information of the page to decode.
   procedure Read_Info
     (S       : in out Support.Session;
      Data    : not null Streams.Const_Byte_Array_Access;
      Globals : not null Streams.Const_Byte_Array_Access;
      Kind    : JBIG2.Organisation;
      Info    : out JBIG2.Page_Info);

   --  Decodes the page Info describes into a new page bitmap.
   procedure Decode_Page
     (S       : in out Support.Session;
      Data    : not null Streams.Const_Byte_Array_Access;
      Globals : not null Streams.Const_Byte_Array_Access;
      Kind    : JBIG2.Organisation;
      Info    : JBIG2.Page_Info;
      Page    : out Support.Bitmap);

end Jpeglib.Internal.JBIG2_Decoder;
