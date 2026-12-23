with Jpeglib.Internal.JBIG2_Support;
with Jpeglib.JBIG2;
with Jpeglib.Streams;

package Jpeglib.Internal.JBIG2_Decoder is
   --  @summary
   --  JBIG2 control decoding (T.88 clauses 7 and 8).
   --  @description
   --  The file header (Annex D), segment headers in the embedded, sequential and
   --  random-access organisations, the segment types, the selection of the page,
   --  and page composition with intermediate regions, refinements and stripes.
   --  Malformed input is reported through Support.Fail, which records the error
   --  in the session and raises Support.Decode_Failure.

   --  The session, bitmaps and failure reporting shared by the JBIG2 decoders.
   package Support renames Jpeglib.Internal.JBIG2_Support;

   --  The page information of the page to decode.
   --  @param S The decode session holding the limits, the page number and any error.
   --  @param Data The page's segments (Embedded) or the whole file (File).
   --  @param Globals Segments shared by pages (page association 0), in the embedded organisation; may be empty.
   --  @param Kind How Data stores its segments.
   --  @param Info The page information, with the height an end of stripe segment gives for a page of
   --  unknown height.
   procedure Read_Info
     (S       : in out Support.Session;
      Data    : not null Streams.Const_Byte_Array_Access;
      Globals : not null Streams.Const_Byte_Array_Access;
      Kind    : JBIG2.Organisation;
      Info    : out JBIG2.Page_Info);

   --  Decodes the page Info describes into a new page bitmap.
   --  @param S The decode session holding the limits, the page number and any error.
   --  @param Data The same data given to Read_Info.
   --  @param Globals The same globals given to Read_Info.
   --  @param Kind How Data stores its segments.
   --  @param Info The page information Read_Info returned; a mismatch fails with Invalid_State.
   --  @param Page The composed page, Info.Width by Info.Height, allocated in the session.
   procedure Decode_Page
     (S       : in out Support.Session;
      Data    : not null Streams.Const_Byte_Array_Access;
      Globals : not null Streams.Const_Byte_Array_Access;
      Kind    : JBIG2.Organisation;
      Info    : JBIG2.Page_Info;
      Page    : out Support.Bitmap);

end Jpeglib.Internal.JBIG2_Decoder;
