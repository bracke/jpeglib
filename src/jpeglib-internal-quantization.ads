with Jpeglib.Internal.Segments;
with Jpeglib.Results;

--  @summary
--  JPEG quantization tables: the DQT segment parser and the Annex K tables scaled for an encoder quality.
package Jpeglib.Internal.Quantization is
   pragma Preelaborate;

   --  One quantizer step size; DQT values of 0 are rejected.
   type Quantization_Value is range 1 .. 65_535;
   --  A quantization table in natural (row-major) coefficient order.
   type Quantization_Table is array (Coefficient_Index) of Quantization_Value;

   --  The ITU-T T.81 Annex K luminance table scaled for an encoder quality (IJG scaling, values clamped to
   --  1 .. 255).
   --  @param Quality The quality, 1 .. 100; 50 gives the Annex K table unchanged.
   --  @return The scaled table in natural order.
   function Luma_Table_For_Quality (Quality : Positive) return Quantization_Table
     with Pre => Quality <= 100;
   --  The ITU-T T.81 Annex K chrominance table scaled for an encoder quality (IJG scaling, values clamped to
   --  1 .. 255).
   --  @param Quality The quality, 1 .. 100; 50 gives the Annex K table unchanged.
   --  @return The scaled table in natural order.
   function Chroma_Table_For_Quality (Quality : Positive) return Quantization_Table
     with Pre => Quality <= 100;

   --  The quantization tables defined so far in a decode.
   type Quantization_State is private;

   --  Whether a DQT segment has defined a table.
   --  @param State The defined tables.
   --  @param Index The table destination (Tq).
   --  @return True once a table has been defined at Index.
   function Has_Table (State : Quantization_State; Index : Quantization_Table_Index) return Boolean;
   --  A defined table.
   --  @param State The defined tables.
   --  @param Index The table destination (Tq).
   --  @return The most recently defined table at Index, in natural order.
   function Table (State : Quantization_State; Index : Quantization_Table_Index) return Quantization_Table
     with Pre => Has_Table (State, Index);

   --  Parses every table of a DQT segment payload and stores each in State as it is read.
   --  @param State The defined tables; tables read before a failure stay defined.
   --  @param Segment The DQT segment, read to its end on success.
   --  @return Success, Table_Invalid_Definition for a precision above 1 (16-bit), a destination above 3 or a
   --  zero value, or the failure of reading the segment.
   function Parse_DQT
     (State : in out Quantization_State;
      Segment : in out Segments.Segment_Reader) return Results.Result;

private
   --  Which table destinations have been defined.
   type Table_Presence is array (Quantization_Table_Index) of Boolean;
   --  The table at each destination.
   type Table_Store is array (Quantization_Table_Index) of Quantization_Table;

   --  The defined tables.
   --  @field Present Whether each destination has been defined.
   --  @field Tables Each destination's table; all ones until defined.
   type Quantization_State is record
      Present : Table_Presence := [others => False];
      Tables : Table_Store := [others => [others => 1]];
   end record;
end Jpeglib.Internal.Quantization;
