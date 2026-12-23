with Jpeglib.Streams;

--  @summary
--  Test streams of the hierarchical process (T.81 Annex J).
--  @description
--  T.81 B.3 and Annex J: a differential frame (SOF5, SOF6, SOF7, SOF13, SOF14 or SOF15) occurs only in a
--  hierarchical image, after the DHP segment and a non-differential frame of its components, and the DHP
--  segment has the syntax of a frame header (B.3.2). Streams built for earlier tests open with a
--  differential frame or carry a DHP segment without parameters; Hierarchical_From_Differential turns
--  either into a valid hierarchical image that codes the same data.
package Jpeglib_Testing.Hierarchical_Streams is

   --  The stream Storage with its first frame header made non-differential (SOF5 to SOF1, SOF6 to SOF2,
   --  SOF7 to SOF3, SOF13 to SOF9, SOF14 to SOF10, SOF15 to SOF11) and preceded by a DHP segment of the
   --  first frame's parameters, every Tq zero (B.3.2): a DHP segment shorter than a frame header gets them, and one is
   --  inserted before a differential first frame when there is none. The segments before the first frame
   --  header must all have a length field. A stream with neither is returned as given.
   --  @param Storage The stream, starting with SOI.
   --  @return The hierarchical stream.
   function Hierarchical_From_Differential
     (Storage : Jpeglib.Streams.Byte_Array) return Jpeglib.Streams.Byte_Array;

end Jpeglib_Testing.Hierarchical_Streams;
