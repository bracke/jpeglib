with Ada.Strings.Fixed;
with GNAT.OS_Lib;
with Project_Tools.Files;

package body Jpeglib_Testing.Tool_Output is

   Counter : Natural := 0;

   function Scratch_Path (Label : String; Extension : String) return String is
      function Image (Value : Integer) return String is
        (Ada.Strings.Fixed.Trim (Integer'Image (Value), Ada.Strings.Left));
      Name : String := Label;
   begin
      for Item of Name loop
         if Item not in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '.' then
            Item := '-';
         end if;
      end loop;
      Counter := Counter + 1;
      return
        Project_Tools.Files.Join
          (Project_Tools.Files.Temp_Dir,
           "jpeglib-" & Name & "-" & Image (GNAT.OS_Lib.Pid_To_Integer (GNAT.OS_Lib.Current_Process_Id)) & "-"
           & Image (Counter) & "." & Extension);
   end Scratch_Path;

   function File_Output
     (Program : String;
      Arguments : Project_Tools.Processes.Argument_Vectors.Vector;
      Path : String;
      Status : out Integer;
      Input : String := "") return String
   is
      Exit_Status : aliased Integer := -1;
   begin
      Project_Tools.Files.Delete_File_If_Present (Path);
      declare
         Ignored : constant String :=
           Project_Tools.Processes.Command_Output (Program, Arguments, Input => Input, Status => Exit_Status'Access);
         pragma Unreferenced (Ignored);
      begin
         null;
      end;
      Status := Exit_Status;
      if not Project_Tools.Files.File_Exists (Path) then
         --  Read_Raw_File raises Name_Error for a missing file.
         return "";
      end if;
      declare
         Samples : constant String := Project_Tools.Files.Read_Raw_File (Path);
      begin
         Project_Tools.Files.Delete_File_If_Present (Path);
         return Samples;
      end;
   end File_Output;

end Jpeglib_Testing.Tool_Output;
