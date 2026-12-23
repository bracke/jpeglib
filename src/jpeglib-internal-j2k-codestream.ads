with Ada.Containers.Vectors;
with Ada.Finalization;
with Interfaces;
with Jpeglib.Streams;

--  @summary
--  JPEG 2000 codestream syntax (ISO/IEC 15444-1 Annex A).
--  @description
--  Codestream syntax (ISO/IEC 15444-1 Annex A): the main header, the
--  tile-part index and the tile-part headers, with the COD/COC, QCD/QCC
--  and RGN precedence of A.6 resolved per tile and component.
package Jpeglib.Internal.J2K.Codestream is
   pragma Preelaborate;

   --  The most decomposition levels COD and COC allow.
   Max_Levels : constant := 32;
   --  The number of subbands at Max_Levels decomposition levels.
   Max_Bands  : constant := 3 * Max_Levels + 1;

   --  A precinct size exponent for each resolution level 0 .. Levels.
   type Exponent_Array is array (0 .. Max_Levels) of Interfaces.Unsigned_8;
   --  The QCD/QCC entry of each subband, in the order of the segment.
   type Step_Array is array (0 .. Max_Bands - 1) of Interfaces.Unsigned_16;

   --  Code-block style bits (Table A.19).
   Style_Bypass      : constant := 16#01#;
   --  Reset the context probabilities at the start of each coding pass.
   Style_Reset       : constant := 16#02#;
   --  Terminate the arithmetic coder on each coding pass.
   Style_Terminate   : constant := 16#04#;
   --  Vertically causal context formation.
   Style_Causal      : constant := 16#08#;
   --  Predictable termination.
   Style_Predictable : constant := 16#10#;
   --  Segmentation symbols at the end of each cleanup pass.
   Style_Segmentation : constant := 16#20#;

   --  The coding style of one tile-component (COD/COC SPcod, SPcoc).
   --  @field Levels NL: the number of decomposition levels.
   --  @field Block_Height The code-block height exponent (xcb' + 2 in 2 .. 10).
   --  @field Block_Style The code-block style bits (Style_*).
   --  @field PPx The precinct width exponent of each resolution level; 15 when no precincts are given.
   --  @field PPy The precinct height exponent of each resolution level; 15 when no precincts are given.
   type Coding_Style is record
      Levels       : Natural range 0 .. Max_Levels := 0;
      Block_Width  : Natural range 2 .. 10 := 6;   --  exponents
      Block_Height : Natural range 2 .. 10 := 6;
      Block_Style  : Natural range 0 .. 63 := 0;
      Reversible   : Boolean := True;              --  5/3 when True, 9/7 otherwise
      PPx, PPy     : Exponent_Array := [others => 15];
   end record;

   --  The quantization style of a QCD/QCC segment (Sqcd, Sqcc).
   --  @enum No_Quantization Reversible coding: one exponent per subband.
   --  @enum Scalar_Derived One exponent and mantissa, from which every subband's step is derived (E-5).
   --  @enum Scalar_Expounded One exponent and mantissa per subband.
   type Quantization_Kind is (No_Quantization, Scalar_Derived, Scalar_Expounded);

   --  The quantization of one tile-component.
   --  @field Kind The quantization style.
   --  @field Guard The number of guard bits.
   --  @field Count The number of entries used in Steps.
   type Quantization is record
      Kind  : Quantization_Kind := No_Quantization;
      Guard : Natural range 0 .. 7 := 0;
      Count : Natural range 0 .. Max_Bands := 0;
      Steps : Step_Array := [others => 0];   --  exponent (no quantization) or exponent * 2**11 + mantissa
   end record;

   --  Where a component's parameters came from, in precedence order.
   --  @enum Unset Not given yet.
   --  @enum Main_Default COD or QCD of the main header.
   --  @enum Main_Specific COC, QCC or RGN of the main header.
   --  @enum Tile_Default COD or QCD of a tile-part header.
   --  @enum Tile_Specific COC, QCC or RGN of a tile-part header.
   type Source_Level is (Unset, Main_Default, Main_Specific, Tile_Default, Tile_Specific);

   --  A component as SIZ describes it.
   --  @field Precision The sample precision in bits (Ssiz + 1).
   --  @field Signed Whether the samples are signed.
   --  @field XR The horizontal sub-sampling factor (XRsiz).
   --  @field YR The vertical sub-sampling factor (YRsiz).
   type Component_Info is record
      Precision : Natural range 1 .. 38 := 8;
      Signed    : Boolean := False;
      XR, YR    : Int64 range 1 .. 255 := 1;
   end record;

   --  The coding parameters of one component, with where each came from.
   --  @field Coding The coding style.
   --  @field Coding_From The marker the coding style came from.
   --  @field Quant The quantization.
   --  @field Quant_From The marker the quantization came from.
   --  @field ROI_Shift SPrgn: the region of interest shift of the max-shift method; 0 for none.
   --  @field ROI_From The marker the shift came from.
   type Component_Coding is record
      Coding      : Coding_Style;
      Coding_From : Source_Level := Unset;
      Quant       : Quantization;
      Quant_From  : Source_Level := Unset;
      ROI_Shift   : Natural range 0 .. 255 := 0;
      ROI_From    : Source_Level := Unset;
   end record;

   --  The progression orders of Table A.16.
   --  @enum LRCP Layer, resolution, component, position.
   --  @enum RLCP Resolution, layer, component, position.
   --  @enum RPCL Resolution, position, component, layer.
   --  @enum PCRL Position, component, resolution, layer.
   --  @enum CPRL Component, position, resolution, layer.
   type Progression is (LRCP, RLCP, RPCL, PCRL, CPRL);

   --  One progression order change of a POC segment.
   --  @field First_Resolution RSpoc: the first resolution level.
   --  @field First_Component CSpoc: the first component.
   --  @field Order Ppoc: the progression order.
   type Change is record
      First_Resolution : Natural := 0;
      First_Component  : Natural := 0;
      Last_Layer       : Natural := 0;   --  exclusive
      Last_Resolution  : Natural := 0;   --  exclusive
      Last_Component   : Natural := 0;   --  exclusive
      Order            : Progression := LRCP;
   end record;
   --  Progression order changes in segment order.
   package Change_Vectors is new Ada.Containers.Vectors (Positive, Change);

   --  The scan-wide parameters of a COD segment.
   --  @field SOP SOP marker segments may precede the packets.
   --  @field EPH EPH markers follow the packet headers.
   --  @field Order The progression order.
   --  @field Layers The number of quality layers.
   --  @field MCT The multiple component transform is applied to components 0 .. 2.
   --  @field From The COD segment they came from; Unset before one is read.
   type Tile_Defaults is record
      SOP, EPH : Boolean := False;
      Order    : Progression := LRCP;
      Layers   : Positive := 1;
      MCT      : Boolean := False;
      From     : Source_Level := Unset;
   end record;

   --  Component descriptions indexed by 0-based component.
   type Component_Info_Array is array (Natural range <>) of Component_Info;
   --  Component coding parameters indexed by 0-based component.
   type Component_Coding_Array is array (Natural range <>) of Component_Coding;

   --  A byte range Data (First .. Last) of the input.
   --  @field First Index of the first byte.
   --  @field Last Index of the last byte; Last < First is empty.
   type Span is record
      First : Int64 := 1;
      Last  : Int64 := 0;
      Index : Natural := 0;   --  Zppm / Zppt
   end record;
   --  Byte ranges in segment order.
   package Span_Vectors is new Ada.Containers.Vectors (Positive, Span);

   --  The parameters of the main header or, after Apply_Tile_Headers, of one tile.
   --  @field Last The last 0-based component: Csiz - 1.
   --  @field Profile Rsiz: the capabilities the codestream needs.
   --  @field X1 Xsiz: the right edge of the reference grid (exclusive).
   --  @field Y1 Ysiz: the bottom edge of the reference grid (exclusive).
   --  @field X0 XOsiz: the left edge of the image area.
   --  @field Y0 YOsiz: the top edge of the image area.
   --  @field Tile_W XTsiz: the nominal tile width.
   --  @field Tile_H YTsiz: the nominal tile height.
   --  @field Tile_X0 XTOsiz: the left edge of the first tile.
   --  @field Tile_Y0 YTOsiz: the top edge of the first tile.
   --  @field Tiles_X The number of tiles across.
   --  @field Tiles_Y The number of tiles down.
   --  @field Comp Each component as SIZ describes it.
   --  @field Code Each component's coding parameters, the precedence of A.6 resolved.
   --  @field Defaults The COD parameters that apply.
   type Header (Last : Natural) is record
      Profile          : Natural := 0;
      X1, Y1, X0, Y0   : Int64 := 0;
      Tile_W, Tile_H   : Int64 := 1;
      Tile_X0, Tile_Y0 : Int64 := 0;
      Tiles_X, Tiles_Y : Int64 := 1;
      Comp             : Component_Info_Array (0 .. Last);
      Code             : Component_Coding_Array (0 .. Last);
      Defaults         : Tile_Defaults;
      Changes          : Change_Vectors.Vector;   --  POC entries in order
      Packed           : Span_Vectors.Vector;     --  PPM (main) or PPT (tile) segments
   end record;

   --  Heap storage of a Header, owned by a Header_Holder.
   type Header_Access is access Header;

   --  Owns a default-initialized Header of components 0 .. Last on the heap for its lifetime. A header is
   --  about 330 bytes a component, 85 KiB at 256, more than a task's stack should hold, and
   --  Options.Max_Components may allow up to 16384; it is fixed-size bookkeeping bounded by that option,
   --  not charged to the working memory, as it was not on the stack.
   --  @field Last The last component index.
   --  @field Item The header; never null between elaboration and finalization.
   type Header_Holder (Last : Natural) is new Ada.Finalization.Limited_Controlled with record
      Item : Header_Access := null;
   end record;

   --  Allocates Holder.Item.
   --  @param Holder The holder being elaborated.
   overriding procedure Initialize (Holder : in out Header_Holder);
   --  Gives the header back; Holder.Item becomes null.
   --  @param Holder The holder going out of scope.
   overriding procedure Finalize (Holder : in out Header_Holder);

   --  Where one tile-part lies in the codestream.
   --  @field Tile Isot: the tile index.
   --  @field Header_First The first byte of the tile-part header, after the SOT segment.
   --  @field Header_Last The last byte of the tile-part header, before SOD.
   --  @field Data_First The first byte of the tile-part's packet data, after SOD.
   --  @field Data_Last The last byte of the tile-part.
   type Tile_Part is record
      Tile         : Natural := 0;
      Part         : Natural := 0;    --  TPsot
      Parts        : Natural := 0;    --  TNsot
      Header_First : Int64 := 0;
      Header_Last  : Int64 := -1;
      Data_First   : Int64 := 0;
      Data_Last    : Int64 := -1;
      Sequence     : Positive := 1;   --  position in the codestream
   end record;
   --  Tile-parts in codestream order, or sorted by Sort_Parts.
   package Part_Vectors is new Ada.Containers.Vectors (Positive, Tile_Part);

   --  Reads SOC and SIZ at First and returns Csiz (bounded by the limits).
   --  @param S The session; malformed input or an exceeded limit fails through it.
   --  @param Data The input.
   --  @param First Index of the SOC marker.
   --  @param Last Index of the last byte of the codestream.
   --  @param Count Csiz: the number of components.
   procedure Read_Component_Count
     (S : in out Session; Data : Streams.Byte_Array; First, Last : Int64; Count : out Positive);

   --  Parses the main header starting at SOC. Next is the first SOT (or
   --  EOC, or Last + 1).
   --  @param S The session; malformed input, a missing COD or QCD, or an exceeded limit fails through it.
   --  @param Data The input.
   --  @param First Index of the SOC marker.
   --  @param Last Index of the last byte of the codestream.
   --  @param Item The header, with Last as Read_Component_Count found; filled in.
   --  @param Next Index of the marker after the main header.
   procedure Read_Main_Header
     (S : in out Session; Data : Streams.Byte_Array; First, Last : Int64; Item : in out Header; Next : out Int64);

   --  Indexes every tile-part from Start (the first SOT) to EOC.
   --  @param S The session; malformed or truncated tile-parts fail through it.
   --  @param Data The input.
   --  @param Start Index of the first SOT marker.
   --  @param Last Index of the last byte of the codestream.
   --  @param Main The main header, for the tile count and the component count.
   --  @param Parts The tile-parts in codestream order; cleared first.
   procedure Read_Tile_Parts
     (S     : in out Session;
      Data  : Streams.Byte_Array;
      Start : Int64;
      Last  : Int64;
      Main  : Header;
      Parts : in out Part_Vectors.Vector);

   --  Sorts the tile-parts by tile and TPsot; fails when a tile's parts are
   --  not 0 .. n - 1.
   --  @param S The session, which records the failure.
   --  @param Parts The tile-parts, sorted.
   procedure Sort_Parts (S : in out Session; Parts : in out Part_Vectors.Vector);

   --  Applies the tile-part headers of Parts (in order) to Item, a copy of
   --  the main header; Item.Packed receives the tile's PPT segments.
   --  @param S The session; malformed markers, or PPM and PPT together, fail through it.
   --  @param Data The input.
   --  @param Parts The tile's parts, in TPsot order.
   --  @param Item The tile's header, updated.
   procedure Apply_Tile_Headers
     (S : in out Session; Data : Streams.Byte_Array; Parts : Part_Vectors.Vector; Item : in out Header);

   --  Checks, for every component of a tile, that the coding and
   --  quantization parameters are complete and consistent.
   --  @param S The session; too few quantization entries fail with Table_Invalid_Definition.
   --  @param Item The tile's header.
   procedure Validate_Tile (S : in out Session; Item : Header);

end Jpeglib.Internal.J2K.Codestream;
