with Jpeglib.Errors;
with Jpeglib.Internal.Heap_Boxes;

package body Jpeglib.Internal.J2K.Boxes is

   --  Containers on the heap: one is ten kilobytes.
   package Container_Boxes is new Jpeglib.Internal.Heap_Boxes (Container);

   use type Interfaces.Unsigned_32;


   Box_Signature : constant := 16#6A50_2020#;   --  'jP  '
   Box_File_Type : constant := 16#6674_7970#;   --  'ftyp'
   Box_Header    : constant := 16#6A70_3268#;   --  'jp2h'
   Box_Image_Hdr : constant := 16#6968_6472#;   --  'ihdr'
   Box_Colour    : constant := 16#636F_6C72#;   --  'colr'
   Box_Palette   : constant := 16#7063_6C72#;   --  'pclr'
   Box_Map       : constant := 16#636D_6170#;   --  'cmap'
   Box_Channels  : constant := 16#6364_6566#;   --  'cdef'
   Box_Code      : constant := 16#6A70_3263#;   --  'jp2c'
   --  JPX (ISO/IEC 15444-2 M.11).
   Box_Requirements : constant := 16#7272_6571#;   --  'rreq', M.11.1
   Box_Fragments    : constant := 16#6674_626C#;   --  'ftbl', M.11.3
   Box_Fragment_Lst : constant := 16#666C_7374#;   --  'flst', M.11.3.1
   Box_Cross_Ref    : constant := 16#6372_6566#;   --  'cref', M.11.4
   Box_Code_Header  : constant := 16#6A70_6368#;   --  'jpch', M.11.6
   Box_Layer_Header : constant := 16#6A70_6C68#;   --  'jplh', M.11.7
   Box_Colour_Group : constant := 16#6367_7270#;   --  'cgrp', M.11.7.1
   Box_Opacity      : constant := 16#6F70_6374#;   --  'opct', M.11.7.6
   Box_Registration : constant := 16#6372_6567#;   --  'creg', M.11.7.7
   Box_Pixel_Format : constant := 16#7078_666D#;   --  'pxfm', M.11.7.8
   Box_Bits         : constant := 16#6270_6363#;   --  'bpcc'
   Box_Resolution   : constant := 16#7265_7320#;   --  'res '
   Box_Layer_Ext    : constant := 16#6A63_6C78#;   --  'jclx', M.11.21
   Box_Multi_Code   : constant := 16#6A32_6378#;   --  'j2cx', M.11.23
   Brand_JP2     : constant := 16#6A70_3220#;   --  'jp2 '
   Brand_JPX     : constant := 16#6A70_7820#;   --  'jpx '
   Brand_JPXB    : constant := 16#6A70_7862#;   --  'jpxb', JPX baseline (M.9.2.3)

   --  Superboxes whose contents are walked (and so bounded in depth).
   function Is_Superbox (Kind : Int64) return Boolean is
     (Kind in Box_Header
            | Box_Resolution
            | 16#7569_6E66#    --  uinf
            | 16#6173_6F63#    --  asoc
            | Box_Code_Header
            | Box_Layer_Header
            | Box_Colour_Group
            | Box_Fragments
            | Box_Layer_Ext
            | Box_Multi_Code
            | 16#636F_6D70#);  --  comp

   --  Where a header box is read: the jp2h box, the first jpch box, the
   --  first jplh box, or a cgrp box within it.
   type Header_Context is (In_JP2_Header, In_Code_Header, In_Layer_Header, In_Colour_Group);

   procedure Parse (S : in out Session; Data : Streams.Byte_Array; Item : out Container) is
      First : constant Int64 := Int64 (Data'First);
      Last  : constant Int64 := Int64 (Data'Last);

      Seen_Header       : Boolean := False;
      Seen_Code_Header  : Boolean := False;
      Seen_Layer_Header : Boolean := False;
      Seen_Requirements : Boolean := False;
      Seen_Layer_Ext    : Boolean := False;
      Found_Code        : Boolean := False;

      --  The jpch and jplh boxes of codestream 0 and compositing layer 0.
      Code_Header_Box  : Container_Boxes.Holder;
      Layer_Header_Box : Container_Boxes.Holder;
      Code_Header  : Container renames Code_Header_Box.Item.all;
      Layer_Header : Container renames Layer_Header_Box.Item.all;

      procedure Read_Image_Header (Into : in out Container; P, L : Int64) is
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
         Into.Has_Image := True;
      end Read_Image_Header;

      --  JP2 (I.5.3.3): the first colr box applies. JPX (M.3.1, M.11.7.2):
      --  of the boxes with a method this decoder interprets (1, 2, 3), the
      --  one with the highest PREC, then the lowest APPROX (1 .. 4; 0, which
      --  M.11.7.2 forbids in JPX, ranks last), then the first. Methods 4
      --  (vendor), 5 (parameterized) and reserved ones are skipped; when no
      --  box is usable the method is reported as Other_Method.
      procedure Read_Colour (Into : in out Container; P, L : Int64) is
         Method : Int64;
         Prec   : Integer;
         Approx : Natural;
         function Rank (A : Natural) return Natural is (if A in 1 .. 4 then A else 5);
      begin
         if Into.Colour_Seen and then not Item.Is_JPX then
            return;   --  the first colr box applies
         end if;
         if L - P + 1 < 3 then
            Fail (S, Errors.Segment_Invalid_Length, P);
         end if;
         Method := U8 (S, Data, P, L);
         Prec := Integer (U8 (S, Data, P + 1, L));
         if Prec >= 128 then
            Prec := Prec - 256;
         end if;
         Approx := Natural (U8 (S, Data, P + 2, L));
         if Method not in 1 .. 3 then
            if not Into.Colour_Seen then
               Into.Colour := JPEG2000.Other_Method;
               Into.Colour_Seen := True;
            end if;
            return;
         end if;
         if Method = 1 and then L - P + 1 < 7 then
            Fail (S, Errors.Segment_Invalid_Length, P);
         end if;
         if Into.Colour_Usable
           and then (Prec < Into.Precedence
                     or else (Prec = Into.Precedence and then Rank (Approx) >= Rank (Into.Approximation)))
         then
            return;   --  the box already chosen takes precedence
         end if;
         Into.Colour_Seen := True;
         Into.Colour_Usable := True;
         Into.Precedence := Prec;
         Into.Approximation := Approx;
         Into.Colour_Space := 0;
         Into.ICC_First := 0;
         Into.ICC_Length := 0;
         Into.Parameter_Count := 0;
         Into.Parameters := [others => 0];
         case Method is
            when 1 =>
               Into.Colour := JPEG2000.Enumerated;
               Into.Colour_Space := Interfaces.Unsigned_32 (U32 (S, Data, P + 3, L));
               --  EP (M.11.7.3.1, M.11.7.4): all bytes after EnumCS; for
               --  CIELab (14) none or RL, OL, RA, OA, RB, OB, IL, for CIEJab
               --  (19) none or RJ, OJ, RA, OA, RB, OB.
               if Item.Is_JPX and then Into.Colour_Space in 14 | 19 and then L - P + 1 > 7 then
                  declare
                     Count : constant Natural := (if Into.Colour_Space = 14 then 7 else 6);
                  begin
                     if L - P + 1 /= 7 + 4 * Int64 (Count) then
                        Fail (S, Errors.Segment_Invalid_Length, P);
                     end if;
                     for K in 1 .. Count loop
                        Into.Parameters (K) := Interfaces.Unsigned_32 (U32 (S, Data, P + 3 + 4 * Int64 (K), L));
                     end loop;
                     Into.Parameter_Count := Count;
                  end;
               end if;
            when others =>
               Into.Colour := (if Method = 2 then JPEG2000.Restricted_ICC else JPEG2000.Any_ICC);
               Into.ICC_First := P + 3;
               Into.ICC_Length := L - P - 2;
         end case;
      end Read_Colour;

      procedure Read_Palette (Into : in out Container; P, L : Int64) is
         Entries : constant Int64 := U16 (S, Data, P, L);
         Columns : constant Int64 := U8 (S, Data, P + 2, L);
         Offset  : Natural := 0;
         Table   : Int64;
      begin
         if Into.Palette_Entries /= 0 then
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
               Into.Columns (K) :=
                 (Precision => Depth, Signed => B >= 128, Bytes => (Depth + 7) / 8, Offset => Offset);
               Offset := Offset + (Depth + 7) / 8;
            end;
         end loop;
         Table := P + 3 + Columns;
         if Table - 1 + Entries * Int64 (Offset) > L then
            Fail (S, Errors.Segment_Invalid_Length, P);
         end if;
         Into.Palette_Entries := Natural (Entries);
         Into.Palette_Columns := Natural (Columns);
         Into.Row_Bytes := Offset;
         Into.Palette_First := Table;
      end Read_Palette;

      procedure Read_Map (Into : in out Container; P, L : Int64) is
         Count : constant Int64 := (L - P + 1) / 4;
      begin
         if Into.Mappings /= 0 or else (L - P + 1) mod 4 /= 0 or else Count not in 1 .. JPEG2000.Max_Channels then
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
               Into.Map (K) :=
                 (Component => Natural (U16 (S, Data, Q, L)),
                  Palette   => Kind = 1,
                  Column    => Natural (U8 (S, Data, Q + 3, L)));
            end;
         end loop;
         Into.Mappings := Natural (Count);
      end Read_Map;

      procedure Read_Definitions (Into : in out Container; P, L : Int64) is
         Count : constant Int64 := U16 (S, Data, P, L);
      begin
         if Into.Definitions /= 0 or else Count not in 1 .. JPEG2000.Max_Channels
           or else L - P + 1 /= 2 + 6 * Count
         then
            Fail (S, Errors.Table_Invalid_Definition, P);
         end if;
         for K in 1 .. Natural (Count) loop
            declare
               Q : constant Int64 := P + 2 + 6 * Int64 (K - 1);
            begin
               Into.Defs (K) :=
                 (Channel     => Natural (U16 (S, Data, Q, L)),
                  Kind        => Natural (U16 (S, Data, Q + 2, L)),
                  Association => Natural (U16 (S, Data, Q + 4, L)));
            end;
         end loop;
         Into.Definitions := Natural (Count);
      end Read_Definitions;

      --  M.11.7.6: Otyp 0 or 1 (last channel opacity, premultiplied or
      --  not), or 2 (chroma key: NCH, then one CV per channel, checked
      --  against the channels when the header is filled in).
      procedure Read_Opacity (Into : in out Container; P, L : Int64) is
         Kind : constant Int64 := U8 (S, Data, P, L);
      begin
         if Into.Has_Opacity then
            Fail (S, Errors.Table_Invalid_Definition, P);   --  zero or one per layer
         end if;
         case Kind is
            when 0 | 1 =>
               if L /= P then
                  Fail (S, Errors.Segment_Invalid_Length, P);
               end if;
            when 2 =>
               Into.Chroma_Channels := Natural (U8 (S, Data, P + 1, L));
               if Into.Chroma_Channels = 0 then
                  Fail (S, Errors.Table_Invalid_Definition, P + 1);
               end if;
               Into.Chroma_First := P + 2;
               Into.Chroma_Last := L;
            when others =>
               Fail (S, Errors.Table_Invalid_Definition, P);
         end case;
         Into.Has_Opacity := True;
         Into.Opacity_Type := Natural (Kind);
      end Read_Opacity;

      --  M.11.7.8: N, then N {Cn, F}; only integer samples (F = 0) are
      --  decoded as such.
      procedure Read_Pixel_Format (Into : in out Container; P, L : Int64) is
         Count : constant Int64 := U16 (S, Data, P, L);
      begin
         if Into.Has_Pixel_Format then
            Fail (S, Errors.Table_Invalid_Definition, P);   --  at most one
         elsif L - P + 1 /= 2 + 4 * Count then
            Fail (S, Errors.Segment_Invalid_Length, P);
         end if;
         Into.Has_Pixel_Format := True;
         for K in 0 .. Count - 1 loop
            if U16 (S, Data, P + 4 + 4 * K, L) /= 0 then
               Into.Non_Integer := True;
            end if;
         end loop;
      end Read_Pixel_Format;

      --  M.11.7.7: XS, YS, then {CDN, XR, YR, XO, YO}. Compositing layer 0
      --  is decoded only when it is codestream 0 alone.
      procedure Read_Registration (P, L : Int64) is
      begin
         if L - P + 1 < 4 or else (L - P + 1 - 4) mod 6 /= 0 then
            Fail (S, Errors.Segment_Invalid_Length, P);
         elsif L - P + 1 /= 10 or else U16 (S, Data, P + 4, L) /= 0 then
            Fail (S, Errors.Unsupported_Feature, P);   --  a layer of other or several codestreams
         end if;
      end Read_Registration;

      --  M.11.4: a cross-reference stands for the box it references; one
      --  standing for a header box this decoder reads is not followed.
      procedure Read_Cross_Reference (P, L : Int64) is
         Referenced : constant Int64 := U32 (S, Data, P, L);
      begin
         if Referenced in Box_Image_Hdr | Box_Bits | Box_Palette | Box_Map | Box_Colour | Box_Colour_Group
           | Box_Channels | Box_Opacity | Box_Registration | Box_Pixel_Format
         then
            Fail (S, Errors.Unsupported_Feature, P);
         end if;
      end Read_Cross_Reference;

      --  M.11.1: ML (1, 2, 4 or 8), FUAM, DCM, NSF {SF, SM}, NVF {VF, VM},
      --  exactly filling the box. Not required, and its masks not used.
      procedure Read_Requirements (P, L : Int64) is
         Mask : constant Int64 := U8 (S, Data, P, L);
         Q    : Int64;
      begin
         if Seen_Requirements then
            Fail (S, Errors.Table_Invalid_Definition, P);   --  one and only one
         elsif Mask not in 1 | 2 | 4 | 8 then
            Fail (S, Errors.Table_Invalid_Definition, P);
         end if;
         Seen_Requirements := True;
         Q := P + 1 + 2 * Mask;
         Q := Q + 2 + U16 (S, Data, Q, L) * (2 + Mask);
         Q := Q + 2 + U16 (S, Data, Q, L) * (16 + Mask);
         if Q /= L + 1 then
            Fail (S, Errors.Segment_Invalid_Length, P);
         end if;
      end Read_Requirements;

      --  M.11.3, M.11.3.1: one flst box of NF {OFF (64 bits), LEN, DR}.
      --  Only fragments in this file (DR = 0) are used: another data
      --  reference names a URL of the Data Reference box, which is never
      --  followed. Each fragment must lie within the file.
      procedure Read_Fragment_Table (P, L : Int64) is
         Box_Length : constant Int64 := U32 (S, Data, P, L);
         Count      : Int64;
         Total      : Int64 := 0;
      begin
         if U32 (S, Data, P + 4, L) /= Box_Fragment_Lst then
            Fail (S, Errors.Marker_Expected, P + 4);
         elsif Box_Length /= L - P + 1 or else Box_Length < 10 then
            Fail (S, Errors.Segment_Invalid_Length, P);   --  exactly one flst box with a 32-bit length
         end if;
         Count := U16 (S, Data, P + 8, L);
         if Box_Length /= 10 + 14 * Count then
            Fail (S, Errors.Segment_Invalid_Length, P);
         end if;
         for K in 0 .. Count - 1 loop
            declare
               Q        : constant Int64 := P + 10 + 14 * K;
               High     : constant Int64 := U32 (S, Data, Q, L);
               Low      : constant Int64 := U32 (S, Data, Q + 4, L);
               Length   : constant Int64 := U32 (S, Data, Q + 8, L);
               Resource : constant Int64 := U16 (S, Data, Q + 12, L);
            begin
               Advance (S, 14);
               if Resource /= 0 then
                  Fail (S, Errors.Unsupported_Feature, Q + 12, Resource);   --  an external fragment
               elsif High /= 0 or else Low > Last - First + 1 or else Length > Last - First + 1 - Low then
                  Fail (S, Errors.Segment_Boundary_Exceeded, Q);
               end if;
               Total := Total + Length;
            end;
         end loop;
         Item.Fragmented := True;
         Item.Fragment_First := P + 10;
         Item.Fragment_Count := Natural (Count);
         Item.Fragment_Total := Total;
      end Read_Fragment_Table;

      procedure Read_File_Type (P, L : Int64) is
         Brand : constant Int64 := U32 (S, Data, P, L);
         Lists_JP2, Lists_JPX : Boolean := False;
         Q : Int64 := P + 8;
      begin
         if L - P + 1 < 8 or else (L - P + 1) mod 4 /= 0 then
            Fail (S, Errors.Segment_Invalid_Length, P);
         end if;
         while Q + 3 <= L loop
            case U32 (S, Data, Q, L) is
               when Brand_JP2 => Lists_JP2 := True;
               when Brand_JPX | Brand_JPXB => Lists_JPX := True;
               when others => null;
            end case;
            Q := Q + 4;
         end loop;
         --  M.2.1, M.8: BR 'jpx ' for a JPX file; a JPX file readable as
         --  JP2 lists 'jp2 ', and one with BR 'jp2 ' is read as JP2.
         if Brand = Brand_JPX or else (Brand /= Brand_JP2 and then Lists_JPX) then
            Item.Is_JPX := True;
         elsif Brand /= Brand_JP2 and then not Lists_JP2 then
            Fail (S, Errors.Unsupported_Feature, P);   --  JPM, MJ2 or another family member
         end if;
      end Read_File_Type;

      procedure Walk (P_First, P_Last : Int64; Depth : Natural; Context : Header_Context; Into : in out Container);
      procedure Walk_Plain (P_First, P_Last : Int64; Depth : Natural);

      --  The boxes of P_First .. P_Last: calls Visit for each with its
      --  type, contents and depth.
      generic
         with procedure Visit (Kind, P, Box_Last : Int64; Depth : Natural; Done : out Boolean);
      procedure Each_Box (P_First, P_Last : Int64; Depth : Natural);

      procedure Each_Box (P_First, P_Last : Int64; Depth : Natural) is
         P    : Int64 := P_First;
         Done : Boolean := False;
      begin
         if Depth > S.Opts.Max_Box_Depth then
            Fail (S, Errors.Metadata_Limit_Exceeded, P_First, Int64 (Depth));
         end if;
         while P <= P_Last and then not Done loop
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
               Visit (Kind, P + Header, Box_Last, Depth, Done);
               P := Box_Last + 1;
            end;
         end loop;
      end Each_Box;

      --  Header boxes: what Context allows is read into Into, superboxes
      --  are walked for their depth, other boxes are skipped (M.12).
      procedure Walk (P_First, P_Last : Int64; Depth : Natural; Context : Header_Context; Into : in out Container) is
         procedure Visit (Kind, P, Box_Last : Int64; Depth : Natural; Done : out Boolean) is
         begin
            Done := False;
            case Context is
               when In_JP2_Header =>
                  case Kind is
                     when Box_Image_Hdr => Read_Image_Header (Into, P, Box_Last);
                     when Box_Colour => Read_Colour (Into, P, Box_Last);
                     when Box_Palette => Read_Palette (Into, P, Box_Last);
                     when Box_Map => Read_Map (Into, P, Box_Last);
                     when Box_Channels => Read_Definitions (Into, P, Box_Last);
                     when Box_Pixel_Format =>
                        if Item.Is_JPX then
                           Read_Pixel_Format (Into, P, Box_Last);
                        end if;
                     when others =>
                        if Is_Superbox (Kind) then
                           Walk_Plain (P, Box_Last, Depth + 1);
                        end if;
                  end case;
               when In_Code_Header =>
                  case Kind is
                     when Box_Image_Hdr => Read_Image_Header (Into, P, Box_Last);
                     when Box_Palette => Read_Palette (Into, P, Box_Last);
                     when Box_Map => Read_Map (Into, P, Box_Last);
                     when Box_Cross_Ref => Read_Cross_Reference (P, Box_Last);
                     when others =>
                        if Is_Superbox (Kind) then
                           Walk_Plain (P, Box_Last, Depth + 1);
                        end if;
                  end case;
               when In_Layer_Header =>
                  case Kind is
                     when Box_Colour_Group =>
                        if Into.Colour_Seen then
                           Fail (S, Errors.Table_Invalid_Definition, P);   --  one colour group per layer
                        end if;
                        Walk (P, Box_Last, Depth + 1, In_Colour_Group, Into);
                     when Box_Channels => Read_Definitions (Into, P, Box_Last);
                     when Box_Opacity => Read_Opacity (Into, P, Box_Last);
                     when Box_Registration => Read_Registration (P, Box_Last);
                     when Box_Pixel_Format => Read_Pixel_Format (Into, P, Box_Last);
                     when Box_Cross_Ref => Read_Cross_Reference (P, Box_Last);
                     when others =>
                        if Is_Superbox (Kind) then
                           Walk_Plain (P, Box_Last, Depth + 1);
                        end if;
                  end case;
               when In_Colour_Group =>
                  if Kind = Box_Colour then
                     Read_Colour (Into, P, Box_Last);
                  elsif Kind = Box_Cross_Ref then
                     Read_Cross_Reference (P, Box_Last);
                  end if;
            end case;
         end Visit;
         procedure Walk_Boxes is new Each_Box (Visit);
      begin
         Walk_Boxes (P_First, P_Last, Depth);
      end Walk;

      --  A superbox whose contents are not used: walked for its depth.
      procedure Walk_Plain (P_First, P_Last : Int64; Depth : Natural) is
         procedure Visit (Kind, P, Box_Last : Int64; Depth : Natural; Done : out Boolean) is
         begin
            Done := False;
            if Is_Superbox (Kind) then
               Walk_Plain (P, Box_Last, Depth + 1);
            end if;
         end Visit;
         procedure Walk_Boxes is new Each_Box (Visit);
      begin
         Walk_Boxes (P_First, P_Last, Depth);
      end Walk_Plain;

      --  The top level. JP2 (I.5): the jp2h box, then the first jp2c box,
      --  where the walk stops. JPX: the whole file, for the jp2h box (which
      --  may follow the codestream, M.8), the first jpch and jplh boxes, the
      --  first codestream (jp2c or ftbl, M.5.1.3) and the rreq box.
      procedure Visit_Top (Kind, P, Box_Last : Int64; Depth : Natural; Done : out Boolean) is
      begin
         Done := False;
         case Kind is
            when Box_Header =>
               if not Seen_Header then
                  Seen_Header := True;
                  Walk (P, Box_Last, Depth + 1, In_JP2_Header, Item);
                  if not Item.Has_Image and then not Item.Is_JPX then
                     Fail (S, Errors.Frame_Invalid_Definition, P);
                  end if;
               end if;
            when Box_Code | Box_Fragments =>
               if Kind = Box_Fragments and then not Item.Is_JPX then
                  Walk_Plain (P, Box_Last, Depth + 1);
               elsif not Found_Code then
                  if not Seen_Header and then not Item.Is_JPX then
                     Fail (S, Errors.Marker_Unexpected, P);   --  jp2c before jp2h
                  end if;
                  Found_Code := True;
                  if Kind = Box_Code then
                     Item.Codestream_First := P;
                     Item.Codestream_Last := Box_Last;
                  else
                     Read_Fragment_Table (P, Box_Last);
                  end if;
                  Done := not Item.Is_JPX;
               end if;
            when Box_Code_Header | Box_Layer_Header =>
               if not Item.Is_JPX then
                  Walk_Plain (P, Box_Last, Depth + 1);
               elsif Kind = Box_Code_Header then
                  if Seen_Code_Header then
                     Walk_Plain (P, Box_Last, Depth + 1);
                  else
                     Seen_Code_Header := True;
                     Walk (P, Box_Last, Depth + 1, In_Code_Header, Code_Header);
                  end if;
               elsif Seen_Layer_Header then
                  Walk_Plain (P, Box_Last, Depth + 1);
               else
                  Seen_Layer_Header := True;
                  Walk (P, Box_Last, Depth + 1, In_Layer_Header, Layer_Header);
               end if;
            when Box_Requirements =>
               if Item.Is_JPX then
                  Read_Requirements (P, Box_Last);
               end if;
            when Box_Multi_Code =>
               if Item.Is_JPX and then not Found_Code then
                  Fail (S, Errors.Unsupported_Feature, P);   --  codestream 0 in a Multiple Codestream box
               end if;
               Walk_Plain (P, Box_Last, Depth + 1);
            when Box_Layer_Ext =>
               Seen_Layer_Ext := True;
               Walk_Plain (P, Box_Last, Depth + 1);
            when others =>
               if Is_Superbox (Kind) then
                  Walk_Plain (P, Box_Last, Depth + 1);
               end if;
         end case;
      end Visit_Top;
      procedure Walk_Top is new Each_Box (Visit_Top);

   begin
      declare
         --  A fresh container copied in: the aggregate (others => <>) would be built on the stack first.
         Fresh : Container_Boxes.Holder;
      begin
         Item := Fresh.Item.all;
      end;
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
         Walk_Top (P + Length, Last, 1);
      end;
      if Item.Is_JPX then
         --  M.11.6, M.11.7: header boxes found only in a Compositing Layer
         --  Extensions box are not read.
         if Seen_Layer_Ext and then not (Seen_Code_Header and then Seen_Layer_Header) then
            Fail (S, Errors.Unsupported_Feature);
         end if;
         --  M.5.2.1: the jpch and jplh boxes override the jp2h defaults.
         if Code_Header.Has_Image then
            Item.Has_Image := True;
         end if;
         if Code_Header.Palette_Entries /= 0 then
            Item.Palette_Entries := Code_Header.Palette_Entries;
            Item.Palette_Columns := Code_Header.Palette_Columns;
            Item.Columns := Code_Header.Columns;
            Item.Row_Bytes := Code_Header.Row_Bytes;
            Item.Palette_First := Code_Header.Palette_First;
         end if;
         if Code_Header.Mappings /= 0 then
            Item.Mappings := Code_Header.Mappings;
            Item.Map := Code_Header.Map;
         end if;
         --  M.11.7: a Colour Group box replaces the jp2h colr boxes.
         if Layer_Header.Colour_Seen then
            Item.Colour := Layer_Header.Colour;
            Item.Colour_Space := Layer_Header.Colour_Space;
            Item.ICC_First := Layer_Header.ICC_First;
            Item.ICC_Length := Layer_Header.ICC_Length;
            Item.Colour_Seen := True;
            Item.Colour_Usable := Layer_Header.Colour_Usable;
            Item.Precedence := Layer_Header.Precedence;
            Item.Approximation := Layer_Header.Approximation;
            Item.Parameter_Count := Layer_Header.Parameter_Count;
            Item.Parameters := Layer_Header.Parameters;
         end if;
         --  M.11.7, M.11.7.6: an Opacity box excludes a Channel Definition
         --  box in the layer and makes the jp2h one ignored.
         if Layer_Header.Has_Opacity then
            if Layer_Header.Definitions /= 0 then
               Fail (S, Errors.Table_Invalid_Definition);
            end if;
            Item.Has_Opacity := True;
            Item.Opacity_Type := Layer_Header.Opacity_Type;
            Item.Chroma_Channels := Layer_Header.Chroma_Channels;
            Item.Chroma_First := Layer_Header.Chroma_First;
            Item.Chroma_Last := Layer_Header.Chroma_Last;
            Item.Definitions := 0;
         elsif Layer_Header.Definitions /= 0 then
            Item.Definitions := Layer_Header.Definitions;
            Item.Defs := Layer_Header.Defs;
         end if;
         if Layer_Header.Has_Pixel_Format then
            Item.Has_Pixel_Format := True;
            Item.Non_Integer := Layer_Header.Non_Integer;
         end if;
         if Item.Non_Integer then
            Fail (S, Errors.Unsupported_Feature);   --  fixed point, floating point, mantissa or exponent channels
         end if;
         if not Item.Has_Image then
            Fail (S, Errors.Frame_Invalid_Definition);   --  no ihdr in the jp2h or the first jpch box
         end if;
      elsif not Seen_Header then
         Fail (S, Errors.Marker_Expected, Last);
      end if;
      if not Found_Code then
         Fail (S, Errors.Source_Unexpected_EOI, Last);
      elsif Item.Palette_Entries /= 0 and then Item.Mappings = 0 then
         Fail (S, Errors.Table_Invalid_Definition);   --  a palette needs a component mapping
      end if;
   end Parse;

   procedure Assemble
     (S : in out Session; Data : Streams.Byte_Array; Item : Container; Code : out Streams.Byte_Array)
   is
      Last : constant Int64 := Item.Fragment_First + 14 * Int64 (Item.Fragment_Count) - 1;
      At_C : Int64 := Int64 (Code'First);
   begin
      for K in 0 .. Int64 (Item.Fragment_Count) - 1 loop
         declare
            Q      : constant Int64 := Item.Fragment_First + 14 * K;
            Offset : constant Int64 := U32 (S, Data, Q + 4, Last);   --  the high word is 0 (Parse)
            Length : constant Int64 := U32 (S, Data, Q + 8, Last);
         begin
            Advance (S, Length);
            for B in 0 .. Length - 1 loop
               Code (Positive (At_C + B)) := Data (Positive (Int64 (Data'First) + Offset + B));
            end loop;
            At_C := At_C + Length;
         end;
      end loop;
   end Assemble;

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
