with Ada.Strings.Bounded;
--  @summary
--  Error and warning codes, their stable identifiers and diagnostic context.
--  @description
--  Every failure of the library is an Error value: a code, the code's stable
--  dotted identifier (Identifier_For) and the position where it was detected.
package Jpeglib.Errors is
   pragma Preelaborate;

   --  Bounded strings holding an identifier of at most 96 characters.
   package Identifiers is new Ada.Strings.Bounded.Generic_Bounded_Length (Max => 96);

   --  The reason an operation failed.
   --  @enum No_Error No failure (identifier "jpeg.ok").
   --  @enum Source_Read_Failed A source read failed (a memory source has no storage attached).
   --  @enum Source_Unexpected_EOI The input ended before the data being parsed was complete.
   --  @enum Source_Zero_Progress A source read or skip returned no bytes without reporting end of input.
   --  @enum Destination_Write_Failed A destination write failed (a buffer destination has no storage).
   --  @enum Marker_Expected A marker was required where other data was found.
   --  @enum Marker_Unexpected A marker appeared where it is not allowed.
   --  @enum Segment_Invalid_Length A marker segment or box length is invalid.
   --  @enum Segment_Boundary_Exceeded Parsing would run past the end of the enclosing segment or box.
   --  @enum Table_Invalid_Definition A quantization or other table definition is invalid.
   --  @enum Huffman_Invalid_Definition A Huffman table definition is invalid.
   --  @enum Frame_Invalid_Definition A frame (image) header is invalid.
   --  @enum Scan_Invalid_Definition A scan (or tile, coding style) header is invalid.
   --  @enum Entropy_Invalid_Category Entropy-coded data decodes to an invalid symbol or value.
   --  @enum Entropy_Unexpected_Marker A marker interrupted entropy-coded data.
   --  @enum Coefficient_Invalid_Encoding Coded coefficient data is invalid.
   --  @enum Restart_Invalid_State A restart marker is missing, out of sequence or misplaced.
   --  @enum Unsupported_Feature The input uses a feature this library does not implement.
   --  @enum Invalid_State An operation was called in a state that does not allow it, or inputs disagree.
   --  @enum Integer_Overflow A size or offset computation would overflow.
   --  @enum Pixel_Count_Exceeded A pixel, sample or similar count limit was exceeded.
   --  @enum Metadata_Limit_Exceeded A limit on metadata, segments, nesting or symbols was exceeded.
   --  @enum Output_Limit_Exceeded An output or working memory limit was exceeded, or caller storage is too small.
   --  @enum Operation_Cancelled The caller cancelled the operation.
   --  @enum Internal_Invariant_Failed A defect in the library: an internal check failed.
   type Error_Code is
     (No_Error,
      Source_Read_Failed,
      Source_Unexpected_EOI,
      Source_Zero_Progress,
      Destination_Write_Failed,
      Marker_Expected,
      Marker_Unexpected,
      Segment_Invalid_Length,
      Segment_Boundary_Exceeded,
      Table_Invalid_Definition,
      Huffman_Invalid_Definition,
      Frame_Invalid_Definition,
      Scan_Invalid_Definition,
      Entropy_Invalid_Category,
      Entropy_Unexpected_Marker,
      Coefficient_Invalid_Encoding,
      Restart_Invalid_State,
      Unsupported_Feature,
      Invalid_State,
      Integer_Overflow,
      Pixel_Count_Exceeded,
      Metadata_Limit_Exceeded,
      Output_Limit_Exceeded,
      Operation_Cancelled,
      Internal_Invariant_Failed);

   --  The kind of a non-fatal warning.
   --  @enum Generic_Warning A warning of no more specific kind.
   --  @enum Compatibility_Issue The input deviates from the standard but was accepted.
   --  @enum Recovery_Applied The decoder recovered from damaged input.
   --  @enum Data_Loss Part of the image could not be decoded.
   --  @enum Warnings_Suppressed Further warnings were dropped.
   type Warning_Code is
     (Generic_Warning,
      Compatibility_Issue,
      Recovery_Applied,
      Data_Loss,
      Warnings_Suppressed);

   --  How serious a warning is.
   --  @enum Informational No effect on the output.
   --  @enum Compatibility Non-standard input accepted.
   --  @enum Recovery Damaged input repaired or skipped.
   --  @enum Data_Loss Some output is missing or wrong.
   type Warning_Severity is (Informational, Compatibility, Recovery, Data_Loss);

   --  Where a diagnostic was detected; components that do not apply keep their defaults.
   --  @field Source Byte offset in the source.
   --  @field Destination Byte offset in the destination.
   --  @field Marker The marker being processed, or 0.
   --  @field Frame_Component Frame component index.
   --  @field Scan_Component Component index within the scan.
   --  @field Scan Scan number, or 0.
   --  @field MCU_R MCU row.
   --  @field MCU_C MCU column.
   --  @field Block Block index.
   --  @field Coefficient Coefficient index in zig-zag order.
   --  @field Detail A code-specific value, such as the offending symbol, count or limit.
   --  @field Underlying_Code An underlying code from a lower layer; meaningful when Has_Underlying_Code.
   --  @field Has_Underlying_Code Whether Underlying_Code is set.
   type Diagnostic_Context is record
      Source : Source_Offset := 0;
      Destination : Destination_Offset := 0;
      Marker : Marker_Code := 0;
      Frame_Component : Component_Index := Component_Index'First;
      Scan_Component : Component_Index := Component_Index'First;
      Scan : Scan_Number := 0;
      MCU_R : MCU_Row := 0;
      MCU_C : MCU_Column := 0;
      Block : Block_Index := 0;
      Coefficient : Coefficient_Index := 0;
      Detail : Long_Long_Integer := 0;
      Underlying_Code : Long_Long_Integer := 0;
      Has_Underlying_Code : Boolean := False;
   end record;

   --  An error: its code, identifier and context; the default is success.
   --  @field Code The error code.
   --  @field Identifier The stable dotted identifier, Identifier_For (Code) or a more specific one.
   --  @field Context Where the error was detected.
   type Error is record
      Code : Error_Code := No_Error;
      Identifier : Identifiers.Bounded_String := Identifiers.To_Bounded_String ("jpeg.ok");
      Context : Diagnostic_Context;
   end record;

   --  A non-fatal warning.
   --  @field Code The warning code.
   --  @field Identifier The stable dotted identifier.
   --  @field Severity How serious the warning is.
   --  @field Context Where the warning was detected.
   type Warning is record
      Code : Warning_Code := Generic_Warning;
      Identifier : Identifiers.Bounded_String := Identifiers.To_Bounded_String ("jpeg.warning");
      Severity : Warning_Severity := Informational;
      Context : Diagnostic_Context;
   end record;

   --  The stable dotted identifier of an error code.
   --  @param Code The error code.
   --  @return The identifier, such as "jpeg.marker.expected".
   function Identifier_For (Code : Error_Code) return String;
   --  Builds an error with the code's identifier.
   --  @param Code The error code.
   --  @param Context Where the error was detected.
   --  @return The error, with Identifier set to Identifier_For (Code).
   function Make (Code : Error_Code; Context : Diagnostic_Context := (others => <>)) return Error;
   --  Whether an error value reports a failure.
   --  @param Item The error.
   --  @return True unless Item.Code is No_Error.
   function Is_Fatal (Item : Error) return Boolean is (Item.Code /= No_Error);
end Jpeglib.Errors;
