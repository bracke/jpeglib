with Interfaces;
with Jpeglib.Streams;

--  A minimal lossless JPEG 2000 encoder for tests: reversible 5/3 wavelet,
--  no quantization, one precinct per resolution, the code-block styles,
--  region of interest (max-shift), several layers, every progression order
--  and progression order changes, SOP/EPH, packed packet headers (PPM, PPT)
--  and tile-parts split and interleaved across tiles. It exists to produce
--  codestreams with features no installed encoder writes; its output is
--  checked against an independent decoder (OpenJPEG) when fixtures are made.
--  Also builds JP2 boxes.
package Jpeglib_Testing.J2K_Writer is

   subtype Int64 is Interfaces.Integer_64;

   Max_Components : constant := 8;

   type Order_Kind is (LRCP, RLCP, RPCL, PCRL, CPRL);
   type Packing is (In_Tile_Data, PPM_Headers, PPT_Headers);

   type Change_Entry is record
      RS, CS  : Natural := 0;
      LYE     : Natural := 1;
      RE, CE  : Natural := 1;
      Order   : Order_Kind := LRCP;
   end record;
   type Change_List is array (1 .. 4) of Change_Entry;

   type Component_Spec is record
      Precision : Positive range 1 .. 38 := 8;
      Signed    : Boolean := False;
      XR, YR    : Positive range 1 .. 255 := 1;
      ROI       : Boolean := False;   --  the top-left quarter of each band is a region of interest
   end record;
   type Component_Specs is array (1 .. Max_Components) of Component_Spec;

   type Params is record
      Width, Height    : Positive := 16;   --  image area
      X0, Y0           : Natural := 0;     --  image offset on the canvas
      Tile_W, Tile_H   : Natural := 0;     --  0: one tile
      Tile_X0, Tile_Y0 : Natural := 0;
      Components       : Positive range 1 .. Max_Components := 1;
      Comp             : Component_Specs;
      Levels           : Natural := 2;
      Block_W, Block_H : Positive range 2 .. 10 := 4;   --  exponents
      Style            : Natural range 0 .. 63 := 0;
      Layers           : Positive := 1;
      Order            : Order_Kind := LRCP;
      SOP, EPH         : Boolean := False;
      Guard            : Natural range 0 .. 7 := 2;
      Packed           : Packing := In_Tile_Data;
      Changes          : Natural range 0 .. 4 := 0;
      Change_Table     : Change_List;
      Parts_Per_Tile   : Positive := 1;
      Interleave_Parts : Boolean := False;   --  part 0 of every tile, then part 1, ...
      Extra_Markers    : Boolean := False;   --  COM, TLM, CRG, PLT segments
      MCT              : Boolean := False;   --  forward RCT on components 1 .. 3
   end record;

   type Sample_Array is array (Positive range <>) of Int64;

   --  Width and height of component C's grid.
   function Component_Width (P : Params; C : Positive) return Natural;
   function Component_Height (P : Params; C : Positive) return Natural;
   --  Samples of all components, planes concatenated.
   function Sample_Count (P : Params) return Natural;

   --  Deterministic pseudo-random samples within each component's range.
   function Test_Image (P : Params; Seed : Natural := 1) return Sample_Array;

   --  The codestream (SOC .. EOC) coding Samples losslessly.
   function Encode (P : Params; Samples : Sample_Array) return Jpeglib.Streams.Byte_Array;

   --  JP2 boxes.
   subtype Box_Type is String (1 .. 4);
   function Box (Kind : Box_Type; Content : Jpeglib.Streams.Byte_Array) return Jpeglib.Streams.Byte_Array;
   --  A box with an extended (XLBox) length.
   function Long_Box (Kind : Box_Type; Content : Jpeglib.Streams.Byte_Array) return Jpeglib.Streams.Byte_Array;
   function Signature return Jpeglib.Streams.Byte_Array;
   function File_Type (Brand : Box_Type := "jp2 ") return Jpeglib.Streams.Byte_Array;
   function Image_Header (P : Params) return Jpeglib.Streams.Byte_Array;
   function Colour_Enumerated (Space : Natural) return Jpeglib.Streams.Byte_Array;
   function Colour_ICC (Profile : Jpeglib.Streams.Byte_Array; Method : Natural := 2) return Jpeglib.Streams.Byte_Array;

   function U8 (V : Int64) return Jpeglib.Streams.Byte_Array;
   function U16 (V : Int64) return Jpeglib.Streams.Byte_Array;
   function U32 (V : Int64) return Jpeglib.Streams.Byte_Array;

   --  A JP2 file: signature, ftyp, jp2h (ihdr then Header_Extra), jp2c.
   function JP2
     (P : Params; Codestream : Jpeglib.Streams.Byte_Array; Header_Extra : Jpeglib.Streams.Byte_Array)
      return Jpeglib.Streams.Byte_Array;

end Jpeglib_Testing.J2K_Writer;
