with Jpeglib.Errors;

package body Jpeglib.Internal.J2K.Boxes is


   Box_Signature : constant := 16#6A50_2020#;   --  'jP  '
   Box_File_Type : constant := 16#6674_7970#;   --  'ftyp'
   Box_Header    : constant := 16#6A70_3268#;   --  'jp2h'
   Box_Image_Hdr : constant := 16#6968_6472#;   --  'ihdr'
   Box_Colour    : constant := 16#636F_6C72#;   --  'colr'
   Box_Palette   : constant := 16#7063_6C72#;   --  'pclr'
   Box_Map       : constant := 16#636D_6170#;   --  'cmap'
   Box_Channels  : constant := 16#6364_6566#;   --  'cdef'
   Box_Code      : constant := 16#6A70_3263#;   --  'jp2c'
   Brand_JP2     : constant := 16#6A70_3220#;   --  'jp2 '
   Brand_JPX     : constant := 16#6A70_7820#;   --  'jpx '

   --  Superboxes whose contents are walked (and so bounded in depth).
   function Is_Superbox (Kind : Int64) return Boolean is
     (Kind in Box_Header
            | 16#7265_7320#    --  res
            | 16#7569_6E66#    --  uinf
            | 16#6173_6F63#    --  asoc
            | 16#6A70_6368#    --  jpch
            | 16#6A70_6C68#    --  jplh
            | 16#6367_7270#    --  cgrp
            | 16#6674_626C#    --  ftbl
            | 16#636F_6D70#);  --  comp

   procedure Parse (S : in out Session; Data : Streams.Byte_Array; Item : out Container) is
      First : constant Int64 := Int64 (Data'First);
      Last  : constant Int64 := Int64 (Data'Last);

      Seen_Header : Boolean := False;
      Seen_Colour : Boolean := False;
      Seen_Image  : Boolean := False;
      Found_Code  : Boolean := False;

      procedure Read_Image_Header (P, L : Int64) is
      begin
         if L - P + 1 /= 14 then
            Fail (S, Errors.Segment_Invalid_Length, P);
         end if;
         if U32 (S, Data, P, L) = 0 or else U32 (S, Data, P + 4, L) = 0 or else U16 (S, Data, P + 8, L) = 0 then
            Fail (S, Errors.Frame_Invalid_Definition, P);
         end if;
         if U8 (S, Data, P + 11, L) /= 7 then
            Fail (S, Errors.Unsupported_Feature, P + 11);   --  not a JPEG 2000 codestream
         end if;
         Seen_Image := True;
      end Read_Image_Header;

      procedure Read_Colour (P, L : Int64) is
         Method : Int64;
      begin
         if Seen_Colour then
            return;   --  the first colr box applies
         end if;
         Seen_Colour := True;
         Method := U8 (S, Data, P, L);
         if L - P + 1 < 3 then
            Fail (S, Errors.Segment_Invalid_Length, P);
         end if;
         case Method is
            when 1 =>
               if L - P + 1 < 7 then
                  Fail (S, Errors.Segment_Invalid_Length, P);
               end if;
               Item.Colour := JPEG2000.Enumerated;
               Item.Colour_Space := Interfaces.Unsigned_32 (U32 (S, Data, P + 3, L));
            when 2 | 3 =>
               Item.Colour := (if Method = 2 then JPEG2000.Restricted_ICC else JPEG2000.Any_ICC);
               Item.ICC_First := P + 3;
               Item.ICC_Length := L - P - 2;
            when others =>
               Item.Colour := JPEG2000.Other_Method;
         end case;
      end Read_Colour;

      procedure Read_Palette (P, L : Int64) is
         Entries : constant Int64 := U16 (S, Data, P, L);
         Columns : constant Int64 := U8 (S, Data, P + 2, L);
         Offset  : Natural := 0;
         Table   : Int64;
      begin
         if Item.Palette_Entries /= 0 then
            Fail (S, Errors.Table_Invalid_Definition, P);
         end if;
         if Entries not in 1 .. 1_024 or else Columns not in 1 .. Max_Palette_Columns then
            Fail (S, Errors.Table_Invalid_Definition, P);
         end if;
         for K in 1 .. Natural (Columns) loop
            declare
               B : constant Int64 := U8 (S, Data, P + 2 + Int64 (K), L);
               Depth : constant Natural := Natural (B mod 128) + 1;
            begin
               if Depth > 38 then
                  Fail (S, Errors.Table_Invalid_Definition, P + 2 + Int64 (K));
               end if;
               Item.Columns (K) :=
                 (Precision => Depth, Signed => B >= 128, Bytes => (Depth + 7) / 8, Offset => Offset);
               Offset := Offset + (Depth + 7) / 8;
            end;
         end loop;
         Table := P + 3 + Columns;
         if Table - 1 + Entries * Int64 (Offset) > L then
            Fail (S, Errors.Segment_Invalid_Length, P);
         end if;
         Item.Palette_Entries := Natural (Entries);
         Item.Palette_Columns := Natural (Columns);
         Item.Row_Bytes := Offset;
         Item.Palette_First := Table;
      end Read_Palette;

      procedure Read_Map (P, L : Int64) is
         Count : constant Int64 := (L - P + 1) / 4;
      begin
         if Item.Mappings /= 0 or else (L - P + 1) mod 4 /= 0 or else Count not in 1 .. JPEG2000.Max_Channels then
            Fail (S, Errors.Table_Invalid_Definition, P);
         end if;
         for K in 1 .. Natural (Count) loop
            declare
               Q    : constant Int64 := P + 4 * Int64 (K - 1);
               Kind : constant Int64 := U8 (S, Data, Q + 2, L);
            begin
               if Kind > 1 then
                  Fail (S, Errors.Table_Invalid_Definition, Q + 2);
               end if;
               Item.Map (K) :=
                 (Component => Natural (U16 (S, Data, Q, L)),
                  Palette   => Kind = 1,
                  Column    => Natural (U8 (S, Data, Q + 3, L)));
            end;
         end loop;
         Item.Mappings := Natural (Count);
      end Read_Map;

      procedure Read_Definitions (P, L : Int64) is
         Count : constant Int64 := U16 (S, Data, P, L);
      begin
         if Item.Definitions /= 0 or else Count not in 1 .. JPEG2000.Max_Channels
           or else L - P + 1 /= 2 + 6 * Count
         then
            Fail (S, Errors.Table_Invalid_Definition, P);
         end if;
         for K in 1 .. Natural (Count) loop
            declare
               Q : constant Int64 := P + 2 + 6 * Int64 (K - 1);
            begin
               Item.Defs (K) :=
                 (Channel     => Natural (U16 (S, Data, Q, L)),
                  Kind        => Natural (U16 (S, Data, Q + 2, L)),
                  Association => Natural (U16 (S, Data, Q + 4, L)));
            end;
         end loop;
         Item.Definitions := Natural (Count);
      end Read_Definitions;

      procedure Read_File_Type (P, L : Int64) is
         Brand : constant Int64 := U32 (S, Data, P, L);
         Readable : Boolean := Brand = Brand_JP2 or else Brand = Brand_JPX;
         Q : Int64 := P + 8;
      begin
         if L - P + 1 < 8 or else (L - P + 1) mod 4 /= 0 then
            Fail (S, Errors.Segment_Invalid_Length, P);
         end if;
         while Q + 3 <= L loop
            if U32 (S, Data, Q, L) = Brand_JP2 then
               Readable := True;
            end if;
            Q := Q + 4;
         end loop;
         if not Readable then
            Fail (S, Errors.Unsupported_Feature, P);   --  JPM, MJ2 or another family member
         end if;
      end Read_File_Type;

      procedure Walk (P_First, P_Last : Int64; Depth : Natural; In_Header : Boolean) is
         P : Int64 := P_First;
      begin
         if Depth > S.Opts.Max_Box_Depth then
            Fail (S, Errors.Metadata_Limit_Exceeded, P_First, Int64 (Depth));
         end if;
         while P <= P_Last and then not Found_Code loop
            Advance (S, 8);
            declare
               Length : Int64 := U32 (S, Data, P, P_Last);
               Kind   : constant Int64 := U32 (S, Data, P + 4, P_Last);
               Header : Int64 := 8;
               Box_Last : Int64;
            begin
               if Length = 1 then
                  if U32 (S, Data, P + 8, P_Last) >= 2 ** 31 then
                     Fail (S, Errors.Segment_Invalid_Length, P);
                  end if;
                  Length := U32 (S, Data, P + 8, P_Last) * 2 ** 32 + U32 (S, Data, P + 12, P_Last);
                  Header := 16;
               elsif Length = 0 then
                  Length := P_Last - P + 1;
               end if;
               if Length < Header then
                  Fail (S, Errors.Segment_Invalid_Length, P);
               elsif Length > P_Last - P + 1 then
                  Fail (S, Errors.Source_Unexpected_EOI, P);
               end if;
               Box_Last := P + Length - 1;
               if In_Header then
                  case Kind is
                     when Box_Image_Hdr => Read_Image_Header (P + Header, Box_Last);
                     when Box_Colour => Read_Colour (P + Header, Box_Last);
                     when Box_Palette => Read_Palette (P + Header, Box_Last);
                     when Box_Map => Read_Map (P + Header, Box_Last);
                     when Box_Channels => Read_Definitions (P + Header, Box_Last);
                     when others =>
                        if Is_Superbox (Kind) then
                           Walk (P + Header, Box_Last, Depth + 1, False);
                        end if;
                  end case;
               elsif Depth = 1 and then Kind = Box_Header then
                  if not Seen_Header then
                     Seen_Header := True;
                     Walk (P + Header, Box_Last, Depth + 1, True);
                     if not Seen_Image then
                        Fail (S, Errors.Frame_Invalid_Definition, P);
                     end if;
                  end if;
               elsif Depth = 1 and then Kind = Box_Code then
                  if not Seen_Header then
                     Fail (S, Errors.Marker_Unexpected, P);   --  jp2c before jp2h
                  end if;
                  Item.Codestream_First := P + Header;
                  Item.Codestream_Last := Box_Last;
                  Found_Code := True;
               elsif Is_Superbox (Kind) then
                  Walk (P + Header, Box_Last, Depth + 1, False);
               end if;
               P := Box_Last + 1;
            end;
         end loop;
      end Walk;

   begin
      Item := (others => <>);
      if Last - First + 1 >= 2 and then Data (Data'First) = 16#FF# and then Data (Data'First + 1) = 16#4F# then
         Item.Codestream_First := First;
         Item.Codestream_Last := Last;
         return;
      end if;
      --  Signature box, then the file type box.
      if U32 (S, Data, First, Last) /= 12 or else U32 (S, Data, First + 4, Last) /= Box_Signature
        or else U32 (S, Data, First + 8, Last) /= 16#0D0A_870A#
      then
         Fail (S, Errors.Marker_Expected, First);
      end if;
      Item.Is_JP2 := True;
      declare
         P      : constant Int64 := First + 12;
         Length : constant Int64 := U32 (S, Data, P, Last);
      begin
         if U32 (S, Data, P + 4, Last) /= Box_File_Type then
            Fail (S, Errors.Marker_Expected, P);
         elsif Length < 16 or else Length > Last - P + 1 then
            Fail (S, Errors.Segment_Invalid_Length, P);
         end if;
         Read_File_Type (P + 8, P + Length - 1);
         Walk (P + Length, Last, 1, False);
      end;
      if not Seen_Header then
         Fail (S, Errors.Marker_Expected, Last);
      elsif not Found_Code then
         Fail (S, Errors.Source_Unexpected_EOI, Last);
      elsif Item.Palette_Entries /= 0 and then Item.Mappings = 0 then
         Fail (S, Errors.Table_Invalid_Definition);   --  a palette needs a component mapping
      end if;
   end Parse;

   function Palette_Value
     (Item : Container; Data : Streams.Byte_Array; Entry_Index, Column : Natural) return Int64
   is
      C     : constant Palette_Column := Item.Columns (Column + 1);
      Start : constant Int64 := Item.Palette_First + Int64 (Entry_Index) * Int64 (Item.Row_Bytes) + Int64 (C.Offset);
      Value : Int64 := 0;
   begin
      for K in 0 .. C.Bytes - 1 loop
         Value := Value * 256 + Int64 (Data (Positive (Start + Int64 (K))));
      end loop;
      Value := Value mod Pow2 (C.Precision);
      if C.Signed and then Value >= Pow2 (C.Precision - 1) then
         Value := Value - Pow2 (C.Precision);
      end if;
      return Value;
   end Palette_Value;

end Jpeglib.Internal.J2K.Boxes;
