with Jpeglib.Streams;

--  @summary
--  The source a decoder reads through when its caller can cancel the decode.
package Jpeglib.Internal.Polling_Sources is
   pragma Preelaborate;

   --  The caller is asked whether to go on once per this many bytes read.
   Poll_Bytes : constant Byte_Count := 4_096;

   --  Another source, asking Continue about going on as it is read.
   --  @field Inner The source of the bytes.
   --  @field Continue The caller's answer: True to go on, False to cancel.
   --  @field Since The bytes counted since Continue was last asked.
   --  @field Stopped Whether Continue has said no; every read fails from then on.
   type Polling_Source is limited new Streams.Source with record
      Inner : access Streams.Source'Class;
      Continue : access function return Boolean;
      Since : Byte_Count := 0;
      Stopped : Boolean := False;
   end record;

   --  Reads from Inner, asking Continue first when it is due.
   --  @param Object The source.
   --  @param Buffer The bytes read; zeros once stopped.
   --  @return What Inner returned, or Operation_Cancelled once stopped.
   overriding function Read (Object : in out Polling_Source; Buffer : out Streams.Byte_Array)
                             return Streams.Source_Result;
   --  The position in Inner.
   --  @param Object The source.
   --  @return Inner's offset.
   overriding function Offset (Object : Polling_Source) return Source_Offset;
   --  Skips bytes of Inner, asking Continue first when it is due.
   --  @param Object The source.
   --  @param Count The number of bytes to skip.
   --  @return What Inner returned, or Operation_Cancelled once stopped.
   overriding function Skip (Object : in out Polling_Source; Count : Byte_Count) return Streams.Source_Result;

   --  How many bytes may be taken from Inner directly, and then counted with Count_Direct, before Continue has
   --  to be asked.
   --  @param Object The source.
   --  @return The number of bytes; 0 once stopped.
   function Direct_Bytes (Object : Polling_Source) return Natural
     with Post => Direct_Bytes'Result < Natural (Poll_Bytes);

   --  Counts bytes that were taken from Inner directly, as reading them through Object would have.
   --  @param Object The source.
   --  @param Count The number of bytes taken.
   procedure Count_Direct (Object : in out Polling_Source; Count : Natural)
     with Pre => Count <= Direct_Bytes (Object);
end Jpeglib.Internal.Polling_Sources;
