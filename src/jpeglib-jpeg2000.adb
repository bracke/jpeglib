with Ada.Assertions;
with Ada.Finalization;
with Ada.Unchecked_Deallocation;
with Jpeglib.Errors;
with Jpeglib.Internal.J2K;
with Jpeglib.Internal.J2K.Boxes;
with Jpeglib.Internal.J2K.Codestream;
with Jpeglib.Internal.J2K.Tiles;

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
            T          : JC.Header := Item;
         begin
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
      Info := (others => <>);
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
      Box    : JB.Container;
      Holder : Byte_Holder;

      --  Data: the codestream's bytes.
      procedure Work (Data : Streams.Byte_Array) is
         Count : Positive;
      begin
         JC.Read_Component_Count (S, Data, Box.Codestream_First, Box.Codestream_Last, Count);
         declare
            Item : JC.Header (Count - 1);
            Next : J.Int64;
         begin
            JC.Read_Main_Header (S, Data, Box.Codestream_First, Box.Codestream_Last, Item, Next);
            Fill_Info (S, Read_Header.Data, Box, Item, Info, Levels => Main_Levels (Item));
         end;
      end Work;
   begin
      Info := (others => <>);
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
      Box    : JB.Container;
      Holder : Byte_Holder;

      --  Data: the codestream's bytes.
      procedure Work (Data : Streams.Byte_Array) is
         Count : Positive;
      begin
         JC.Read_Component_Count (S, Data, Box.Codestream_First, Box.Codestream_Last, Count);
         declare
            Item   : JC.Header (Count - 1);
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
      Info := (others => <>);
      S.Opts := Opts;
      JB.Parse (S, Data, Box);
      Prepare (S, Data, Box, Holder);
      Work ((if Holder.Data = null then Data else Holder.Data.all));
      Result := Results.Success;
   exception
      when J.Decode_Failure =>
         Info := (others => <>);
         Result := Failure_For (S);
      when Constraint_Error | Ada.Assertions.Assertion_Error =>
         Info := (others => <>);
         Result := Results.Failure (Errors.Internal_Invariant_Failed);
      when Storage_Error =>
         Info := (others => <>);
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
      Box : JB.Container;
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

   generic
      type Sample is range <>;
      type Sample_Storage is array (Sample_Index range <>) of Sample;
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
      S      : J.Session;
      Box    : JB.Container;
      Holder : Byte_Holder;

      --  Data: the codestream's bytes; Decode_Into.Data the file's.
      procedure Work (Data : Streams.Byte_Array) is
         Count : Positive;
      begin
         JC.Read_Component_Count (S, Data, Box.Codestream_First, Box.Codestream_Last, Count);
         declare
            Item  : JC.Header (Count - 1);
            Next  : J.Int64;
            Parts : JC.Part_Vectors.Vector;
            Offsets : array (Channel_Index) of Sample_Count := [others => 0];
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

            type Output_Sink is new JT.Sink with null record;
            overriding procedure Put_Row
              (Object : in out Output_Sink; Component : Natural; X0, Y : J.Int64; Values : JT.Sample_Row);
            overriding procedure Put_Row
              (Object : in out Output_Sink; Component : Natural; X0, Y : J.Int64; Values : JT.Sample_Row)
            is
               pragma Unreferenced (Object);
               CI   : constant JC.Component_Info := Item.Comp (Component);
               D    : constant J.Int64 := J.Pow2 (Info.Reduce);
               CX0  : constant J.Int64 := J.Ceil_Div (J.Ceil_Div (Item.X0, CI.XR), D);
               CY0  : constant J.Int64 := J.Ceil_Div (J.Ceil_Div (Item.Y0, CI.YR), D);
            begin
               for K in 1 .. Info.Channels loop
                  declare
                     Ch : constant Channel_Info := Info.Channel (K);
                  begin
                     if Ch.Component = Component + 1 then
                        declare
                           Base : constant Sample_Count :=
                             Offsets (K) + Sample_Count (Y - CY0) * Sample_Count (Ch.Width) + Sample_Count (X0 - CX0);
                        begin
                           for I in Values'Range loop
                              declare
                                 V : J.Int64 := Values (I);
                              begin
                                 if Ch.From_Palette then
                                    V := JB.Palette_Value
                                      (Box, Decode_Into.Data,
                                       Natural (J.Int64'Max (0, J.Int64'Min (V, J.Int64 (Box.Palette_Entries - 1)))),
                                       Ch.Palette_Column - 1);
                                 end if;
                                 Output (Output'First + Base + Sample_Count (I - Values'First)) := Sample (V);
                              end;
                           end loop;
                        end;
                     end if;
                  end;
               end loop;
            end Put_Row;

            Sink : Output_Sink;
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
               Fill_Info (S, Decode_Into.Data, Box, Item, Info, Opts.Reduce, Levels);
            end;
            for K in 1 .. Info.Channels loop
               declare
                  Ch : constant Channel_Info := Info.Channel (K);
                  Bits : constant J.Int64 := J.Int64 (Ch.Precision) + (if Ch.Signed then 0 else 1);
               begin
                  if Bits > J.Int64 (Sample'Size) then
                     J.Fail (S, Errors.Unsupported_Feature, Detail => J.Int64 (Ch.Precision));
                  end if;
               end;
               if K > 1 then
                  Offsets (K) := Offsets (K - 1)
                    + Sample_Count (Info.Channel (K - 1).Width) * Sample_Count (Info.Channel (K - 1).Height);
               end if;
            end loop;
            if Output'Length < Required_Length (Info) then
               J.Fail (S, Errors.Output_Limit_Exceeded, Detail => J.Int64 (Required_Length (Info)));
            end if;
            declare
               Cursor : Positive := 1;
            begin
               for Tile in 0 .. Natural (Item.Tiles_X * Item.Tiles_Y) - 1 loop
                  declare
                     Tile_Parts : JC.Part_Vectors.Vector;
                     T          : JC.Header := Item;
                     Packed     : Byte_Holder;
                     Has_Packed : Boolean := False;
                     Length     : J.Int64 := 0;
                     At_P       : Positive := 1;
                  begin
                     while Cursor <= Natural (Parts.Length) and then Parts (Cursor).Tile = Tile loop
                        Tile_Parts.Append (Parts (Cursor));
                        Cursor := Cursor + 1;
                     end loop;
                     JC.Apply_Tile_Headers (S, Data, Tile_Parts, T);
                     JC.Validate_Tile (S, T);
                     if Ippm /= null then
                        Has_Packed := True;
                        for P of Tile_Parts loop
                           Length := Length + (Ippm (P.Sequence).Last - Ippm (P.Sequence).First + 1);
                        end loop;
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
                        J.Release (S, Length);
                     else
                        Packed.Data := new Streams.Byte_Array (1 .. 0);
                     end if;
                     JT.Decode_Tile (S, Data, T, Tile, Tile_Parts, Has_Packed, Packed.Data.all, Sink);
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
      Info := (others => <>);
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

end Jpeglib.JPEG2000;
