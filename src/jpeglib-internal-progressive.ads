with Jpeglib.Internal.Frames;
with Jpeglib.Internal.Heap_Values;
with Jpeglib.Internal.Scans;
with Jpeglib.Results;

--  @summary
--  Checks of the sequence of scans in a progressive DCT frame.
--  @description
--  Scan_State records, per component and coefficient, whether a first scan
--  has coded it and the point transform (Al) of its latest scan, so that
--  Accept_Scan refuses a repeated first scan or a refinement scan that does
--  not continue from the previous one.
package Jpeglib.Internal.Progressive is
   pragma Preelaborate;

   --  The coefficients coded so far in a progressive frame.
   type Scan_State is private;

   --  Forget every scan.
   --  @param State Becomes the state before the first scan.
   procedure Reset (State : out Scan_State);

   --  Check a progressive scan against the scans before it and record it.
   --  @param State The scans so far; updated for each coefficient accepted.
   --  @param Frame The frame; must be progressive.
   --  @param Scan The scan header.
   --  @return Success; the frame's or scan's failure; or Scan_Invalid_Definition for a non-progressive
   --  frame, a first scan (Ah = 0) of a coefficient already coded, or a refinement of a coefficient not
   --  yet coded or whose Ah is not the previous Al.
   function Accept_Scan
     (State : in out Scan_State;
      Frame : Frames.Frame;
      Scan : Scans.Scan) return Results.Result;

   --  Whether a scan has coded a coefficient of a component.
   --  @param State The scans so far.
   --  @param Component The frame component.
   --  @param Coefficient The coefficient, in zig-zag order.
   --  @return True once an accepted scan has covered it.
   function Coefficient_Seen
     (State : Scan_State;
      Component : Component_Index;
      Coefficient : Coefficient_Index) return Boolean;

private
   --  A flag per component and coefficient.
   type Coefficient_Flag_Array is array (Component_Index, Coefficient_Index) of Boolean;
   --  A successive approximation bit position per component and coefficient.
   type Approximation_Array is array (Component_Index, Coefficient_Index) of Successive_Approximation_Value;

   --  The coefficients coded so far in a progressive frame.
   --  @field Seen Whether an accepted scan has covered the coefficient.
   --  @field Last_Low The Al of the latest accepted scan covering it.
   type Scan_Data is record
      Seen : Coefficient_Flag_Array := [others => [others => False]];
      Last_Low : Approximation_Array := [others => [others => 0]];
   end record;

   --  Scan_Data on the heap: it is 32 kilobytes.
   package Scan_Values is new Heap_Values (Scan_Data);

   --  The coefficients coded so far, held on the heap.
   --  @field Data What the scans accepted so far coded; nothing until one is accepted.
   type Scan_State is record
      Data : Scan_Values.Value;
   end record;
end Jpeglib.Internal.Progressive;
