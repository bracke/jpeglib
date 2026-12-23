with Jpeglib.Internal.Arithmetic;
with Jpeglib.Internal.Frames;
with Jpeglib.Internal.Coefficients;
with Jpeglib.Internal.Heap_Boxes;
with Jpeglib.Internal.Huffman;
with Jpeglib.Internal.Quantization;
with Jpeglib.Internal.Scans;
with Jpeglib.Limits;
with Jpeglib.Metadata;
with Jpeglib.Results;
with Jpeglib.Streams;

--  @summary
--  JPEG decoding to quantized DCT coefficients: the header up to the first scan, then every scan of a
--  sequential (Huffman or arithmetic) or progressive frame.
package Jpeglib.Internal.Decoder is
   pragma Preelaborate;

   --  The sequence number of an ICC profile APP2 fragment.
   subtype ICC_Fragment_Index is Natural range 1 .. 255;
   --  Which ICC fragment sequence numbers have been seen.
   type ICC_Fragment_Seen_Array is array (ICC_Fragment_Index) of Boolean;

   --  The state after the markers from SOI to the first SOS (or after a later scan header).
   --  @field Outcome Success, or the first failure; the other components then describe what was read so far.
   --  @field Frame The frame header (SOF).
   --  @field Scan The current scan header (SOS).
   --  @field Quantization_State The quantization tables defined so far.
   --  @field Huffman_State The Huffman tables defined so far.
   --  @field Arithmetic_State The arithmetic conditioning tables defined so far (DAC).
   --  @field Entropy Arithmetic for SOF9 .. SOF11 and SOF13 .. SOF15, Huffman otherwise.
   --  @field Restart The restart interval in MCUs from the last DRI; 0 for none.
   --  @field Metadata_Segments The number of APPn and COM segments read.
   --  @field Metadata_Bytes Their total payload bytes.
   --  @field Retained_Metadata_Bytes Bytes copied into the metadata buffer, from its start.
   --  @field Metadata_Callbacks The number of metadata callback calls made.
   --  @field ICC_Profile_Bytes The ICC profile bytes in the APP2 fragments read, without fragment headers.
   --  @field ICC_Profile_Fragments The number of ICC fragments read; they must come in sequence.
   --  @field ICC_Profile_Fragment_Count The fragment count the ICC fragments declare; 0 before the first.
   --  @field ICC_Profile_Fragment_Seen Which fragment sequence numbers have been read.
   --  @field Has_Exif_Orientation Whether an Exif APP1 gave a known orientation.
   --  @field Exif_Orientation That orientation; meaningful when Has_Exif_Orientation.
   --  @field Has_JFIF_APP0 Whether a JFIF APP0 segment (identifier "JFIF" and a payload of at least 14 bytes)
   --  was read.
   --  @field Has_Adobe_APP14_Transform Whether an Adobe APP14 segment was read.
   --  @field Adobe_APP14_Transform Its transform flag (0 none, 1 YCbCr, 2 YCCK).
   --  @field Hierarchical Whether a DHP marker was read.
   --  @field DHP_Frame The DHP segment, parsed as a frame header (T.81 B.3.2): the components, size and
   --  sampling factors of the completed hierarchical image; meaningful when Hierarchical.
   --  @field Retained_Metadata_Summaries The number of entries of Metadata_Summaries in use.
   --  @field Metadata_Summaries Summaries of the metadata segments the policy retains, in file order; segments
   --  beyond Max_Header_Summaries get none.
   --  @field Saw_SOS Whether a scan header was read successfully and its data follows.
   type Header_Result is record
      Outcome : Results.Result := Results.Success;
      Frame : Frames.Frame;
      Scan : Scans.Scan;
      Quantization_State : Quantization.Quantization_State;
      Huffman_State : Huffman.Huffman_State;
      Arithmetic_State : Arithmetic.Arithmetic_State;
      Entropy : Entropy_Mode := Entropy_Mode'Val (0);
      Restart : Restart_Interval := 0;
      Metadata_Segments : Natural := 0;
      Metadata_Bytes : Byte_Count := 0;
      Retained_Metadata_Bytes : Byte_Count := 0;
      Metadata_Callbacks : Natural := 0;
      ICC_Profile_Bytes : Byte_Count := 0;
      ICC_Profile_Fragments : Natural := 0;
      ICC_Profile_Fragment_Count : Natural := 0;
      ICC_Profile_Fragment_Seen : ICC_Fragment_Seen_Array := [others => False];
      Has_Exif_Orientation : Boolean := False;
      Exif_Orientation : Metadata.Exif_Orientation := Metadata.Orientation_Normal;
      Has_JFIF_APP0 : Boolean := False;
      Has_Adobe_APP14_Transform : Boolean := False;
      Adobe_APP14_Transform : Natural range 0 .. 255 := 0;
      Hierarchical : Boolean := False;
      DHP_Frame : Frames.Frame;
      Retained_Metadata_Summaries : Natural range 0 .. Metadata.Max_Header_Summaries := 0;
      Metadata_Summaries : Metadata.Segment_Summary_Array := [others => (others => <>)];
      Saw_SOS : Boolean := False;
   end record;

   --  Header_Result working copies on the heap: one is about two kilobytes, and a decode nests several.
   package Header_Boxes is new Internal.Heap_Boxes (Header_Result);

   --  A holder of a copy of Item, built in place: Box : constant Header_Boxes.Holder := Copy (Item).
   --  @param Item The header to copy.
   --  @return A holder whose element is a copy of Item.
   function Copy (Item : Header_Result) return Header_Boxes.Holder;

   --  Sets Item to a default-initialized Header_Result, copied from the heap: the aggregate (others => <>)
   --  would be built on the stack first.
   --  @param Item The header to clear.
   procedure Clear (Item : out Header_Result);

   --  Reads SOI and every marker segment up to and including the first SOS.
   --  Tables, DRI and metadata are recorded; markers this decoder does not implement (DNL before a scan,
   --  reserved markers, unknown frame types) fail with Unsupported_Feature, and the frame and metadata are
   --  checked against Decode_Limits.
   --  @param Input The source, positioned at SOI; on success it is positioned at the first scan's data.
   --  @param Metadata_Policy Which APPn and COM segments are summarized, copied or streamed.
   --  @param Selected_Metadata The kinds retained under Preserve_Selected.
   --  @param Metadata_Callback Under Stream_To_Callback, called with begin, data (byte by byte) and end events
   --  for each segment; may be null.
   --  @param Metadata_Buffer Where retained payloads are copied one after another; null retains none.
   --  @param Decode_Limits The resource limits.
   --  @return The header; Saw_SOS is True on success.
   function Read_Header
     (Input : not null access Streams.Source'Class;
      Metadata_Policy : Metadata.Metadata_Policy := Metadata.Parse_Known_Without_Retention;
      Selected_Metadata : Metadata.Kind_Set := [others => False];
      Metadata_Callback : Metadata.Callback_Access := null;
      Metadata_Buffer : Streams.Byte_Array_Access := null;
      Decode_Limits : Limits.Limit_Set := Limits.Default_Limits) return Header_Result;

   --  The frame that describes the decoded image: for a hierarchical image whose DHP segment gives a
   --  height, the first frame with the DHP segment's size, which the last frame must have (T.81 B.3.2:
   --  the DHP segment "defines the image components, size, and sampling factors for the completed
   --  hierarchical sequence of frames"); otherwise the first frame itself.
   --  @param Header A header from Read_Header.
   --  @return The frame of the image's size, with the first frame's process, precision, components and
   --  limits.
   function Image_Frame (Header : Header_Result) return Frames.Frame;

   --  The coefficients decoded, or the reason decoding stopped.
   --  @field Outcome Success, or the first failure.
   --  @field Header The header state after the last scan header read.
   --  @field Blocks_Decoded The blocks decoded: distinct blocks for a sequential frame, block decodes over
   --  all scans for a progressive one.
   --  @field Ending_Marker The marker that ended the frame, after the tables and DNL segment that follow its
   --  last scan: EOI or, in a hierarchical image, the next frame's SOF or the EXP segment before it; 0 on
   --  failure.
   --  @field Ending_Source The source offset of that marker.
   --  @field DNL_Seen Whether a DNL segment followed a scan of the frame.
   --  @field Frame_Tables The quantization tables that dequantize the frame's components, each component's
   --  as its destination held it when the first scan containing it began (Quantization.Latch): T.81 B.2.2,
   --  Tqi, the table "shall have been installed in this destination by the time the decoder is ready to
   --  decode the scan(s) containing component Ci" and not changed "until all scans containing Ci have been
   --  completed". A later scan of a component whose table a DQT segment changed fails the decode with
   --  Table_Invalid_Definition; a DQT segment after the last scan, before the next frame of a hierarchical
   --  image, is in Header only.
   type Coefficient_Result is record
      Outcome : Results.Result := Results.Success;
      Header : Header_Result;
      Blocks_Decoded : Block_Count := 0;
      Ending_Marker : Marker_Code := 0;
      Ending_Source : Source_Offset := 0;
      DNL_Seen : Boolean := False;
      Frame_Tables : Quantization.Frame_Tables;
   end record;

   --  Coefficient_Result working copies on the heap, as Header_Boxes holds headers.
   package Coefficient_Boxes is new Internal.Heap_Boxes (Coefficient_Result);

   --  Reads the header, then decodes a sequential Huffman-coded frame as the next function does.
   --  @param Input The source, positioned at SOI.
   --  @param Blocks Receives the coefficients of every block.
   --  @param Metadata_Policy As for Read_Header.
   --  @param Selected_Metadata As for Read_Header.
   --  @param Metadata_Callback As for Read_Header.
   --  @param Metadata_Buffer As for Read_Header.
   --  @param Decode_Limits As for Read_Header.
   --  @return The coefficients' outcome.
   function Decode_Baseline_Coefficients
     (Input : not null access Streams.Source'Class;
      Blocks : in out Coefficients.Block_Array;
      Metadata_Policy : Metadata.Metadata_Policy := Metadata.Parse_Known_Without_Retention;
      Selected_Metadata : Metadata.Kind_Set := [others => False];
      Metadata_Callback : Metadata.Callback_Access := null;
      Metadata_Buffer : Streams.Byte_Array_Access := null;
      Decode_Limits : Limits.Limit_Set := Limits.Default_Limits) return Coefficient_Result;

   --  Decodes every scan of a sequential Huffman-coded DCT frame (SOF0, SOF1, SOF5), reading the table and
   --  scan headers between scans, until every component has been coded and EOI or (hierarchical) the next
   --  frame follows.
   --  @param Header The header from Read_Header; a failed header's outcome is returned, one without a scan
   --  fails with Invalid_State, another process or arithmetic coding with Unsupported_Feature.
   --  @param Input The source, positioned at the first scan's data.
   --  @param Blocks Receives the coefficients; it must hold Frames.Total_Blocks blocks, or the decode fails
   --  with Output_Limit_Exceeded before writing. The scans may code the components in any order and grouping
   --  (T.81 B.2.3); the blocks are stored by component whatever that order, in Coefficients.MCU_Order when
   --  the first scan is interleaved and in Coefficients.Component_Order when it codes one component.
   --  @return The coefficients' outcome; a component never coded fails with Scan_Invalid_Definition.
   function Decode_Baseline_Coefficients
     (Header : Header_Result;
      Input : not null access Streams.Source'Class;
      Blocks : in out Coefficients.Block_Array) return Coefficient_Result;

   --  Decodes every scan of a sequential arithmetic-coded DCT frame (SOF9, SOF13).
   --  @param Header The header from Read_Header; a failed header's outcome is returned, one without a scan
   --  fails with Invalid_State, another process or Huffman coding with Unsupported_Feature.
   --  @param Input The source, positioned at the first scan's data.
   --  @param Blocks Receives the coefficients; it must hold Frames.Total_Blocks blocks, or the decode fails
   --  with Output_Limit_Exceeded before writing. They are stored as Decode_Baseline_Coefficients stores them.
   --  @return The coefficients' outcome; a component never coded fails with Scan_Invalid_Definition.
   function Decode_Arithmetic_Coefficients
     (Header : Header_Result;
      Input : not null access Streams.Source'Class;
      Blocks : in out Coefficients.Block_Array) return Coefficient_Result;

   --  Reads the header, then decodes a progressive frame as the next function does.
   --  @param Input The source, positioned at SOI.
   --  @param Blocks Receives the coefficients of every block.
   --  @param Metadata_Policy As for Read_Header.
   --  @param Selected_Metadata As for Read_Header.
   --  @param Metadata_Callback As for Read_Header.
   --  @param Metadata_Buffer As for Read_Header.
   --  @param Decode_Limits As for Read_Header.
   --  @return The coefficients' outcome.
   function Decode_Progressive_Coefficients
     (Input : not null access Streams.Source'Class;
      Blocks : in out Coefficients.Block_Array;
      Metadata_Policy : Metadata.Metadata_Policy := Metadata.Parse_Known_Without_Retention;
      Selected_Metadata : Metadata.Kind_Set := [others => False];
      Metadata_Callback : Metadata.Callback_Access := null;
      Metadata_Buffer : Streams.Byte_Array_Access := null;
      Decode_Limits : Limits.Limit_Set := Limits.Default_Limits) return Coefficient_Result;

   --  Decodes every scan of a progressive DCT frame (SOF2, SOF6, SOF10, SOF14), Huffman or arithmetic coded,
   --  refining Blocks scan by scan until EOI or (hierarchical) the next frame follows.
   --  @param Header The header from Read_Header; a failed header's outcome is returned, one without a scan
   --  fails with Invalid_State, a non-progressive frame with Unsupported_Feature.
   --  @param Input The source, positioned at the first scan's data.
   --  @param Blocks Receives the coefficients; it must hold Frames.Total_Blocks blocks, or the decode fails
   --  with Output_Limit_Exceeded before writing.
   --  @return The coefficients' outcome.
   function Decode_Progressive_Coefficients
     (Header : Header_Result;
      Input : not null access Streams.Source'Class;
      Blocks : in out Coefficients.Block_Array) return Coefficient_Result;
end Jpeglib.Internal.Decoder;
