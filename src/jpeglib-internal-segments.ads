with Jpeglib.Internal.Bytes;
with Jpeglib.Results;
with Jpeglib.Streams;

package Jpeglib.Internal.Segments is
   --  Bounded reading of JPEG marker segments: the length field and a payload
   --  that is never read past.

   pragma Preelaborate;

   --  The payload length a segment's length field implies.
   --  @field Valid Whether the declared length covers the field's own two bytes.
   --  @field Payload_Length The declared length minus 2 when Valid, else 0.
   type Payload_Length_Result is record
      Valid : Boolean := False;
      Payload_Length : Byte_Count := 0;
   end record;

   --  The payload length of a segment whose length field holds Declared_Length.
   --  @param Declared_Length The length field's value, which counts the field itself.
   --  @return Valid with the payload length when Declared_Length is at least 2.
   function Decode_Payload_Length (Declared_Length : Byte_Count) return Payload_Length_Result
     with SPARK_Mode => On,
          Post =>
            (if Decode_Payload_Length'Result.Valid then
               Declared_Length >= 2
               and then Decode_Payload_Length'Result.Payload_Length = Declared_Length - 2
             else
               Declared_Length < 2
               and then Decode_Payload_Length'Result.Payload_Length = 0);

   --  Whether a skip of Count bytes made progress and stays within Remaining.
   --  @param Remaining Payload bytes left in the segment.
   --  @param Count Bytes the source reports skipped.
   --  @return True when Count is in 1 .. Remaining.
   function Skip_Count_Is_Bounded (Remaining, Count : Byte_Count) return Boolean
     with SPARK_Mode => On,
          Post =>
            Skip_Count_Is_Bounded'Result =
              (Count > 0 and then Count <= Remaining);

   --  The payload bytes left after skipping Count of Remaining.
   --  @param Remaining Payload bytes left in the segment.
   --  @param Count Bytes skipped, 1 .. Remaining.
   --  @return Remaining - Count.
   function Remaining_After_Skip (Remaining, Count : Byte_Count) return Byte_Count
     with SPARK_Mode => On,
          Pre => Skip_Count_Is_Bounded (Remaining, Count),
          Post => Remaining_After_Skip'Result = Remaining - Count;

   --  A marker segment as its header declares it.
   --  @field Marker The segment's marker code.
   --  @field Marker_Source The source offset of the marker.
   --  @field Length_Source The source offset of the two-byte length field.
   --  @field Declared_Length The length field's value, which counts the field itself.
   --  @field Payload_Length The payload bytes after the length field; 0 when the
   --  length field could not be read or is below 2.
   --  @field Payload_Source The source offset after the length field.
   type Segment_Descriptor is record
      Marker : Marker_Code := 0;
      Marker_Source : Source_Offset := 0;
      Length_Source : Source_Offset := 0;
      Declared_Length : Byte_Count := 0;
      Payload_Length : Byte_Count := 0;
      Payload_Source : Source_Offset := 0;
   end record;

   --  Reads one marker segment's payload from Input, never past its end; the
   --  first failure sticks.
   --  @field Input The source the segment is read from.
   type Segment_Reader (Input : not null access Streams.Source'Class) is limited private;

   --  Reads the length field that follows a marker and opens its segment.
   --  @param Input The source, positioned just after the marker.
   --  @param Marker The marker code read.
   --  @param Marker_Source The source offset of the marker.
   --  @return The reader; its Status fails when the length field cannot be read
   --  or is below 2 (Segment_Invalid_Length).
   function Open
     (Input : not null access Streams.Source'Class;
      Marker : Marker_Code;
      Marker_Source : Source_Offset) return Segment_Reader;

   --  The segment as its header declares it.
   --  @param Object The reader.
   --  @return The segment's descriptor.
   function Descriptor (Object : Segment_Reader) return Segment_Descriptor;
   --  Payload bytes not yet read or skipped.
   --  @param Object The reader.
   --  @return The remaining payload length.
   function Remaining (Object : Segment_Reader) return Byte_Count;
   --  The reader's state.
   --  @param Object The reader.
   --  @return Success, or the first failure of the reader.
   function Status (Object : Segment_Reader) return Results.Result;
   --  Reads the next payload byte; reading past the payload fails with
   --  Segment_Boundary_Exceeded, and after a failure every read returns it.
   --  @param Object The reader.
   --  @return The byte, or the failure.
   function Read_Byte (Object : in out Segment_Reader) return Bytes.Read_Byte_Result;
   --  Skips the rest of the payload.
   --  @param Object The reader.
   --  @return Success, or the failure (also recorded as the reader's Status).
   function Skip_Remaining (Object : in out Segment_Reader) return Results.Result;

private
   --  The reader's state.
   --  @field Input The source the segment is read from.
   --  @field Item The segment's descriptor.
   --  @field Bytes_Remaining Payload bytes not yet read or skipped.
   --  @field Outcome Success, or the first failure, which every later read returns.
   type Segment_Reader (Input : not null access Streams.Source'Class) is limited record
      Item : Segment_Descriptor;
      Bytes_Remaining : Byte_Count := 0;
      Outcome : Results.Result := Results.Success;
   end record;
end Jpeglib.Internal.Segments;
