with Project_Tools.Processes;

--  @summary
--  The bytes an external tool (ffmpeg, ImageMagick) writes, read back from a scratch file.
--  @description
--  Project_Tools.Processes.Command_Output returns standard output without a final line feed byte
--  (GNAT.Expect.Get_Command_Output drops it), so a decoded picture whose last sample is 16#0A# came back
--  one byte short. The tools are told to write to a file instead, and the file is read whole.
package Jpeglib_Testing.Tool_Output is

   --  A path in the temporary directory, unique to this process and call: "jpeglib-", Label with every
   --  character other than a letter, a digit, '-' or '.' replaced by '-', the process id, a counter, then
   --  "." and Extension.
   --  @param Label What the file is for.
   --  @param Extension The file name extension, without the dot.
   --  @return The path; no file is created.
   function Scratch_Path (Label : String; Extension : String) return String;

   --  Run Program with Arguments, one of which names Path as its output file, feeding Input on standard
   --  input, and return the bytes the program wrote to Path, one character a byte. Path is deleted before
   --  the run and after it; the program's standard output is ignored.
   --  @param Program The executable.
   --  @param Arguments Its arguments.
   --  @param Path The output file the arguments name, from Scratch_Path.
   --  @param Status The program's exit status.
   --  @param Input Standard input for the program; empty for none.
   --  @return The contents of Path, or "" when the program wrote no file.
   function File_Output
     (Program : String;
      Arguments : Project_Tools.Processes.Argument_Vectors.Vector;
      Path : String;
      Status : out Integer;
      Input : String := "") return String;

end Jpeglib_Testing.Tool_Output;
