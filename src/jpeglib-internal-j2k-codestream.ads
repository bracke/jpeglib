with Ada.Containers.Vectors;
with Interfaces;
with Jpeglib.Streams;

--  Codestream syntax (ISO/IEC 15444-1 Annex A): the main header, the
--  tile-part index and the tile-part headers, with the COD/COC, QCD/QCC
--  and RGN precedence of A.6 resolved per tile and component.
package Jpeglib.Internal.J2K.Codestream is
   pragma Preelaborate;

   Max_Levels : constant := 32;
   Max_Bands  : constant := 3 * Max_Levels + 1;

   type Exponent_Array is array (0 .. Max_Levels) of Interfaces.Unsigned_8;
   type Step_Array is array (0 .. Max_Bands - 1) of Interfaces.Unsigned_16;

   --  Code-block style bits (Table A.19).
   Style_Bypass      : constant := 16#01#;
   Style_Reset       : constant := 16#02#;
   Style_Terminate   : constant := 16#04#;
   Style_Causal      : constant := 16#08#;
   Style_Predictable : constant := 16#10#;
   Style_Segmentation : constant := 16#20#;

   type Coding_Style is record
      Levels       : Natural range 0 .. Max_Levels := 0;
      Block_Width  : Natural range 2 .. 10 := 6;   --  exponents
      Block_Height : Natural range 2 .. 10 := 6;
      Block_Style  : Natural range 0 .. 63 := 0;
      Reversible   : Boolean := True;              --  5/3 when True, 9/7 otherwise
      PPx, PPy     : Exponent_Array := [others => 15];
   end record;

   type Quantization_Kind is (No_Quantization, Scalar_Derived, Scalar_Expounded);

   type Quantization is record
      Kind  : Quantization_Kind := No_Quantization;
      Guard : Natural range 0 .. 7 := 0;
      Count : Natural range 0 .. Max_Bands := 0;
      Steps : Step_Array := [others => 0];   --  exponent (no quantization) or exponent * 2**11 + mantissa
   end record;

   --  Where a component's parameters came from, in precedence order.
   type Source_Level is (Unset, Main_Default, Main_Specific, Tile_Default, Tile_Specific);

   type Component_Info is record
      Precision : Natural range 1 .. 38 := 8;
      Signed    : Boolean := False;
      XR, YR    : Int64 range 1 .. 255 := 1;
   end record;

   type Component_Coding is record
      Coding      : Coding_Style;
      Coding_From : Source_Level := Unset;
      Quant       : Quantization;
      Quant_From  : Source_Level := Unset;
      ROI_Shift   : Natural range 0 .. 255 := 0;
      ROI_From    : Source_Level := Unset;
   end record;

   type Progression is (LRCP, RLCP, RPCL, PCRL, CPRL);

   type Change is record
      First_Resolution : Natural := 0;
      First_Component  : Natural := 0;
      Last_Layer       : Natural := 0;   --  exclusive
      Last_Resolution  : Natural := 0;   --  exclusive
      Last_Component   : Natural := 0;   --  exclusive
      Order            : Progression := LRCP;
   end record;
   package Change_Vectors is new Ada.Containers.Vectors (Positive, Change);

   type Tile_Defaults is record
      SOP, EPH : Boolean := False;
      Order    : Progression := LRCP;
      Layers   : Positive := 1;
      MCT      : Boolean := False;
      From     : Source_Level := Unset;
   end record;

   type Component_Info_Array is array (Natural range <>) of Component_Info;
   type Component_Coding_Array is array (Natural range <>) of Component_Coding;

   --  A byte range Data (First .. Last) of the input.
   type Span is record
      First : Int64 := 1;
      Last  : Int64 := 0;
      Index : Natural := 0;   --  Zppm / Zppt
   end record;
   package Span_Vectors is new Ada.Containers.Vectors (Positive, Span);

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
   package Part_Vectors is new Ada.Containers.Vectors (Positive, Tile_Part);

   --  Reads SOC and SIZ at First and returns Csiz (bounded by the limits).
   procedure Read_Component_Count
     (S : in out Session; Data : Streams.Byte_Array; First, Last : Int64; Count : out Positive);

   --  Parses the main header starting at SOC. Next is the first SOT (or
   --  EOC, or Last + 1).
   procedure Read_Main_Header
     (S : in out Session; Data : Streams.Byte_Array; First, Last : Int64; Item : in out Header; Next : out Int64);

   --  Indexes every tile-part from Start (the first SOT) to EOC.
   procedure Read_Tile_Parts
     (S     : in out Session;
      Data  : Streams.Byte_Array;
      Start : Int64;
      Last  : Int64;
      Main  : Header;
      Parts : in out Part_Vectors.Vector);

   --  Sorts the tile-parts by tile and TPsot; fails when a tile's parts are
   --  not 0 .. n - 1.
   procedure Sort_Parts (S : in out Session; Parts : in out Part_Vectors.Vector);

   --  Applies the tile-part headers of Parts (in order) to Item, a copy of
   --  the main header; Item.Packed receives the tile's PPT segments.
   procedure Apply_Tile_Headers
     (S : in out Session; Data : Streams.Byte_Array; Parts : Part_Vectors.Vector; Item : in out Header);

   --  Checks, for every component of a tile, that the coding and
   --  quantization parameters are complete and consistent.
   procedure Validate_Tile (S : in out Session; Item : Header);

end Jpeglib.Internal.J2K.Codestream;
