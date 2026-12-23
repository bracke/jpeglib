with Interfaces;
with Jpeglib.Internal.J2K.Buffers;
with Jpeglib.Internal.J2K.Codestream;
with Jpeglib.Internal.J2K.Wavelets;
with Jpeglib.Streams;

--  Decoding of one tile: tier-2 (packet iteration with progression order
--  changes, tag trees, packet headers, packed headers), tier-1 per
--  code-block, region-of-interest descaling, dequantization, the inverse
--  wavelet transform, the inverse component transform, the DC level shift
--  and clamping to each component's precision.
--
--  Plane width: each tile-component is held in one plane of 32-bit or
--  64-bit elements, chosen per tile from the codestream's own parameters
--  before anything is allocated:
--
--  * 5/3 (reversible): Integer_32 when Reversible_Bound (followed by
--    RCT_Bound when the component transform applies) is at most
--    Integer_32_Limit, else Integer_64. A band's coefficients have
--    magnitudes below 2 ** min (Tier1.Max_Planes, Mb + ROI shift)
--    (Mb = guard bits + exponent - 1, E-2), because a code-block's packet
--    header can admit at most Mb + ROI shift magnitude bit-planes; the
--    bound follows that through every lifting step of every kept level,
--    rounding every term up, so no stored value and no intermediate sum
--    can leave the Integer_32 range, whatever the input.
--  * 9/7 (irreversible): Float when the component precision is at most
--    Real_32_Precision bits and Irreversible_Bound (then ICT_Bound) stays
--    below Real_32_Limit, far inside Float's range; else Long_Float.
--
--  The components the component transform combines (0 .. 2) share one
--  width. The DC level shift and clamping are done in 64 bits when a
--  sample is read (Value), so they need no headroom.
package Jpeglib.Internal.J2K.Tiles is
   pragma Preelaborate;

   --  The element type of a tile-component's plane.
   --  @enum Integer_32_Plane Interfaces.Integer_32 elements (5/3, bound fits).
   --  @enum Integer_64_Plane Int64 elements (5/3).
   --  @enum Real_32_Plane Float elements (9/7, precision and bound fit).
   --  @enum Real_64_Plane Long_Float elements (9/7).
   type Plane_Kind is (Integer_32_Plane, Integer_64_Plane, Real_32_Plane, Real_64_Plane);

   --  Bytes of one plane element.
   Element_Bytes : constant array (Plane_Kind) of Int64 := [4, 8, 4, 8];

   --  The largest magnitude an Integer_32 plane may have to hold.
   Integer_32_Limit : constant Int64 := Int64 (Interfaces.Integer_32'Last);

   --  The largest component precision decoded in Float planes.
   Real_32_Precision : constant := 16;
   --  The largest magnitude bound accepted for Float planes.
   Real_32_Limit : constant Long_Float := 2.0 ** 100;

   --  Where the integer bounds saturate.
   Saturation : constant Int64 := 2 ** 62;

   --  Bits (R): the coefficients of resolution R (0 .. the kept levels)
   --  have magnitudes below 2 ** Bits (R).
   type Bit_Count_Array is array (Natural range <>) of Natural;

   --  A bound, saturated at Saturation, on the magnitude of every value and
   --  every lifting sum an inverse 5/3 transform of Bits'Length - 1 levels
   --  produces from such coefficients.
   --  @param Bits The magnitude bits of each kept resolution's coefficients.
   --  @return The bound, at most Saturation.
   function Reversible_Bound (Bits : Bit_Count_Array) return Int64
   with Pre => Bits'Length > 0 and then (for all B of Bits => B <= 61);

   --  A bound, saturated at Saturation, on the inverse RCT's sums and
   --  results (G.2) from inputs of magnitude at most A.
   --  @param A The largest input magnitude.
   --  @return The bound, at most Saturation.
   function RCT_Bound (A : Int64) return Int64
   with Pre => A in 0 .. Saturation;

   --  Where the real bounds saturate.
   Real_Saturation : constant Long_Float := 2.0 ** 200;

   --  Magnitudes (R): the coefficients of resolution R have magnitudes at
   --  most Magnitudes (R).
   type Magnitude_Array is array (Natural range <>) of Long_Float;

   --  A bound, saturated at Real_Saturation, on the magnitude of every value
   --  an inverse 9/7 transform of Magnitudes'Length - 1 levels produces.
   --  @param Magnitudes The largest coefficient magnitude of each kept resolution.
   --  @return The bound, at most Real_Saturation.
   function Irreversible_Bound (Magnitudes : Magnitude_Array) return Long_Float
   with Pre => Magnitudes'Length > 0 and then (for all M of Magnitudes => M in 0.0 .. Real_Saturation);

   --  A bound on the inverse ICT's results (G.3) from inputs of magnitude
   --  at most A, saturated likewise.
   --  @param A The largest input magnitude.
   --  @return The bound, at most Real_Saturation.
   function ICT_Bound (A : Long_Float) return Long_Float
   with Pre => A in 0.0 .. Real_Saturation;

   --  A decoded tile: the planes of its components after every inverse
   --  transform.
   type Decoded_Tile (Last : Natural) is tagged limited private;

   --  The tile's index in the tile grid.
   --  @param Tile The tile.
   --  @return The tile index, row by row from 0.
   function Index (Tile : Decoded_Tile) return Natural;

   --  The sample area of Component (0-based) in this tile, on the
   --  component's grid (canvas coordinates divided by the sub-sampling
   --  factors, then by 2 ** Opts.Reduce, rounding up: B-15): X0 .. X1 - 1
   --  by Y0 .. Y1 - 1, possibly empty.
   --  @param Tile The tile.
   --  @param Component The component, 0 .. Tile.Last.
   --  @return The first column, X0.
   function X0 (Tile : Decoded_Tile; Component : Natural) return Int64
   with Pre => Component <= Tile.Last;
   --  One past the last column of Component's sample area (see X0).
   --  @param Tile The tile.
   --  @param Component The component, 0 .. Tile.Last.
   --  @return X1.
   function X1 (Tile : Decoded_Tile; Component : Natural) return Int64
   with Pre => Component <= Tile.Last;
   --  The first row of Component's sample area (see X0).
   --  @param Tile The tile.
   --  @param Component The component, 0 .. Tile.Last.
   --  @return Y0.
   function Y0 (Tile : Decoded_Tile; Component : Natural) return Int64
   with Pre => Component <= Tile.Last;
   --  One past the last row of Component's sample area (see X0).
   --  @param Tile The tile.
   --  @param Component The component, 0 .. Tile.Last.
   --  @return Y1.
   function Y1 (Tile : Decoded_Tile; Component : Natural) return Int64
   with Pre => Component <= Tile.Last;

   --  The plane width chosen for Component.
   --  @param Tile The tile.
   --  @param Component The component, 0 .. Tile.Last.
   --  @return The element type of the component's plane.
   function Kind (Tile : Decoded_Tile; Component : Natural) return Plane_Kind
   with Pre => Component <= Tile.Last;

   --  The final sample (shifted, rounded and clamped to the component's
   --  precision) of Component at (X, Y) on its grid.
   --  @param Tile The tile.
   --  @param Component The component, 0 .. Tile.Last.
   --  @param X A column, X0 .. X1 - 1.
   --  @param Y A row, Y0 .. Y1 - 1.
   --  @return The sample, within the component's precision and signedness.
   function Value (Tile : Decoded_Tile; Component : Natural; X, Y : Int64) return Int64
   with Pre => Component <= Tile.Last
               and then X in X0 (Tile, Component) .. X1 (Tile, Component) - 1
               and then Y in Y0 (Tile, Component) .. Y1 (Tile, Component) - 1;

   --  Receives decoded tiles.
   type Sink is limited interface;
   --  Receives one decoded tile.
   --  @param Object The sink.
   --  @param Tile The tile, valid only during the call.
   procedure Put_Tile (Object : in out Sink; Tile : Decoded_Tile'Class) is abstract;

   --  Decodes tile Tile of Item (the main header with this tile's tile-part
   --  headers applied) and passes it to Output. Parts are the tile's
   --  tile-parts in order; Packed holds the tile's packed packet headers
   --  (from PPM or PPT) when Has_Packed. With Measure_Only, every
   --  working-memory reservation of the decode is made, in the same order
   --  and size, and the packets are parsed, but planes are not allocated,
   --  code-blocks are not decoded, no inverse transform runs and Output is
   --  not called: the session's peak is then that of the full decode.
   --  @param S The session: limits, working memory and cancellation; every failure
   --  is recorded in it and raises Decode_Failure.
   --  @param Data The codestream.
   --  @param Item The codestream header with the tile's tile-part headers applied.
   --  @param Tile The tile index.
   --  @param Parts The tile's tile-parts, in order.
   --  @param Has_Packed Whether the packet headers come from Packed.
   --  @param Packed The tile's packed packet headers, when Has_Packed.
   --  @param Measure_Only Whether only the working memory is measured.
   --  @param Output Receives the decoded tile, unless Measure_Only.
   procedure Decode_Tile
     (S            : in out Session;
      Data         : Streams.Byte_Array;
      Item         : Codestream.Header;
      Tile         : Natural;
      Parts        : Codestream.Part_Vectors.Vector;
      Has_Packed   : Boolean;
      Packed       : Streams.Byte_Array;
      Measure_Only : Boolean;
      Output       : in out Sink'Class);

private

   --  Integer_32 plane storage.
   package Int32_Buffers is new Buffers (Interfaces.Integer_32, Wavelets.Int32_Plane);
   --  Int64 plane storage.
   package Int64_Buffers is new Buffers (Int64, Wavelets.Int64_Plane);
   --  Float plane storage.
   package Real32_Buffers is new Buffers (Float, Wavelets.Real32_Plane);
   --  Long_Float plane storage.
   package Real64_Buffers is new Buffers (Long_Float, Wavelets.Real_Plane);

   --  One Integer_32 buffer per component.
   type Int32_Buffer_Array is array (Natural range <>) of Int32_Buffers.Buffer;
   --  One Int64 buffer per component.
   type Int64_Buffer_Array is array (Natural range <>) of Int64_Buffers.Buffer;
   --  One Float buffer per component.
   type Real32_Buffer_Array is array (Natural range <>) of Real32_Buffers.Buffer;
   --  One Long_Float buffer per component.
   type Real64_Buffer_Array is array (Natural range <>) of Real64_Buffers.Buffer;

   --  X0 .. Y1: the tile-component (B-12); RX0 .. RY1: its resolution
   --  Kept = Levels - Opts.Reduce (B-15), the one decoded and emitted.
   --  Shift, Low and High: the DC level shift and the clamping range.
   --  @field X0 The tile-component's first column (B-12).
   --  @field X1 One past the tile-component's last column.
   --  @field Y0 The tile-component's first row.
   --  @field Y1 One past the tile-component's last row.
   --  @field RX0 The first column of resolution Kept.
   --  @field RX1 One past the last column of resolution Kept.
   --  @field RY0 The first row of resolution Kept.
   --  @field RY1 One past the last row of resolution Kept.
   --  @field Levels The decomposition levels (NL).
   --  @field Kept The resolution decoded, Levels - Opts.Reduce.
   --  @field First_Resolution The index of the component's resolution 0 among
   --  the tile's resolutions, all components' counted in order.
   --  @field Reversible Whether the 5/3 (reversible) wavelet is used.
   --  @field Kind The element type of the component's plane.
   --  @field Bounded Whether the bound for Kind did not saturate.
   --  @field Shift The DC level shift: 2 ** (precision - 1) for unsigned
   --  components, else 0.
   --  @field Low The smallest sample value of the component's precision.
   --  @field High The largest sample value of the component's precision.
   type Component_Tile is record
      X0, X1, Y0, Y1   : Int64 := 0;
      RX0, RX1         : Int64 := 0;
      RY0, RY1         : Int64 := 0;
      Levels           : Natural := 0;
      Kept             : Natural := 0;
      First_Resolution : Int64 := 0;
      Reversible       : Boolean := True;
      Kind             : Plane_Kind := Integer_64_Plane;
      Bounded          : Boolean := True;   --  the bound for Kind did not saturate
      Shift            : Int64 := 0;
      Low, High        : Int64 := 0;
   end record;
   --  The tile's components, from 0.
   type Component_Tile_Array is array (Natural range <>) of Component_Tile;

   --  Only the buffer of each component's Kind is allocated.
   --  @field Last The last component index.
   --  @field Number The tile index.
   --  @field Comps The components' geometry and sample parameters.
   --  @field Int32s The Integer_32 planes.
   --  @field Int64s The Int64 planes.
   --  @field Real32s The Float planes.
   --  @field Real64s The Long_Float planes.
   type Decoded_Tile (Last : Natural) is tagged limited record
      Number  : Natural := 0;
      Comps   : Component_Tile_Array (0 .. Last);
      Int32s  : Int32_Buffer_Array (0 .. Last);
      Int64s  : Int64_Buffer_Array (0 .. Last);
      Real32s : Real32_Buffer_Array (0 .. Last);
      Real64s : Real64_Buffer_Array (0 .. Last);
   end record;

   --  The tile's index in the tile grid.
   --  @param Tile The tile.
   --  @return Tile.Number.
   function Index (Tile : Decoded_Tile) return Natural is (Tile.Number);
   --  X0, from the component's record.
   --  @param Tile The tile.
   --  @param Component The component.
   --  @return Comps (Component).RX0.
   function X0 (Tile : Decoded_Tile; Component : Natural) return Int64 is (Tile.Comps (Component).RX0);
   --  X1, from the component's record.
   --  @param Tile The tile.
   --  @param Component The component.
   --  @return Comps (Component).RX1.
   function X1 (Tile : Decoded_Tile; Component : Natural) return Int64 is (Tile.Comps (Component).RX1);
   --  Y0, from the component's record.
   --  @param Tile The tile.
   --  @param Component The component.
   --  @return Comps (Component).RY0.
   function Y0 (Tile : Decoded_Tile; Component : Natural) return Int64 is (Tile.Comps (Component).RY0);
   --  Y1, from the component's record.
   --  @param Tile The tile.
   --  @param Component The component.
   --  @return Comps (Component).RY1.
   function Y1 (Tile : Decoded_Tile; Component : Natural) return Int64 is (Tile.Comps (Component).RY1);
   --  Kind, from the component's record.
   --  @param Tile The tile.
   --  @param Component The component.
   --  @return Comps (Component).Kind.
   function Kind (Tile : Decoded_Tile; Component : Natural) return Plane_Kind is (Tile.Comps (Component).Kind);

end Jpeglib.Internal.J2K.Tiles;
