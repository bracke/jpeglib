with Jpeglib.Internal.J2K.Codestream;
with Jpeglib.Internal.J2K.Wavelets;
with Jpeglib.Streams;

--  Decoding of one tile: tier-2 (packet iteration with progression order
--  changes, tag trees, packet headers, packed headers), tier-1 per
--  code-block, region-of-interest descaling, dequantization, the inverse
--  wavelet transform, the inverse component transform, the DC level shift
--  and clamping to each component's precision.
package Jpeglib.Internal.J2K.Tiles is
   pragma Preelaborate;

   subtype Sample_Row is Wavelets.Int64_Plane;

   --  Receives decoded rows.
   type Sink is limited interface;
   --  Row Y of component Component (0-based) on the component's grid
   --  (canvas coordinates divided by the sub-sampling factors, then by
   --  2 ** Opts.Reduce, rounding up: B-15), starting at column X0, final
   --  (shifted and clamped) sample values.
   procedure Put_Row (Object : in out Sink; Component : Natural; X0, Y : Int64; Values : Sample_Row) is abstract;

   --  Decodes tile Tile of Item (the main header with this tile's tile-part
   --  headers applied). Parts are the tile's tile-parts in order; Packed
   --  holds the tile's packed packet headers (from PPM or PPT) when
   --  Has_Packed.
   procedure Decode_Tile
     (S          : in out Session;
      Data       : Streams.Byte_Array;
      Item       : Codestream.Header;
      Tile       : Natural;
      Parts      : Codestream.Part_Vectors.Vector;
      Has_Packed : Boolean;
      Packed     : Streams.Byte_Array;
      Output     : in out Sink'Class);

end Jpeglib.Internal.J2K.Tiles;
