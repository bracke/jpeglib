with Ada.Containers.Ordered_Maps;
with Ada.Containers.Vectors;
with Jpeglib.Errors;
with Jpeglib.Internal.JBIG2_Arith;
with Jpeglib.Internal.JBIG2_Generic;
with Jpeglib.Internal.JBIG2_Halftone;
with Jpeglib.Internal.JBIG2_Huffman;
with Jpeglib.Internal.JBIG2_MMR;
with Jpeglib.Internal.JBIG2_Symbols;
with Jpeglib.Internal.JBIG2_Text;

package body Jpeglib.Internal.JBIG2_Decoder is

   package Arith renames Jpeglib.Internal.JBIG2_Arith;
   package Generic_Region renames Jpeglib.Internal.JBIG2_Generic;
   package Halftone renames Jpeglib.Internal.JBIG2_Halftone;
   package Huffman renames Jpeglib.Internal.JBIG2_Huffman;
   package Symbols renames Jpeglib.Internal.JBIG2_Symbols;
   package Text renames Jpeglib.Internal.JBIG2_Text;

   use type JBIG2.Organisation;
   use type JBIG2.Page_Info;
   use type Arith.Context_Access;
   use type Streams.Byte_Array;
   use type Support.Combination_Operator;

   --  Segment types (7.3).
   Symbol_Dictionary        : constant := 0;
   Intermediate_Text        : constant := 4;
   Immediate_Text           : constant := 6;
   Immediate_Lossless_Text  : constant := 7;
   Pattern_Dictionary       : constant := 16;
   Intermediate_Halftone    : constant := 20;
   Immediate_Halftone       : constant := 22;
   Immediate_Lossless_Halftone : constant := 23;
   Intermediate_Generic     : constant := 36;
   Immediate_Generic        : constant := 38;
   Immediate_Lossless_Generic : constant := 39;
   Intermediate_Refinement  : constant := 40;
   Immediate_Refinement     : constant := 42;
   Immediate_Lossless_Refinement : constant := 43;
   Page_Information         : constant := 48;
   End_Of_Page              : constant := 49;
   End_Of_Stripe            : constant := 50;
   End_Of_File              : constant := 51;
   Profiles                 : constant := 52;
   Tables                   : constant := 53;
   Colour_Palette           : constant := 54;
   Extension                : constant := 62;

   Unknown_Length : constant := 16#FFFF_FFFF#;

   type Segment is record
      Number     : Long_Long_Integer := 0;
      Kind       : Natural := 0;
      Page       : Long_Long_Integer := 0;
      Refs_First : Natural := 0;   --  in the reference vector
      Refs_Count : Natural := 0;
      Data       : Streams.Const_Byte_Array_Access := null;
      First      : Positive := 1;  --  the data part
      Last       : Natural := 0;
      Global     : Boolean := False;
      Unknown    : Boolean := False;   --  data length 0xFFFFFFFF (7.2.7)
   end record;

   package Segment_Vectors is new Ada.Containers.Vectors (Natural, Segment);
   package Number_Vectors is new Ada.Containers.Vectors (Natural, Long_Long_Integer);
   package Number_Maps is new Ada.Containers.Ordered_Maps (Long_Long_Integer, Natural);

   type Segment_List is record
      Items   : Segment_Vectors.Vector;
      Refs    : Number_Vectors.Vector;
      Main    : Number_Maps.Map;   --  segment number to index, data stream
      Shared  : Number_Maps.Map;   --  the same for the globals
   end record;

   --  The 8-byte ID string of a JBIG2 file (D.4.1).
   File_ID : constant Streams.Byte_Array := [16#97#, 16#4A#, 16#42#, 16#32#, 16#0D#, 16#0A#, 16#1A#, 16#0A#];

   function Is_Region (Kind : Natural) return Boolean is
     (Kind in Intermediate_Text | Immediate_Text | Immediate_Lossless_Text | Intermediate_Halftone
            | Immediate_Halftone | Immediate_Lossless_Halftone | Intermediate_Generic | Immediate_Generic
            | Immediate_Lossless_Generic | Intermediate_Refinement | Immediate_Refinement
            | Immediate_Lossless_Refinement);

   function Is_Intermediate (Kind : Natural) return Boolean is
     (Kind in Intermediate_Text | Intermediate_Halftone | Intermediate_Generic | Intermediate_Refinement);

   --  Finds where an immediate generic region of unknown length ends (7.2.7,
   --  7.4.6.4): the end sequence (0x00 0x00 for MMR, 0xFF 0xAC otherwise)
   --  followed by the four-byte row count. Returns the last byte's index.
   function Find_Unknown_End
     (S     : in out Support.Session;
      Data  : Streams.Const_Byte_Array_Access;
      First : Positive;
      Last  : Natural) return Natural
   is
      Flags_Index : constant Natural := First + 17;
   begin
      if Flags_Index > Last then
         Support.Fail (S, Errors.Source_Unexpected_EOI, "segment.unknown_length_header");
      end if;
      declare
         MMR      : constant Boolean := Natural (Data (Flags_Index)) mod 2 = 1;
         Template : constant Natural := Natural (Data (Flags_Index)) / 2 mod 4;
         Extended : constant Boolean := Natural (Data (Flags_Index)) / 16 mod 2 = 1;
         Start    : constant Natural :=
           Flags_Index + 1 + (if MMR then 0 elsif Template = 0 then (if Extended then 24 else 8) else 2);
         Marker_1 : constant Byte := (if MMR then 16#00# else 16#FF#);
         Marker_2 : constant Byte := (if MMR then 16#00# else 16#AC#);
      begin
         for K in Start .. Last - 5 loop
            if Data (K) = Marker_1 and then Data (K + 1) = Marker_2 then
               return K + 5;
            end if;
         end loop;
      end;
      Support.Fail (S, Errors.Segment_Invalid_Length, "segment.unknown_length_unterminated");
   end Find_Unknown_End;

   --  Reads one segment header at R (7.2).
   procedure Read_Header
     (S    : in out Support.Session;
      R    : in out Support.Reader;
      List : in out Segment_List;
      Item : out Segment;
      Size : out Long_Long_Integer)
   is
      Limits : constant JBIG2.Options := Support.Options_Of (S);
      Flags  : Long_Long_Integer;
      Count  : Long_Long_Integer;
      First  : Long_Long_Integer;
   begin
      Item.Number := Support.Read_U32 (S, R);
      Flags := Support.Read_U8 (S, R);
      Item.Kind := Natural (Flags mod 64);
      First := Support.Read_U8 (S, R);
      Count := First / 32;
      if Count = 7 then
         R.Next := R.Next - 1;
         Count := Support.Read_U32 (S, R) mod 2 ** 29;
         if Count > Long_Long_Integer (Limits.Max_Segments) then
            Support.Fail (S, Errors.Metadata_Limit_Exceeded, "limit.referred_segments", Count);
         end if;
         Support.Skip (S, R, (Count + 8) / 8);
      elsif Count > 4 then
         Support.Fail (S, Errors.Segment_Invalid_Length, "segment.referred_count", Count);
      end if;
      Item.Refs_First := Natural (List.Refs.Length);
      Item.Refs_Count := Natural (Count);
      declare
         Width : constant Positive := (if Item.Number <= 256 then 1 elsif Item.Number <= 65_536 then 2 else 4);
      begin
         if Count * Long_Long_Integer (Width) > Long_Long_Integer (Support.Remaining (R)) then
            Support.Fail (S, Errors.Source_Unexpected_EOI, "segment.referred_numbers");
         end if;
         for K in 1 .. Natural (Count) loop
            declare
               Number : constant Long_Long_Integer :=
                 (case Width is
                     when 1 => Support.Read_U8 (S, R),
                     when 2 => Support.Read_U16 (S, R),
                     when others => Support.Read_U32 (S, R));
            begin
               if Number >= Item.Number then
                  Support.Fail (S, Errors.Segment_Invalid_Length, "segment.forward_reference", Number);
               end if;
               List.Refs.Append (Number);
            end;
         end loop;
      end;
      Item.Page := (if Flags / 64 mod 2 = 1 then Support.Read_U32 (S, R) else Support.Read_U8 (S, R));
      Size := Support.Read_U32 (S, R);
   end Read_Header;

   --  Reads the segments of Data (First .. Last) in the given organisation.
   procedure Parse
     (S          : in out Support.Session;
      Data       : Streams.Const_Byte_Array_Access;
      First      : Positive;
      Last       : Natural;
      Random     : Boolean;
      Global     : Boolean;
      List       : in out Segment_List)
   is
      Limits : constant JBIG2.Options := Support.Options_Of (S);
      R      : Support.Reader := Support.Make_Reader (Data, First, Last);
      Sizes  : Number_Vectors.Vector;
      Start  : constant Natural := Natural (List.Items.Length);

      procedure Insert (Map : in out Number_Maps.Map; Item : Segment) is
      begin
         if Map.Contains (Item.Number) then
            Support.Fail (S, Errors.Segment_Invalid_Length, "segment.duplicate_number", Item.Number);
         end if;
         Map.Insert (Item.Number, Natural (List.Items.Length));
      end Insert;

      procedure Add (Item : Segment) is
      begin
         if Natural (List.Items.Length) >= Limits.Max_Segments then
            Support.Fail (S, Errors.Metadata_Limit_Exceeded, "limit.segments", Long_Long_Integer (Limits.Max_Segments));
         end if;
         if Global then
            Insert (List.Shared, Item);
         else
            Insert (List.Main, Item);
         end if;
         List.Items.Append (Item);
      end Add;
   begin
      while Support.Remaining (R) > 0 loop
         Support.Poll (S);
         declare
            Item : Segment;
            Size : Long_Long_Integer;
         begin
            Read_Header (S, R, List, Item, Size);
            Item.Data := Data;
            Item.Global := Global;
            if Random then
               if Size = Unknown_Length then
                  Support.Fail (S, Errors.Segment_Invalid_Length, "segment.unknown_length_random_access");
               end if;
               Sizes.Append (Size);
               Add (Item);
            else
               Item.First := R.Next;
               if Size = Unknown_Length then
                  if Item.Kind not in Intermediate_Generic | Immediate_Generic | Immediate_Lossless_Generic then
                     Support.Fail (S, Errors.Segment_Invalid_Length, "segment.unknown_length_type");
                  end if;
                  Item.Last := Find_Unknown_End (S, Data, R.Next, Last);
                  Item.Unknown := True;
                  Size := Long_Long_Integer (Item.Last - Item.First + 1);
                  Support.Skip (S, R, Size);
               else
                  Support.Skip (S, R, Size);
                  Item.Last := R.Next - 1;
               end if;
               Add (Item);
            end if;
            exit when Item.Kind = End_Of_File;
         end;
      end loop;
      if Random then
         --  The data parts follow the headers, in order (D.2).
         for K in Sizes.First_Index .. Sizes.Last_Index loop
            declare
               Item : Segment := List.Items (Start + K);
            begin
               Item.First := R.Next;
               Support.Skip (S, R, Sizes.Element (K));
               Item.Last := R.Next - 1;
               List.Items.Replace_Element (Start + K, Item);
            end;
         end loop;
      end if;
   end Parse;

   procedure Parse_All
     (S       : in out Support.Session;
      Data    : Streams.Const_Byte_Array_Access;
      Globals : Streams.Const_Byte_Array_Access;
      Kind    : JBIG2.Organisation;
      List    : out Segment_List)
   is
      Data_Last : constant Natural := Data'Last - 1;   --  the copy's sentinel byte is not data
   begin
      Parse (S, Globals, 1, Globals'Last - 1, False, True, List);
      if Kind = JBIG2.Embedded then
         Parse (S, Data, 1, Data_Last, False, False, List);
      else
         declare
            R      : Support.Reader := Support.Make_Reader (Data, 1, Data_Last);
            Flags  : Long_Long_Integer;
         begin
            if Data_Last < 9 or else Data (1 .. 8) /= File_ID then
               Support.Fail (S, Errors.Marker_Expected, "file.id_string");
            end if;
            R.Next := 9;
            Flags := Support.Read_U8 (S, R);
            if Flags / 2 mod 2 = 0 then
               declare
                  Pages : constant Long_Long_Integer := Support.Read_U32 (S, R);
               begin
                  if Pages = 0 then
                     Support.Fail (S, Errors.Frame_Invalid_Definition, "file.no_pages");
                  end if;
               end;
            end if;
            Parse (S, Data, R.Next, Data_Last, Flags mod 2 = 0, False, List);
         end;
      end if;
   end Parse_All;

   --  The index of the segment Number refers to from segment Index.
   function Find
     (S      : in out Support.Session;
      List   : Segment_List;
      Index  : Natural;
      Number : Long_Long_Integer) return Natural
   is
      Position : Number_Maps.Cursor;
   begin
      if not List.Items (Index).Global then
         Position := List.Main.Find (Number);
         if Number_Maps.Has_Element (Position) and then Number_Maps.Element (Position) < Index then
            return Number_Maps.Element (Position);
         end if;
      end if;
      Position := List.Shared.Find (Number);
      if Number_Maps.Has_Element (Position) and then Number_Maps.Element (Position) < Index then
         return Number_Maps.Element (Position);
      end if;
      Support.Fail (S, Errors.Table_Invalid_Definition, "segment.missing_reference", Number);
   end Find;

   function Target_Page
     (S    : in out Support.Session;
      List : Segment_List;
      Kind : JBIG2.Organisation) return Long_Long_Integer is
   begin
      if Kind = JBIG2.File then
         return Long_Long_Integer (Support.Options_Of (S).Page);
      end if;
      for Item of List.Items loop
         if Item.Kind = Page_Information and then not Item.Global then
            return Item.Page;
         end if;
      end loop;
      for Item of List.Items loop
         if Item.Kind = Page_Information then
            return Item.Page;
         end if;
      end loop;
      Support.Fail (S, Errors.Frame_Invalid_Definition, "page.no_page_information");
   end Target_Page;

   procedure Read_Page_Segment (S : in out Support.Session; Item : Segment; Info : out JBIG2.Page_Info) is
      R : Support.Reader := Support.Make_Reader (Item.Data, Item.First, Item.Last);
      Width, Height : Long_Long_Integer;
      Flags, Striping : Long_Long_Integer;
   begin
      Width := Support.Read_U32 (S, R);
      Height := Support.Read_U32 (S, R);
      Info.X_Resolution := Support.Read_U32 (S, R);
      Info.Y_Resolution := Support.Read_U32 (S, R);
      Flags := Support.Read_U8 (S, R);
      Striping := Support.Read_U16 (S, R);
      Info.Eventually_Lossless := Flags mod 2 = 1;
      Info.Default_Pixel := Natural (Flags / 4 mod 2);
      Info.Striped := Striping >= 2 ** 15;
      Info.Max_Stripe_Size := Natural (Striping mod 2 ** 15);
      Info.Height_Defined := Height /= Unknown_Length;
      Info.Page_Number := Item.Page;
      if Width = 0 or else Width > Support.Max_Dimension then
         Support.Fail (S, Errors.Frame_Invalid_Definition, "page.width", Width);
      end if;
      if Info.Height_Defined then
         if Height = 0 or else Height > Support.Max_Dimension then
            Support.Fail (S, Errors.Frame_Invalid_Definition, "page.height", Height);
         end if;
         Info.Height := Natural (Height);
      elsif not Info.Striped then
         Support.Fail (S, Errors.Frame_Invalid_Definition, "page.unknown_height_not_striped");
      end if;
      Info.Width := Natural (Width);
   end Read_Page_Segment;

   procedure Find_Info
     (S    : in out Support.Session;
      List : Segment_List;
      Kind : JBIG2.Organisation;
      Info : out JBIG2.Page_Info)
   is
      Page  : constant Long_Long_Integer := Target_Page (S, List, Kind);
      Found : Boolean := False;
      Last_Row : Long_Long_Integer := -1;
   begin
      Info := (others => <>);
      if Page = 0 then
         Support.Fail (S, Errors.Frame_Invalid_Definition, "page.association_zero");
      end if;
      for Item of List.Items loop
         if Item.Page = Page then
            if Item.Kind = Page_Information and then not Found then
               Read_Page_Segment (S, Item, Info);
               Found := True;
            elsif Item.Kind = End_Of_Stripe then
               declare
                  R : Support.Reader := Support.Make_Reader (Item.Data, Item.First, Item.Last);
                  Row : constant Long_Long_Integer := Support.Read_U32 (S, R);
               begin
                  if Row <= Last_Row then
                     Support.Fail (S, Errors.Frame_Invalid_Definition, "page.stripe_order", Row);
                  end if;
                  Last_Row := Row;
               end;
            end if;
         end if;
      end loop;
      if not Found then
         Support.Fail (S, Errors.Frame_Invalid_Definition, "page.not_found", Page);
      end if;
      if not Info.Height_Defined then
         if Last_Row < 0 then
            Support.Fail (S, Errors.Frame_Invalid_Definition, "page.unknown_height_without_stripes");
         elsif Last_Row + 1 > Support.Max_Dimension then
            Support.Fail (S, Errors.Pixel_Count_Exceeded, "limit.dimension", Last_Row + 1);
         end if;
         Info.Height := Natural (Last_Row + 1);
      end if;
      if Long_Long_Integer (Info.Width) * Long_Long_Integer (Info.Height)
        > Long_Long_Integer (Support.Options_Of (S).Max_Page_Pixels)
      then
         Support.Fail (S, Errors.Pixel_Count_Exceeded, "limit.page_pixels",
                       Long_Long_Integer (Info.Width) * Long_Long_Integer (Info.Height));
      end if;
   end Find_Info;

   procedure Read_Info
     (S       : in out Support.Session;
      Data    : not null Streams.Const_Byte_Array_Access;
      Globals : not null Streams.Const_Byte_Array_Access;
      Kind    : JBIG2.Organisation;
      Info    : out JBIG2.Page_Info)
   is
      List : Segment_List;
   begin
      Parse_All (S, Data, Globals, Kind, List);
      Find_Info (S, List, Kind, Info);
   end Read_Info;

   ------------------------------------------------------------------------
   --  Segment results

   type Result_Kind is (Nothing, Dictionary, Patterns, Table, Auxiliary);

   type Region_Info is record
      Width, Height : Long_Long_Integer := 0;
      X, Y          : Long_Long_Integer := 0;
      Operator      : Support.Combination_Operator := Support.Op_Or;
   end record;

   type Segment_Result is record
      Kind      : Result_Kind := Nothing;
      Bitmaps   : Support.Bitmap_Vectors.Vector;   --  exported symbols or patterns
      Codes     : Huffman.Table;
      Saved     : Arith.Saved_Contexts;
      Buffer    : Support.Bitmap;
      Region    : Region_Info;
      Consumed  : Boolean := False;
   end record;

   package Result_Vectors is new Ada.Containers.Vectors (Natural, Segment_Result);

   --  Frees the saved contexts, which the session does not own.
   procedure Free_All (S : in out Support.Session; Results : in out Result_Vectors.Vector) is
   begin
      for Index in Results.First_Index .. Results.Last_Index loop
         declare
            Item : Segment_Result := Results (Index);
         begin
            Arith.Free (S, Item.Saved);
         end;
      end loop;
      Results.Clear;
   end Free_All;

   function Operator_Of (S : in out Support.Session; Code : Long_Long_Integer) return Support.Combination_Operator is
   begin
      if Code > 4 then
         Support.Fail (S, Errors.Frame_Invalid_Definition, "region.combination_operator", Code);
      end if;
      return Support.Combination_Operator'Val (Code);
   end Operator_Of;

   --  Reads the region segment information field (7.4.1). The size is
   --  checked against the limits unless Check is False (a generic region of
   --  unknown length, whose row count comes last).
   procedure Read_Region_Info
     (S     : in out Support.Session;
      R     : in out Support.Reader;
      Info  : out Region_Info;
      Check : Boolean := True)
   is
      Flags : Long_Long_Integer;
   begin
      Info.Width := Support.Read_U32 (S, R);
      Info.Height := Support.Read_U32 (S, R);
      Info.X := Support.Read_U32 (S, R);
      Info.Y := Support.Read_U32 (S, R);
      Flags := Support.Read_U8 (S, R);
      if Flags / 8 mod 2 = 1 then
         Support.Fail (S, Errors.Unsupported_Feature, "region.colour_extension");
      end if;
      Info.Operator := Operator_Of (S, Flags mod 8);
      if Check then
         Support.Check_Region (S, Info.Width, Info.Height, "region");
      end if;
   end Read_Region_Info;

   function Read_AT (S : in out Support.Session; R : in out Support.Reader; Count : Natural)
                     return Generic_Region.AT_Pixels
   is
      Result : Generic_Region.AT_Pixels := [others => (0, 0)];
   begin
      for K in 1 .. Count loop
         Result (K).X := Support.Read_S8 (S, R);
         Result (K).Y := Support.Read_S8 (S, R);
      end loop;
      return Result;
   end Read_AT;

   procedure Decode_Page
     (S       : in out Support.Session;
      Data    : not null Streams.Const_Byte_Array_Access;
      Globals : not null Streams.Const_Byte_Array_Access;
      Kind    : JBIG2.Organisation;
      Info    : JBIG2.Page_Info;
      Page    : out Support.Bitmap)
   is
      List    : Segment_List;
      Results : Result_Vectors.Vector;
      Found   : JBIG2.Page_Info;
      Target  : Long_Long_Integer;
      Seen_Page : Boolean := False;

      function Ref (Index : Natural; K : Positive) return Natural is
        (Find (S, List, Index, List.Refs (List.Items (Index).Refs_First + K - 1)));

      --  The user-supplied tables a segment refers to, in order.
      procedure Referred_Tables (Index : Natural; Into : out Result_Vectors.Vector) is
      begin
         Into.Clear;
         for K in 1 .. List.Items (Index).Refs_Count loop
            declare
               Other : constant Natural := Ref (Index, K);
            begin
               if List.Items (Other).Kind = Tables then
                  Into.Append (Results (Other));
               end if;
            end;
         end loop;
      end Referred_Tables;

      --  The exported symbols of the dictionaries a segment refers to.
      procedure Referred_Symbols (Index : Natural; Into : out Support.Bitmap_Vectors.Vector; Last : out Integer) is
         Total : Long_Long_Integer := 0;
      begin
         Into.Clear;
         Last := -1;
         for K in 1 .. List.Items (Index).Refs_Count loop
            declare
               Other : constant Natural := Ref (Index, K);
            begin
               if List.Items (Other).Kind = Symbol_Dictionary then
                  if Results (Other).Kind /= Dictionary then
                     Support.Fail (S, Errors.Table_Invalid_Definition, "symbols.reference_not_decoded");
                  end if;
                  Total := Total + Long_Long_Integer (Results (Other).Bitmaps.Length);
                  if Total > Long_Long_Integer (Support.Options_Of (S).Max_Symbols) then
                     Support.Fail (S, Errors.Metadata_Limit_Exceeded, "limit.symbols", Total);
                  end if;
                  for Item of Results (Other).Bitmaps loop
                     Into.Append (Item);
                  end loop;
                  Last := Other;
               end if;
            end;
         end loop;
      end Referred_Symbols;

      --  The standard table number for each selection value; 0 for a value
      --  not permitted, 99 for the next user-supplied table.
      type Huffman_Choices is array (0 .. 3) of Natural;

      --  The table a Huffman table selection field selects.
      procedure Select_Table
        (Selection : Long_Long_Integer;
         Choices   : Huffman_Choices;
         User      : Result_Vectors.Vector;
         Next_User : in out Natural;
         Into      : out Huffman.Table;
         What      : String)
      is
         Choice : constant Natural := Choices (Natural (Selection));
      begin
         if Choice = 0 then
            Support.Fail (S, Errors.Huffman_Invalid_Definition, What & ".table_selection", Selection);
         elsif Choice = 99 then
            if Next_User >= Natural (User.Length) then
               Support.Fail (S, Errors.Huffman_Invalid_Definition, What & ".missing_user_table");
            end if;
            Into := User (Next_User).Codes;
            Next_User := Next_User + 1;
         else
            Into := Huffman.Standard (S, Choice);
         end if;
      end Select_Table;

      procedure Decode_Symbol_Dictionary (Index : Natural) is
         Item   : constant Segment := List.Items (Index);
         R      : Support.Reader := Support.Make_Reader (Item.Data, Item.First, Item.Last);
         Flags  : constant Long_Long_Integer := Support.Read_U16 (S, R);
         P      : Symbols.Parameters;
         Used, Retained : Boolean;
         Inputs : Support.Bitmap_Vectors.Vector;
         Last_Dictionary : Integer;
         User   : Result_Vectors.Vector;
         Next_User : Natural := 0;
         C      : Arith.Coder;
         Result : Segment_Result;
      begin
         P.Huffman_Coded := Flags mod 2 = 1;
         P.Ref_Agg := Flags / 2 mod 2 = 1;
         Used := Flags / 256 mod 2 = 1;
         Retained := Flags / 512 mod 2 = 1;
         P.Template := Natural (Flags / 1024 mod 4);
         P.R_Template := Natural (Flags / 4096 mod 2);
         if Flags / 8192 /= 0 then
            Support.Fail (S, Errors.Segment_Invalid_Length, "symbols.reserved_flags", Flags);
         end if;
         if not P.Huffman_Coded then
            P.Pixels := Read_AT (S, R, (if P.Template = 0 then 4 else 1));
         end if;
         if P.Ref_Agg and then P.R_Template = 0 then
            P.R_Pixels := Read_AT (S, R, 2);
         end if;
         P.Exported := Support.Read_U32 (S, R);
         P.New_Symbols := Support.Read_U32 (S, R);
         Referred_Symbols (Index, Inputs, Last_Dictionary);
         Referred_Tables (Index, User);
         if P.Huffman_Coded then
            Select_Table (Flags / 4 mod 4, [4, 5, 0, 99], User, Next_User, P.DH, "symbols.dh");
            Select_Table (Flags / 16 mod 4, [2, 3, 0, 99], User, Next_User, P.DW, "symbols.dw");
            Select_Table (Flags / 64 mod 2, [1, 99, 0, 0], User, Next_User, P.BMSIZE, "symbols.bmsize");
            Select_Table (Flags / 128 mod 2, [1, 99, 0, 0], User, Next_User, P.AGGINST, "symbols.agginst");
         end if;
         Arith.Start (S, C, Item.Data, R.Next, Item.Last);
         if Used then
            if Last_Dictionary < 0 or else Results (Last_Dictionary).Saved.Generic_Part = null then
               Support.Fail (S, Errors.Table_Invalid_Definition, "symbols.no_retained_contexts");
            end if;
            Arith.Load (C, Results (Last_Dictionary).Saved);
         end if;
         Symbols.Decode (S, P, Inputs, C, R, Result.Bitmaps);
         Result.Kind := Dictionary;
         if Retained then
            Arith.Save (S, C, Result.Saved);
         end if;
         Results.Replace_Element (Index, Result);
      end Decode_Symbol_Dictionary;

      procedure Decode_Table (Index : Natural) is
         Item   : constant Segment := List.Items (Index);
         R      : Support.Reader := Support.Make_Reader (Item.Data, Item.First, Item.Last);
         Result : Segment_Result;
      begin
         Huffman.Read_Table_Segment (S, R, Result.Codes);
         Result.Kind := Table;
         Results.Replace_Element (Index, Result);
      end Decode_Table;

      procedure Decode_Pattern_Dictionary (Index : Natural) is
         Item   : constant Segment := List.Items (Index);
         R      : Support.Reader := Support.Make_Reader (Item.Data, Item.First, Item.Last);
         Flags  : constant Long_Long_Integer := Support.Read_U8 (S, R);
         Width  : constant Long_Long_Integer := Support.Read_U8 (S, R);
         Height : constant Long_Long_Integer := Support.Read_U8 (S, R);
         Gray_Max : constant Long_Long_Integer := Support.Read_U32 (S, R);
         C      : Arith.Coder;
         Result : Segment_Result;
      begin
         if Width = 0 or else Height = 0 then
            Support.Fail (S, Errors.Frame_Invalid_Definition, "patterns.size");
         end if;
         if Flags mod 2 = 0 then
            Arith.Start (S, C, Item.Data, R.Next, Item.Last);
         end if;
         Halftone.Decode_Patterns
           (S, Flags mod 2 = 1, Natural (Flags / 2 mod 4), Natural (Width), Natural (Height), Gray_Max, C, R,
            Result.Bitmaps);
         Result.Kind := Patterns;
         Results.Replace_Element (Index, Result);
      end Decode_Pattern_Dictionary;

      --  Places a decoded region: on the page, or in an auxiliary buffer.
      procedure Place (Index : Natural; Region : Region_Info; Bitmap : in out Support.Bitmap) is
      begin
         if Is_Intermediate (List.Items (Index).Kind) then
            declare
               Result : Segment_Result;
            begin
               Result.Kind := Auxiliary;
               Result.Buffer := Bitmap;
               Result.Region := Region;
               Results.Replace_Element (Index, Result);
            end;
         else
            Support.Compose (S, Page, Bitmap, Region.X, Region.Y, Region.Operator);
            Support.Release (S, Bitmap);
         end if;
      end Place;

      procedure Decode_Text_Region (Index : Natural) is
         Item    : constant Segment := List.Items (Index);
         R       : Support.Reader := Support.Make_Reader (Item.Data, Item.First, Item.Last);
         Region  : Region_Info;
         Flags   : Long_Long_Integer;
         H_Flags : Long_Long_Integer := 0;
         P       : Text.Parameters;
         Syms    : Support.Bitmap_Vectors.Vector;
         Last_Dictionary : Integer;
         User    : Result_Vectors.Vector;
         Next_User : Natural := 0;
         Set     : Text.Table_Set;
         Codes   : Huffman.Table;
         C       : Arith.Coder;
         Bitmap  : Support.Bitmap;
      begin
         Read_Region_Info (S, R, Region);
         Flags := Support.Read_U16 (S, R);
         P.Huffman_Coded := Flags mod 2 = 1;
         P.Refine := Flags / 2 mod 2 = 1;
         P.Log_Strips := Natural (Flags / 4 mod 4);
         P.Reference := Text.Corner'Val (Flags / 16 mod 4);
         P.Transposed := Flags / 64 mod 2 = 1;
         P.Operator := Support.Combination_Operator'Val (Flags / 128 mod 4);
         P.Default_Pixel := Natural (Flags / 512 mod 2);
         P.DS_Offset := Integer (Flags / 1024 mod 32);
         if P.DS_Offset >= 16 then
            P.DS_Offset := P.DS_Offset - 32;
         end if;
         P.R_Template := Natural (Flags / 32768);
         if P.Huffman_Coded then
            H_Flags := Support.Read_U16 (S, R);
            if H_Flags >= 2 ** 15 then
               Support.Fail (S, Errors.Segment_Invalid_Length, "text.reserved_huffman_flag");
            end if;
         end if;
         if P.Refine and then P.R_Template = 0 then
            P.R_Pixels := Read_AT (S, R, 2);
         end if;
         P.Instances := Support.Read_U32 (S, R);
         if P.Instances > Long_Long_Integer (Support.Options_Of (S).Max_Symbol_Instances) then
            Support.Fail (S, Errors.Metadata_Limit_Exceeded, "limit.symbol_instances", P.Instances);
         end if;
         Referred_Symbols (Index, Syms, Last_Dictionary);
         Referred_Tables (Index, User);
         if P.Huffman_Coded then
            Select_Table (H_Flags mod 4, [6, 7, 0, 99], User, Next_User, Set.FS, "text.fs");
            Select_Table (H_Flags / 4 mod 4, [8, 9, 10, 99], User, Next_User, Set.DS, "text.ds");
            Select_Table (H_Flags / 16 mod 4, [11, 12, 13, 99], User, Next_User, Set.DT, "text.dt");
            Select_Table (H_Flags / 64 mod 4, [14, 15, 0, 99], User, Next_User, Set.RDW, "text.rdw");
            Select_Table (H_Flags / 256 mod 4, [14, 15, 0, 99], User, Next_User, Set.RDH, "text.rdh");
            Select_Table (H_Flags / 1024 mod 4, [14, 15, 0, 99], User, Next_User, Set.RDX, "text.rdx");
            Select_Table (H_Flags / 4096 mod 4, [14, 15, 0, 99], User, Next_User, Set.RDY, "text.rdy");
            Select_Table (H_Flags / 16384 mod 2, [1, 99, 0, 0], User, Next_User, Set.RSIZE, "text.rsize");
            Huffman.Read_Symbol_Code_Table (S, R, Natural (Syms.Length), Codes);
         else
            Arith.Start (S, C, Item.Data, R.Next, Item.Last);
            Arith.Set_Symbol_Code_Length (S, C, Support.Ceiling_Log2 (Long_Long_Integer (Syms.Length)));
         end if;
         Bitmap := Support.New_Bitmap (S, Region.Width, Region.Height, P.Default_Pixel);
         Text.Decode (S, P, Syms, Set, Codes, C, R, Bitmap);
         Arith.Finish (S, C);
         Place (Index, Region, Bitmap);
      end Decode_Text_Region;

      procedure Decode_Halftone_Region (Index : Natural) is
         Item    : constant Segment := List.Items (Index);
         R       : Support.Reader := Support.Make_Reader (Item.Data, Item.First, Item.Last);
         Region  : Region_Info;
         Flags   : Long_Long_Integer;
         P       : Halftone.Parameters;
         C       : Arith.Coder;
         Bitmap  : Support.Bitmap;
         Dictionary_Index : Natural;
      begin
         Read_Region_Info (S, R, Region);
         Flags := Support.Read_U8 (S, R);
         P.MMR := Flags mod 2 = 1;
         P.Template := Natural (Flags / 2 mod 4);
         P.Enable_Skip := Flags / 8 mod 2 = 1 and then not P.MMR;
         P.Operator := Operator_Of (S, Flags / 16 mod 8);
         P.Default_Pixel := Natural (Flags / 128);
         P.Grid_Width := Support.Read_U32 (S, R);
         P.Grid_Height := Support.Read_U32 (S, R);
         P.Grid_X := Support.Read_S32 (S, R);
         P.Grid_Y := Support.Read_S32 (S, R);
         P.Step_X := Support.Read_U16 (S, R);
         P.Step_Y := Support.Read_U16 (S, R);
         if Item.Refs_Count /= 1 then
            Support.Fail (S, Errors.Table_Invalid_Definition, "halftone.reference_count");
         end if;
         Dictionary_Index := Ref (Index, 1);
         if Results (Dictionary_Index).Kind /= Patterns then
            Support.Fail (S, Errors.Table_Invalid_Definition, "halftone.reference_type");
         end if;
         if not P.MMR then
            Arith.Start (S, C, Item.Data, R.Next, Item.Last);
         end if;
         Bitmap := Support.New_Bitmap (S, Region.Width, Region.Height, P.Default_Pixel);
         Halftone.Decode_Region (S, P, Results (Dictionary_Index).Bitmaps, C, R, Bitmap);
         Place (Index, Region, Bitmap);
      end Decode_Halftone_Region;

      procedure Decode_Generic_Region (Index : Natural) is
         Item    : constant Segment := List.Items (Index);
         Last    : Natural := Item.Last;
         R       : Support.Reader;
         Region  : Region_Info;
         Flags   : Long_Long_Integer;
         C       : Arith.Coder;
         Bitmap  : Support.Bitmap;
         MMR     : Boolean;
         Template : Generic_Region.Template_Number;
         Pixels  : Generic_Region.AT_Pixels;
         Extended : Boolean;
         Wide    : Generic_Region.Extended_AT_Pixels;
      begin
         R := Support.Make_Reader (Item.Data, Item.First, Item.Last);
         Read_Region_Info (S, R, Region, Check => not Item.Unknown);
         Flags := Support.Read_U8 (S, R);
         MMR := Flags mod 2 = 1;
         Template := Natural (Flags / 2 mod 4);
         --  EXTTEMPLATE (7.4.6.2 bit 4, T.88 Amendment 2) is used only when
         --  MMR is 0 and GBTEMPLATE is 0 (Table 2 note e)); otherwise it is
         --  ignored, as the AT flags field of 7.4.6.3 then has its usual size.
         Extended := Flags / 16 mod 2 = 1 and then not MMR and then Template = 0;
         if Extended then
            if Flags / 8 mod 2 = 1 then
               --  6.2.5.7 step 3 b) gives the SLTP context (Figure 8) for the
               --  Figure 3(a) template only; the Annex K sample software uses a
               --  context that differs from Figure 8's pixels placed on Figure
               --  3(b). Not guessed.
               Support.Fail (S, Errors.Unsupported_Feature, "generic.extended_template_tpgdon");
            end if;
            --  7.4.6.3, Figure 50: GBATX1, GBATY1 .. GBATX12, GBATY12. The
            --  text calls it a 32-byte field but lists bytes 0 to 23, and the
            --  Annex K sample software reads 24 bytes.
            for K in Wide'Range loop
               Wide (K).X := Support.Read_S8 (S, R);
               Wide (K).Y := Support.Read_S8 (S, R);
            end loop;
         elsif not MMR then
            Pixels := Read_AT (S, R, (if Template = 0 then 4 else 1));
         end if;
         --  An immediate generic region of unknown length ends in its row count
         --  (7.4.6.4); the segment data length then was 0xFFFFFFFF.
         if Item.Unknown then
            declare
               Rows_Reader : Support.Reader := Support.Make_Reader (Item.Data, Item.Last - 3, Item.Last);
               Rows : constant Long_Long_Integer := Support.Read_U32 (S, Rows_Reader);
            begin
               if Rows > Region.Height then
                  Support.Fail (S, Errors.Frame_Invalid_Definition, "generic.row_count", Rows);
               end if;
               Region.Height := Rows;
               Last := Item.Last - 4;
               R.Last := Last;
            end;
         end if;
         Bitmap := Support.New_Bitmap (S, Region.Width, Region.Height);
         if MMR then
            JBIG2_MMR.Decode (S, R, Bitmap);
         else
            Arith.Start (S, C, Item.Data, R.Next, Last);
            if Extended then
               Generic_Region.Decode_Extended (S, C, Wide, Bitmap);
            else
               Generic_Region.Decode (S, C, Template, Flags / 8 mod 2 = 1, Pixels, Bitmap);
            end if;
         end if;
         Place (Index, Region, Bitmap);
      end Decode_Generic_Region;

      procedure Decode_Refinement_Region (Index : Natural) is
         Item     : constant Segment := List.Items (Index);
         R        : Support.Reader := Support.Make_Reader (Item.Data, Item.First, Item.Last);
         Region   : Region_Info;
         Flags    : Long_Long_Integer;
         Pixels   : Generic_Region.AT_Pixels := Generic_Region.Refinement_Nominal;
         C        : Arith.Coder;
         Bitmap   : Support.Bitmap;
         Base     : Support.Bitmap;
         Other    : Integer := -1;
      begin
         Read_Region_Info (S, R, Region);
         Flags := Support.Read_U8 (S, R);
         if Flags mod 2 = 0 then
            Pixels := Read_AT (S, R, 2);
         end if;
         if Item.Refs_Count > 1 then
            Support.Fail (S, Errors.Table_Invalid_Definition, "refinement.reference_count");
         elsif Item.Refs_Count = 1 then
            Other := Ref (Index, 1);
            if not Is_Intermediate (List.Items (Other).Kind) or else Results (Other).Kind /= Auxiliary
              or else Results (Other).Consumed
            then
               Support.Fail (S, Errors.Table_Invalid_Definition, "refinement.reference");
            end if;
            Base := Results (Other).Buffer;
         else
            Base := Support.Extract (S, Page, Region.X, Region.Y, Region.Width, Region.Height);
         end if;
         Arith.Start (S, C, Item.Data, R.Next, Item.Last);
         Bitmap := Support.New_Bitmap (S, Region.Width, Region.Height);
         Generic_Region.Refine (S, C, Natural (Flags mod 2), Base, 0, 0, Flags / 2 mod 2 = 1, Pixels, Bitmap);
         if Other >= 0 then
            declare
               Previous : Segment_Result := Results (Other);
            begin
               Support.Release (S, Previous.Buffer);
               Previous.Consumed := True;
               Results.Replace_Element (Other, Previous);
            end;
         else
            Support.Release (S, Base);
         end if;
         Place (Index, Region, Bitmap);
      end Decode_Refinement_Region;

   begin
      Parse_All (S, Data, Globals, Kind, List);
      Find_Info (S, List, Kind, Found);
      if Found /= Info then
         Support.Fail (S, Errors.Invalid_State, "page.info_mismatch");
      end if;
      Target := Found.Page_Number;
      Page := Support.New_Page (S, Long_Long_Integer (Info.Width), Long_Long_Integer (Info.Height),
                                Info.Default_Pixel);
      Results.Set_Length (List.Items.Length);
      for Index in List.Items.First_Index .. List.Items.Last_Index loop
         Support.Poll (S);
         declare
            Item : constant Segment := List.Items (Index);
         begin
            if Item.Page = 0 or else Item.Page = Target then
               if Is_Region (Item.Kind) and then Item.Page = Target and then not Seen_Page then
                  Support.Fail (S, Errors.Frame_Invalid_Definition, "page.region_before_page_information");
               end if;
               case Item.Kind is
                  when Symbol_Dictionary =>
                     Decode_Symbol_Dictionary (Index);
                  when Pattern_Dictionary =>
                     Decode_Pattern_Dictionary (Index);
                  when Tables =>
                     Decode_Table (Index);
                  when Intermediate_Text | Immediate_Text | Immediate_Lossless_Text =>
                     if Item.Page = Target then
                        Decode_Text_Region (Index);
                     end if;
                  when Intermediate_Halftone | Immediate_Halftone | Immediate_Lossless_Halftone =>
                     if Item.Page = Target then
                        Decode_Halftone_Region (Index);
                     end if;
                  when Intermediate_Generic | Immediate_Generic | Immediate_Lossless_Generic =>
                     if Item.Page = Target then
                        Decode_Generic_Region (Index);
                     end if;
                  when Intermediate_Refinement | Immediate_Refinement | Immediate_Lossless_Refinement =>
                     if Item.Page = Target then
                        Decode_Refinement_Region (Index);
                     end if;
                  when Page_Information =>
                     if Item.Page = Target then
                        Seen_Page := True;
                     end if;
                  when End_Of_Page =>
                     exit when Item.Page = Target;
                  when End_Of_Stripe | Profiles =>
                     null;
                  when End_Of_File =>
                     exit;
                  when Extension =>
                     declare
                        R : Support.Reader := Support.Make_Reader (Item.Data, Item.First, Item.Last);
                        Extension_Type : constant Long_Long_Integer := Support.Read_U32 (S, R);
                     begin
                        if Extension_Type >= 2 ** 31 then
                           Support.Fail (S, Errors.Unsupported_Feature, "extension.necessary", Extension_Type);
                        end if;
                     end;
                  when Colour_Palette =>
                     Support.Fail (S, Errors.Unsupported_Feature, "segment.colour_palette");
                  when others =>
                     Support.Fail (S, Errors.Unsupported_Feature, "segment.type", Long_Long_Integer (Item.Kind));
               end case;
            end if;
         end;
      end loop;
      Free_All (S, Results);
   exception
      when others =>
         Free_All (S, Results);
         raise;
   end Decode_Page;

end Jpeglib.Internal.JBIG2_Decoder;
