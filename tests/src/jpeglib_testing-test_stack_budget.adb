with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Exceptions;
with Ada.Strings.Unbounded;
with Ada.Text_IO;
with Ada.Unchecked_Deallocation;
with AUnit.Assertions;
with Jpeglib.JPEG2000;
with Jpeglib.Results;
with Jpeglib.Streams;
with Jpeglib_Testing.Fixtures;
with Project_Tools.Files;

package body Jpeglib_Testing.Test_Stack_Budget is
   use AUnit.Assertions;
   use Ada.Strings.Unbounded;

   package F renames Jpeglib_Testing.Fixtures;
   package J renames Jpeglib.JPEG2000;

   --  The stack every case must decode in.
   Budget_KiB : constant := 64;

   type Bytes_Access is access Jpeglib.Streams.Byte_Array;
   procedure Free is new Ada.Unchecked_Deallocation (Jpeglib.Streams.Byte_Array, Bytes_Access);
   type Samples_Access is access J.Sample_Array;
   procedure Free is new Ada.Unchecked_Deallocation (J.Sample_Array, Samples_Access);
   type Info_Access is access J.Header_Info;
   procedure Free is new Ada.Unchecked_Deallocation (J.Header_Info, Info_Access);

   --  The case a worker task runs, set before the task starts.
   Current : Positive := 1;
   Current_Data : Bytes_Access;

   type Work is access procedure (Passed : out Boolean; Message : out Unbounded_String);

   procedure Image_Case (Passed : out Boolean; Message : out Unbounded_String) is
      Item : F.Image_Fixture renames F.Image_Fixtures (Current);
      Check : constant F.Decode_Check := F.Decode_Image_File (F.Path_For (F.Project_Root, Item.Id), Item);
   begin
      Passed := Check.Passed;
      Message := Check.Message;
   end Image_Case;

   procedure Coefficient_Case (Passed : out Boolean; Message : out Unbounded_String) is
      Item : F.Fixture renames F.Coefficient_Fixtures (Current);
      Check : constant F.Decode_Check := F.Decode_File (F.Path_For (F.Project_Root, Item.Id), Item);
   begin
      Passed := Check.Passed;
      Message := Check.Message;
   end Coefficient_Case;

   --  The header lives on the heap: it is the caller's record, not the decoder's working storage.
   procedure JPEG2000_Case (Passed : out Boolean; Message : out Unbounded_String) is
      Info : Info_Access := new J.Header_Info;
      Samples : Samples_Access;
      Result : Jpeglib.Results.Result;
   begin
      J.Read_Header (Current_Data.all, (others => <>), Info.all, Result);
      if Jpeglib.Results.Succeeded (Result) then
         Samples := new J.Sample_Array (1 .. J.Sample_Index (J.Required_Length (Info.all)));
         J.Decode (Current_Data.all, (others => <>), Samples.all, Info.all, Result);
         Free (Samples);
      end if;
      Passed := Jpeglib.Results.Succeeded (Result);
      Message := To_Unbounded_String (Result.First_Error.Code'Image);
      Free (Info);
   end JPEG2000_Case;

   function Fits (Size_KiB : Positive; Action : not null Work; Message : out Unbounded_String) return Boolean is
      Passed : Boolean := False;
      Raised : Boolean := False;
   begin
      Message := Null_Unbounded_String;
      declare
         task Worker with Storage_Size => Size_KiB * 1_024;
         task body Worker is
         begin
            Action (Passed, Message);
         exception
            when Error : others =>
               Raised := True;
               Message := To_Unbounded_String (Ada.Exceptions.Exception_Information (Error));
         end Worker;
      begin
         null;
      end;
      return Passed and then not Raised;
   end Fits;

   --  In probe mode, runs the case once in a 4 MiB stack; otherwise asserts it decodes in Budget_KiB.
   procedure Check (Label : String; Action : not null Work) is
      Message : Unbounded_String;
   begin
      if Ada.Environment_Variables.Exists ("JPEGLIB_STACK_PROBE") then
         --  Built with the binder's -u switch, the run time reports each worker's peak stack use at exit,
         --  in this order.
         Ada.Text_IO.Put_Line ("stack case: " & Label & " "
                               & (if Fits (4_096, Action, Message) then "decoded" else To_String (Message)));
      else
         Assert (Fits (Budget_KiB, Action, Message),
                 Label & " does not decode in a" & Budget_KiB'Image & " KiB stack: " & To_String (Message));
      end if;
   end Check;

   procedure JPEG_Images (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      for Index in F.Image_Fixtures'Range loop
         Current := Index;
         Check (F.Name_Of (F.Image_Fixtures (Index).Id), Image_Case'Access);
      end loop;
   end JPEG_Images;

   procedure JPEG_Coefficients (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
   begin
      for Index in F.Coefficient_Fixtures'Range loop
         Current := Index;
         Check (F.Name_Of (F.Coefficient_Fixtures (Index).Id), Coefficient_Case'Access);
      end loop;
   end JPEG_Coefficients;

   procedure JPEG2000_Files (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Directory : constant String := Project_Tools.Files.Join (F.Project_Root, "tests/fixtures/jpeg2000");
      Search : Ada.Directories.Search_Type;
      Entry_Item : Ada.Directories.Directory_Entry_Type;
   begin
      Ada.Directories.Start_Search
        (Search, Directory, "*.j*", [Ada.Directories.Ordinary_File => True, others => False]);
      while Ada.Directories.More_Entries (Search) loop
         Ada.Directories.Get_Next_Entry (Search, Entry_Item);
         declare
            Simple : constant String := Ada.Directories.Simple_Name (Entry_Item);
            Extension : constant String := Ada.Directories.Extension (Simple);
         begin
            if Extension = "jp2" or else Extension = "j2k" then
               declare
                  Text : constant String := Project_Tools.Files.Read_Raw_File (Ada.Directories.Full_Name (Entry_Item));
               begin
                  Current_Data := new Jpeglib.Streams.Byte_Array (1 .. Text'Length);
                  for K in Current_Data'Range loop
                     Current_Data (K) := Jpeglib.Byte (Character'Pos (Text (Text'First + K - 1)));
                  end loop;
               end;
               Check (Simple, JPEG2000_Case'Access);
               Free (Current_Data);
            end if;
         end;
      end loop;
      Ada.Directories.End_Search (Search);
   end JPEG2000_Files;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("stack budget");
   end Name;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, JPEG_Images'Access, "stack_budget.jpeg_images");
      Register_Routine (T, JPEG_Coefficients'Access, "stack_budget.jpeg_coefficients");
      Register_Routine (T, JPEG2000_Files'Access, "stack_budget.jpeg2000_files");
   end Register_Tests;
end Jpeglib_Testing.Test_Stack_Budget;
