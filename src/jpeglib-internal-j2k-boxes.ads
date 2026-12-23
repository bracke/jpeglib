with Interfaces;
with Jpeglib.Streams;

--  The JP2 file format (ISO/IEC 15444-1 Annex I): the signature, ftyp and
--  jp2h boxes (ihdr, colr, pclr, cmap, cdef) and the first codestream box.
--  A raw codestream (starting with SOC) is recognised too. Files whose
--  brand is 'jpx ' (or, without brand 'jp2 ', that list 'jpx ' or 'jpxb'
--  as compatible) are read by the JPX rules of ISO/IEC 15444-2 Annex M
--  (ITU-T T.801 (06/2021)) as far as the first codestream needs them: the
--  colr box chosen by precedence among several (M.3.1, M.11.7.2), the
--  first Codestream Header box (jpch, M.11.6) and Compositing Layer Header
--  box (jplh, M.11.7) overriding the jp2h defaults (M.5.2.1), the Opacity
--  box (M.11.7.6), a Fragment Table (ftbl/flst, M.11.3) whose fragments lie
--  in the file, and the Reader Requirements box (rreq, M.11.1) checked for
--  consistency.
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

   type Parameter_Array is array (1 .. 7) of Interfaces.Unsigned_32;

   type Container is record
      Is_JP2           : Boolean := False;
      Is_JPX           : Boolean := False;   --  read by the JPX rules
      Has_Image        : Boolean := False;   --  an ihdr box was read
      Colour_Seen      : Boolean := False;   --  some colr box was read
      Colour_Usable    : Boolean := False;   --  the chosen colr box has method 1, 2 or 3
      Precedence       : Integer := 0;       --  PREC of the chosen box
      Approximation    : Natural := 0;       --  APPROX of the chosen box
      Parameter_Count  : Natural := 0;       --  EP words of the chosen enumerated box
      Parameters       : Parameter_Array := [others => 0];
      Has_Opacity      : Boolean := False;   --  an opct box applies
      Opacity_Type     : Natural := 0;       --  Otyp
      Chroma_Channels  : Natural := 0;       --  NCH
      Chroma_First     : Int64 := 0;         --  first CV byte
      Chroma_Last      : Int64 := -1;        --  last byte of the opct box
      Has_Pixel_Format : Boolean := False;
      Non_Integer      : Boolean := False;   --  a pxfm entry other than integer
      Fragmented       : Boolean := False;   --  the codestream is a fragment list
      Fragment_First   : Int64 := 0;         --  first {OFF, LEN, DR} tuple of the flst box
      Fragment_Count   : Natural := 0;
      Fragment_Total   : Int64 := 0;         --  sum of LEN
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

   --  Copies the fragments of a fragmented codestream (Item.Fragmented),
   --  in order, into Code (Item.Fragment_Total bytes).
   procedure Assemble
     (S : in out Session; Data : Streams.Byte_Array; Item : Container; Code : out Streams.Byte_Array)
   with Pre => Item.Fragmented and then Code'Length = Item.Fragment_Total;

   --  Palette value at 0-based Entry and Column.
   function Palette_Value
     (Item : Container; Data : Streams.Byte_Array; Entry_Index, Column : Natural) return Int64;

end Jpeglib.Internal.J2K.Boxes;
