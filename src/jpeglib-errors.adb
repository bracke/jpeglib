package body Jpeglib.Errors is
   --  Every identifier, end to end, and where each one lies: Make copies its
   --  slice, with no case, no secondary stack and no function returning
   --  an unconstrained string, since a source read makes one per byte.
   Names : constant String :=
     "jpeg.ok" & "jpeg.source.read_failed" & "jpeg.source.unexpected_eoi" & "jpeg.source.zero_progress" &
     "jpeg.destination.write_failed" & "jpeg.marker.expected" & "jpeg.marker.unexpected" &
     "jpeg.segment.invalid_length" & "jpeg.segment.boundary_exceeded" & "jpeg.table.invalid_definition" &
     "jpeg.huffman.invalid_definition" & "jpeg.frame.invalid_definition" & "jpeg.scan.invalid_definition" &
     "jpeg.entropy.invalid_category" & "jpeg.entropy.unexpected_marker" & "jpeg.coefficient.invalid_encoding" &
     "jpeg.restart.invalid_state" & "jpeg.feature.unsupported" & "jpeg.state.invalid" &
     "jpeg.security.integer_overflow" & "jpeg.limit.pixel_count_exceeded" & "jpeg.limit.metadata_bytes_exceeded" &
     "jpeg.limit.output_bytes_exceeded" & "jpeg.operation.cancelled" & "jpeg.internal.invariant_failed";

   type Name_Bounds is record
      First : Positive;
      Last : Positive;
   end record;

   Name_Of : constant array (Error_Code) of Name_Bounds :=
     [No_Error => (1, 7),
      Source_Read_Failed => (8, 30),
      Source_Unexpected_EOI => (31, 56),
      Source_Zero_Progress => (57, 81),
      Destination_Write_Failed => (82, 110),
      Marker_Expected => (111, 130),
      Marker_Unexpected => (131, 152),
      Segment_Invalid_Length => (153, 179),
      Segment_Boundary_Exceeded => (180, 209),
      Table_Invalid_Definition => (210, 238),
      Huffman_Invalid_Definition => (239, 269),
      Frame_Invalid_Definition => (270, 298),
      Scan_Invalid_Definition => (299, 326),
      Entropy_Invalid_Category => (327, 355),
      Entropy_Unexpected_Marker => (356, 385),
      Coefficient_Invalid_Encoding => (386, 418),
      Restart_Invalid_State => (419, 444),
      Unsupported_Feature => (445, 468),
      Invalid_State => (469, 486),
      Integer_Overflow => (487, 516),
      Pixel_Count_Exceeded => (517, 547),
      Metadata_Limit_Exceeded => (548, 581),
      Output_Limit_Exceeded => (582, 613),
      Operation_Cancelled => (614, 637),
      Internal_Invariant_Failed => (638, 667)];

   function Identifier_For (Code : Error_Code) return String is
     (Names (Name_Of (Code).First .. Name_Of (Code).Last));

   function Make (Code : Error_Code; Context : Diagnostic_Context := (others => <>)) return Error is
     ((Code => Code,
       Identifier => Identifiers.To_Bounded_String (Names (Name_Of (Code).First .. Name_Of (Code).Last)),
       Context => Context));
end Jpeglib.Errors;
