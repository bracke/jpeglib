with Jpeglib.Errors;

package body Jpeglib.Internal.Polling_Sources is
   --  Counts Amount bytes; polls each Poll_Bytes. False once stopped.
   function Go_On (Object : in out Polling_Source; Amount : Byte_Count) return Boolean is
   begin
      if not Object.Stopped then
         if Amount >= Poll_Bytes - Object.Since then
            Object.Since := 0;
            Object.Stopped := not Object.Continue.all;
         else
            Object.Since := Object.Since + Amount;
         end if;
      end if;
      return not Object.Stopped;
   end Go_On;

   overriding function Read (Object : in out Polling_Source; Buffer : out Streams.Byte_Array)
                             return Streams.Source_Result is
   begin
      if not Go_On (Object, Byte_Count (Buffer'Length)) then
         Buffer := [others => 0];
         return (Result => Errors.Make (Errors.Operation_Cancelled), Count => 0, End_Of_Input => False);
      end if;
      return Streams.Read (Object.Inner.all, Buffer);
   end Read;

   overriding function Offset (Object : Polling_Source) return Source_Offset is (Streams.Offset (Object.Inner.all));

   overriding function Skip (Object : in out Polling_Source; Count : Byte_Count) return Streams.Source_Result is
   begin
      if not Go_On (Object, Count) then
         return (Result => Errors.Make (Errors.Operation_Cancelled), Count => 0, End_Of_Input => False);
      end if;
      return Streams.Skip (Object.Inner.all, Count);
   end Skip;

   function Direct_Bytes (Object : Polling_Source) return Natural is
     (if Object.Stopped then 0 else Natural (Poll_Bytes - Object.Since - 1));

   procedure Count_Direct (Object : in out Polling_Source; Count : Natural) is
   begin
      Object.Since := Object.Since + Byte_Count (Count);
   end Count_Direct;
end Jpeglib.Internal.Polling_Sources;
