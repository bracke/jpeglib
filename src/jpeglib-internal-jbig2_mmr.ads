with Jpeglib.Internal.JBIG2_Support;

--  The MMR decoder of T.88 6.2.6: ITU-T T.6 (Group 4) two-dimensional
--  coding with the run-length codes of ITU-T T.4 Tables 2 and 3, black
--  decoded as 1. Extension codes (uncompressed mode) are rejected, as T.88
--  requires. The decode starts on a byte boundary, consumes an EOFB if one
--  follows the last row (or ends the bitmap early at one, leaving the
--  remaining rows 0) and ends on a byte boundary.
package Jpeglib.Internal.JBIG2_MMR is

   package Support renames Jpeglib.Internal.JBIG2_Support;

   --  Decodes Result.Width x Result.Height pixels into Result (all 0 on
   --  entry) from R.
   procedure Decode (S : in out Support.Session; R : in out Support.Reader; Result : Support.Bitmap);

end Jpeglib.Internal.JBIG2_MMR;
