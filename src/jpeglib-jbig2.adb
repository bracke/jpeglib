with Jpeglib.Errors;
with Jpeglib.Internal.JBIG2_Decoder;
with Jpeglib.Internal.JBIG2_Support;

package body Jpeglib.JBIG2 is

   package Support renames Jpeglib.Internal.JBIG2_Support;
   package Decoder renames Jpeglib.Internal.JBIG2_Decoder;

   function Row_Stride (Info : Page_Info) return Byte_Count is (Byte_Count ((Info.Width + 7) / 8));

   function Required_Length (Info : Page_Info) return Byte_Count is
     (Row_Stride (Info) * Byte_Count (Info.Height));

   procedure Read_Page_Info
     (Data    : Streams.Byte_Array;
      Globals : Streams.Byte_Array;
      Opts    : Options;
      Info    : out Page_Info;
      Result  : out Results.Result;
      Kind    : Organisation := Embedded)
   is
      S : Support.Session;
   begin
      Info := (others => <>);
      Support.Start (S, Opts);
      declare
         Data_Copy    : constant Streams.Const_Byte_Array_Access := Support.Copy_Input (S, Data);
         Globals_Copy : constant Streams.Const_Byte_Array_Access := Support.Copy_Input (S, Globals);
      begin
         Decoder.Read_Info (S, Data_Copy, Globals_Copy, Kind, Info);
      end;
      Result := Results.Success;
   exception
      when Support.Decode_Failure =>
         Info := (others => <>);
         Result := Results.Failure (Support.Error_Of (S));
      when Storage_Error =>
         Info := (others => <>);
         Result := Results.Failure (Errors.Output_Limit_Exceeded);
      when others =>
         Support.Record_Internal (S, "internal");
         Info := (others => <>);
         Result := Results.Failure (Support.Error_Of (S));
   end Read_Page_Info;

   procedure Decode
     (Data    : Streams.Byte_Array;
      Globals : Streams.Byte_Array;
      Opts    : Options;
      Info    : Page_Info;
      Output  : in out Streams.Byte_Array;
      Height  : out Natural;
      Result  : out Results.Result;
      Kind    : Organisation := Embedded)
   is
      S : Support.Session;
   begin
      Height := 0;
      if Info.Width = 0 or else Info.Height = 0 then
         Result := Results.Failure (Errors.Invalid_State);
         return;
      elsif Byte_Count (Output'Length) < Required_Length (Info) then
         Result := Results.Failure (Errors.Output_Limit_Exceeded);
         return;
      end if;
      Support.Start (S, Opts);
      declare
         Data_Copy    : constant Streams.Const_Byte_Array_Access := Support.Copy_Input (S, Data);
         Globals_Copy : constant Streams.Const_Byte_Array_Access := Support.Copy_Input (S, Globals);
         Page         : Support.Bitmap;
      begin
         Decoder.Decode_Page (S, Data_Copy, Globals_Copy, Kind, Info, Page);
         Output (Output'First .. Output'First + Page.Data'Length - 1) := Page.Data.all;
         Height := Info.Height;
      end;
      Result := Results.Success;
   exception
      when Support.Decode_Failure =>
         Height := 0;
         Result := Results.Failure (Support.Error_Of (S));
      when Storage_Error =>
         Height := 0;
         Result := Results.Failure (Errors.Output_Limit_Exceeded);
      when others =>
         Support.Record_Internal (S, "internal");
         Height := 0;
         Result := Results.Failure (Support.Error_Of (S));
   end Decode;

end Jpeglib.JBIG2;
