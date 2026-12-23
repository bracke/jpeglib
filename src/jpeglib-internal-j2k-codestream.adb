with Ada.Unchecked_Deallocation;
with Jpeglib.Errors;

package body Jpeglib.Internal.J2K.Codestream is

   procedure Free is new Ada.Unchecked_Deallocation (Header, Header_Access);

   overriding procedure Initialize (Holder : in out Header_Holder) is
   begin
      Holder.Item := new Header (Holder.Last);
   end Initialize;

   overriding procedure Finalize (Holder : in out Header_Holder) is
   begin
      Free (Holder.Item);
   end Finalize;

   M_SOC : constant := 16#FF4F#;
   M_CAP : constant := 16#FF50#;
   M_SIZ : constant := 16#FF51#;
   M_COD : constant := 16#FF52#;
   M_COC : constant := 16#FF53#;
   M_TLM : constant := 16#FF55#;
   M_PLM : constant := 16#FF57#;
   M_PLT : constant := 16#FF58#;
   M_CPF : constant := 16#FF59#;
   M_QCD : constant := 16#FF5C#;
   M_QCC : constant := 16#FF5D#;
   M_RGN : constant := 16#FF5E#;
   M_POC : constant := 16#FF5F#;
   M_PPM : constant := 16#FF60#;
   M_PPT : constant := 16#FF61#;
   M_CRG : constant := 16#FF63#;
   M_COM : constant := 16#FF64#;
   M_SOT : constant := 16#FF90#;
   M_SOD : constant := 16#FF93#;
   M_EOC : constant := 16#FFD9#;

   procedure Read_Component_Count
     (S : in out Session; Data : Streams.Byte_Array; First, Last : Int64; Count : out Positive)
   is
      Csiz : Int64;
   begin
      if U16 (S, Data, First, Last) /= M_SOC then
         Fail (S, Errors.Marker_Expected, First);
      elsif U16 (S, Data, First + 2, Last) /= M_SIZ then
         Fail (S, Errors.Marker_Expected, First + 2);
      end if;
      Csiz := U16 (S, Data, First + 40, Last);
      if Csiz = 0 or else Csiz > 16_384 then
         Fail (S, Errors.Frame_Invalid_Definition, First + 40);
      elsif Csiz > Int64 (Integer'Min (S.Opts.Max_Components, JPEG2000.Max_Channels)) then
         Fail (S, Errors.Pixel_Count_Exceeded, First + 40, Csiz);
      end if;
      Count := Positive (Csiz);
   end Read_Component_Count;

   --  The component index field of COC, QCC, RGN and POC: one byte below
   --  257 components, two otherwise.
   function Component_Bytes (Item : Header) return Int64 is (if Item.Last < 256 then 1 else 2);

   procedure Read_Coding_Parameters
     (S : in out Session; Data : Streams.Byte_Array; P, Last : Int64; Precincts : Boolean;
      Style : out Coding_Style)
   is
      Levels : constant Int64 := U8 (S, Data, P, Last);
      Width  : constant Int64 := U8 (S, Data, P + 1, Last);
      Height : constant Int64 := U8 (S, Data, P + 2, Last);
      Blocks : constant Int64 := U8 (S, Data, P + 3, Last);
      Filter : constant Int64 := U8 (S, Data, P + 4, Last);
   begin
      Style := (others => <>);
      if Levels > Max_Levels then
         Fail (S, Errors.Scan_Invalid_Definition, P);
      elsif Width > 8 or else Height > 8 or else Width + Height > 8 then
         Fail (S, Errors.Scan_Invalid_Definition, P + 1);
      elsif Blocks >= 64 then
         Fail (S, Errors.Unsupported_Feature, P + 3);   --  Part 15 (HT) or Part 2 block coding
      elsif Filter > 1 then
         Fail (S, Errors.Unsupported_Feature, P + 4);   --  Part 2 arbitrary wavelet
      end if;
      Style.Levels := Natural (Levels);
      Style.Block_Width := Natural (Width) + 2;
      Style.Block_Height := Natural (Height) + 2;
      Style.Block_Style := Natural (Blocks);
      Style.Reversible := Filter = 1;
      if Precincts then
         if P + 4 + Levels + 1 /= Last then
            Fail (S, Errors.Segment_Invalid_Length, P);
         end if;
         for R in 0 .. Natural (Levels) loop
            declare
               V : constant Int64 := U8 (S, Data, P + 5 + Int64 (R), Last);
            begin
               Style.PPx (R) := Interfaces.Unsigned_8 (V mod 16);
               Style.PPy (R) := Interfaces.Unsigned_8 (V / 16);
               if R > 0 and then (V mod 16 = 0 or else V / 16 = 0) then
                  Fail (S, Errors.Scan_Invalid_Definition, P + 5 + Int64 (R));
               end if;
            end;
         end loop;
      elsif P + 4 /= Last then
         Fail (S, Errors.Segment_Invalid_Length, P);
      end if;
   end Read_Coding_Parameters;

   procedure Read_Quantization
     (S : in out Session; Data : Streams.Byte_Array; P, Last : Int64; Quant : out Quantization)
   is
      Sq     : constant Int64 := U8 (S, Data, P, Last);
      Length : constant Int64 := Last - P;   --  bytes after Sqcd
   begin
      Quant := (others => <>);
      Quant.Guard := Natural (Sq / 32);
      case Sq mod 32 is
         when 0 =>
            Quant.Kind := No_Quantization;
            if Length not in 1 .. Max_Bands then
               Fail (S, Errors.Table_Invalid_Definition, P);
            end if;
            Quant.Count := Natural (Length);
            for K in 0 .. Quant.Count - 1 loop
               Quant.Steps (K) := Interfaces.Unsigned_16 (U8 (S, Data, P + 1 + Int64 (K), Last) / 8);
            end loop;
         when 1 | 2 =>
            Quant.Kind := (if Sq mod 32 = 1 then Scalar_Derived else Scalar_Expounded);
            if Length mod 2 /= 0 or else Length / 2 not in 1 .. Max_Bands
              or else (Quant.Kind = Scalar_Derived and then Length /= 2)
            then
               Fail (S, Errors.Table_Invalid_Definition, P);
            end if;
            Quant.Count := Natural (Length / 2);
            for K in 0 .. Quant.Count - 1 loop
               Quant.Steps (K) := Interfaces.Unsigned_16 (U16 (S, Data, P + 1 + 2 * Int64 (K), Last));
            end loop;
         when others =>
            Fail (S, Errors.Table_Invalid_Definition, P);
      end case;
   end Read_Quantization;

   procedure Read_SIZ (S : in out Session; Data : Streams.Byte_Array; P, Last : Int64; Item : in out Header) is
      --  P is the first byte after Lsiz.
      Rsiz : constant Int64 := U16 (S, Data, P, Last);
   begin
      if Last - P + 1 /= 36 + 3 * Int64 (Item.Last + 1) then
         Fail (S, Errors.Segment_Invalid_Length, P);
      end if;
      if Rsiz >= 16#4000# then
         Fail (S, Errors.Unsupported_Feature, P, Rsiz);   --  Part 2 extensions or Part 15 (HTJ2K)
      end if;
      Item.Profile := Natural (Rsiz);
      Item.X1 := U32 (S, Data, P + 2, Last);
      Item.Y1 := U32 (S, Data, P + 6, Last);
      Item.X0 := U32 (S, Data, P + 10, Last);
      Item.Y0 := U32 (S, Data, P + 14, Last);
      Item.Tile_W := U32 (S, Data, P + 18, Last);
      Item.Tile_H := U32 (S, Data, P + 22, Last);
      Item.Tile_X0 := U32 (S, Data, P + 26, Last);
      Item.Tile_Y0 := U32 (S, Data, P + 30, Last);
      if Item.X0 >= Item.X1 or else Item.Y0 >= Item.Y1 or else Item.Tile_W = 0 or else Item.Tile_H = 0
        or else Item.Tile_X0 > Item.X0 or else Item.Tile_Y0 > Item.Y0
        or else Item.Tile_X0 + Item.Tile_W <= Item.X0 or else Item.Tile_Y0 + Item.Tile_H <= Item.Y0
      then
         Fail (S, Errors.Frame_Invalid_Definition, P);
      end if;
      Item.Tiles_X := Ceil_Div (Item.X1 - Item.Tile_X0, Item.Tile_W);
      Item.Tiles_Y := Ceil_Div (Item.Y1 - Item.Tile_Y0, Item.Tile_H);
      if Item.Tiles_X * Item.Tiles_Y > 65_535 or else Item.Tiles_X * Item.Tiles_Y > Int64 (S.Opts.Max_Tiles) then
         Fail (S, Errors.Pixel_Count_Exceeded, P, Item.Tiles_X * Item.Tiles_Y);
      end if;
      for C in 0 .. Item.Last loop
         declare
            Q  : constant Int64 := P + 36 + 3 * Int64 (C);
            Sz : constant Int64 := U8 (S, Data, Q, Last);
            XR : constant Int64 := U8 (S, Data, Q + 1, Last);
            YR : constant Int64 := U8 (S, Data, Q + 2, Last);
         begin
            if Sz mod 128 > 37 or else XR = 0 or else YR = 0 then
               Fail (S, Errors.Frame_Invalid_Definition, Q);
            end if;
            Item.Comp (C) := (Precision => Natural (Sz mod 128) + 1, Signed => Sz >= 128, XR => XR, YR => YR);
         end;
      end loop;
   end Read_SIZ;

   procedure Read_Change
     (S : in out Session; Data : Streams.Byte_Array; P, Last : Int64; Item : in out Header)
   is
      Wide  : constant Int64 := Component_Bytes (Item);
      Entry_Size : constant Int64 := 5 + 2 * Wide;
      Q     : Int64 := P;
   begin
      if Last - P + 1 = 0 or else (Last - P + 1) mod Entry_Size /= 0 then
         Fail (S, Errors.Segment_Invalid_Length, P);
      end if;
      while Q <= Last loop
         declare
            RS  : constant Int64 := U8 (S, Data, Q, Last);
            CS  : constant Int64 := (if Wide = 1 then U8 (S, Data, Q + 1, Last) else U16 (S, Data, Q + 1, Last));
            LYE : constant Int64 := U16 (S, Data, Q + 1 + Wide, Last);
            RE  : constant Int64 := U8 (S, Data, Q + 3 + Wide, Last);
            CE0 : constant Int64 :=
              (if Wide = 1 then U8 (S, Data, Q + 4 + Wide, Last) else U16 (S, Data, Q + 4 + Wide, Last));
            CE  : constant Int64 := (if CE0 = 0 and then Wide = 1 then 256 else CE0);
            Ord : constant Int64 := U8 (S, Data, Q + 4 + 2 * Wide, Last);
         begin
            if RS > Max_Levels or else RE > Max_Levels + 1 or else RS >= RE or else CS >= CE or else Ord > 4 then
               Fail (S, Errors.Scan_Invalid_Definition, Q);
            end if;
            Item.Changes.Append
              (Change'(First_Resolution => Natural (RS),
                First_Component  => Natural (CS),
                Last_Layer       => Natural (LYE),
                Last_Resolution  => Natural (RE),
                Last_Component   => Natural (Int64'Min (CE, Int64 (Item.Last + 1))),
                Order            => Progression'Val (Ord)));
         end;
         Q := Q + Entry_Size;
      end loop;
   end Read_Change;

   type Header_Place is (Main_Header, First_Tile_Part, Later_Tile_Part);

   --  Parses the markers from P up to (not including) the marker Stop_A or
   --  Stop_B; Stop is left on that marker.
   procedure Read_Markers
     (S     : in out Session;
      Data  : Streams.Byte_Array;
      From  : Int64;
      Last  : Int64;
      Place : Header_Place;
      Item  : in out Header;
      Stop    : out Int64;
      Tile_Changes : in out Boolean)
   is
      P : Int64 := From;
      Default_Level  : constant Source_Level := (if Place = Main_Header then Main_Default else Tile_Default);
      Specific_Level : constant Source_Level := (if Place = Main_Header then Main_Specific else Tile_Specific);
      Seen_COD, Seen_QCD : Boolean := False;

      function Component_At (Q : Int64) return Natural is
         C : constant Int64 :=
           (if Component_Bytes (Item) = 1 then U8 (S, Data, Q, Last) else U16 (S, Data, Q, Last));
      begin
         if C >= Int64 (Item.Last + 1) then
            Fail (S, Errors.Table_Invalid_Definition, Q);
         end if;
         return Natural (C);
      end Component_At;
   begin
      loop
         if P > Last then
            if Place = Main_Header then
               Stop := P;
               return;
            end if;
            Fail (S, Errors.Source_Unexpected_EOI, P);
         end if;
         declare
            Marker : constant Int64 := U16 (S, Data, P, Last);
         begin
            if Marker = M_SOT or else Marker = M_EOC then
               if Place /= Main_Header then
                  Fail (S, Errors.Marker_Unexpected, P);
               end if;
               Stop := P;
               return;
            elsif Marker = M_SOD then
               if Place = Main_Header then
                  Fail (S, Errors.Marker_Unexpected, P);
               end if;
               Stop := P;
               return;
            elsif Marker / 256 /= 16#FF# or else Marker < 16#FF30# then
               Fail (S, Errors.Marker_Expected, P);
            elsif Marker <= 16#FF3F# then
               P := P + 2;   --  reserved marker without a segment
            else
               declare
                  Length : constant Int64 := U16 (S, Data, P + 2, Last);
                  Body_First : constant Int64 := P + 4;
                  Body_Last  : constant Int64 := P + 1 + Length;
               begin
                  if Length < 2 then
                     Fail (S, Errors.Segment_Invalid_Length, P + 2);
                  elsif Body_Last > Last then
                     Fail (S, Errors.Source_Unexpected_EOI, P);
                  end if;
                  Advance (S, Length);
                  case Marker is
                     when M_COD =>
                        if Place = Later_Tile_Part or else Seen_COD then
                           Fail (S, Errors.Marker_Unexpected, P);
                        end if;
                        Seen_COD := True;
                        declare
                           Scod   : constant Int64 := U8 (S, Data, Body_First, Body_Last);
                           Order  : constant Int64 := U8 (S, Data, Body_First + 1, Body_Last);
                           Layers : constant Int64 := U16 (S, Data, Body_First + 2, Body_Last);
                           MCT    : constant Int64 := U8 (S, Data, Body_First + 4, Body_Last);
                           Style  : Coding_Style;
                        begin
                           if Scod >= 8 then
                              Fail (S, Errors.Unsupported_Feature, Body_First);
                           elsif Order > 4 then
                              Fail (S, Errors.Scan_Invalid_Definition, Body_First + 1);
                           elsif Layers = 0 then
                              Fail (S, Errors.Scan_Invalid_Definition, Body_First + 2);
                           elsif Layers > Int64 (S.Opts.Max_Layers) then
                              Fail (S, Errors.Pixel_Count_Exceeded, Body_First + 2, Layers);
                           elsif MCT > 1 then
                              Fail (S, Errors.Unsupported_Feature, Body_First + 4);
                           end if;
                           Read_Coding_Parameters (S, Data, Body_First + 5, Body_Last, Scod mod 2 = 1, Style);
                           Item.Defaults :=
                             (SOP    => (Scod / 2) mod 2 = 1,
                              EPH    => (Scod / 4) mod 2 = 1,
                              Order  => Progression'Val (Order),
                              Layers => Positive (Layers),
                              MCT    => MCT = 1,
                              From   => Default_Level);
                           for C of Item.Code loop
                              if C.Coding_From <= Default_Level then
                                 C.Coding := Style;
                                 C.Coding_From := Default_Level;
                              end if;
                           end loop;
                        end;
                     when M_COC =>
                        if Place = Later_Tile_Part then
                           Fail (S, Errors.Marker_Unexpected, P);
                        end if;
                        declare
                           C     : constant Natural := Component_At (Body_First);
                           Q     : constant Int64 := Body_First + Component_Bytes (Item);
                           Scoc  : constant Int64 := U8 (S, Data, Q, Body_Last);
                           Style : Coding_Style;
                        begin
                           if Scoc > 1 then
                              Fail (S, Errors.Unsupported_Feature, Q);
                           end if;
                           Read_Coding_Parameters (S, Data, Q + 1, Body_Last, Scoc = 1, Style);
                           if Item.Code (C).Coding_From <= Specific_Level then
                              Item.Code (C).Coding := Style;
                              Item.Code (C).Coding_From := Specific_Level;
                           end if;
                        end;
                     when M_QCD =>
                        if Place = Later_Tile_Part or else Seen_QCD then
                           Fail (S, Errors.Marker_Unexpected, P);
                        end if;
                        Seen_QCD := True;
                        declare
                           Quant : Quantization;
                        begin
                           Read_Quantization (S, Data, Body_First, Body_Last, Quant);
                           for C of Item.Code loop
                              if C.Quant_From <= Default_Level then
                                 C.Quant := Quant;
                                 C.Quant_From := Default_Level;
                              end if;
                           end loop;
                        end;
                     when M_QCC =>
                        if Place = Later_Tile_Part then
                           Fail (S, Errors.Marker_Unexpected, P);
                        end if;
                        declare
                           C     : constant Natural := Component_At (Body_First);
                           Quant : Quantization;
                        begin
                           Read_Quantization (S, Data, Body_First + Component_Bytes (Item), Body_Last, Quant);
                           if Item.Code (C).Quant_From <= Specific_Level then
                              Item.Code (C).Quant := Quant;
                              Item.Code (C).Quant_From := Specific_Level;
                           end if;
                        end;
                     when M_RGN =>
                        if Place = Later_Tile_Part then
                           Fail (S, Errors.Marker_Unexpected, P);
                        end if;
                        declare
                           C     : constant Natural := Component_At (Body_First);
                           Q     : constant Int64 := Body_First + Component_Bytes (Item);
                        begin
                           if Q + 1 /= Body_Last then
                              Fail (S, Errors.Segment_Invalid_Length, P);
                           elsif U8 (S, Data, Q, Body_Last) /= 0 then
                              Fail (S, Errors.Unsupported_Feature, Q);   --  only the max-shift method
                           end if;
                           Item.Code (C).ROI_Shift := Natural (U8 (S, Data, Q + 1, Body_Last));
                           Item.Code (C).ROI_From := Specific_Level;
                        end;
                     when M_POC =>
                        if Place /= Main_Header and then not Tile_Changes then
                           Item.Changes.Clear;   --  the tile's own changes replace the main header's
                           Tile_Changes := True;
                        end if;
                        Read_Change (S, Data, Body_First, Body_Last, Item);
                     when M_PPM =>
                        if Place /= Main_Header then
                           Fail (S, Errors.Marker_Unexpected, P);
                        elsif Length < 3 then
                           Fail (S, Errors.Segment_Invalid_Length, P);
                        end if;
                        Item.Packed.Append
                          (Span'(First => Body_First + 1, Last => Body_Last,
                            Index => Natural (U8 (S, Data, Body_First, Body_Last))));
                     when M_PPT =>
                        if Place = Main_Header then
                           Fail (S, Errors.Marker_Unexpected, P);
                        elsif Length < 3 then
                           Fail (S, Errors.Segment_Invalid_Length, P);
                        end if;
                        Item.Packed.Append
                          (Span'(First => Body_First + 1, Last => Body_Last,
                            Index => Natural (U8 (S, Data, Body_First, Body_Last))));
                     when M_TLM | M_PLM | M_CRG =>
                        if Place /= Main_Header then
                           Fail (S, Errors.Marker_Unexpected, P);
                        end if;
                     when M_PLT =>
                        if Place = Main_Header then
                           Fail (S, Errors.Marker_Unexpected, P);
                        end if;
                     when M_COM =>
                        null;
                     when M_SIZ | M_SOC =>
                        Fail (S, Errors.Marker_Unexpected, P);
                     when M_CAP | M_CPF | 16#FF70# .. 16#FF7F# =>
                        Fail (S, Errors.Unsupported_Feature, P, Marker);   --  Part 2 or Part 15 marker
                     when others =>
                        null;   --  an unknown segment is skipped
                  end case;
                  P := Body_Last + 1;
               end;
            end if;
         end;
      end loop;
   end Read_Markers;

   procedure Read_Main_Header
     (S : in out Session; Data : Streams.Byte_Array; First, Last : Int64; Item : in out Header; Next : out Int64)
   is
      Length : constant Int64 := U16 (S, Data, First + 4, Last);
      Changes : Boolean := False;
   begin
      if First + 3 + Length > Last then
         Fail (S, Errors.Source_Unexpected_EOI, First);
      end if;
      Read_SIZ (S, Data, First + 6, First + 3 + Length, Item);
      Read_Markers (S, Data, First + 4 + Length, Last, Main_Header, Item, Next, Changes);
      if Item.Defaults.From = Unset then
         Fail (S, Errors.Marker_Expected, Next);   --  no COD
      end if;
      for C of Item.Code loop
         if C.Quant_From = Unset then
            Fail (S, Errors.Marker_Expected, Next);   --  no QCD
         end if;
      end loop;
   end Read_Main_Header;

   procedure Read_Tile_Parts
     (S     : in out Session;
      Data  : Streams.Byte_Array;
      Start : Int64;
      Last  : Int64;
      Main  : Header;
      Parts : in out Part_Vectors.Vector)
   is
      P     : Int64 := Start;
      Tiles : constant Int64 := Main.Tiles_X * Main.Tiles_Y;
   begin
      Parts.Clear;
      while P + 1 <= Last loop
         declare
            Marker : constant Int64 := U16 (S, Data, P, Last);
         begin
            exit when Marker = M_EOC;
            if Marker /= M_SOT then
               Fail (S, Errors.Marker_Expected, P);
            elsif U16 (S, Data, P + 2, Last) /= 10 then
               Fail (S, Errors.Segment_Invalid_Length, P + 2);
            end if;
            Poll (S);
            declare
               Tile   : constant Int64 := U16 (S, Data, P + 4, Last);
               Length : constant Int64 := U32 (S, Data, P + 6, Last);
               Part   : constant Int64 := U8 (S, Data, P + 10, Last);
               Count  : constant Int64 := U8 (S, Data, P + 11, Last);
               Part_Last : Int64;
               Item   : Tile_Part;
               Scratch_Holder : Header_Holder (Main.Last);
               Scratch : Header renames Scratch_Holder.Item.all;
               Changes : Boolean := False;
               SOD    : Int64;
            begin
               if Tile >= Tiles then
                  Fail (S, Errors.Scan_Invalid_Definition, P + 4);
               elsif Length /= 0 and then Length < 14 then
                  Fail (S, Errors.Segment_Invalid_Length, P + 6);
               elsif Count /= 0 and then Part >= Count then
                  Fail (S, Errors.Scan_Invalid_Definition, P + 10);
               end if;
               if Length = 0 then
                  --  The last tile-part runs to EOC.
                  Part_Last := (if Last - 1 > P and then U16 (S, Data, Last - 1, Last) = M_EOC then Last - 2 else Last);
               else
                  Part_Last := P + Length - 1;
                  if Part_Last > Last then
                     Fail (S, Errors.Source_Unexpected_EOI, P, Part_Last - Last);
                  end if;
               end if;
               --  Find SOD: the header markers are only scanned here.
               Read_Markers
                 (S, Data, P + 12, Part_Last, (if Part = 0 then First_Tile_Part else Later_Tile_Part),
                  Scratch, SOD, Changes);
               Item :=
                 (Tile         => Natural (Tile),
                  Part         => Natural (Part),
                  Parts        => Natural (Count),
                  Header_First => P + 12,
                  Header_Last  => SOD - 1,
                  Data_First   => SOD + 2,
                  Data_Last    => Part_Last,
                  Sequence     => Natural (Parts.Length) + 1);
               Parts.Append (Item);
               P := (if Length = 0 then Last + 1 else Part_Last + 1);
            end;
         end;
      end loop;
   end Read_Tile_Parts;

   function Before (Left, Right : Tile_Part) return Boolean is
     (Left.Tile < Right.Tile or else (Left.Tile = Right.Tile and then Left.Part < Right.Part));
   package Part_Sorting is new Part_Vectors.Generic_Sorting (Before);

   procedure Sort_Parts (S : in out Session; Parts : in out Part_Vectors.Vector) is
      Previous : Tile_Part;
      First    : Boolean := True;
   begin
      Part_Sorting.Sort (Parts);
      for Item of Parts loop
         if (First or else Item.Tile /= Previous.Tile) then
            if Item.Part /= 0 then
               Fail (S, Errors.Scan_Invalid_Definition, Item.Header_First);   --  a tile-part is missing
            end if;
         elsif Item.Part /= Previous.Part + 1 then
            Fail (S, Errors.Scan_Invalid_Definition, Item.Header_First);
         end if;
         Previous := Item;
         First := False;
      end loop;
   end Sort_Parts;

   procedure Apply_Tile_Headers
     (S : in out Session; Data : Streams.Byte_Array; Parts : Part_Vectors.Vector; Item : in out Header)
   is
      Changes : Boolean := False;
      Main_Packed : constant Boolean := not Item.Packed.Is_Empty;
      Stop : Int64;
   begin
      Item.Packed.Clear;
      for Part of Parts loop
         Read_Markers
           (S, Data, Part.Header_First, Part.Header_Last + 2,
            (if Part.Part = 0 then First_Tile_Part else Later_Tile_Part), Item, Stop, Changes);
      end loop;
      if Main_Packed and then not Item.Packed.Is_Empty then
         Fail (S, Errors.Marker_Unexpected);   --  PPM and PPT together
      end if;
   end Apply_Tile_Headers;

   procedure Validate_Tile (S : in out Session; Item : Header) is
   begin
      for C of Item.Code loop
         declare
            Bands : constant Natural := 3 * C.Coding.Levels + 1;
         begin
            if C.Quant.Kind /= Scalar_Derived and then C.Quant.Count < Bands then
               Fail (S, Errors.Table_Invalid_Definition, Detail => Int64 (C.Quant.Count));
            end if;
         end;
      end loop;
   end Validate_Tile;

end Jpeglib.Internal.J2K.Codestream;
