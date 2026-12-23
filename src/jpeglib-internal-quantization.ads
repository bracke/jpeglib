with Jpeglib.Internal.Heap_Values;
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

   --  The most distinct tables the components of one frame are dequantized with. With four destinations a
   --  frame needs more only when DQT segments between its scans redefine destinations for components that
   --  have not been coded yet more than twelve times.
   Max_Frame_Tables : constant := 16;

   --  The tables the components of one frame are dequantized with (T.81 B.2.2): for each component, a copy
   --  of the table its destination Tqi held when the first scan containing the component began, kept for the
   --  rest of the frame however later DQT segments redefine Tqi; identical copies are shared.
   type Frame_Tables is private;

   --  Whether Component was latched with a table: it has been in a scan of the frame, and its destination
   --  held a table then.
   --  @param Tables The frame's tables.
   --  @param Component The frame component.
   --  @return True when Component_Table gives the component's table.
   function Has_Component_Table (Tables : Frame_Tables; Component : Component_Index) return Boolean;

   --  The table a component is dequantized with.
   --  @param Tables The frame's tables.
   --  @param Component The frame component.
   --  @return The table its destination held at the first scan containing it, in natural order.
   function Component_Table (Tables : Frame_Tables; Component : Component_Index) return Quantization_Table
     with Pre => Has_Component_Table (Tables, Component);

   --  Records that a scan containing Component begins with the tables State defines, Index being the
   --  component's destination Tqi. At the first scan containing Component its table is copied, or the
   --  component is marked as coded without one when Index holds none (Has_Component_Table stays False for
   --  the rest of the frame, which matters only to a caller that dequantizes). At a later scan the table at
   --  Index must still be the copy: T.81 B.2.2, Tqi "shall not be changed until all scans containing Ci have
   --  been completed". A DQT segment that redefines Index with the same values changes nothing; one that
   --  leaves different values there when another scan containing Component follows fails here, when that
   --  scan begins. Huffman and arithmetic conditioning tables may change between scans (T.81 B.2.4) and are
   --  not latched.
   --  @param Tables The frame's tables, updated.
   --  @param Component The frame component the scan contains.
   --  @param State The tables defined when the scan begins.
   --  @param Index The component's destination Tqi.
   --  @return Success; Table_Invalid_Definition (with the component, and the destination as detail) when a
   --  later scan containing a latched Component finds different values at Index, or none; Unsupported_Feature
   --  (detail Max_Frame_Tables) when the frame would need more than Max_Frame_Tables distinct tables.
   function Latch
     (Tables : in out Frame_Tables;
      Component : Component_Index;
      State : Quantization_State;
      Index : Quantization_Table_Index) return Results.Result;

private
   --  Which table destinations have been defined.
   type Table_Presence is array (Quantization_Table_Index) of Boolean;
   --  The table at each destination.
   type Table_Store is array (Quantization_Table_Index) of Quantization_Table;

   --  The tables at the destinations.
   --  @field Items Each destination's table; all ones until defined.
   type Table_Store_Data is record
      Items : Table_Store := [others => [others => 1]];
   end record;
   --  The tables of a Quantization_State on the heap.
   package Table_Values is new Heap_Values (Table_Store_Data);

   --  The defined tables.
   --  @field Present Whether each destination has been defined.
   --  @field Tables Each destination's table, on the heap; all ones until defined.
   type Quantization_State is record
      Present : Table_Presence := [others => False];
      Tables : Table_Values.Value;
   end record;

   --  A copy in Frame_Tables, or none.
   subtype Frame_Table_Slot is Natural range 0 .. Max_Frame_Tables;
   --  What Frame_Tables records for one component.
   --  @enum Not_Coded The component has not been in a scan of the frame yet.
   --  @enum Latched The component is dequantized with a copy.
   --  @enum Coded_Without_Table The component's destination held no table at its first scan.
   type Component_Latch is (Not_Coded, Latched, Coded_Without_Table);
   --  What each component has recorded.
   type Component_Latch_Array is array (Component_Index) of Component_Latch;
   --  Each component's copy.
   type Component_Slot_Array is array (Component_Index) of Frame_Table_Slot;
   --  The copies.
   type Frame_Table_Store is array (1 .. Max_Frame_Tables) of Quantization_Table;

   --  The copies and which component uses which.
   --  @field Used How many copies Tables holds.
   --  @field Tables The copies, 1 .. Used.
   --  @field State What each component has recorded.
   --  @field Slot With Latched, the component's copy.
   type Frame_Table_Data is record
      Used : Frame_Table_Slot := 0;
      Tables : Frame_Table_Store := [others => [others => 1]];
      State : Component_Latch_Array := [others => Not_Coded];
      Slot : Component_Slot_Array := [others => 0];
   end record;

   --  Frame_Table_Data on the heap: it is over five kilobytes.
   package Frame_Table_Values is new Heap_Values (Frame_Table_Data);

   --  The copies, held on the heap.
   --  @field Data The copies and which component uses which.
   type Frame_Tables is record
      Data : Frame_Table_Values.Value;
   end record;
end Jpeglib.Internal.Quantization;
