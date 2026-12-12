with Jpeglib.Results;
with Jpeglib.Streams;

package Jpeglib.Internal.Bytes is
   pragma Preelaborate;

   type Read_Byte_Result is record
      Outcome : Results.Result := Results.Success;
      Source : Source_Offset := 0;
      Value : Byte := 0;
      End_Of_Input : Boolean := False;
   end record;

   type Read_U16_Result is record
      Outcome : Results.Result := Results.Success;
      Source : Source_Offset := 0;
      Value : Natural range 0 .. 65_535 := 0;
      End_Of_Input : Boolean := False;
   end record;

   --  Read byte.
   --  @param Input See package contract for this parameter.
   --  @return Operation result.
   function Read_Byte (Input : in out Streams.Source'Class) return Read_Byte_Result;
   --  The result Read_Byte gives for a one-byte read of a source.
   --  @param Read_Result What the source's Read returned.
   --  @param Start The source's offset before the read.
   --  @param Value The byte read, when one was.
   --  @return Operation result.
   function Classify_Read
     (Read_Result : Streams.Source_Result;
      Start : Source_Offset;
      Value : Byte) return Read_Byte_Result;
   --  Read big endian u16.
   --  @param Input See package contract for this parameter.
   --  @return Operation result.
   function Read_Big_Endian_U16 (Input : in out Streams.Source'Class) return Read_U16_Result;
end Jpeglib.Internal.Bytes;
