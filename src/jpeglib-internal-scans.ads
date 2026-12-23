with Jpeglib.Internal.Frames;
with Jpeglib.Internal.Heap_Values;
with Jpeglib.Internal.Segments;
with Jpeglib.Results;

--  @summary
--  The JPEG scan header (SOS segment): its components, tables and spectral and approximation parameters.
package Jpeglib.Internal.Scans is
   pragma Preelaborate;

   --  One component of a scan.
   --  @field Frame_Component The index of the component in the frame header.
   --  @field DC_Table The DC (or lossless) entropy table destination (Td).
   --  @field AC_Table The AC entropy table destination (Ta).
   type Scan_Component is record
      Frame_Component : Component_Index := Component_Index'First;
      DC_Table : Huffman_Table_Index := 0;
      AC_Table : Huffman_Table_Index := 0;
   end record;

   --  The components of a scan in scan order; only the first Components entries are meaningful.
   type Scan_Component_Array is array (Component_Index) of Scan_Component;

   --  A parsed scan header, or the reason it is invalid.
   type Scan is private;

   --  Parses an SOS segment payload against the frame header.
   --  @param Frame The frame header; a failed frame makes the scan fail with the frame's status.
   --  @param Segment The SOS segment; it must be consumed exactly.
   --  @param Progressive Whether the frame is progressive (Ss, Se, Ah and Al checked as in G.1.1.1).
   --  @param Lossless Whether the frame is lossless: Se is 0, Ah is 0, and Ss is the predictor 1 .. 7, or 0
   --  in a differential lossless frame (T.81 Table B.3, note b); Al, the point transform, is 0 .. 15.
   --  @return The scan; Status reports Scan_Invalid_Definition for an invalid component count, an unknown
   --  or repeated component, a table destination above 3, parameters invalid for the process or trailing
   --  bytes, or the failure of reading the segment.
   function Parse_SOS
     (Frame : Frames.Frame;
      Segment : in out Segments.Segment_Reader;
      Progressive : Boolean := False;
      Lossless : Boolean := False) return Scan;

   --  Whether the scan header is valid.
   --  @param Item The scan.
   --  @return Success, or the failure found by Parse_SOS.
   function Status (Item : Scan) return Results.Result;
   --  The number of components in the scan (Ns).
   --  @param Item The scan.
   --  @return Ns, 1 .. the frame's component count.
   function Components (Item : Scan) return Component_Count;
   --  One component of the scan.
   --  @param Item The scan.
   --  @param Index The position in the scan, 1 .. Components (Item).
   --  @return The component's frame index and table destinations.
   function Component (Item : Scan; Index : Component_Index) return Scan_Component
     with Pre => Index <= Component_Index (Components (Item));
   --  The start of spectral selection (Ss); the predictor in a lossless scan.
   --  @param Item The scan.
   --  @return Ss.
   function Spectral_Start (Item : Scan) return Spectral_Selection_Index;
   --  The end of spectral selection (Se).
   --  @param Item The scan.
   --  @return Se.
   function Spectral_End (Item : Scan) return Spectral_Selection_Index;
   --  The successive approximation bit position high (Ah).
   --  @param Item The scan.
   --  @return Ah, 0 in a first scan of a band.
   function Successive_High (Item : Scan) return Successive_Approximation_Value;
   --  The successive approximation bit position low (Al); the point transform in a lossless scan.
   --  @param Item The scan.
   --  @return Al.
   function Successive_Low (Item : Scan) return Successive_Approximation_Value;

private
   --  A scan's components, on the heap: room for 255 is a kilobyte.
   package Component_Values is new Heap_Values (Scan_Component_Array);

   --  A scan header.
   --  @field Outcome Success, or why the header is invalid.
   --  @field Component_Total The number of scan components (Ns).
   --  @field Component_Items The scan components in scan order.
   --  @field Ss Start of spectral selection, or the lossless predictor.
   --  @field Se End of spectral selection.
   --  @field Ah Successive approximation bit position high.
   --  @field Al Successive approximation bit position low, or the lossless point transform.
   type Scan is record
      Outcome : Results.Result := Results.Success;
      Component_Total : Component_Count := 1;
      Component_Items : Component_Values.Value;
      Ss : Spectral_Selection_Index := 0;
      Se : Spectral_Selection_Index := 63;
      Ah : Successive_Approximation_Value := 0;
      Al : Successive_Approximation_Value := 0;
   end record;
end Jpeglib.Internal.Scans;
