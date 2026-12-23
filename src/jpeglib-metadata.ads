with Jpeglib.Streams;

--  @summary
--  Metadata (APPn and COM segment) policies, kinds and summaries for the
--  JPEG decoder and encoder.
--  @description
--  Whatever the policy, the decoder recognises each segment's kind and
--  reads what it needs from known ones (the ICC profile chunk, the Exif
--  orientation, the Adobe APP14 transform); the policy decides what is kept.
--  Retained payloads go to the caller's Decoding.Options.Metadata_Buffer;
--  without one, no payload is retained.
package Jpeglib.Metadata is
   pragma Preelaborate;

   --  What the decoder keeps of the metadata segments it reads.
   --  @enum Discard_All Keeps no summary and no payload.
   --  @enum Parse_Known_Without_Retention Keeps summaries of segments of known
   --  kinds (not Unknown_APP), no payload.
   --  @enum Preserve_Known Keeps summaries and payloads of segments of known kinds.
   --  @enum Preserve_Selected Keeps summaries and payloads of the kinds in
   --  Decoding.Options.Selected_Metadata.
   --  @enum Preserve_All_Bounded Keeps summaries and payloads of every segment,
   --  within the buffer and the limits.
   --  @enum Stream_To_Callback Keeps summaries of segments of known kinds and
   --  passes every segment's payload to Decoding.Options.Metadata_Callback, when set.
   type Metadata_Policy is
     (Discard_All,
      Parse_Known_Without_Retention,
      Preserve_Known,
      Preserve_Selected,
      Preserve_All_Bounded,
      Stream_To_Callback);

   --  A metadata segment's kind, from its marker and identifier prefix.
   --  @enum JFIF APP0 with identifier "JFIF".
   --  @enum JFXX APP0 with identifier "JFXX" (JFIF extension).
   --  @enum Adobe_APP14 Any APP14 segment.
   --  @enum Photoshop_APP13 APP13 with identifier "Photoshop 3.0".
   --  @enum ICC APP2 with identifier "ICC_PROFILE": an ICC profile chunk.
   --  @enum Exif APP1 with identifier "Exif" followed by two zero bytes.
   --  @enum XMP APP1 with the XMP namespace identifier.
   --  @enum Extended_XMP APP1 with the extended XMP namespace identifier.
   --  @enum Comment A COM segment.
   --  @enum Unknown_APP Any other APPn segment.
   type Metadata_Kind is
     (JFIF,
      JFXX,
      Adobe_APP14,
      Photoshop_APP13,
      ICC,
      Exif,
      XMP,
      Extended_XMP,
      Comment,
      Unknown_APP);
   --  A set of metadata kinds; True for a member.
   type Kind_Set is array (Metadata_Kind) of Boolean;

   --  The Exif (TIFF) Orientation tag: how the stored image must be
   --  transformed for display.
   --  @enum Orientation_Unknown No tag, or a value outside 1 .. 8.
   --  @enum Orientation_Normal Value 1: as stored.
   --  @enum Orientation_Mirror_Horizontal Value 2: mirrored left to right.
   --  @enum Orientation_Rotate_180 Value 3: rotated by 180 degrees.
   --  @enum Orientation_Mirror_Vertical Value 4: mirrored top to bottom.
   --  @enum Orientation_Transpose Value 5: mirrored across the main diagonal.
   --  @enum Orientation_Rotate_90 Value 6: rotated 90 degrees clockwise.
   --  @enum Orientation_Transverse Value 7: mirrored across the anti-diagonal.
   --  @enum Orientation_Rotate_270 Value 8: rotated 270 degrees clockwise.
   type Exif_Orientation is
     (Orientation_Unknown,
      Orientation_Normal,
      Orientation_Mirror_Horizontal,
      Orientation_Rotate_180,
      Orientation_Mirror_Vertical,
      Orientation_Transpose,
      Orientation_Rotate_90,
      Orientation_Transverse,
      Orientation_Rotate_270);

   --  One metadata segment the decoder kept a summary of.
   --  @field Marker The segment's marker (APPn or COM).
   --  @field Kind The segment's kind.
   --  @field Source The source offset of the segment's marker.
   --  @field Payload_Length The payload bytes after the length field.
   --  @field Payload_Offset Where the retained payload starts in the metadata
   --  buffer (0-based); 0 when nothing was retained.
   --  @field Retained_Length Bytes retained in the metadata buffer: the payload,
   --  for ICC without its APP2 ICC header; 0 when nothing was retained.
   type Segment_Summary is record
      Marker : Marker_Code := 0;
      Kind : Metadata_Kind := Unknown_APP;
      Source : Source_Offset := 0;
      Payload_Length : Byte_Count := 0;
      Payload_Offset : Byte_Count := 0;
      Retained_Length : Byte_Count := 0;
   end record;

   --  The most segment summaries a decoded header keeps (later segments get
   --  none) and the most metadata segments an encoder accepts.
   Max_Header_Summaries : constant := 16;
   --  An index into a Segment_Summary_Array.
   type Segment_Summary_Index is range 1 .. Max_Header_Summaries;
   --  Segment summaries in stream order.
   type Segment_Summary_Array is array (Segment_Summary_Index) of Segment_Summary;

   --  A metadata segment for an encoder to write.
   --  @field Marker The segment's marker: APPn or COM.
   --  @field Payload The payload written after the length field; not copied, so
   --  it must stay valid until the encode is done.
   type Encode_Segment is record
      Marker : Marker_Code := 0;
      Payload : Streams.Const_Byte_Array_Access := null;
   end record;

   --  Metadata segments to write, in order.
   type Encode_Segment_Array is array (Positive range <>) of Encode_Segment;
   --  No metadata segments.
   No_Encode_Segments : constant Encode_Segment_Array (1 .. 0) := [];

   --  A step of streaming one segment to the metadata callback.
   --  @enum Segment_Begin The segment starts; Chunk is null.
   --  @enum Segment_Data One payload byte, in Chunk.
   --  @enum Segment_End The segment ends; Chunk is null.
   type Callback_Event is (Segment_Begin, Segment_Data, Segment_End);

   --  What the metadata callback receives with each event.
   --  @field Marker The segment's marker.
   --  @field Kind The segment's kind.
   --  @field Source The source offset of the segment's marker.
   --  @field Declared_Payload_Length The payload bytes after the length field.
   --  @field Chunk_Offset The offset of Chunk in the payload; at Segment_End, the
   --  payload bytes delivered.
   --  @field Chunk The payload byte of a Segment_Data event, valid only during the
   --  call; null for the other events.
   type Callback_View is record
      Marker : Marker_Code;
      Kind : Metadata_Kind;
      Source : Source_Offset;
      Declared_Payload_Length : Byte_Count;
      Chunk_Offset : Byte_Count;
      Chunk : Streams.Const_Byte_Array_Access;
   end record;

   --  Receives streamed metadata under Stream_To_Callback.
   --  @param Event The step.
   --  @param View The segment and the data of the step.
   type Callback_Access is access procedure (Event : Callback_Event; View : Callback_View);
end Jpeglib.Metadata;
