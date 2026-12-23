with Interfaces;
with Jpeglib.Streams;

--  @summary
--  The JP2 file format (ISO/IEC 15444-1 Annex I): the signature, ftyp and
--  jp2h boxes (ihdr, colr, pclr, cmap, cdef) and the first codestream box.
--  @description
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

   --  The most palette columns (NPC) a pclr box may have.
   Max_Palette_Columns : constant := JPEG2000.Max_Channels;

   --  The format of one palette column (B of the pclr box).
   --  @field Signed Whether the column's values are signed.
   type Palette_Column is record
      Precision : Natural := 0;      --  1 .. 38
      Signed    : Boolean := False;
      Bytes     : Natural := 0;      --  bytes per entry value
      Offset    : Natural := 0;      --  byte offset of the column within an entry row
   end record;
   --  The columns of a palette, 1-based; the first Palette_Columns are used.
   type Palette_Column_Array is array (1 .. Max_Palette_Columns) of Palette_Column;

   --  One cmap entry: the source of an output channel.
   --  @field Palette Whether the channel is a palette column indexed by Component (MTYP 1)
   --  rather than Component itself (MTYP 0).
   type Mapping is record
      Component : Natural := 0;      --  0-based codestream component
      Palette   : Boolean := False;
      Column    : Natural := 0;      --  0-based palette column
   end record;
   --  The cmap entries in channel order, 1-based; the first Mappings are used.
   type Mapping_Array is array (1 .. JPEG2000.Max_Channels) of Mapping;

   --  One cdef entry.
   type Definition is record
      Channel     : Natural := 0;    --  0-based channel (Cn)
      Kind        : Natural := 0;    --  Typ
      Association : Natural := 0;    --  Asoc
   end record;
   --  The cdef entries in box order, 1-based; the first Definitions are used.
   type Definition_Array is array (1 .. JPEG2000.Max_Channels) of Definition;

   --  The EP words of an enumerated colr box (CIELab: 7, CIEJab: 6).
   type Parameter_Array is array (1 .. 7) of Interfaces.Unsigned_32;

   --  What the container says about the first codestream. Offsets are indices into the parsed data.
   --  @field Is_JP2 The data is a JP2 or JPX file rather than a raw codestream.
   --  @field Parameters The EP words, the first Parameter_Count of them.
   --  @field Has_Pixel_Format A pxfm box applies.
   --  @field Fragment_Count The number of fragments in the flst box.
   --  @field Codestream_First First byte of the codestream (unless Fragmented).
   --  @field Codestream_Last Last byte of the codestream (unless Fragmented).
   --  @field Colour The colour specification method of the chosen colr box.
   --  @field Colour_Space EnumCS of the chosen box, when Colour is Enumerated.
   --  @field ICC_First First byte of the ICC profile, when Colour is an ICC method.
   --  @field ICC_Length Length of the ICC profile in bytes.
   --  @field Palette_Columns NPC: the number of palette columns.
   --  @field Columns The format of each palette column.
   --  @field Row_Bytes Bytes in one palette entry (one value of every column).
   --  @field Map The cmap entries, the first Mappings of them.
   --  @field Definitions The number of cdef entries; 0: no cdef.
   --  @field Defs The cdef entries, the first Definitions of them.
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
   --  @param S The session; malformed or unsupported input fails through it (raising Decode_Failure).
   --  @param Data The whole input.
   --  @param Item What the container describes.
   procedure Parse (S : in out Session; Data : Streams.Byte_Array; Item : out Container);

   --  Copies the fragments of a fragmented codestream (Item.Fragmented),
   --  in order, into Code (Item.Fragment_Total bytes).
   --  @param S The session, which counts the copied bytes for cancellation.
   --  @param Data The whole input, as given to Parse.
   --  @param Item The parsed container.
   --  @param Code The assembled codestream.
   procedure Assemble
     (S : in out Session; Data : Streams.Byte_Array; Item : Container; Code : out Streams.Byte_Array)
   with Pre => Item.Fragmented and then Code'Length = Item.Fragment_Total;

   --  Palette value at 0-based Entry and Column.
   --  @param Item The parsed container, which has a palette.
   --  @param Data The whole input, as given to Parse.
   --  @param Entry_Index The 0-based entry, below Item.Palette_Entries.
   --  @param Column The 0-based column, below Item.Palette_Columns.
   --  @return The value at the column's precision, sign-extended if the column is signed.
   function Palette_Value
     (Item : Container; Data : Streams.Byte_Array; Entry_Index, Column : Natural) return Int64;

end Jpeglib.Internal.J2K.Boxes;
