with AUnit.Test_Cases;
with Jpeglib_Testing.Test_Arithmetic;
with Jpeglib_Testing.Test_Capabilities_Release;
with Jpeglib_Testing.Test_Coefficient_Scans;
with Jpeglib_Testing.Test_Coefficient_Encoding;
with Jpeglib_Testing.Test_Continue;
with Jpeglib_Testing.Test_Core;
with Jpeglib_Testing.Test_Entropy_Fixes;
with Jpeglib_Testing.Test_Encoder_Cleanup;
with Jpeglib_Testing.Test_Entropy_Tables;
with Jpeglib_Testing.Test_Foundation;
with Jpeglib_Testing.Test_Headers_Metadata;
with Jpeglib_Testing.Test_Image_Pipeline;
with Jpeglib_Testing.Test_JBIG2;
with Jpeglib_Testing.Test_Libjpeg_Parity;
with Jpeglib_Testing.Test_Decoder_Fixes;
with Jpeglib_Testing.Test_Scan_Order;
with Jpeglib_Testing.Test_Limits_Fixes;
with Jpeglib_Testing.Test_Header_Fixes;
with Jpeglib_Testing.Test_Lossless_Fixes;
with Jpeglib_Testing.Test_Lossless_Decode_Fixes;
with Jpeglib_Testing.Test_Stack_Budget;
with Jpeglib_Testing.Test_Lossless_Encode_Precision;
with Jpeglib_Testing.Test_Hierarchical_Fixes;
with Jpeglib_Testing.Test_JPEG2000;
with Jpeglib_Testing.Test_JPEG2000_Reduce;
with Jpeglib_Testing.Test_JPEG2000_Tiles;
with Jpeglib_Testing.Test_JPX;
with Jpeglib_Testing.Test_MQ;
with Jpeglib_Testing.Test_Writers_Streams;

