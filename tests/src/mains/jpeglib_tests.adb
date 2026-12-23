with Ada.Command_Line;
with Ada.Text_IO;
with AUnit;
with AUnit.Options;
with AUnit.Reporter.Text;
with AUnit.Run;
with Jpeglib_Testing.Name_Filters;
with Jpeglib_Testing.Suite;

--  AUnit's plain Test_Runner reports success however many assertions
--  failed, so a build server ticks a job green over a failing suite.
--  The outcome is carried in the exit status here instead.
--
--  Arguments select test routines: a routine runs when its name ("case : routine", as the report
--  prints it) contains one of them, ignoring case, for example `jpeglib_tests scan_order lossless`.
--  With no arguments the whole suite runs. Arguments that select nothing are a failure, so that a
--  mistyped name cannot pass.
procedure Jpeglib_Tests is
   use type AUnit.Status;

   function Run is new AUnit.Run.Test_Runner_With_Status (Jpeglib_Testing.Suite.All_Tests);
   Reporter : AUnit.Reporter.Text.Text_Reporter;
   Filter   : aliased Jpeglib_Testing.Name_Filters.Substring_Filter :=
     Jpeglib_Testing.Name_Filters.From_Command_Line;
   Options  : constant AUnit.Options.AUnit_Options :=
     (AUnit.Options.Default_Options with delta Filter => Filter'Unchecked_Access);
   Status   : AUnit.Status;
begin
   Status := Run (Reporter, Options);

   if Status /= AUnit.Success then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   elsif not Jpeglib_Testing.Name_Filters.Selected_Any then
      Ada.Text_IO.Put_Line (Ada.Text_IO.Standard_Error, "jpeglib_tests: no test routine matches the arguments");
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Jpeglib_Tests;
