with Jpeglib.Results;
with Jpeglib.Streams;

--  @summary
--  JPEG marker codes (ITU-T T.81 Table B.1), their classification, and reading the next marker.
package Jpeglib.Internal.Markers is
   pragma Preelaborate;

   --  Start of frame: baseline DCT, Huffman coding.
   SOF0 : constant Marker_Code := 16#C0#;
   --  Start of frame: extended sequential DCT, Huffman coding.
   SOF1 : constant Marker_Code := 16#C1#;
   --  Start of frame: progressive DCT, Huffman coding.
   SOF2 : constant Marker_Code := 16#C2#;
   --  Start of frame: lossless (sequential), Huffman coding.
   SOF3 : constant Marker_Code := 16#C3#;
   --  Define Huffman table(s).
   DHT : constant Marker_Code := 16#C4#;
   --  Start of frame: differential sequential DCT, Huffman coding.
   SOF5 : constant Marker_Code := 16#C5#;
   --  Start of frame: differential progressive DCT, Huffman coding.
   SOF6 : constant Marker_Code := 16#C6#;
   --  Start of frame: differential lossless, Huffman coding.
   SOF7 : constant Marker_Code := 16#C7#;
   --  Reserved for JPEG extensions.
   JPG : constant Marker_Code := 16#C8#;
   --  Start of frame: extended sequential DCT, arithmetic coding.
   SOF9 : constant Marker_Code := 16#C9#;
   --  Start of frame: progressive DCT, arithmetic coding.
   SOF10 : constant Marker_Code := 16#CA#;
   --  Start of frame: lossless (sequential), arithmetic coding.
   SOF11 : constant Marker_Code := 16#CB#;
   --  Define arithmetic coding conditioning(s).
   DAC : constant Marker_Code := 16#CC#;
   --  Start of frame: differential sequential DCT, arithmetic coding.
   SOF13 : constant Marker_Code := 16#CD#;
   --  Start of frame: differential progressive DCT, arithmetic coding.
   SOF14 : constant Marker_Code := 16#CE#;
   --  Start of frame: differential lossless, arithmetic coding.
   SOF15 : constant Marker_Code := 16#CF#;

   --  Restart marker 0 (modulo-8 restart interval count).
   RST0 : constant Marker_Code := 16#D0#;
   --  Restart marker 1 (modulo-8 restart interval count).
   RST1 : constant Marker_Code := 16#D1#;
   --  Restart marker 2 (modulo-8 restart interval count).
   RST2 : constant Marker_Code := 16#D2#;
   --  Restart marker 3 (modulo-8 restart interval count).
   RST3 : constant Marker_Code := 16#D3#;
   --  Restart marker 4 (modulo-8 restart interval count).
   RST4 : constant Marker_Code := 16#D4#;
   --  Restart marker 5 (modulo-8 restart interval count).
   RST5 : constant Marker_Code := 16#D5#;
   --  Restart marker 6 (modulo-8 restart interval count).
   RST6 : constant Marker_Code := 16#D6#;
   --  Restart marker 7 (modulo-8 restart interval count).
   RST7 : constant Marker_Code := 16#D7#;
   --  Start of image.
   SOI : constant Marker_Code := 16#D8#;
   --  End of image.
   EOI : constant Marker_Code := 16#D9#;
   --  Start of scan.
   SOS : constant Marker_Code := 16#DA#;
   --  Define quantization table(s).
   DQT : constant Marker_Code := 16#DB#;
   --  Define number of lines.
   DNL : constant Marker_Code := 16#DC#;
   --  Define restart interval.
   DRI : constant Marker_Code := 16#DD#;
   --  Define hierarchical progression.
   DHP : constant Marker_Code := 16#DE#;
   --  Expand reference component(s).
   EXP : constant Marker_Code := 16#DF#;

   --  Application segment 0 (JFIF).
   APP0 : constant Marker_Code := 16#E0#;
   --  Application segment 1 (Exif, XMP).
   APP1 : constant Marker_Code := 16#E1#;
   --  Application segment 2 (ICC profile).
   APP2 : constant Marker_Code := 16#E2#;
   --  Application segment 13 (Photoshop IRB).
   APP13 : constant Marker_Code := 16#ED#;
   --  Application segment 14 (Adobe).
   APP14 : constant Marker_Code := 16#EE#;
   --  Application segment 15, the last APPn.
   APP15 : constant Marker_Code := 16#EF#;
   --  The first of the reserved JPEG extension markers JPG0 .. JPG13.
   JPG0 : constant Marker_Code := 16#F0#;
   --  The last of the reserved JPEG extension markers JPG0 .. JPG13.
   JPG13 : constant Marker_Code := 16#FD#;
   --  Comment.
   COM : constant Marker_Code := 16#FE#;
   --  For temporary private use in arithmetic coding; stands alone, without a length.
   TEM : constant Marker_Code := 16#01#;

   --  Whether a marker is a restart marker.
   --  @param Marker The marker code.
   --  @return True for RST0 .. RST7.
   function Is_Restart (Marker : Marker_Code) return Boolean is (Marker in RST0 .. RST7)
     with SPARK_Mode => On;
   --  The number of a restart marker.
   --  @param Marker A restart marker.
   --  @return 0 for RST0 up to 7 for RST7.
   function Restart_Number (Marker : Marker_Code) return Natural
     with Pre => Is_Restart (Marker),
          Post => Restart_Number'Result <= 7,
          SPARK_Mode => On;

   --  Whether a marker starts an application segment.
   --  @param Marker The marker code.
   --  @return True for APP0 .. APP15.
   function Is_APP (Marker : Marker_Code) return Boolean is (Marker in APP0 .. APP15)
     with SPARK_Mode => On;
   --  Whether a marker is a reserved JPEG extension marker.
   --  @param Marker The marker code.
   --  @return True for JPG0 .. JPG13.
   function Is_JPG_Extension (Marker : Marker_Code) return Boolean is (Marker in JPG0 .. JPG13)
     with SPARK_Mode => On;
   --  Whether a marker starts a frame.
   --  @param Marker The marker code.
   --  @return True for every SOFn (n in 0 .. 3, 5 .. 7, 9 .. 11, 13 .. 15).
   function Is_Frame (Marker : Marker_Code) return Boolean
     with SPARK_Mode => On;
   --  Whether a marker stands alone, without a length field and segment.
   --  @param Marker The marker code.
   --  @return True for SOI, EOI, TEM and RST0 .. RST7.
   function Is_Standalone (Marker : Marker_Code) return Boolean
     with SPARK_Mode => On;
   --  Whether a marker is followed by a two-byte length and a segment.
   --  @param Marker The marker code.
   --  @return True unless the code is 0x00, 0xFF or a standalone marker.
   function Has_Length (Marker : Marker_Code) return Boolean
     with SPARK_Mode => On;
   --  Whether a code is reserved and not to be interpreted.
   --  @param Marker The marker code.
   --  @return True for 0x00, 0xFF, JPG and JPG0 .. JPG13.
   function Is_Reserved (Marker : Marker_Code) return Boolean
     with SPARK_Mode => On;

   --  The result of searching for a marker.
   --  @field Outcome Success, or the read failure or Marker_Expected for a stuffed 0xFF 0x00.
   --  @field Source Input offset of the marker's 0xFF prefix; if none was found, of the failed read.
   --  @field Marker The marker code; 0 on failure.
   type Marker_Result is record
      Outcome : Results.Result := Results.Success;
      Source : Source_Offset := 0;
      Marker : Marker_Code := 0;
   end record;

   --  Reads up to and including the next marker, skipping bytes before its 0xFF prefix and 0xFF fill bytes.
   --  @param Input The source, left just after the marker code.
   --  @return The marker and its offset, or the failure.
   function Read_Next (Input : in out Streams.Source'Class) return Marker_Result;
end Jpeglib.Internal.Markers;
