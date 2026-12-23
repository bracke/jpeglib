with Ada.Containers.Generic_Array_Sort;
with Ada.Containers.Vectors;
with Ada.Finalization;
with Ada.Unchecked_Deallocation;
with Jpeglib.Errors;
with Jpeglib.Internal.Heap_Arrays;
with Jpeglib.Internal.J2K.Tier1;

package body Jpeglib.Internal.J2K.Tiles is

   package CS renames Jpeglib.Internal.J2K.Codestream;
   package WT renames Jpeglib.Internal.J2K.Wavelets;
   use type CS.Quantization_Kind;
   use type Tier1.Orientation;
   use type Streams.Byte_Array_Access;

   --  Working storage whose size the codestream chooses is kept on the heap, not the stack: a tile's
   --  components (about 200 bytes each, and Options.Max_Components may allow 16384), a code-block's
   --  coefficients (32 KiB for 64 x 64) and the per-component bounds.

   --  Heap storage of a Decoded_Tile, owned by a Tile_Holder.
   type Decoded_Tile_Access is access Decoded_Tile;

   --  Owns a default-initialized Decoded_Tile of components 0 .. Last for its lifetime.
   --  @field Last The last component index.
   --  @field Item The tile; never null between elaboration and finalization.
   type Tile_Holder (Last : Natural) is new Ada.Finalization.Limited_Controlled with record
      Item : Decoded_Tile_Access := null;
   end record;

   overriding procedure Initialize (Holder : in out Tile_Holder);
   overriding procedure Finalize (Holder : in out Tile_Holder);

   procedure Free is new Ada.Unchecked_Deallocation (Decoded_Tile, Decoded_Tile_Access);

   overriding procedure Initialize (Holder : in out Tile_Holder) is
   begin
      Holder.Item := new Decoded_Tile (Holder.Last);
   end Initialize;

   overriding procedure Finalize (Holder : in out Tile_Holder) is
   begin
      Free (Holder.Item);
   end Finalize;

   --  Per-component bounds while the planes' kinds are chosen.
   type Int64_Bound_Array is array (Natural range <>) of Int64;
   type Real_Bound_Array is array (Natural range <>) of Long_Float;
   type Narrow_Array is array (Natural range <>) of Boolean;
   package Int64_Bound_Heap is new Jpeglib.Internal.Heap_Arrays (Int64, Int64_Bound_Array, 0);
   package Real_Bound_Heap is new Jpeglib.Internal.Heap_Arrays (Long_Float, Real_Bound_Array, 0.0);
   package Narrow_Heap is new Jpeglib.Internal.Heap_Arrays (Boolean, Narrow_Array, False);
   package Coefficient_Heap is new Jpeglib.Internal.Heap_Arrays (Int64, Tier1.Coefficient_Array, 0);

   --  Tile structures ------------------------------------------------------

   type Band_Info is record
      Component      : Natural := 0;
      Resolution     : Natural := 0;
      Orient         : Tier1.Orientation := Tier1.LL;
      X0, X1, Y0, Y1 : Int64 := 0;      --  band coordinates
      X_Offset       : Int64 := 0;      --  position of the band in the Mallat layout
      Y_Offset       : Int64 := 0;
      Cb_W, Cb_H     : Natural := 6;    --  code-block exponents in this band
      Cb_X0, Cb_Y0   : Int64 := 0;      --  first code-block grid index
      Cb_Across      : Int64 := 0;
      First_Block    : Int64 := 0;
      Mb             : Integer := 0;    --  magnitude bit-planes (E-2)
      Step           : Long_Float := 1.0;
   end record;
   type Band_Array is array (Int64 range <>) of Band_Info;

   type Resolution_Info is record
      X0, X1, Y0, Y1 : Int64 := 0;
      PPx, PPy       : Natural := 15;
      PW, PH         : Int64 := 0;
      First_Precinct : Int64 := 0;
      First_Band     : Int64 := 0;
      Band_Count     : Int64 := 1;
   end record;
   type Resolution_Array is array (Int64 range <>) of Resolution_Info;

   type Precinct_Band is record
      Cx0, Cy0     : Int64 := 0;
      CW, CH       : Int64 := 0;
      Inclusion    : Int64 := 0;   --  first tag tree node
      Zero_Planes  : Int64 := 0;
   end record;
   type Precinct_Band_Array is array (Int64 range <>) of Precinct_Band;

   type Precinct_Info is record
      Next_Layer : Natural := 0;
      First_Band : Int64 := 0;     --  first Precinct_Band
   end record;
   type Precinct_Array is array (Int64 range <>) of Precinct_Info;

   type Block_State is record
      Included      : Boolean := False;
      Planes        : Integer := 0;   --  Mb minus the zero bit-planes
      Lblock        : Natural := 3;
      Passes        : Natural := 0;
      Segments      : Natural := 0;
      First_Segment : Natural := 0;   --  index into Segment_Vectors, 0: none
      Last_Segment  : Natural := 0;
   end record;
   type Block_Array is array (Int64 range <>) of Block_State;

   type Node is record
      Value : Integer := Integer'Last;
      Low   : Integer := 0;
   end record;
   type Node_Array is array (Int64 range <>) of Node;

   type Segment_Info is record
      Next        : Natural := 0;
      Max_Passes  : Natural := 0;
      Passes      : Natural := 0;
      First_Chunk : Natural := 0;
      Last_Chunk  : Natural := 0;
      Length      : Int64 := 0;
   end record;
   package Segment_Vectors is new Ada.Containers.Vectors (Positive, Segment_Info);

   type Chunk_Info is record
      Next   : Natural := 0;
      Offset : Int64 := 0;
      Length : Int64 := 0;
   end record;
   package Chunk_Vectors is new Ada.Containers.Vectors (Positive, Chunk_Info);

   type Position_Key is record
      K1, K2, K3, K4 : Int64 := 0;
      Component      : Natural := 0;
      Resolution     : Natural := 0;
      Precinct       : Int64 := 0;
   end record;
   type Position_Array is array (Int64 range <>) of Position_Key;
   function Less (Left, Right : Position_Key) return Boolean is
     (Left.K1 < Right.K1
      or else (Left.K1 = Right.K1
               and then (Left.K2 < Right.K2
                         or else (Left.K2 = Right.K2
                                  and then (Left.K3 < Right.K3
                                            or else (Left.K3 = Right.K3 and then Left.K4 < Right.K4))))));
   procedure Sort is new Ada.Containers.Generic_Array_Sort (Int64, Position_Key, Position_Array, Less);

   type Byte_Array is array (Int64 range <>) of Jpeglib.Byte;

   package Band_Buffers is new Buffers (Band_Info, Band_Array);
   package Resolution_Buffers is new Buffers (Resolution_Info, Resolution_Array);
   package Precinct_Band_Buffers is new Buffers (Precinct_Band, Precinct_Band_Array);
   package Precinct_Buffers is new Buffers (Precinct_Info, Precinct_Array);
   package Block_Buffers is new Buffers (Block_State, Block_Array);
   package Node_Buffers is new Buffers (Node, Node_Array);
   package Position_Buffers is new Buffers (Position_Key, Position_Array);
   package Byte_Buffers is new Buffers (Jpeglib.Byte, Byte_Array);

   --  An aliased Streams.Byte_Array for the MQ decoder.
   type Scratch_Buffer is new Ada.Finalization.Limited_Controlled with record
      Data : Streams.Byte_Array_Access := null;
   end record;
   procedure Free is new Ada.Unchecked_Deallocation (Streams.Byte_Array, Streams.Byte_Array_Access);
   overriding procedure Finalize (Object : in out Scratch_Buffer);
   overriding procedure Finalize (Object : in out Scratch_Buffer) is
   begin
      if Object.Data /= null then
         Free (Object.Data);
      end if;
   end Finalize;

   --  Number of tag tree nodes for W x H leaves.
   function Tree_Nodes (W, H : Int64) return Int64 is
      Total : Int64 := 0;
      A     : Int64 := W;
      B     : Int64 := H;
   begin
      if W = 0 or else H = 0 then
         return 0;
      end if;
      loop
         Total := Total + A * B;
         exit when A = 1 and then B = 1;
         A := Ceil_Div (A, 2);
         B := Ceil_Div (B, 2);
      end loop;
      return Total;
   end Tree_Nodes;

   function Floor_Log2 (N : Natural) return Natural is
      R : Natural := 0;
      V : Natural := N;
   begin
      while V > 1 loop
         V := V / 2;
         R := R + 1;
      end loop;
      return R;
   end Floor_Log2;

   --  Plane width bounds ----------------------------------------------------

   function Sat_Add (A, B : Int64) return Int64 is (if A > Saturation - B then Saturation else A + B)
   with Pre => A in 0 .. Saturation and then B in 0 .. Saturation;

   --  One 1D 5/3 synthesis pass (F-5 then F-6) over samples of magnitude at
   --  most A. An even result x - floor ((a + b + 2) / 4) is at most
   --  E = A + (A + 1) / 2 + 2 (the floor is at most A / 2 + 3 / 2 in
   --  magnitude); an odd result x + floor ((a' + b') / 2) over those is at
   --  most A + E + 1; the sums are at most 2 * E + 2. A becomes the new
   --  bound, Peak the largest of all.
   procedure Pass_53 (A : in out Int64; Peak : in out Int64)
   with Pre => A in 0 .. Saturation and then Peak in 0 .. Saturation,
        Post => A in 0 .. Saturation and then Peak in A .. Saturation
   is
      E : constant Int64 := Sat_Add (Sat_Add (A, (A + 1) / 2), 2);
      O : constant Int64 := Sat_Add (Sat_Add (A, E), 1);
   begin
      Peak := Int64'Max (Peak, Int64'Max (O, Sat_Add (Sat_Add (E, E), 2)));
      A := O;
   end Pass_53;

   function Reversible_Bound (Bits : Bit_Count_Array) return Int64 is
      A    : Int64 := Pow2 (Bits (Bits'First));
      Peak : Int64 := A;
   begin
      for R in Bits'First + 1 .. Bits'Last loop
         --  Resolution R: the lower resolution's result and this one's
         --  high-pass coefficients, a horizontal then a vertical pass.
         A := Int64'Max (A, Pow2 (Bits (R)));
         Peak := Int64'Max (Peak, A);
         Pass_53 (A, Peak);
         Pass_53 (A, Peak);
      end loop;
      return Peak;
   end Reversible_Bound;

   --  G = Y0 - floor ((Y1 + Y2) / 4) is at most A + (A + 1) / 2 + 1, R and
   --  B = Y2 + G, Y1 + G at most A + that; the sum Y1 + Y2 at most 2 * A.
   function RCT_Bound (A : Int64) return Int64 is
      G : constant Int64 := Sat_Add (Sat_Add (A, (A + 1) / 2), 1);
   begin
      return Sat_Add (A, G);
   end RCT_Bound;

   --  Every step's bound grows by this factor to cover rounding.
   Real_Margin : constant := 1.001;

   function Irreversible_Bound (Magnitudes : Magnitude_Array) return Long_Float is
      A    : Long_Float := Magnitudes (Magnitudes'First);
      Peak : Long_Float := A;

      --  One 1D 9/7 synthesis pass (F.3.8.2): the scaling, then each lifting
      --  step adds twice its coefficient's magnitude times the neighbours'
      --  bound; the neighbour sums are at most twice the result.
      procedure Pass is
         Scaled : constant Long_Float := A * 1.230_174_104_914_001 * Real_Margin;
         E1     : constant Long_Float := Scaled * (1.0 + 2.0 * 0.443_506_852_043_971) * Real_Margin;
         O1     : constant Long_Float := (Scaled + 2.0 * 0.882_911_075_530_934 * E1) * Real_Margin;
         E2     : constant Long_Float := (E1 + 2.0 * 0.052_980_118_572_961 * O1) * Real_Margin;
         O2     : constant Long_Float := (O1 + 2.0 * 1.586_134_342_059_924 * E2) * Real_Margin;
      begin
         A := Long_Float'Min (Real_Saturation, O2);
         Peak := Long_Float'Min (Real_Saturation, Long_Float'Max (Peak, 2.0 * A));
      end Pass;
   begin
      for R in Magnitudes'First + 1 .. Magnitudes'Last loop
         A := Long_Float'Max (A, Magnitudes (R));
         Peak := Long_Float'Max (Peak, A);
         Pass;
         Pass;
      end loop;
      return Peak;
   end Irreversible_Bound;

   --  The largest row sum of the ICT's coefficients (G.3) is 1 + 1.772.
   function ICT_Bound (A : Long_Float) return Long_Float is
     (Long_Float'Min (Real_Saturation, A * 2.772 * Real_Margin));

   function Value (Tile : Decoded_Tile; Component : Natural; X, Y : Int64) return Int64 is
      T : Component_Tile renames Tile.Comps (Component);
      I : constant Int64 := (Y - T.RY0) * (T.RX1 - T.RX0) + (X - T.RX0);

      --  V + Shift clamped, without overflow for any V.
      function Clamp (V : Int64) return Int64 is
        (if V >= T.High - T.Shift then T.High elsif V <= T.Low - T.Shift then T.Low else V + T.Shift);

      function Round (V : Long_Float) return Int64 is
         W : constant Long_Float := V + Long_Float (T.Shift);
      begin
         return (if W <= Long_Float (T.Low) then T.Low
                 elsif W >= Long_Float (T.High) then T.High
                 else Int64 (Long_Float'Unbiased_Rounding (W)));
      end Round;
   begin
      case T.Kind is
         when Integer_32_Plane =>
            return Clamp (Int64 (Tile.Int32s (Component).Data (I)));
         when Integer_64_Plane =>
            return Clamp (Tile.Int64s (Component).Data (I));
         when Real_32_Plane =>
            return Round (Long_Float (Tile.Real32s (Component).Data (I)));
         when Real_64_Plane =>
            return Round (Tile.Real64s (Component).Data (I));
      end case;
   end Value;

   package Filter_53_32 is new WT.Filter_53 (Interfaces.Integer_32, WT.Int32_Plane);
   package Filter_53_64 is new WT.Filter_53 (Int64, WT.Int64_Plane);
   package Filter_97_32 is new WT.Filter_97 (Float, WT.Real32_Plane);
   package Filter_97_64 is new WT.Filter_97 (Long_Float, WT.Real_Plane);
   procedure Inverse_53_32 (S : in out Session; Plane : in out WT.Int32_Plane; Stride : Int64;
                            Levels : WT.Extent_Array; Line : in out WT.Int32_Plane) renames Filter_53_32.Inverse;
   procedure Inverse_53_64 (S : in out Session; Plane : in out WT.Int64_Plane; Stride : Int64;
                            Levels : WT.Extent_Array; Line : in out WT.Int64_Plane) renames Filter_53_64.Inverse;
   procedure Inverse_97_32 (S : in out Session; Plane : in out WT.Real32_Plane; Stride : Int64;
                            Levels : WT.Extent_Array; Line : in out WT.Real32_Plane) renames Filter_97_32.Inverse;
   procedure Inverse_97_64 (S : in out Session; Plane : in out WT.Real_Plane; Stride : Int64;
                            Levels : WT.Extent_Array; Line : in out WT.Real_Plane) renames Filter_97_64.Inverse;

   procedure Decode_Tile
     (S            : in out Session;
      Data         : Streams.Byte_Array;
      Item         : Codestream.Header;
      Tile         : Natural;
      Parts        : Codestream.Part_Vectors.Vector;
      Has_Packed   : Boolean;
      Packed       : Streams.Byte_Array;
      Measure_Only : Boolean;
      Output       : in out Sink'Class)
   is
      Last_Comp : constant Natural := Item.Last;
      P  : constant Int64 := Int64 (Tile) mod Item.Tiles_X;
      Q  : constant Int64 := Int64 (Tile) / Item.Tiles_X;
      TX0 : constant Int64 := Int64'Max (Item.Tile_X0 + P * Item.Tile_W, Item.X0);
      TX1 : constant Int64 := Int64'Min (Item.Tile_X0 + (P + 1) * Item.Tile_W, Item.X1);
      TY0 : constant Int64 := Int64'Max (Item.Tile_Y0 + Q * Item.Tile_H, Item.Y0);
      TY1 : constant Int64 := Int64'Min (Item.Tile_Y0 + (Q + 1) * Item.Tile_H, Item.Y1);

      Planes_Holder : Tile_Holder (Last_Comp);
      Planes : Decoded_Tile renames Planes_Holder.Item.all;
      Comps  : Component_Tile_Array renames Planes.Comps;

      Resolutions : Resolution_Buffers.Buffer;
      Bands       : Band_Buffers.Buffer;
      Precincts   : Precinct_Buffers.Buffer;
      PBands      : Precinct_Band_Buffers.Buffer;
      Blocks      : Block_Buffers.Buffer;
      Nodes       : Node_Buffers.Buffer;
      Tile_Data   : Byte_Buffers.Buffer;
      Segments    : Segment_Vectors.Vector;
      Chunks      : Chunk_Vectors.Vector;
      Total_Resolutions : Int64 := 0;
      Total_Bands       : Int64 := 0;
      Total_Precincts   : Int64 := 0;
      Total_PBands      : Int64 := 0;
      Total_Blocks      : Int64 := 0;
      Total_Nodes       : Int64 := 0;
      Data_Length       : Int64 := 0;
      Reserved          : Int64 := 0;

      procedure Take (Bytes : Int64) is
      begin
         Reserve (S, Bytes);
         Reserved := Reserved + Bytes;
      end Take;

      --  Geometry ----------------------------------------------------------

      procedure Count_Structures is
      begin
         for C in 0 .. Last_Comp loop
            declare
               Info  : constant CS.Component_Info := Item.Comp (C);
               Style : constant CS.Coding_Style := Item.Code (C).Coding;
               T     : Component_Tile renames Comps (C);
            begin
               T.X0 := Ceil_Div (TX0, Info.XR);
               T.X1 := Ceil_Div (TX1, Info.XR);
               T.Y0 := Ceil_Div (TY0, Info.YR);
               T.Y1 := Ceil_Div (TY1, Info.YR);
               T.Levels := Style.Levels;
               if S.Opts.Reduce > Style.Levels then
                  --  Read_Reduced_Header and Decode check every tile first.
                  Fail (S, Errors.Invalid_State, Detail => Int64 (Style.Levels));
               end if;
               T.Kept := Style.Levels - S.Opts.Reduce;
               T.RX0 := Ceil_Div (T.X0, Pow2 (S.Opts.Reduce));
               T.RX1 := Ceil_Div (T.X1, Pow2 (S.Opts.Reduce));
               T.RY0 := Ceil_Div (T.Y0, Pow2 (S.Opts.Reduce));
               T.RY1 := Ceil_Div (T.Y1, Pow2 (S.Opts.Reduce));
               T.Reversible := Style.Reversible;
               T.Shift := (if Info.Signed then 0 else Pow2 (Info.Precision - 1));
               T.Low := (if Info.Signed then -Pow2 (Info.Precision - 1) else 0);
               T.High := (if Info.Signed then Pow2 (Info.Precision - 1) - 1 else Pow2 (Info.Precision) - 1);
               T.First_Resolution := Total_Resolutions;
               Total_Resolutions := Total_Resolutions + Int64 (Style.Levels) + 1;
               Total_Bands := Total_Bands + 3 * Int64 (Style.Levels) + 1;
               Data_Length := Add (S, Data_Length, Mul (S, T.RX1 - T.RX0, T.RY1 - T.RY0));
            end;
         end loop;
      end Count_Structures;

      procedure Build_Geometry is
         R_Index : Int64 := 0;
         B_Index : Int64 := 0;
      begin
         for C in 0 .. Last_Comp loop
            declare
               Info  : constant CS.Component_Info := Item.Comp (C);
               Code  : constant CS.Component_Coding := Item.Code (C);
               Style : constant CS.Coding_Style := Code.Coding;
               T     : constant Component_Tile := Comps (C);
               NL    : constant Natural := Style.Levels;
            begin
               for R in 0 .. NL loop
                  declare
                     Lev : constant Natural := NL - R;
                     Res : Resolution_Info;
                     D   : constant Int64 := Pow2 (Lev);
                  begin
                     Res.X0 := Ceil_Div (T.X0, D);
                     Res.X1 := Ceil_Div (T.X1, D);
                     Res.Y0 := Ceil_Div (T.Y0, D);
                     Res.Y1 := Ceil_Div (T.Y1, D);
                     Res.PPx := Natural (Style.PPx (R));
                     Res.PPy := Natural (Style.PPy (R));
                     if Res.X1 > Res.X0 and then Res.Y1 > Res.Y0 then
                        Res.PW := Ceil_Div (Res.X1, Pow2 (Res.PPx)) - Floor_Div (Res.X0, Pow2 (Res.PPx));
                        Res.PH := Ceil_Div (Res.Y1, Pow2 (Res.PPy)) - Floor_Div (Res.Y0, Pow2 (Res.PPy));
                     end if;
                     Res.First_Precinct := Total_Precincts;
                     Total_Precincts := Add (S, Total_Precincts, Mul (S, Res.PW, Res.PH));
                     if Total_Precincts > Int64 (S.Opts.Max_Precincts) then
                        Fail (S, Errors.Pixel_Count_Exceeded, Detail => Total_Precincts);
                     end if;
                     Res.First_Band := B_Index;
                     Res.Band_Count := (if R = 0 then 1 else 3);
                     for K in 0 .. Res.Band_Count - 1 loop
                        declare
                           Band  : Band_Info;
                           NB    : constant Natural := (if R = 0 then NL else NL - R + 1);
                           XOB   : constant Int64 := (if R > 0 and then K /= 1 then 1 else 0);
                           YOB   : constant Int64 := (if R > 0 and then K /= 0 then 1 else 0);
                           Half  : constant Int64 := (if NB = 0 then 0 else Pow2 (NB - 1));
                           Index : constant Natural := (if R = 0 then 0 else 3 * (R - 1) + 1 + Natural (K));
                           Gain  : constant Natural := Natural (XOB + YOB);
                           Eps   : Integer;
                           Mu    : Natural;
                           Quant : CS.Quantization renames Code.Quant;
                        begin
                           Band.Component := C;
                           Band.Resolution := R;
                           Band.Orient :=
                             (if R = 0 then Tier1.LL elsif K = 0 then Tier1.HL elsif K = 1 then Tier1.LH else Tier1.HH);
                           Band.X0 := Ceil_Div (T.X0 - Half * XOB, Pow2 (NB));
                           Band.X1 := Ceil_Div (T.X1 - Half * XOB, Pow2 (NB));
                           Band.Y0 := Ceil_Div (T.Y0 - Half * YOB, Pow2 (NB));
                           Band.Y1 := Ceil_Div (T.Y1 - Half * YOB, Pow2 (NB));
                           if R > 0 then
                              declare
                                 Lower : constant Resolution_Info := Resolutions.Data (R_Index - 1);
                              begin
                                 Band.X_Offset := (if XOB = 1 then Lower.X1 - Lower.X0 else 0);
                                 Band.Y_Offset := (if YOB = 1 then Lower.Y1 - Lower.Y0 else 0);
                              end;
                           end if;
                           Band.Cb_W := Natural'Min (Style.Block_Width, Res.PPx - (if R > 0 then 1 else 0));
                           Band.Cb_H := Natural'Min (Style.Block_Height, Res.PPy - (if R > 0 then 1 else 0));
                           if Band.X1 > Band.X0 and then Band.Y1 > Band.Y0 then
                              Band.Cb_X0 := Floor_Div (Band.X0, Pow2 (Band.Cb_W));
                              Band.Cb_Y0 := Floor_Div (Band.Y0, Pow2 (Band.Cb_H));
                              Band.Cb_Across := Ceil_Div (Band.X1, Pow2 (Band.Cb_W)) - Band.Cb_X0;
                              Band.First_Block := Total_Blocks;
                              Total_Blocks :=
                                Add (S, Total_Blocks,
                                     Mul (S, Band.Cb_Across, Ceil_Div (Band.Y1, Pow2 (Band.Cb_H)) - Band.Cb_Y0));
                              if Total_Blocks > Int64 (S.Opts.Max_Code_Blocks) then
                                 Fail (S, Errors.Pixel_Count_Exceeded, Detail => Total_Blocks);
                              end if;
                           end if;
                           --  Quantization (E.1).
                           if Quant.Kind = CS.Scalar_Derived then
                              Eps := Integer (Quant.Steps (0)) / 2 ** 11 - NL + NB;
                              Mu := Natural (Quant.Steps (0)) mod 2 ** 11;
                           elsif Quant.Kind = CS.Scalar_Expounded then
                              Eps := Integer (Quant.Steps (Index)) / 2 ** 11;
                              Mu := Natural (Quant.Steps (Index)) mod 2 ** 11;
                           else
                              Eps := Integer (Quant.Steps (Index));
                              Mu := 0;
                           end if;
                           if Eps < 0 then
                              Fail (S, Errors.Table_Invalid_Definition, Detail => Int64 (Eps));
                           end if;
                           Band.Mb := Quant.Guard + Eps - 1;
                           Band.Step :=
                             2.0 ** (Info.Precision + Gain - Eps) * (1.0 + Long_Float (Mu) / 2_048.0);
                           Bands.Data (B_Index) := Band;
                           B_Index := B_Index + 1;
                        end;
                     end loop;
                     Resolutions.Data (R_Index) := Res;
                     R_Index := R_Index + 1;
                  end;
               end loop;
            end;
         end loop;
      end Build_Geometry;

      --  Precinct partition of each resolution's bands (B.6, B.7).
      procedure Count_Precinct_Bands is
         G : Int64 := 0;
      begin
         for RI in 0 .. Total_Resolutions - 1 loop
            declare
               Res : constant Resolution_Info := Resolutions.Data (RI);
            begin
               for J in 0 .. Res.PH - 1 loop
                  for I in 0 .. Res.PW - 1 loop
                     Precincts.Data (G) := (Next_Layer => 0, First_Band => Total_PBands);
                     G := G + 1;
                     for K in 0 .. Res.Band_Count - 1 loop
                        declare
                           Band : constant Band_Info := Bands.Data (Res.First_Band + K);
                           Sh   : constant Natural := (if Band.Resolution > 0 then 1 else 0);
                           PX0  : constant Int64 := (Floor_Div (Res.X0, Pow2 (Res.PPx)) + I) * Pow2 (Res.PPx - Sh);
                           PY0  : constant Int64 := (Floor_Div (Res.Y0, Pow2 (Res.PPy)) + J) * Pow2 (Res.PPy - Sh);
                           QX0  : constant Int64 := Int64'Max (PX0, Band.X0);
                           QX1  : constant Int64 := Int64'Min (PX0 + Pow2 (Res.PPx - Sh), Band.X1);
                           QY0  : constant Int64 := Int64'Max (PY0, Band.Y0);
                           QY1  : constant Int64 := Int64'Min (PY0 + Pow2 (Res.PPy - Sh), Band.Y1);
                           PB   : Precinct_Band;
                        begin
                           if QX1 > QX0 and then QY1 > QY0 then
                              PB.Cx0 := Floor_Div (QX0, Pow2 (Band.Cb_W));
                              PB.Cy0 := Floor_Div (QY0, Pow2 (Band.Cb_H));
                              PB.CW := Ceil_Div (QX1, Pow2 (Band.Cb_W)) - PB.Cx0;
                              PB.CH := Ceil_Div (QY1, Pow2 (Band.Cb_H)) - PB.Cy0;
                              PB.Inclusion := Total_Nodes;
                              PB.Zero_Planes := Total_Nodes + Tree_Nodes (PB.CW, PB.CH);
                              Total_Nodes := Total_Nodes + 2 * Tree_Nodes (PB.CW, PB.CH);
                           end if;
                           PBands.Data (Total_PBands) := PB;
                           Total_PBands := Total_PBands + 1;
                        end;
                     end loop;
                  end loop;
               end loop;
            end;
         end loop;
      end Count_Precinct_Bands;

      --  Tier 2 ------------------------------------------------------------

      Data_Last  : Int64 := -1;   --  Tile_Data'Last
      Body_Pos   : Int64 := 0;
      Packed_Pos : Int64 := Int64 (Packed'First);
      Packets    : Int64 := 0;
      Stop_Packets : exception;

      type Bit_Reader is record
         From_Packed : Boolean := False;
         Pos         : Int64 := 0;
         Last        : Int64 := -1;
         Buf         : Natural := 0;
         CT          : Natural := 0;
      end record;

      function Byte_At (R : Bit_Reader; Pos : Int64) return Natural is
        (if R.From_Packed then Natural (Packed (Positive (Pos))) else Natural (Tile_Data.Data (Pos)));

      function Read_Bit (R : in out Bit_Reader) return Natural is
      begin
         if R.CT = 0 then
            if R.Pos > R.Last then
               Fail (S, Errors.Source_Unexpected_EOI, Detail => R.Pos);
            end if;
            R.CT := (if R.Buf = 16#FF# then 7 else 8);
            R.Buf := Byte_At (R, R.Pos);
            R.Pos := R.Pos + 1;
         end if;
         R.CT := R.CT - 1;
         return (R.Buf / 2 ** R.CT) mod 2;
      end Read_Bit;

      function Read_Bits (R : in out Bit_Reader; N : Natural) return Int64 is
         V : Int64 := 0;
      begin
         for K in 1 .. N loop
            V := V * 2 + Int64 (Read_Bit (R));
         end loop;
         return V;
      end Read_Bits;

      procedure Align (R : in out Bit_Reader) is
      begin
         if R.Buf = 16#FF# then
            if R.Pos > R.Last then
               Fail (S, Errors.Source_Unexpected_EOI, Detail => R.Pos);
            end if;
            R.Pos := R.Pos + 1;   --  the stuffed byte after 0xFF
         end if;
         R.Buf := 0;
         R.CT := 0;
      end Align;

      --  Tag tree decoding (B.10.2): whether the leaf's value is below
      --  Threshold, reading as many bits as that takes.
      function Tag_Decode
        (R : in out Bit_Reader; Base, W, H, X, Y : Int64; Threshold : Integer) return Boolean
      is
         Path   : array (0 .. 40) of Int64;
         Levels : Natural := 0;
         Offset : Int64 := 0;
         A      : Int64 := W;
         B      : Int64 := H;
         Low    : Integer := 0;
      begin
         loop
            Path (Levels) := Base + Offset + (Y / Pow2 (Levels)) * A + X / Pow2 (Levels);
            exit when A = 1 and then B = 1;
            Offset := Offset + A * B;
            A := Ceil_Div (A, 2);
            B := Ceil_Div (B, 2);
            Levels := Levels + 1;
         end loop;
         for L in reverse 0 .. Levels loop
            declare
               N : Node renames Nodes.Data (Path (L));
            begin
               if Low > N.Low then
                  N.Low := Low;
               else
                  Low := N.Low;
               end if;
               while Low < Threshold and then Low < N.Value loop
                  if Read_Bit (R) = 1 then
                     N.Value := Low;
                  else
                     Low := Low + 1;
                  end if;
               end loop;
               N.Low := Low;
            end;
         end loop;
         return Nodes.Data (Path (0)).Value < Threshold;
      end Tag_Decode;

      function Read_Passes (R : in out Bit_Reader) return Natural is
         V : Int64;
      begin
         if Read_Bit (R) = 0 then
            return 1;
         elsif Read_Bit (R) = 0 then
            return 2;
         end if;
         V := Read_Bits (R, 2);
         if V < 3 then
            return 3 + Natural (V);
         end if;
         V := Read_Bits (R, 5);
         if V < 31 then
            return 6 + Natural (V);
         end if;
         return 37 + Natural (Read_Bits (R, 7));
      end Read_Passes;

      procedure New_Segment (B : in out Block_State; Style : Natural) is
         Seg : Segment_Info;
      begin
         if (Style / CS.Style_Terminate) mod 2 = 1 then
            Seg.Max_Passes := 1;
         elsif (Style / CS.Style_Bypass) mod 2 = 1 then
            if B.Segments = 0 then
               Seg.Max_Passes := 10;
            else
               declare
                  Previous : constant Natural := Segments (B.Last_Segment).Max_Passes;
               begin
                  Seg.Max_Passes := (if Previous = 1 or else Previous = 10 then 2 else 1);
               end;
            end if;
         else
            Seg.Max_Passes := Natural'Last;
         end if;
         Take (64);
         Segments.Append (Seg);
         if B.Last_Segment /= 0 then
            Segments (B.Last_Segment).Next := Natural (Segments.Length);
         else
            B.First_Segment := Natural (Segments.Length);
         end if;
         B.Last_Segment := Natural (Segments.Length);
         B.Segments := B.Segments + 1;
      end New_Segment;

      type Contribution is record
         Segment : Positive;
         Length  : Int64;
      end record;
      package Contribution_Vectors is new Ada.Containers.Vectors (Positive, Contribution);
      Pending : Contribution_Vectors.Vector;

      procedure Decode_Packet (Layer : Natural; C : Natural; RI : Int64; G : Int64) is
         Res    : constant Resolution_Info := Resolutions.Data (RI);
         --  A discarded resolution's packets are parsed (their headers carry
         --  the tag tree and code-block state) but their data is not kept.
         Keep   : constant Boolean := RI - Comps (C).First_Resolution <= Int64 (Comps (C).Kept);
         Style  : constant Natural := Item.Code (C).Coding.Block_Style;
         ROI    : constant Natural := Item.Code (C).ROI_Shift;
         Reader : Bit_Reader;
         Start  : Int64;
      begin
         if not Has_Packed and then Body_Pos > Data_Last then
            raise Stop_Packets;   --  the tile's data ends: the remaining packets are absent
         elsif Has_Packed and then Packed_Pos > Int64 (Packed'Last) then
            raise Stop_Packets;
         end if;
         Start := Body_Pos;
         --  SOP marker segment (A.8.1).
         if Item.Defaults.SOP and then Body_Pos + 5 <= Data_Last
           and then Tile_Data.Data (Body_Pos) = 16#FF# and then Tile_Data.Data (Body_Pos + 1) = 16#91#
         then
            Body_Pos := Body_Pos + 6;
         end if;
         if Has_Packed then
            Reader := (From_Packed => True, Pos => Packed_Pos, Last => Int64 (Packed'Last), Buf => 0, CT => 0);
         else
            Reader := (From_Packed => False, Pos => Body_Pos, Last => Data_Last, Buf => 0, CT => 0);
         end if;
         Pending.Clear;
         if Read_Bit (Reader) = 1 then
            for K in 0 .. Res.Band_Count - 1 loop
               declare
                  Band : constant Band_Info := Bands.Data (Res.First_Band + K);
                  PB   : constant Precinct_Band := PBands.Data (Precincts.Data (G).First_Band + K);
               begin
                  for Y in 0 .. PB.CH - 1 loop
                     for X in 0 .. PB.CW - 1 loop
                        declare
                           Index : constant Int64 :=
                             Band.First_Block + (PB.Cy0 + Y - Band.Cb_Y0) * Band.Cb_Across + (PB.Cx0 + X - Band.Cb_X0);
                           B : Block_State renames Blocks.Data (Index);
                           Included : Boolean;
                        begin
                           if B.Included then
                              Included := Read_Bit (Reader) = 1;
                           else
                              Included := Tag_Decode (Reader, PB.Inclusion, PB.CW, PB.CH, X, Y, Layer + 1);
                           end if;
                           if Included then
                              if not B.Included then
                                 declare
                                    T : Integer := 1;
                                 begin
                                    while not Tag_Decode (Reader, PB.Zero_Planes, PB.CW, PB.CH, X, Y, T) loop
                                       T := T + 1;
                                       if T > 80 then
                                          Fail (S, Errors.Coefficient_Invalid_Encoding, Start);
                                       end if;
                                    end loop;
                                    B.Planes := Band.Mb - (T - 1);
                                    B.Included := True;
                                    B.Lblock := 3;
                                 end;
                              end if;
                              declare
                                 New_Passes : constant Natural := Read_Passes (Reader);
                                 Planes     : constant Integer := B.Planes + ROI;
                                 Remaining  : Natural := New_Passes;
                              begin
                                 while Read_Bit (Reader) = 1 loop
                                    B.Lblock := B.Lblock + 1;
                                    if B.Lblock > 32 then
                                       Fail (S, Errors.Coefficient_Invalid_Encoding, Start);
                                    end if;
                                 end loop;
                                 if Planes < 1 or else Planes > Tier1.Max_Planes
                                   or else B.Passes + New_Passes > 3 * Planes - 2
                                 then
                                    Fail (S, Errors.Coefficient_Invalid_Encoding, Start, Int64 (Planes));
                                 end if;
                                 if B.Last_Segment = 0
                                   or else Segments (B.Last_Segment).Passes = Segments (B.Last_Segment).Max_Passes
                                 then
                                    New_Segment (B, Style);
                                 end if;
                                 loop
                                    declare
                                       Seg  : Segment_Info renames Segments (B.Last_Segment);
                                       Take_Passes : constant Natural :=
                                         Natural'Min (Seg.Max_Passes - Seg.Passes, Remaining);
                                       Length : constant Int64 :=
                                         Read_Bits (Reader, B.Lblock + Floor_Log2 (Take_Passes));
                                    begin
                                       Seg.Passes := Seg.Passes + Take_Passes;
                                       Remaining := Remaining - Take_Passes;
                                       Pending.Append (Contribution'(Segment => B.Last_Segment, Length => Length));
                                    end;
                                    exit when Remaining = 0;
                                    New_Segment (B, Style);
                                 end loop;
                                 B.Passes := B.Passes + New_Passes;
                              end;
                           end if;
                        end;
                     end loop;
                  end loop;
               end;
            end loop;
         end if;
         Align (Reader);
         --  EPH marker (A.8.2).
         if Item.Defaults.EPH and then Reader.Pos + 1 <= Reader.Last
           and then Byte_At (Reader, Reader.Pos) = 16#FF# and then Byte_At (Reader, Reader.Pos + 1) = 16#92#
         then
            Reader.Pos := Reader.Pos + 2;
         end if;
         if Has_Packed then
            Packed_Pos := Reader.Pos;
         else
            Body_Pos := Reader.Pos;
         end if;
         for Item_C of Pending loop
            if Item_C.Length > Data_Last - Body_Pos + 1 then
               Fail (S, Errors.Source_Unexpected_EOI, Body_Pos, Item_C.Length);
            end if;
            if Item_C.Length > 0 and then Keep then
               Take (32);
               Chunks.Append (Chunk_Info'(Next => 0, Offset => Body_Pos, Length => Item_C.Length));
               declare
                  Seg : Segment_Info renames Segments (Item_C.Segment);
               begin
                  if Seg.Last_Chunk /= 0 then
                     Chunks (Seg.Last_Chunk).Next := Natural (Chunks.Length);
                  else
                     Seg.First_Chunk := Natural (Chunks.Length);
                  end if;
                  Seg.Last_Chunk := Natural (Chunks.Length);
                  Seg.Length := Seg.Length + Item_C.Length;
               end;
            end if;
            Body_Pos := Body_Pos + Item_C.Length;
         end loop;
         Advance (S, Body_Pos - Start + 1);
      end Decode_Packet;

      procedure Visit (Layer : Natural; C : Natural; R : Natural; K : Int64) is
         RI : constant Int64 := Comps (C).First_Resolution + Int64 (R);
         G  : constant Int64 := Resolutions.Data (RI).First_Precinct + K;
      begin
         Packets := Packets + 1;
         if Packets > Int64 (S.Opts.Max_Packets) then
            Fail (S, Errors.Pixel_Count_Exceeded, Detail => Packets);
         end if;
         if Precincts.Data (G).Next_Layer = Layer then
            Precincts.Data (G).Next_Layer := Layer + 1;
            Decode_Packet (Layer, C, RI, G);
         end if;
      end Visit;

      Max_Levels : Natural := 0;

      procedure Run_Progression (Change : CS.Change) is
         Layers : constant Natural := Natural'Min (Change.Last_Layer, Item.Defaults.Layers);
         R_End  : constant Natural := Natural'Min (Change.Last_Resolution, Max_Levels + 1);
         C_End  : constant Natural := Natural'Min (Change.Last_Component, Last_Comp + 1);
         RS     : constant Natural := Change.First_Resolution;
         CS0    : constant Natural := Change.First_Component;

         function Count (C, R : Natural) return Int64 is
           (if R > Comps (C).Levels then 0
            else Resolutions.Data (Comps (C).First_Resolution + Int64 (R)).PW
                 * Resolutions.Data (Comps (C).First_Resolution + Int64 (R)).PH);
      begin
         case Change.Order is
            when CS.LRCP =>
               for L in 0 .. Layers - 1 loop
                  for R in RS .. R_End - 1 loop
                     for C in CS0 .. C_End - 1 loop
                        for K in 0 .. Count (C, R) - 1 loop
                           Visit (L, C, R, K);
                        end loop;
                     end loop;
                  end loop;
               end loop;
            when CS.RLCP =>
               for R in RS .. R_End - 1 loop
                  for L in 0 .. Layers - 1 loop
                     for C in CS0 .. C_End - 1 loop
                        for K in 0 .. Count (C, R) - 1 loop
                           Visit (L, C, R, K);
                        end loop;
                     end loop;
                  end loop;
               end loop;
            when CS.RPCL | CS.PCRL | CS.CPRL =>
               declare
                  Total : Int64 := 0;
                  List  : Position_Buffers.Buffer;
                  N     : Int64 := 0;
               begin
                  for C in CS0 .. C_End - 1 loop
                     for R in RS .. R_End - 1 loop
                        Total := Total + Count (C, R);
                     end loop;
                  end loop;
                  if Total = 0 or else Layers = 0 then
                     return;
                  end if;
                  Take (Total * 64);
                  Position_Buffers.Allocate (List, 0, Total - 1, (others => <>));
                  for C in CS0 .. C_End - 1 loop
                     for R in RS .. R_End - 1 loop
                        if R <= Comps (C).Levels then
                           declare
                              Res : constant Resolution_Info :=
                                Resolutions.Data (Comps (C).First_Resolution + Int64 (R));
                              Lev : constant Natural := Comps (C).Levels - R;
                              XR  : constant Int64 := Item.Comp (C).XR;
                              YR  : constant Int64 := Item.Comp (C).YR;
                              BX  : constant Int64 := Floor_Div (Res.X0, Pow2 (Res.PPx));
                              BY  : constant Int64 := Floor_Div (Res.Y0, Pow2 (Res.PPy));
                           begin
                              for J in 0 .. Res.PH - 1 loop
                                 for I in 0 .. Res.PW - 1 loop
                                    declare
                                       --  The canvas position at which B.12.1.3 - B.12.1.5 reach the precinct.
                                       X : constant Int64 :=
                                         (if I = 0 and then Res.X0 mod Pow2 (Res.PPx) /= 0 then TX0
                                          else Mul (S, Mul (S, XR, Pow2 (Lev + Res.PPx)), BX + I));
                                       Y : constant Int64 :=
                                         (if J = 0 and then Res.Y0 mod Pow2 (Res.PPy) /= 0 then TY0
                                          else Mul (S, Mul (S, YR, Pow2 (Lev + Res.PPy)), BY + J));
                                       Key : Position_Key :=
                                         (Component => C, Resolution => R, Precinct => J * Res.PW + I, others => 0);
                                    begin
                                       case Change.Order is
                                          when CS.RPCL =>
                                             Key.K1 := Int64 (R);
                                             Key.K2 := Y;
                                             Key.K3 := X;
                                             Key.K4 := Int64 (C);
                                          when CS.PCRL =>
                                             Key.K1 := Y;
                                             Key.K2 := X;
                                             Key.K3 := Int64 (C);
                                             Key.K4 := Int64 (R);
                                          when others =>
                                             Key.K1 := Int64 (C);
                                             Key.K2 := Y;
                                             Key.K3 := X;
                                             Key.K4 := Int64 (R);
                                       end case;
                                       List.Data (N) := Key;
                                       N := N + 1;
                                    end;
                                 end loop;
                              end loop;
                           end;
                        end if;
                     end loop;
                  end loop;
                  Sort (List.Data.all);
                  for E of List.Data.all loop
                     for L in 0 .. Layers - 1 loop
                        Visit (L, E.Component, E.Resolution, E.Precinct);
                     end loop;
                  end loop;
                  Position_Buffers.Clear (List);
                  Release (S, Total * 64);
                  Reserved := Reserved - Total * 64;
               end;
         end case;
      end Run_Progression;

      procedure Run_Packets is
      begin
         if Item.Changes.Is_Empty then
            Run_Progression
              ((First_Resolution => 0, First_Component => 0, Last_Layer => Item.Defaults.Layers,
                Last_Resolution => Max_Levels + 1, Last_Component => Last_Comp + 1, Order => Item.Defaults.Order));
         else
            for Change of Item.Changes loop
               Run_Progression (Change);
            end loop;
         end if;
      exception
         when Stop_Packets =>
            null;
      end Run_Packets;

      --  Tier 1, dequantization ------------------------------------------

      procedure Decode_Blocks is
         Max_Length : Int64 := 1;
         Scratch    : Scratch_Buffer;
      begin
         for Seg of Segments loop
            Max_Length := Int64'Max (Max_Length, Seg.Length);
         end loop;
         --  A code-block's segments together: bounded by the tile data.
         Max_Length := Int64'Min (Data_Last + 1, Int64'Max (1, Max_Length * 1));
         declare
            Longest : Int64 := 1;
         begin
            for BI in 0 .. Total_Blocks - 1 loop
               declare
                  B     : constant Block_State := Blocks.Data (BI);
                  Sum   : Int64 := 0;
                  Seg_I : Natural := B.First_Segment;
               begin
                  while Seg_I /= 0 loop
                     Sum := Sum + Segments (Seg_I).Length;
                     Seg_I := Segments (Seg_I).Next;
                  end loop;
                  Longest := Int64'Max (Longest, Sum);
               end;
            end loop;
            Max_Length := Longest;
         end;
         Take (Max_Length);
         if Measure_Only then
            return;
         end if;
         Scratch.Data := new Streams.Byte_Array (1 .. Positive (Max_Length));
         for BandI in 0 .. Total_Bands - 1 loop
            declare
               Band  : constant Band_Info := Bands.Data (BandI);
               C     : constant Natural := Band.Component;
               T     : constant Component_Tile := Comps (C);
               Code  : constant CS.Component_Coding := Item.Code (C);
               Rows  : constant Int64 :=
                 (if Band.X1 > Band.X0 and then Band.Y1 > Band.Y0 and then Band.Resolution <= T.Kept
                  then Ceil_Div (Band.Y1, Pow2 (Band.Cb_H)) - Band.Cb_Y0 else 0);
               Stride : constant Int64 := T.RX1 - T.RX0;
            begin
               for CY in 0 .. Rows - 1 loop
                  for CX in 0 .. Band.Cb_Across - 1 loop
                     declare
                        B   : constant Block_State := Blocks.Data (Band.First_Block + CY * Band.Cb_Across + CX);
                        BX0 : constant Int64 := Int64'Max (Band.X0, (Band.Cb_X0 + CX) * Pow2 (Band.Cb_W));
                        BX1 : constant Int64 := Int64'Min (Band.X1, (Band.Cb_X0 + CX + 1) * Pow2 (Band.Cb_W));
                        BY0 : constant Int64 := Int64'Max (Band.Y0, (Band.Cb_Y0 + CY) * Pow2 (Band.Cb_H));
                        BY1 : constant Int64 := Int64'Min (Band.Y1, (Band.Cb_Y0 + CY + 1) * Pow2 (Band.Cb_H));
                        W   : constant Positive := Positive (BX1 - BX0);
                        H   : constant Positive := Positive (BY1 - BY0);
                     begin
                        Poll (S);
                        if B.Passes > 0 then
                           declare
                              Segs   : Tier1.Segment_Array (1 .. B.Segments);
                              Pos    : Positive := 1;
                              Seg_I  : Natural := B.First_Segment;
                              Coeffs_Room : Coefficient_Heap.Holder (0, W * H - 1);
                              Coeffs : Tier1.Coefficient_Array renames Coeffs_Room.Data.all;
                              ROI    : constant Natural := Code.ROI_Shift;
                           begin
                              for K in Segs'Range loop
                                 declare
                                    Seg   : constant Segment_Info := Segments (Seg_I);
                                    Chunk : Natural := Seg.First_Chunk;
                                    First : constant Positive := Pos;
                                 begin
                                    while Chunk /= 0 loop
                                       declare
                                          Ch : constant Chunk_Info := Chunks (Chunk);
                                       begin
                                          for J in 0 .. Ch.Length - 1 loop
                                             Scratch.Data (Pos) := Tile_Data.Data (Ch.Offset + J);
                                             Pos := Pos + 1;
                                          end loop;
                                          Chunk := Ch.Next;
                                       end;
                                    end loop;
                                    Segs (K) := (First => First, Last => Pos - 1, Passes => Seg.Passes);
                                    Seg_I := Seg.Next;
                                 end;
                              end loop;
                              Tier1.Decode
                                (S, Streams.Const_Byte_Array_Access (Scratch.Data), Segs, W, H, Band.Orient,
                                 B.Planes + ROI, Code.Coding.Block_Style, Coeffs);
                              for Y in 0 .. Int64 (H) - 1 loop
                                 for X in 0 .. Int64 (W) - 1 loop
                                    declare
                                       V   : constant Int64 := Coeffs (Natural (Y * Int64 (W) + X));
                                       M   : Int64 := abs V;
                                       Dst : constant Int64 :=
                                         (BY0 - Band.Y0 + Y + Band.Y_Offset) * Stride
                                         + (BX0 - Band.X0 + X + Band.X_Offset);
                                    begin
                                       --  M is below 2 ** (Tier1.Max_Planes + 1), so a larger shift never applies.
                                       if ROI in 1 .. Tier1.Max_Planes and then M >= Pow2 (ROI + 1) then
                                          M := M / Pow2 (ROI);
                                       end if;
                                       case T.Kind is
                                          when Integer_32_Plane =>
                                             Planes.Int32s (C).Data (Dst) :=
                                               Interfaces.Integer_32 (if V < 0 then -(M / 2) else M / 2);
                                          when Integer_64_Plane =>
                                             Planes.Int64s (C).Data (Dst) := (if V < 0 then -(M / 2) else M / 2);
                                          when Real_32_Plane =>
                                             Planes.Real32s (C).Data (Dst) :=
                                               Float ((if V < 0 then -1.0 else 1.0) * Long_Float (M) * Band.Step / 2.0);
                                          when Real_64_Plane =>
                                             Planes.Real64s (C).Data (Dst) :=
                                               (if V < 0 then -1.0 else 1.0) * Long_Float (M) * Band.Step / 2.0;
                                       end case;
                                    end;
                                 end loop;
                              end loop;
                           end;
                        end if;
                     end;
                  end loop;
               end loop;
            end;
         end loop;
      end Decode_Blocks;

      --  Plane widths ------------------------------------------------------

      --  Chooses each component's Kind from its bands' parameters (see the
      --  package description) and returns the planes' bytes.
      function Choose_Kinds return Int64 is
         Int_Bound_Room  : Int64_Bound_Heap.Holder (0, Last_Comp);
         Real_Bound_Room : Real_Bound_Heap.Holder (0, Last_Comp);
         Narrow_Room     : Narrow_Heap.Holder (0, Last_Comp);
         Int_Bound  : Int64_Bound_Array renames Int_Bound_Room.Data.all;
         Real_Bound : Real_Bound_Array renames Real_Bound_Room.Data.all;
         Narrow     : Narrow_Array renames Narrow_Room.Data.all;   --  precision allows Float
         Total      : Int64 := 0;
      begin
         for C in 0 .. Last_Comp loop
            declare
               T    : constant Component_Tile := Comps (C);
               ROI  : constant Int64 := Int64 (Item.Code (C).ROI_Shift);
               Bits : Bit_Count_Array (0 .. T.Kept) := [others => 0];
               Mags : Magnitude_Array (0 .. T.Kept) := [others => 0.0];
            begin
               for BI in 0 .. Total_Bands - 1 loop
                  declare
                     Band : constant Band_Info := Bands.Data (BI);
                     --  Tier-1 decodes at most Mb + ROI (and Tier1.Max_Planes)
                     --  magnitude bit-planes; a coefficient is below 2 ** that.
                     B    : constant Natural :=
                       Natural (Int64'Max (0, Int64'Min (Tier1.Max_Planes, Int64 (Band.Mb) + ROI)));
                  begin
                     if Band.Component = C and then Band.Resolution <= T.Kept then
                        Bits (Band.Resolution) := Natural'Max (Bits (Band.Resolution), B);
                        Mags (Band.Resolution) :=
                          Long_Float'Max
                            (Mags (Band.Resolution), Long_Float'Min (Real_Saturation, 2.0 ** B * Band.Step));
                     end if;
                  end;
               end loop;
               Int_Bound (C) := Reversible_Bound (Bits);
               Real_Bound (C) := Irreversible_Bound (Mags);
               Narrow (C) := Item.Comp (C).Precision <= Real_32_Precision;
            end;
         end loop;
         --  The component transform combines components 0 .. 2: one bound
         --  and one width for the three.
         if Item.Defaults.MCT and then Last_Comp >= 2 then
            declare
               A : constant Int64 := Int64'Max (Int_Bound (0), Int64'Max (Int_Bound (1), Int_Bound (2)));
               R : constant Long_Float :=
                 Long_Float'Max (Real_Bound (0), Long_Float'Max (Real_Bound (1), Real_Bound (2)));
               N : constant Boolean := Narrow (0) and then Narrow (1) and then Narrow (2);
            begin
               for C in 0 .. 2 loop
                  Int_Bound (C) := Int64'Max (A, RCT_Bound (A));
                  Real_Bound (C) := Long_Float'Max (R, ICT_Bound (R));
                  Narrow (C) := N;
               end loop;
            end;
         end if;
         for C in 0 .. Last_Comp loop
            declare
               T : Component_Tile renames Comps (C);
            begin
               if T.Reversible then
                  T.Kind := (if Int_Bound (C) <= Integer_32_Limit then Integer_32_Plane else Integer_64_Plane);
                  T.Bounded := Int_Bound (C) < Saturation;
               else
                  T.Kind :=
                    (if Narrow (C) and then Real_Bound (C) < Real_32_Limit then Real_32_Plane else Real_64_Plane);
                  T.Bounded := Real_Bound (C) < Real_Saturation;
               end if;
               Total := Add (S, Total, Mul (S, Mul (S, T.RX1 - T.RX0, T.RY1 - T.RY0), Element_Bytes (T.Kind)));
            end;
         end loop;
         return Total;
      end Choose_Kinds;

      --  Wavelet, component transform --------------------------------------

      procedure Inverse_Transforms is
      begin
         for C in 0 .. Last_Comp loop
            declare
               T      : constant Component_Tile := Comps (C);
               Levels : WT.Extent_Array (0 .. T.Kept);
               Longest : constant Int64 := Int64'Max (T.RX1 - T.RX0, T.RY1 - T.RY0) + 8;
               Stride : constant Int64 := T.RX1 - T.RX0;
            begin
               for R in 0 .. T.Kept loop
                  declare
                     Res : constant Resolution_Info := Resolutions.Data (T.First_Resolution + Int64 (R));
                  begin
                     Levels (R) := (U0 => Res.X0, U1 => Res.X1, V0 => Res.Y0, V1 => Res.Y1);
                  end;
               end loop;
               if T.RX1 > T.RX0 and then T.RY1 > T.RY0 and then T.Kept > 0 then
                  Take (Longest * Element_Bytes (T.Kind));
                  if not Measure_Only then
                     case T.Kind is
                        when Integer_32_Plane =>
                           declare
                              Line : Int32_Buffers.Buffer;
                           begin
                              Int32_Buffers.Allocate (Line, 0, Longest - 1, 0);
                              Inverse_53_32 (S, Planes.Int32s (C).Data.all, Stride, Levels, Line.Data.all);
                           end;
                        when Integer_64_Plane =>
                           declare
                              Line : Int64_Buffers.Buffer;
                           begin
                              Int64_Buffers.Allocate (Line, 0, Longest - 1, 0);
                              Inverse_53_64 (S, Planes.Int64s (C).Data.all, Stride, Levels, Line.Data.all);
                           end;
                        when Real_32_Plane =>
                           declare
                              Line : Real32_Buffers.Buffer;
                           begin
                              Real32_Buffers.Allocate (Line, 0, Longest - 1, 0.0);
                              Inverse_97_32 (S, Planes.Real32s (C).Data.all, Stride, Levels, Line.Data.all);
                           end;
                        when Real_64_Plane =>
                           declare
                              Line : Real64_Buffers.Buffer;
                           begin
                              Real64_Buffers.Allocate (Line, 0, Longest - 1, 0.0);
                              Inverse_97_64 (S, Planes.Real64s (C).Data.all, Stride, Levels, Line.Data.all);
                           end;
                     end case;
                  end if;
               end if;
            end;
         end loop;
         --  Inverse component transform (G.2, G.3), computed in 64 bits;
         --  Choose_Kinds gave components 0 .. 2 one width.
         if Item.Defaults.MCT and then Last_Comp >= 2 then
            for C in 1 .. 2 loop
               if Comps (C).RX0 /= Comps (0).RX0 or else Comps (C).RX1 /= Comps (0).RX1
                 or else Comps (C).RY0 /= Comps (0).RY0 or else Comps (C).RY1 /= Comps (0).RY1
               then
                  Fail (S, Errors.Frame_Invalid_Definition);
               end if;
            end loop;
            if not (Comps (0).Reversible = Comps (1).Reversible and then Comps (1).Reversible = Comps (2).Reversible)
            then
               Fail (S, Errors.Unsupported_Feature);   --  a component transform over mixed filters
            elsif Measure_Only then
               null;
            elsif Comps (0).Reversible then
               declare
                  function Get (C : Natural; I : Int64) return Int64 is
                    (if Comps (C).Kind = Integer_32_Plane then Int64 (Planes.Int32s (C).Data (I))
                     else Planes.Int64s (C).Data (I));
                  procedure Set (C : Natural; I : Int64; V : Int64) is
                  begin
                     if Comps (C).Kind = Integer_32_Plane then
                        Planes.Int32s (C).Data (I) := Interfaces.Integer_32 (V);
                     else
                        Planes.Int64s (C).Data (I) := V;
                     end if;
                  end Set;
               begin
                  for I in 0 .. (Comps (0).RX1 - Comps (0).RX0) * (Comps (0).RY1 - Comps (0).RY0) - 1 loop
                     declare
                        Y0 : constant Int64 := Get (0, I);
                        Y1 : constant Int64 := Get (1, I);
                        Y2 : constant Int64 := Get (2, I);
                        G  : constant Int64 := Y0 - Floor_Div (Y1 + Y2, 4);
                     begin
                        Set (0, I, Y2 + G);
                        Set (1, I, G);
                        Set (2, I, Y1 + G);
                     end;
                  end loop;
               end;
            else
               declare
                  function Get (C : Natural; I : Int64) return Long_Float is
                    (if Comps (C).Kind = Real_32_Plane then Long_Float (Planes.Real32s (C).Data (I))
                     else Planes.Real64s (C).Data (I));
                  procedure Set (C : Natural; I : Int64; V : Long_Float) is
                  begin
                     if Comps (C).Kind = Real_32_Plane then
                        Planes.Real32s (C).Data (I) := Float (V);
                     else
                        Planes.Real64s (C).Data (I) := V;
                     end if;
                  end Set;
               begin
                  for I in 0 .. (Comps (0).RX1 - Comps (0).RX0) * (Comps (0).RY1 - Comps (0).RY0) - 1 loop
                     declare
                        Y0 : constant Long_Float := Get (0, I);
                        Y1 : constant Long_Float := Get (1, I);
                        Y2 : constant Long_Float := Get (2, I);
                     begin
                        Set (0, I, Y0 + 1.402 * Y2);
                        Set (1, I, Y0 - 0.344_13 * Y1 - 0.714_14 * Y2);
                        Set (2, I, Y0 + 1.772 * Y1);
                     end;
                  end loop;
               end;
            end if;
         end if;
      end Inverse_Transforms;

   begin
      Planes.Number := Tile;
      --  Structure counts and the working memory they need.
      Count_Structures;
      for C in 0 .. Last_Comp loop
         Max_Levels := Natural'Max (Max_Levels, Comps (C).Levels);
      end loop;
      Take (Total_Resolutions * 96 + Total_Bands * 160);
      Resolution_Buffers.Allocate (Resolutions, 0, Total_Resolutions - 1, (others => <>));
      Band_Buffers.Allocate (Bands, 0, Total_Bands - 1, (others => <>));
      Build_Geometry;
      Take (Choose_Kinds);
      Take (Mul (S, Total_Precincts, 16) + Mul (S, Total_Precincts, 3 * 48));
      Precinct_Buffers.Allocate (Precincts, 0, Total_Precincts - 1, (others => <>));
      Precinct_Band_Buffers.Allocate (PBands, 0, 3 * Total_Precincts - 1, (others => <>));
      Count_Precinct_Bands;
      Take (Mul (S, Total_Blocks, 32) + Mul (S, Total_Nodes, 8));
      Block_Buffers.Allocate (Blocks, 0, Total_Blocks - 1, (others => <>));
      Node_Buffers.Allocate (Nodes, 0, Total_Nodes - 1, (others => <>));

      --  The tile's data: its tile-parts' bodies, in order.
      declare
         Length : Int64 := 0;
         At_Pos : Int64 := 0;
      begin
         for Part of Parts loop
            Length := Length + Int64'Max (0, Part.Data_Last - Part.Data_First + 1);
         end loop;
         Take (Length);
         Byte_Buffers.Allocate (Tile_Data, 0, Length - 1, 0);
         for Part of Parts loop
            for K in Part.Data_First .. Part.Data_Last loop
               Tile_Data.Data (At_Pos) := Data (Positive (K));
               At_Pos := At_Pos + 1;
            end loop;
         end loop;
         Data_Last := Length - 1;
      end;

      if not Measure_Only then
         for C in 0 .. Last_Comp loop
            declare
               T : constant Component_Tile := Comps (C);
               N : constant Int64 := (T.RX1 - T.RX0) * (T.RY1 - T.RY0);
            begin
               case T.Kind is
                  when Integer_32_Plane => Int32_Buffers.Allocate (Planes.Int32s (C), 0, N - 1, 0);
                  when Integer_64_Plane => Int64_Buffers.Allocate (Planes.Int64s (C), 0, N - 1, 0);
                  when Real_32_Plane => Real32_Buffers.Allocate (Planes.Real32s (C), 0, N - 1, 0.0);
                  when Real_64_Plane => Real64_Buffers.Allocate (Planes.Real64s (C), 0, N - 1, 0.0);
               end case;
            end;
         end loop;
      end if;

      Run_Packets;
      begin
         Decode_Blocks;
         Inverse_Transforms;
      exception
         when Constraint_Error =>
            --  Only a tile-component whose bound saturated (no 64-bit bound
            --  holds for its parameters) can overflow on valid arithmetic: that
            --  is a property of the input. Anywhere else it is a defect.
            if (for some T of Comps => not T.Bounded) then
               Fail (S, Errors.Integer_Overflow);
            end if;
            raise;
      end;
      if not Measure_Only then
         Output.Put_Tile (Planes);
      end if;
      Release (S, Reserved);
   end Decode_Tile;

end Jpeglib.Internal.J2K.Tiles;
