package body Jpeglib_Testing.Hierarchical_Streams is
   use type Jpeglib.Byte;
   use type Jpeglib.Streams.Byte_Array;

   --  The frame header parameters Frame (Lf onwards) with every Tq zero, as a DHP segment has them (B.3.2).
   function DHP_Parameters (Frame : Jpeglib.Streams.Byte_Array) return Jpeglib.Streams.Byte_Array is
      Result : Jpeglib.Streams.Byte_Array := Frame;
      Offset : Natural := Result'First + 10;
   begin
      while Offset <= Result'Last loop
         Result (Offset) := 0;
         Offset := Offset + 3;
      end loop;
      return Result;
   end DHP_Parameters;

   function Hierarchical_From_Differential
     (Storage : Jpeglib.Streams.Byte_Array) return Jpeglib.Streams.Byte_Array
   is
      Position : Natural := Storage'First + 2;
      DHP_Position : Natural := 0;
      DHP_Length : Natural := 0;
   begin
      while Position + 3 <= Storage'Last and then Storage (Position) = 16#FF# loop
         --  TEM and RSTm have no length field (T.81 B.1.1.3).
         while Position + 3 <= Storage'Last and then Storage (Position + 1) in 16#01# | 16#D0# .. 16#D7# loop
            Position := Position + 2;
         end loop;
         exit when Position + 3 > Storage'Last
           or else Position + 1 + Natural (Storage (Position + 2)) * 256 + Natural (Storage (Position + 3))
                   > Storage'Last;
         declare
            Code : constant Jpeglib.Byte := Storage (Position + 1);
            Length : constant Natural :=
              Natural (Storage (Position + 2)) * 256 + Natural (Storage (Position + 3));
            Differential : constant Boolean := Code in 16#C5# | 16#C6# | 16#C7# | 16#CD# | 16#CE# | 16#CF#;
            Parameters : constant Jpeglib.Streams.Byte_Array :=
              DHP_Parameters (Storage (Position + 2 .. Position + 1 + Length));
            Frame_Marker : constant Jpeglib.Streams.Byte_Array :=
              [16#FF#, (if Differential then Code - 4 else Code)];
         begin
            if Code = 16#DE# then
               DHP_Position := Position;
               DHP_Length := Length;
            elsif Differential or else Code in 16#C0# .. 16#C3# | 16#C9# .. 16#CB# then
               if DHP_Position /= 0 and then DHP_Length < 8 then
                  return
                    Storage (Storage'First .. DHP_Position + 1)
                    & Parameters
                    & Storage (DHP_Position + 2 + DHP_Length .. Position - 1)
                    & Frame_Marker
                    & Storage (Position + 2 .. Storage'Last);
               elsif DHP_Position = 0 and then Differential then
                  return
                    Storage (Storage'First .. Position - 1)
                    & [16#FF#, 16#DE#]
                    & Parameters
                    & Frame_Marker
                    & Storage (Position + 2 .. Storage'Last);
               elsif Differential then
                  return
                    Storage (Storage'First .. Position - 1) & Frame_Marker & Storage (Position + 2 .. Storage'Last);
               end if;
               return Storage;
            end if;
            Position := Position + 2 + Length;
         end;
      end loop;
      return Storage;
   end Hierarchical_From_Differential;

end Jpeglib_Testing.Hierarchical_Streams;
