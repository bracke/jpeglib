with Ada.Exceptions;
with Ada.Assertions;
with Ada.Finalization;
with Ada.Unchecked_Deallocation;
with Jpeglib.Errors;
with Jpeglib.Internal.Heap_Boxes;
with Jpeglib.Internal.J2K;
with Jpeglib.Internal.J2K.Boxes;
with Jpeglib.Internal.J2K.Buffers;
with Jpeglib.Internal.J2K.Codestream;
with Jpeglib.Internal.J2K.Tiles;
with Jpeglib.Internal.J2K.Wavelets;

package body Jpeglib.JPEG2000 is

   package J renames Jpeglib.Internal.J2K;
   package JB renames Jpeglib.Internal.J2K.Boxes;
   package JC renames Jpeglib.Internal.J2K.Codestream;
   package JT renames Jpeglib.Internal.J2K.Tiles;
   use type J.Int64;
   use type Errors.Error_Code;
   use type Streams.Byte_Array_Access;

   --  Heap bytes for packed packet headers.
   type Byte_Holder is new Ada.Finalization.Limited_Controlled with record
      Data : Streams.Byte_Array_Access := null;
   end record;
   procedure Free is new Ada.Unchecked_Deallocation (Streams.Byte_Array, Streams.Byte_Array_Access);
   overriding procedure Finalize (Object : in out Byte_Holder);
   overriding procedure Finalize (Object : in out Byte_Holder) is
   begin
      if Object.Data /= null then
         Free (Object.Data);
      end if;
   end Finalize;

   package Table_Buffers is new Jpeglib.Internal.J2K.Buffers (J.Int64, Jpeglib.Internal.J2K.Wavelets.Int64_Plane);

   --  The working records of a decode, ten to fifteen kilobytes each, are kept on the heap, not the stack.
   package Container_Boxes is new Jpeglib.Internal.Heap_Boxes (JB.Container);
   package Info_Boxes is new Jpeglib.Internal.Heap_Boxes (Header_Info);

   --  Sets Info to its default: copied from a default-initialized one on the heap, where the aggregate
   --  (others => <>) would be built on the stack first.
   procedure Clear (Info : out Header_Info) is
      Fresh : Info_Boxes.Holder;
   begin
      Info := Fresh.Item.all;
   end Clear;

   function Failure_For (S : J.Session) return Results.Result is
     (if S.Error.Code = Errors.No_Error then Results.Failure (Errors.Internal_Invariant_Failed)
      else Results.Failure (S.Error));

   --  A fragmented JPX codestream (ISO/IEC 15444-2 M.4, M.11.3) assembled
   --  into Holder, charged to the working memory; Box then locates it in
   --  Holder.Data. Holder stays null for a contiguous codestream.
   procedure Prepare
     (S : in out J.Session; Data : Streams.Byte_Array; Box : in out JB.Container; Holder : in out Byte_Holder) is
   begin
      if Box.Fragmented then
         J.Reserve (S, Box.Fragment_Total);
         Holder.Data := new Streams.Byte_Array (1 .. Natural (Box.Fragment_Total));
         JB.Assemble (S, Data, Box, Holder.Data.all);
         Box.Codestream_First := 1;
         Box.Codestream_Last := Box.Fragment_Total;
      end if;
   end Prepare;

   --  The smallest number of decomposition levels of the main header's
   --  components.
   function Main_Levels (Item : JC.Header) return Natural is
      Result : Natural := JC.Max_Levels;
   begin
      for C of Item.Code loop
         Result := Natural'Min (Result, C.Coding.Levels);
      end loop;
      return Result;
   end Main_Levels;

   --  The smallest number of decomposition levels of every tile-component:
   --  each tile is the main header with its tile-parts' headers applied
   --  (Parts sorted by tile).
   function Tile_Levels
     (S : in out J.Session; Data : Streams.Byte_Array; Item : JC.Header; Parts : JC.Part_Vectors.Vector)
      return Natural
   is
      Result : Natural := JC.Max_Levels;
      Cursor : Positive := 1;
   begin
      for Tile in 0 .. Natural (Item.Tiles_X * Item.Tiles_Y) - 1 loop
         declare
            Tile_Parts : JC.Part_Vectors.Vector;
            T_Holder   : JC.Header_Holder (Item.Last);
            T          : JC.Header renames T_Holder.Item.all;
         begin
            T := Item;
            J.Poll (S);
            while Cursor <= Natural (Parts.Length) and then Parts (Cursor).Tile = Tile loop
               Tile_Parts.Append (Parts (Cursor));
               Cursor := Cursor + 1;
            end loop;
            JC.Apply_Tile_Headers (S, Data, Tile_Parts, T);
            Result := Natural'Min (Result, Main_Levels (T));
         end;
      end loop;
      return Result;
   end Tile_Levels;

   --  Fills Info from the container and the main header, the geometry with
   --  Reduce resolution levels discarded.
   procedure Fill_Info
     (S      : in out J.Session;
      File   : Streams.Byte_Array;
      Box    : JB.Container;
      Item   : JC.Header;
      Info   : out Header_Info;
      Reduce : Natural := 0;
      Levels : Natural := 0)
   is
      Count : constant Natural := Item.Last + 1;
      Total : J.Int64 := 0;
      D     : constant J.Int64 := J.Pow2 (Natural'Min (Reduce, JC.Max_Levels));

      --  A canvas or component coordinate at the reduced resolution (B-15).
      function R (V : J.Int64) return J.Int64 is (J.Ceil_Div (V, D));

      procedure Describe (K : Channel_Index; Component : Natural) is
         C : constant JC.Component_Info := Item.Comp (Component);
      begin
         Info.Channel (K).Width := Dimension (R (J.Ceil_Div (Item.X1, C.XR)) - R (J.Ceil_Div (Item.X0, C.XR)));
         Info.Channel (K).Height := Dimension (R (J.Ceil_Div (Item.Y1, C.YR)) - R (J.Ceil_Div (Item.Y0, C.YR)));
         Info.Channel (K).Precision := Precision_Bits (C.Precision);
         Info.Channel (K).Signed := C.Signed;
         Info.Channel (K).X_Subsampling := Subsampling_Factor (C.XR);
         Info.Channel (K).Y_Subsampling := Subsampling_Factor (C.YR);
         Info.Channel (K).Component := Component + 1;
      end Describe;
   begin
      Clear (Info);
      Info.Container := (if Box.Is_JP2 then JP2_File else Raw_Codestream);
      Info.Width := Dimension (R (Item.X1) - R (Item.X0));
      Info.Height := Dimension (R (Item.Y1) - R (Item.Y0));
      Info.X_Offset := Dimension (R (Item.X0));
      Info.Y_Offset := Dimension (R (Item.Y0));
      Info.Reduce := Reduce;
      Info.Levels := Levels;
      Info.Components := Count;
      Info.Profile := Item.Profile;
      Info.Tiles := Natural (Item.Tiles_X * Item.Tiles_Y);
      Info.Colour := Box.Colour;
      Info.Colour_Space := Box.Colour_Space;
      Info.ICC_Length := Byte_Count (Box.ICC_Length);
      Info.Has_Palette := Box.Palette_Entries > 0;
      Info.Palette_Entries := Box.Palette_Entries;
      Info.JPX := Box.Is_JPX;
      Info.Fragmented := Box.Fragmented;
      Info.Colour_Precedence := Box.Precedence;
      Info.Colour_Approximation := Box.Approximation;
      Info.Colour_Parameter_Count := Box.Parameter_Count;
      Info.Colour_Parameters := [for K in Colour_Parameter_Array'Range => Box.Parameters (K)];
      if Box.Mappings > 0 then
         Info.Channels := Channel_Count (Box.Mappings);
         for K in 1 .. Box.Mappings loop
            declare
               M : constant JB.Mapping := Box.Map (K);
               I : constant Channel_Index := Channel_Index (K);
            begin
               if M.Component >= Count then
                  J.Fail (S, Errors.Table_Invalid_Definition, Detail => J.Int64 (M.Component));
               end if;
               Describe (I, M.Component);
               if M.Palette then
                  if Box.Palette_Entries = 0 or else M.Column >= Box.Palette_Columns then
                     J.Fail (S, Errors.Table_Invalid_Definition, Detail => J.Int64 (M.Column));
                  end if;
                  Info.Channel (I).From_Palette := True;
                  Info.Channel (I).Palette_Column := M.Column + 1;
                  Info.Channel (I).Precision := Precision_Bits (Box.Columns (M.Column + 1).Precision);
                  Info.Channel (I).Signed := Box.Columns (M.Column + 1).Signed;
               end if;
            end;
         end loop;
      else
         Info.Channels := Channel_Count (Count);
         for K in 0 .. Count - 1 loop
            Describe (Channel_Index (K + 1), K);
         end loop;
      end if;
      for K in 1 .. Box.Definitions loop
         declare
            D : constant JB.Definition := Box.Defs (K);
         begin
            if D.Channel >= Natural (Info.Channels) then
               J.Fail (S, Errors.Table_Invalid_Definition, Detail => J.Int64 (D.Channel));
            end if;
            Info.Channel (Channel_Index (D.Channel + 1)).Kind :=
              (case D.Kind is
                  when 0 => Colour_Channel,
                  when 1 => Opacity_Channel,
                  when 2 => Premultiplied_Opacity_Channel,
                  when others => Unspecified_Channel);
            Info.Channel (Channel_Index (D.Channel + 1)).Association := D.Association;
         end;
      end loop;
      --  ISO/IEC 15444-2 M.11.7.6: the Opacity box of compositing layer 0.
      if Box.Has_Opacity then
         case Box.Opacity_Type is
            when 0 | 1 =>
               Info.Opacity := (if Box.Opacity_Type = 0 then Last_Channel_Opacity else Last_Channel_Premultiplied);
               for K in 1 .. Info.Channels loop
                  if K = Info.Channels then
                     Info.Channel (K).Kind :=
                       (if Box.Opacity_Type = 0 then Opacity_Channel else Premultiplied_Opacity_Channel);
                     Info.Channel (K).Association := Association_Whole_Image;
                  else
                     Info.Channel (K).Kind := Colour_Channel;
                     Info.Channel (K).Association := Natural (K);
                  end if;
               end loop;
            when others =>
               --  NCH = the channels; each CV padded to whole bytes, the
               --  value in its low Precision bits.
               Info.Opacity := Chroma_Key;
               if Box.Chroma_Channels /= Natural (Info.Channels) then
                  J.Fail (S, Errors.Table_Invalid_Definition, Detail => J.Int64 (Box.Chroma_Channels));
               end if;
               declare
                  P : J.Int64 := Box.Chroma_First;
               begin
                  for K in 1 .. Info.Channels loop
                     declare
                        Bits  : constant Natural := Natural (Info.Channel (K).Precision);
                        Bytes : constant J.Int64 := J.Int64 ((Bits + 7) / 8);
                        Value : J.Int64 := 0;
                     begin
                        if P + Bytes - 1 > Box.Chroma_Last then
                           J.Fail (S, Errors.Segment_Invalid_Length, P);
                        end if;
                        for B in 0 .. Bytes - 1 loop
                           Value := (Value mod 2 ** 40) * 256 + J.Int64 (File (Positive (P + B)));
                        end loop;
                        Value := Value mod J.Pow2 (Bits);
                        if Info.Channel (K).Signed and then Value >= J.Pow2 (Bits - 1) then
                           Value := Value - J.Pow2 (Bits);
                        end if;
                        Info.Channel (K).Chroma_Key := Value;
                        P := P + Bytes;
                     end;
                  end loop;
                  if P /= Box.Chroma_Last + 1 then
                     J.Fail (S, Errors.Segment_Invalid_Length, P);
                  end if;
               end;
         end case;
      end if;
      for K in 1 .. Info.Channels loop
         Total := Total + J.Int64 (Info.Channel (K).Width) * J.Int64 (Info.Channel (K).Height);
         if Total > J.Int64 (S.Opts.Max_Samples) then
            J.Fail (S, Errors.Pixel_Count_Exceeded, Detail => Total);
         end if;
      end loop;
   end Fill_Info;

   procedure Read_Header
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Info   : out Header_Info;
      Result : out Results.Result)
   is
      S      : J.Session;
      Box_Holder : Container_Boxes.Holder;
      Box    : JB.Container renames Box_Holder.Item.all;
      Holder : Byte_Holder;

      --  Data: the codestream's bytes.
      procedure Work (Data : Streams.Byte_Array) is
         Count : Positive;
      begin
         JC.Read_Component_Count (S, Data, Box.Codestream_First, Box.Codestream_Last, Count);
         declare
            Item_Holder : JC.Header_Holder (Count - 1);
            Item : JC.Header renames Item_Holder.Item.all;
            Next : J.Int64;
         begin
            JC.Read_Main_Header (S, Data, Box.Codestream_First, Box.Codestream_Last, Item, Next);
            Fill_Info (S, Read_Header.Data, Box, Item, Info, Levels => Main_Levels (Item));
         end;
      end Work;
   begin
      Clear (Info);
      S.Opts := Opts;
      JB.Parse (S, Data, Box);
      Prepare (S, Data, Box, Holder);
      Work ((if Holder.Data = null then Data else Holder.Data.all));
      Result := Results.Success;
   exception
      when J.Decode_Failure =>
         Result := Failure_For (S);
      when Constraint_Error | Ada.Assertions.Assertion_Error =>
         Result := Results.Failure (Errors.Internal_Invariant_Failed);
      when Storage_Error =>
         Result := Results.Failure (Errors.Output_Limit_Exceeded);
   end Read_Header;

   procedure Read_Reduced_Header
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Info   : out Header_Info;
      Result : out Results.Result)
   is
      S      : J.Session;
      Box_Holder : Container_Boxes.Holder;
      Box    : JB.Container renames Box_Holder.Item.all;
      Holder : Byte_Holder;

      --  Data: the codestream's bytes.
      procedure Work (Data : Streams.Byte_Array) is
         Count : Positive;
      begin
         JC.Read_Component_Count (S, Data, Box.Codestream_First, Box.Codestream_Last, Count);
         declare
            Item_Holder : JC.Header_Holder (Count - 1);
            Item   : JC.Header renames Item_Holder.Item.all;
            Next   : J.Int64;
            Parts  : JC.Part_Vectors.Vector;
            Levels : Natural;
         begin
            JC.Read_Main_Header (S, Data, Box.Codestream_First, Box.Codestream_Last, Item, Next);
            JC.Read_Tile_Parts (S, Data, Next, Box.Codestream_Last, Item, Parts);
            JC.Sort_Parts (S, Parts);
            Levels := Tile_Levels (S, Data, Item, Parts);
            if Opts.Reduce > Levels then
               J.Fail (S, Errors.Invalid_State, Detail => J.Int64 (Levels));
            end if;
            Fill_Info (S, Read_Reduced_Header.Data, Box, Item, Info, Opts.Reduce, Levels);
         end;
      end Work;
   begin
      Clear (Info);
      S.Opts := Opts;
      JB.Parse (S, Data, Box);
      Prepare (S, Data, Box, Holder);
      Work ((if Holder.Data = null then Data else Holder.Data.all));
      Result := Results.Success;
   exception
      when J.Decode_Failure =>
         Clear (Info);
         Result := Failure_For (S);
      when Constraint_Error | Ada.Assertions.Assertion_Error =>
         Clear (Info);
         Result := Results.Failure (Errors.Internal_Invariant_Failed);
      when Storage_Error =>
         Clear (Info);
         Result := Results.Failure (Errors.Output_Limit_Exceeded);
   end Read_Reduced_Header;

   procedure Copy_ICC_Profile
     (Data    : Streams.Byte_Array;
      Opts    : Options;
      Profile : out Streams.Byte_Array;
      Length  : out Byte_Count;
      Result  : out Results.Result)
   is
      S   : J.Session;
      Box_Holder : Container_Boxes.Holder;
      Box : JB.Container renames Box_Holder.Item.all;
   begin
      Length := 0;
      S.Opts := Opts;
      JB.Parse (S, Data, Box);
      if Box.Colour not in Restricted_ICC | Any_ICC then
         Result := Results.Failure (Errors.Invalid_State);
      elsif J.Int64 (Profile'Length) < Box.ICC_Length then
         Result := Results.Failure (Errors.Output_Limit_Exceeded);
      else
         for K in 0 .. Box.ICC_Length - 1 loop
            Profile (Profile'First + Natural (K)) := Data (Positive (Box.ICC_First + K));
         end loop;
         Length := Byte_Count (Box.ICC_Length);
         Result := Results.Success;
      end if;
   exception
      when J.Decode_Failure =>
         Result := Failure_For (S);
      when Constraint_Error | Ada.Assertions.Assertion_Error =>
         Result := Results.Failure (Errors.Internal_Invariant_Failed);
      when Storage_Error =>
         Result := Results.Failure (Errors.Output_Limit_Exceeded);
   end Copy_ICC_Profile;

   function Required_Length (Info : Header_Info) return Sample_Count is
      Total : Sample_Count := 0;
   begin
      for K in 1 .. Info.Channels loop
         Total := Total + Sample_Count (Info.Channel (K).Width) * Sample_Count (Info.Channel (K).Height);
      end loop;
      return Total;
   end Required_Length;

   function Channel_Offset (Info : Header_Info; Channel : Channel_Index) return Sample_Count is
      Total : Sample_Count := 0;
   begin
      for K in 1 .. Channel - 1 loop
         Total := Total + Sample_Count (Info.Channel (K).Width) * Sample_Count (Info.Channel (K).Height);
      end loop;
      return Total;
   end Channel_Offset;

   --  Tile views ------------------------------------------------------------

   --  Where channel K's samples come from.
   --  Component: the codestream component (0-based); CX0, CY0: the
   --  channel grid's origin on the component's grid; Table: the first entry
   --  of its palette column in View_Context.Table when Palette.
   type Channel_Map is record
      Component : Natural := 0;
      CX0, CY0  : J.Int64 := 0;
      Palette   : Boolean := False;
      Table     : J.Int64 := 0;
   end record;
   type Channel_Map_Array is array (Channel_Index) of Channel_Map;

   --  What every view of one decode shares: the channel mapping and the
   --  palette columns the channels use, read from the file once.
   type View_Context is limited record
      Channels : Channel_Count := 0;
      Map      : Channel_Map_Array;
      Entries  : Natural := 0;
      Table    : Table_Buffers.Buffer;
   end record;

   package Context_Boxes is new Jpeglib.Internal.Heap_Boxes (View_Context);

   type View_State is record
      Tile    : not null access constant JT.Decoded_Tile;
      Context : not null access constant View_Context;
   end record;

   function Map_Of (View : Tile_View; Channel : Channel_Index) return Channel_Map is
     (View.State.Context.Map (Channel));

   function Channels (View : Tile_View) return Channel_Count is (View.State.Context.Channels);

   function Tile_Index (View : Tile_View) return Natural is (JT.Index (View.State.Tile.all));

   function First_X (View : Tile_View; Channel : Channel_Index) return Natural is
     (Natural (JT.X0 (View.State.Tile.all, Map_Of (View, Channel).Component) - Map_Of (View, Channel).CX0));

   function First_Y (View : Tile_View; Channel : Channel_Index) return Natural is
     (Natural (JT.Y0 (View.State.Tile.all, Map_Of (View, Channel).Component) - Map_Of (View, Channel).CY0));

   function Last_X (View : Tile_View; Channel : Channel_Index) return Natural is
     (Natural (JT.X1 (View.State.Tile.all, Map_Of (View, Channel).Component) - Map_Of (View, Channel).CX0));

   function Last_Y (View : Tile_View; Channel : Channel_Index) return Natural is
     (Natural (JT.Y1 (View.State.Tile.all, Map_Of (View, Channel).Component) - Map_Of (View, Channel).CY0));

   --  The sample at (X, Y) of Channel, as Decode_Wide writes it.
   function Wide_Sample (View : Tile_View; Channel : Channel_Index; X, Y : Natural) return J.Int64
   with Pre => Channel <= Channels (View)
               and then X in First_X (View, Channel) .. Last_X (View, Channel) - 1
               and then Y in First_Y (View, Channel) .. Last_Y (View, Channel) - 1;

   function Wide_Sample (View : Tile_View; Channel : Channel_Index; X, Y : Natural) return J.Int64 is
      Context : View_Context renames View.State.Context.all;
      M       : constant Channel_Map := Context.Map (Channel);
      V       : constant J.Int64 :=
        JT.Value (View.State.Tile.all, M.Component, J.Int64 (X) + M.CX0, J.Int64 (Y) + M.CY0);
   begin
      if M.Palette then
         --  The index is clamped to the palette.
         return Context.Table.Data (M.Table + J.Int64'Max (0, J.Int64'Min (V, J.Int64 (Context.Entries) - 1)));
      end if;
      return V;
   end Wide_Sample;

   function Sample (View : Tile_View; Channel : Channel_Index; X, Y : Natural) return Interfaces.Integer_32 is
     (Interfaces.Integer_32 (Wide_Sample (View, Channel, X, Y)));

   --  Fails with Unsupported_Feature when a channel of Info does not fit
   --  samples of Bits bits.
   procedure Check_Precision (S : in out J.Session; Info : Header_Info; Bits : Natural) is
   begin
      for K in 1 .. Info.Channels loop
         declare
            Ch   : constant Channel_Info := Info.Channel (K);
            Need : constant Natural := Natural (Ch.Precision) + (if Ch.Signed then 0 else 1);
         begin
            if Need > Bits then
               J.Fail (S, Errors.Unsupported_Feature, Detail => J.Int64 (Ch.Precision));
            end if;
         end;
      end loop;
   end Check_Precision;

   --  The decode: parses Data, fills Info, calls Start, then decodes the
   --  tiles in order and calls Consume with a view of each. With Measure the
   --  tiles are only measured (Tiles.Decode_Tile Measure_Only) and Consume is
   --  not called. Peak: the most working memory reserved at once.
   generic
      Measure : Boolean;
      with procedure Start (S : in out J.Session; Info : Header_Info);
      with procedure Consume (S : in out J.Session; View : Tile_View);
   procedure Drive
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Info   : out Header_Info;
      Peak   : out J.Int64;
      Result : out Results.Result);

   procedure Drive
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Info   : out Header_Info;
      Peak   : out J.Int64;
      Result : out Results.Result)
   is
      S       : J.Session;
      Box_Holder : Container_Boxes.Holder;
      Box     : JB.Container renames Box_Holder.Item.all;
      Holder  : Byte_Holder;
      Context_Holder : Context_Boxes.Holder;
      Context : View_Context renames Context_Holder.Item.all;

      type View_Sink is new JT.Sink with null record;
      overriding procedure Put_Tile (Object : in out View_Sink; Tile : JT.Decoded_Tile'Class);
      overriding procedure Put_Tile (Object : in out View_Sink; Tile : JT.Decoded_Tile'Class) is
         pragma Unreferenced (Object);
         State : aliased constant View_State := (Tile => Tile'Unchecked_Access, Context => Context'Unchecked_Access);
         View  : Tile_View (State'Unchecked_Access);
      begin
         Consume (S, View);
      end Put_Tile;

      --  The channel mapping and the palette columns in use.
      procedure Map_Channels (Item : JC.Header) is
         D       : constant J.Int64 := J.Pow2 (Info.Reduce);
         Columns : J.Int64 := 0;
      begin
         Context.Channels := Info.Channels;
         Context.Entries := Box.Palette_Entries;
         for K in 1 .. Info.Channels loop
            if Info.Channel (K).From_Palette then
               Columns := Columns + 1;
            end if;
         end loop;
         if Columns > 0 then
            J.Reserve (S, Columns * J.Int64 (Box.Palette_Entries) * 8);
            Table_Buffers.Allocate (Context.Table, 0, Columns * J.Int64 (Box.Palette_Entries) - 1, 0);
         end if;
         Columns := 0;
         for K in 1 .. Info.Channels loop
            declare
               Ch : constant Channel_Info := Info.Channel (K);
               CI : constant JC.Component_Info := Item.Comp (Ch.Component - 1);
               M  : Channel_Map renames Context.Map (K);
            begin
               M.Component := Ch.Component - 1;
               M.CX0 := J.Ceil_Div (J.Ceil_Div (Item.X0, CI.XR), D);
               M.CY0 := J.Ceil_Div (J.Ceil_Div (Item.Y0, CI.YR), D);
               M.Palette := Ch.From_Palette;
               if Ch.From_Palette then
                  M.Table := Columns * J.Int64 (Box.Palette_Entries);
                  for E in 0 .. Box.Palette_Entries - 1 loop
                     Context.Table.Data (M.Table + J.Int64 (E)) :=
                       JB.Palette_Value (Box, Drive.Data, E, Ch.Palette_Column - 1);
                  end loop;
                  Columns := Columns + 1;
               end if;
            end;
         end loop;
      end Map_Channels;

      --  Data: the codestream's bytes; Drive.Data the file's.
      procedure Work (Data : Streams.Byte_Array) is
         Count : Positive;
      begin
         JC.Read_Component_Count (S, Data, Box.Codestream_First, Box.Codestream_Last, Count);
         declare
            Item_Holder : JC.Header_Holder (Count - 1);
            Item  : JC.Header renames Item_Holder.Item.all;
            Next  : J.Int64;
            Parts : JC.Part_Vectors.Vector;
            Packed_Main : Byte_Holder;
            --  Per tile-part sequence number: its Ippm bytes in Packed_Main.
            type Range_Pair is record
               First : J.Int64 := 1;
               Last  : J.Int64 := 0;
            end record;
            type Range_Array is array (Positive range <>) of Range_Pair;
            type Range_Array_Access is access Range_Array;
            procedure Free_Ranges is new Ada.Unchecked_Deallocation (Range_Array, Range_Array_Access);
            Ippm : Range_Array_Access := null;
            Sink : View_Sink;
         begin
            JC.Read_Main_Header (S, Data, Box.Codestream_First, Box.Codestream_Last, Item, Next);
            JC.Read_Tile_Parts (S, Data, Next, Box.Codestream_Last, Item, Parts);

            --  Packed packet headers of the main header (A.7.4): Nppm and
            --  Ippm for every tile-part in codestream order.
            if not Item.Packed.Is_Empty then
               declare
                  Total : J.Int64 := 0;
                  At_P  : Positive := 1;
                  Pos   : J.Int64 := 1;
               begin
                  for Index in 0 .. 255 loop
                     for Seg of Item.Packed loop
                        if Seg.Index = Index then
                           Total := Total + (Seg.Last - Seg.First + 1);
                        end if;
                     end loop;
                  end loop;
                  J.Reserve (S, Total);
                  Packed_Main.Data := new Streams.Byte_Array (1 .. Natural (Total));
                  for Index in 0 .. 255 loop
                     for Seg of Item.Packed loop
                        if Seg.Index = Index then
                           for K in Seg.First .. Seg.Last loop
                              Packed_Main.Data (At_P) := Data (Positive (K));
                              At_P := At_P + 1;
                           end loop;
                        end if;
                     end loop;
                  end loop;
                  Ippm := new Range_Array (1 .. Natural'Max (1, Natural (Parts.Length)));
                  for P of Parts loop
                     declare
                        N : constant J.Int64 := J.U32 (S, Packed_Main.Data.all, Pos, Total);
                     begin
                        if N > Total - (Pos + 3) then
                           J.Fail (S, Errors.Source_Unexpected_EOI, Detail => N);
                        end if;
                        Ippm (P.Sequence) := (First => Pos + 4, Last => Pos + 3 + N);
                        Pos := Pos + 4 + N;
                     end;
                  end loop;
               end;
            end if;

            JC.Sort_Parts (S, Parts);
            declare
               Levels : constant Natural := Tile_Levels (S, Data, Item, Parts);
            begin
               if Opts.Reduce > Levels then
                  J.Fail (S, Errors.Invalid_State, Detail => J.Int64 (Levels));
               end if;
               Fill_Info (S, Drive.Data, Box, Item, Info, Opts.Reduce, Levels);
            end;
            Map_Channels (Item);
            Start (S, Info);
            declare
               Cursor : Positive := 1;
            begin
               for Tile in 0 .. Natural (Item.Tiles_X * Item.Tiles_Y) - 1 loop
                  declare
                     Tile_Parts : JC.Part_Vectors.Vector;
                     T_Holder   : JC.Header_Holder (Item.Last);
                     T          : JC.Header renames T_Holder.Item.all;
                     Packed     : Byte_Holder;
                     Has_Packed : Boolean := False;
                     Length     : J.Int64 := 0;
                     At_P       : Positive := 1;
                  begin
                     T := Item;
                     while Cursor <= Natural (Parts.Length) and then Parts (Cursor).Tile = Tile loop
                        Tile_Parts.Append (Parts (Cursor));
                        Cursor := Cursor + 1;
                     end loop;
                     JC.Apply_Tile_Headers (S, Data, Tile_Parts, T);
                     JC.Validate_Tile (S, T);
                     --  The tile's packed packet headers, held while it decodes.
                     if Ippm /= null then
                        Has_Packed := True;
                        for P of Tile_Parts loop
                           Length := Length + (Ippm (P.Sequence).Last - Ippm (P.Sequence).First + 1);
                        end loop;
                        J.Reserve (S, Length);
                        Packed.Data := new Streams.Byte_Array (1 .. Natural (Length));
                        for P of Tile_Parts loop
                           for K in Ippm (P.Sequence).First .. Ippm (P.Sequence).Last loop
                              Packed.Data (At_P) := Packed_Main.Data (Positive (K));
                              At_P := At_P + 1;
                           end loop;
                        end loop;
                     elsif not T.Packed.Is_Empty then
                        Has_Packed := True;
                        for Seg of T.Packed loop
                           Length := Length + (Seg.Last - Seg.First + 1);
                        end loop;
                        J.Reserve (S, Length);
                        Packed.Data := new Streams.Byte_Array (1 .. Natural (Length));
                        for Index in 0 .. 255 loop
                           for Seg of T.Packed loop
                              if Seg.Index = Index then
                                 for K in Seg.First .. Seg.Last loop
                                    Packed.Data (At_P) := Data (Positive (K));
                                    At_P := At_P + 1;
                                 end loop;
                              end if;
                           end loop;
                        end loop;
                     else
                        Packed.Data := new Streams.Byte_Array (1 .. 0);
                     end if;
                     JT.Decode_Tile (S, Data, T, Tile, Tile_Parts, Has_Packed, Packed.Data.all, Measure, Sink);
                     J.Release (S, Length);
                  end;
               end loop;
            end;
            if Ippm /= null then
               Free_Ranges (Ippm);
            end if;
         exception
            when others =>
               if Ippm /= null then
                  Free_Ranges (Ippm);
               end if;
               raise;
         end;
      end Work;
   begin
      Clear (Info);
      Peak := 0;
      S.Opts := Opts;
      JB.Parse (S, Data, Box);
      Prepare (S, Data, Box, Holder);
      Work ((if Holder.Data = null then Data else Holder.Data.all));
      Peak := S.Peak;
      Result := Results.Success;
   exception
      when J.Decode_Failure =>
         Peak := S.Peak;
         Result := Failure_For (S);
      when Constraint_Error | Ada.Assertions.Assertion_Error =>
         Result := Results.Failure (Errors.Internal_Invariant_Failed);
      when Storage_Error =>
         Result := Results.Failure (Errors.Output_Limit_Exceeded);
   end Drive;

   generic
      type Sample_Type is range <>;
      type Sample_Storage is array (Sample_Index range <>) of Sample_Type;
   procedure Decode_Into
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Output : in out Sample_Storage;
      Info   : out Header_Info;
      Result : out Results.Result);

   procedure Decode_Into
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Output : in out Sample_Storage;
      Info   : out Header_Info;
      Result : out Results.Result)
   is
      Offsets : array (Channel_Index) of Sample_Count := [others => 0];
      Widths  : array (Channel_Index) of Sample_Count := [others => 0];

      procedure Prepare (S : in out J.Session; Info : Header_Info) is
      begin
         Check_Precision (S, Info, Sample_Type'Size);
         for K in 1 .. Info.Channels loop
            Widths (K) := Sample_Count (Info.Channel (K).Width);
            if K > 1 then
               Offsets (K) := Offsets (K - 1) + Widths (K - 1) * Sample_Count (Info.Channel (K - 1).Height);
            end if;
         end loop;
         if Output'Length < Required_Length (Info) then
            J.Fail (S, Errors.Output_Limit_Exceeded, Detail => J.Int64 (Required_Length (Info)));
         end if;
      end Prepare;

      procedure Consume (S : in out J.Session; View : Tile_View) is
      begin
         for K in 1 .. Channels (View) loop
            for Y in First_Y (View, K) .. Last_Y (View, K) - 1 loop
               J.Poll (S);
               declare
                  Row : constant Sample_Count := Output'First + Offsets (K) + Sample_Count (Y) * Widths (K);
               begin
                  for X in First_X (View, K) .. Last_X (View, K) - 1 loop
                     Output (Row + Sample_Count (X)) := Sample_Type (Wide_Sample (View, K, X, Y));
                  end loop;
               end;
            end loop;
         end loop;
      end Consume;

      procedure Run is new Drive (False, Prepare, Consume);
      Peak : J.Int64;
   begin
      Run (Data, Opts, Info, Peak, Result);
   end Decode_Into;

   procedure Decode_32 is new Decode_Into (Interfaces.Integer_32, Sample_Array);
   procedure Decode_64 is new Decode_Into (Interfaces.Integer_64, Wide_Sample_Array);

   procedure Decode
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Output : in out Sample_Array;
      Info   : out Header_Info;
      Result : out Results.Result) renames Decode_32;

   procedure Decode_Wide
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Output : in out Wide_Sample_Array;
      Info   : out Header_Info;
      Result : out Results.Result) renames Decode_64;

   procedure Decode_Tiles
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Info   : out Header_Info;
      Sink   : not null Tile_Sink;
      Result : out Results.Result)
   is
      procedure Prepare (S : in out J.Session; Info : Header_Info) is
      begin
         Check_Precision (S, Info, Interfaces.Integer_32'Size);
      end Prepare;

      Raised : Boolean := False;
      Saved  : Ada.Exceptions.Exception_Occurrence;

      procedure Consume (S : in out J.Session; View : Tile_View) is
         Continue : Boolean;
      begin
         J.Poll (S);
         begin
            Sink (View, Continue);
         exception
            when E : others =>
               --  Re-raised once the decode has released its memory.
               Ada.Exceptions.Save_Occurrence (Saved, E);
               Raised := True;
               S.Cancelled := True;
               J.Fail (S, Errors.Operation_Cancelled, Detail => J.Int64 (Tile_Index (View)));
         end;
         if not Continue then
            S.Cancelled := True;
            J.Fail (S, Errors.Operation_Cancelled, Detail => J.Int64 (Tile_Index (View)));
         end if;
      end Consume;

      procedure Run is new Drive (False, Prepare, Consume);
      Peak : J.Int64;
   begin
      Run (Data, Opts, Info, Peak, Result);
      if Raised then
         Ada.Exceptions.Reraise_Occurrence (Saved);
      end if;
   end Decode_Tiles;

   procedure Working_Bytes_Needed
     (Data   : Streams.Byte_Array;
      Opts   : Options;
      Bytes  : out Byte_Count;
      Result : out Results.Result)
   is
      procedure Prepare (S : in out J.Session; Info : Header_Info) is null;
      procedure Consume (S : in out J.Session; View : Tile_View) is null;
      procedure Run is new Drive (True, Prepare, Consume);
      Info_Holder : Info_Boxes.Holder;
      Info : Header_Info renames Info_Holder.Item.all;
      Peak : J.Int64;
   begin
      Run (Data, Opts, Info, Peak, Result);
      Bytes := (if Results.Succeeded (Result) then Byte_Count (Peak) else 0);
   end Working_Bytes_Needed;

end Jpeglib.JPEG2000;
