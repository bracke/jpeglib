with Jpeglib.Internal.Bit_Streams;
with Jpeglib.Internal.Coefficients;
with Jpeglib.Internal.Frames;
with Jpeglib.Internal.Huffman;
with Jpeglib.Internal.Scans;

--  @summary
--  A Huffman sequential scan encoder driven by a parsed frame and scan header, for scan round-trip tests.
--  @description
--  The library's encoder writes its scans with Encoder_Baseline_Scans from its own planes; this encoder
--  codes caller-given blocks in the order a Frames.Frame and Scans.Scan describe, which is what the
--  coefficient scan tests need to exercise Coefficients.Decode_Baseline_Scan, interleaved colour with
--  restarts included. It moved here from Jpeglib.Internal.Coefficients, where nothing else used it.
package Jpeglib_Testing.Baseline_Scan_Encoder is

   --  Huffman-codes a sequential scan from Blocks, writing restart markers every Restart MCUs.
   --  @param Frame The frame.
   --  @param Scan The scan header.
   --  @param Tables The Huffman tables defined.
   --  @param Bits The bit writer, flushed to a byte boundary at the end.
   --  @param Blocks The blocks, in the order the scan codes them.
   --  @param Restart The restart interval in MCUs; 0 for none.
   --  @return The outcome and the blocks encoded: a failed frame or scan status, a missing table
   --  (Huffman_Invalid_Definition), Coefficient_Invalid_Encoding or a write failure.
   function Encode_Baseline_Scan
     (Frame : Jpeglib.Internal.Frames.Frame;
      Scan : Jpeglib.Internal.Scans.Scan;
      Tables : Jpeglib.Internal.Huffman.Huffman_State;
      Bits : in out Jpeglib.Internal.Bit_Streams.Bit_Writer;
      Blocks : Jpeglib.Internal.Coefficients.Block_Array;
      Restart : Jpeglib.Restart_Interval := 0) return Jpeglib.Internal.Coefficients.Scan_Result;

end Jpeglib_Testing.Baseline_Scan_Encoder;
