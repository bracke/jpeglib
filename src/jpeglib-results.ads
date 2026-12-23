with Jpeglib.Errors;

--  @summary
--  The outcome of a library operation: success, or failure with its first error.
package Jpeglib.Results is
   pragma Preelaborate;

   --  Whether an operation succeeded.
   --  @enum Ok The operation succeeded.
   --  @enum Failed The operation failed; First_Error says why.
   type Status is (Ok, Failed);

   --  An operation's outcome.
   --  @field State Ok or Failed.
   --  @field First_Error The first error detected; No_Error when State is Ok.
   type Result is record
      State : Status := Ok;
      First_Error : Errors.Error := Errors.Make (Errors.No_Error);
   end record;

   --  A successful outcome.
   --  @return State Ok with No_Error.
   function Success return Result is ((State => Ok, First_Error => Errors.Make (Errors.No_Error)));
   --  A failed outcome for an error code without position context.
   --  @param Code The error code.
   --  @return State Failed with Errors.Make (Code).
   function Failure (Code : Errors.Error_Code) return Result is
     ((State => Failed, First_Error => Errors.Make (Code)));
   --  A failed outcome for a complete error.
   --  @param Item The error, with its context.
   --  @return State Failed with Item.
   function Failure (Item : Errors.Error) return Result is ((State => Failed, First_Error => Item));
   --  Whether an outcome is a success.
   --  @param Item The outcome.
   --  @return True when Item.State is Ok.
   function Succeeded (Item : Result) return Boolean is (Item.State = Ok);
end Jpeglib.Results;
