with Interfaces;
with Jpeglib.Streams;

--  The JP2 file format (ISO/IEC 15444-1 Annex I): the signature, ftyp and
--  jp2h boxes (ihdr, colr, pclr, cmap, cdef) and the first codestream box.
--  A raw codestream (starting with SOC) is recognised too.
package Jpeglib.Internal.J2K.Boxes is
   pragma Preelaborate;

   Max_Palette_Columns : constant := JPEG2000.Max_Channels;

   type Palette_Column is record
      Precision : Natural := 0;      --  1 .. 38
      Signed    : Boolean := False;
      Bytes     : Natural := 0;      --  bytes per entry value
      Offset    : Natural := 0;      --  byte offset of the column within an entry row
   end record;
   type Palette_Column_Array is array (1 .. Max_Palette_Columns) of Palette_Column;

   type Mapping is record
      Component : Natural := 0;      --  0-based codestream component
      Palette   : Boolean := False;
      Column    : Natural := 0;      --  0-based palette column
   end record;
   type Mapping_Array is array (1 .. JPEG2000.Max_Channels) of Mapping;

   type Definition is record
      Channel     : Natural := 0;    --  0-based channel (Cn)
      Kind        : Natural := 0;    --  Typ
      Association : Natural := 0;    --  Asoc
   end record;
   type Definition_Array is array (1 .. JPEG2000.Max_Channels) of Definition;

   type Container is record
      Is_JP2           : Boolean := False;
      Codestream_First : Int64 := 0;
      Codestream_Last  : Int64 := -1;
      Colour           : JPEG2000.Colour_Method := JPEG2000.No_Colour_Specification;
      Colour_Space     : Interfaces.Unsigned_32 := 0;
      ICC_First        : Int64 := 0;
      ICC_Length       : Int64 := 0;
      Palette_Entries  : Natural := 0;   --  0: no palette
      Palette_Columns  : Natural := 0;
      Columns          : Palette_Column_Array;
      Row_Bytes        : Natural := 0;
      Palette_First    : Int64 := 0;     --  first byte of the entry table
      Mappings         : Natural := 0;   --  0: no cmap
      Map              : Mapping_Array;
      Definitions      : Natural := 0;
      Defs             : Definition_Array;
   end record;

   --  Recognises a raw codestream or parses a JP2/JPX file down to its
   --  first codestream box.
   procedure Parse (S : in out Session; Data : Streams.Byte_Array; Item : out Container);

   --  Palette value at 0-based Entry and Column.
   function Palette_Value
     (Item : Container; Data : Streams.Byte_Array; Entry_Index, Column : Natural) return Int64;

end Jpeglib.Internal.J2K.Boxes;