package body Jpeglib_Testing.Suite is
   function All_Tests return AUnit.Test_Suites.Access_Test_Suite is
      Suite : constant AUnit.Test_Suites.Access_Test_Suite := AUnit.Test_Suites.New_Suite;
      Arithmetic : constant AUnit.Test_Cases.Test_Case_Access := new Jpeglib_Testing.Test_Arithmetic.Test;
      Capabilities_Release : constant AUnit.Test_Cases.Test_Case_Access :=
        new Jpeglib_Testing.Test_Capabilities_Release.Test;
      Coefficient_Scans : constant AUnit.Test_Cases.Test_Case_Access :=
        new Jpeglib_Testing.Test_Coefficient_Scans.Test;
      Coefficient_Encoding : constant AUnit.Test_Cases.Test_Case_Access :=
        new Jpeglib_Testing.Test_Coefficient_Encoding.Test;
      Continue : constant AUnit.Test_Cases.Test_Case_Access := new Jpeglib_Testing.Test_Continue.Test;
      Core : constant AUnit.Test_Cases.Test_Case_Access := new Jpeglib_Testing.Test_Core.Test;
      Entropy_Fixes : constant AUnit.Test_Cases.Test_Case_Access := new Jpeglib_Testing.Test_Entropy_Fixes.Test;
      Entropy_Tables : constant AUnit.Test_Cases.Test_Case_Access :=
        new Jpeglib_Testing.Test_Entropy_Tables.Test;
      Foundation : constant AUnit.Test_Cases.Test_Case_Access := new Jpeglib_Testing.Test_Foundation.Test;
      Headers_Metadata : constant AUnit.Test_Cases.Test_Case_Access :=
        new Jpeglib_Testing.Test_Headers_Metadata.Test;
      Image_Pipeline : constant AUnit.Test_Cases.Test_Case_Access :=
        new Jpeglib_Testing.Test_Image_Pipeline.Test;
      JBIG2_Decoder : constant AUnit.Test_Cases.Test_Case_Access := new Jpeglib_Testing.Test_JBIG2.Test;
      Libjpeg_Parity : constant AUnit.Test_Cases.Test_Case_Access :=
        new Jpeglib_Testing.Test_Libjpeg_Parity.Test;
      Limits_Fixes : constant AUnit.Test_Cases.Test_Case_Access := new Jpeglib_Testing.Test_Limits_Fixes.Test;
      Decoder_Fixes : constant AUnit.Test_Cases.Test_Case_Access := new Jpeglib_Testing.Test_Decoder_Fixes.Test;
      Scan_Order : constant AUnit.Test_Cases.Test_Case_Access := new Jpeglib_Testing.Test_Scan_Order.Test;
      Header_Fixes : constant AUnit.Test_Cases.Test_Case_Access := new Jpeglib_Testing.Test_Header_Fixes.Test;
      Encoder_Cleanup : constant AUnit.Test_Cases.Test_Case_Access :=
        new Jpeglib_Testing.Test_Encoder_Cleanup.Test;
      Lossless_Fixes : constant AUnit.Test_Cases.Test_Case_Access := new Jpeglib_Testing.Test_Lossless_Fixes.Test;
      Lossless_Decode_Fixes : constant AUnit.Test_Cases.Test_Case_Access :=
        new Jpeglib_Testing.Test_Lossless_Decode_Fixes.Test;
      Stack_Budget : constant AUnit.Test_Cases.Test_Case_Access := new Jpeglib_Testing.Test_Stack_Budget.Test;
      Lossless_Encode_Precision : constant AUnit.Test_Cases.Test_Case_Access :=
        new Jpeglib_Testing.Test_Lossless_Encode_Precision.Test;
      Hierarchical_Fixes : constant AUnit.Test_Cases.Test_Case_Access :=
        new Jpeglib_Testing.Test_Hierarchical_Fixes.Test;
      JPEG2000 : constant AUnit.Test_Cases.Test_Case_Access := new Jpeglib_Testing.Test_JPEG2000.Test;
      JPEG2000_Reduce : constant AUnit.Test_Cases.Test_Case_Access :=
        new Jpeglib_Testing.Test_JPEG2000_Reduce.Test;
      JPEG2000_Tiles : constant AUnit.Test_Cases.Test_Case_Access := new Jpeglib_Testing.Test_JPEG2000_Tiles.Test;
      JPX_Format : constant AUnit.Test_Cases.Test_Case_Access := new Jpeglib_Testing.Test_JPX.Test;
      MQ_Decoder : constant AUnit.Test_Cases.Test_Case_Access := new Jpeglib_Testing.Test_MQ.Test;
      Writers_Streams : constant AUnit.Test_Cases.Test_Case_Access :=
        new Jpeglib_Testing.Test_Writers_Streams.Test;
   begin
      Suite.Add_Test (Arithmetic);
      Suite.Add_Test (Capabilities_Release);
      Suite.Add_Test (Coefficient_Scans);
      Suite.Add_Test (Coefficient_Encoding);
      Suite.Add_Test (Continue);
      Suite.Add_Test (Core);
      Suite.Add_Test (Entropy_Tables);
      Suite.Add_Test (Headers_Metadata);
      Suite.Add_Test (Image_Pipeline);
      Suite.Add_Test (Limits_Fixes);
      Suite.Add_Test (Decoder_Fixes);
      Suite.Add_Test (Scan_Order);
      Suite.Add_Test (Entropy_Fixes);
      Suite.Add_Test (Header_Fixes);
      Suite.Add_Test (Encoder_Cleanup);
      Suite.Add_Test (Lossless_Fixes);
      Suite.Add_Test (Lossless_Decode_Fixes);
      Suite.Add_Test (Stack_Budget);
      Suite.Add_Test (Lossless_Encode_Precision);
      Suite.Add_Test (Hierarchical_Fixes);
      Suite.Add_Test (JBIG2_Decoder);
      Suite.Add_Test (Libjpeg_Parity);
      Suite.Add_Test (JPEG2000);
      Suite.Add_Test (JPEG2000_Reduce);
      Suite.Add_Test (JPEG2000_Tiles);
      Suite.Add_Test (JPX_Format);
      Suite.Add_Test (MQ_Decoder);
      Suite.Add_Test (Writers_Streams);
      Suite.Add_Test (Foundation);
      return Suite;
   end All_Tests;
end Jpeglib_Testing.Suite;
