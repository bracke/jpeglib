with Ada.Command_Line;
with Ada.Directories;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with Ada.Text_IO;

with Jpeglib;
with Jpeglib.Streams;

with Jpeglib_Testing.JBIG2_Cases;
with Jpeglib_Testing.JBIG2_Encoder;
with Jpeglib_Tools;
with Project_Tools.Files;
with Project_Tools.Processes;

--  Cross-checks the JBIG2 known-answer cases against Poppler: every case's
--  stream is wrapped in a one-page PDF as an image XObject with
--  /Filter /JBIG2Decode (and /JBIG2Globals), `pdfimages` extracts the image
--  as PBM, and the bitmap must equal the case's expected page. PDF image
--  samples are 0 = black for /DeviceGray, the inverse of JBIG2's 1 = black;
--  pdfimages writes PBM, where 1 = black again, so no inversion is needed in
--  the comparison (this is checked by the blank and black cases).
--
--  Usage: jpeglib_jbig2_oracle [work-directory]
procedure Jpeglib_JBIG2_Oracle is

   package Cases renames Jpeglib_Testing.JBIG2_Cases;
   package Enc renames Jpeglib_Testing.JBIG2_Encoder;
   use Ada.Strings.Unbounded;

   function Image (Value : Natural) return String is
     (Ada.Strings.Fixed.Trim (Natural'Image (Value), Ada.Strings.Both));

   function To_String (Data : Enc.Bytes) return String is
      Result : String (1 .. Natural (Data.Length));
   begin
      for K in Result'Range loop
         Result (K) := Character'Val (Natural (Data.Element (K)));
      end loop;
      return Result;
   end To_String;

   --  A one-page PDF drawing the JBIG2 image, with a valid cross-reference
   --  table.
   function PDF (Item : Cases.Case_Item) return String is
      Width   : constant String := Image (Item.Expected.Width);
      Height  : constant String := Image (Item.Expected.Height);
      Content : constant String := "q " & Width & " 0 0 " & Height & " 0 0 cm /Im0 Do Q";
      Has_Globals : constant Boolean := not Item.Globals.Is_Empty;
      Objects : array (1 .. 6) of Unbounded_String;
      Text    : Unbounded_String := To_Unbounded_String ("%PDF-1.5" & ASCII.LF);
      Offsets : array (1 .. 6) of Natural := [others => 0];
      Count   : constant Positive := (if Has_Globals then 6 else 5);
   begin
      Objects (1) := To_Unbounded_String ("<< /Type /Catalog /Pages 2 0 R >>");
      Objects (2) := To_Unbounded_String ("<< /Type /Pages /Kids [3 0 R] /Count 1 >>");
      Objects (3) := To_Unbounded_String
        ("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 " & Width & " " & Height
         & "] /Resources << /XObject << /Im0 4 0 R >> >> /Contents 5 0 R >>");
      Objects (4) := To_Unbounded_String
        ("<< /Type /XObject /Subtype /Image /Width " & Width & " /Height " & Height
         & " /ColorSpace /DeviceGray /BitsPerComponent 1 /Filter /JBIG2Decode"
         & (if Has_Globals then " /DecodeParms << /JBIG2Globals 6 0 R >>" else "")
         & " /Length " & Image (Natural (Item.Data.Length)) & " >>" & ASCII.LF & "stream" & ASCII.LF
         & To_String (Item.Data) & ASCII.LF & "endstream");
      Objects (5) := To_Unbounded_String
        ("<< /Length " & Image (Content'Length) & " >>" & ASCII.LF & "stream" & ASCII.LF & Content & ASCII.LF
         & "endstream");
      if Has_Globals then
         Objects (6) := To_Unbounded_String
           ("<< /Length " & Image (Natural (Item.Globals.Length)) & " >>" & ASCII.LF & "stream" & ASCII.LF
            & To_String (Item.Globals) & ASCII.LF & "endstream");
      end if;
      for K in 1 .. Count loop
         Offsets (K) := Length (Text);
         Append (Text, Image (K) & " 0 obj" & ASCII.LF & Objects (K) & ASCII.LF & "endobj" & ASCII.LF);
      end loop;
      declare
         Start : constant Natural := Length (Text);
      begin
         Append (Text, "xref" & ASCII.LF & "0 " & Image (Count + 1) & ASCII.LF & "0000000000 65535 f " & ASCII.LF);
         for K in 1 .. Count loop
            declare
               Number : constant String := Image (Offsets (K));
            begin
               Append (Text, [1 .. 10 - Number'Length => '0'] & Number & " 00000 n " & ASCII.LF);
            end;
         end loop;
         Append (Text, "trailer" & ASCII.LF & "<< /Size " & Image (Count + 1) & " /Root 1 0 R >>" & ASCII.LF
                 & "startxref" & ASCII.LF & Image (Start) & ASCII.LF & "%%EOF" & ASCII.LF);
      end;
      return To_String (Text);
   end PDF;

   --  The packed rows of a binary PBM file, or "" when it is not one of the
   --  expected size.
   function PBM_Rows (File : String; Width, Height : Natural) return String is
      Data     : constant String := Project_Tools.Files.Read_Raw_File (File);
      Position : Natural := Data'First;
      Fields   : Natural := 0;
      Values   : array (1 .. 2) of Natural := [0, 0];
   begin
      if Data'Length < 3 or else Data (Data'First .. Data'First + 1) /= "P4" then
         return "";
      end if;
      Position := Data'First + 2;
      while Fields < 2 loop
         while Position <= Data'Last and then Data (Position) in ' ' | ASCII.LF | ASCII.CR | ASCII.HT loop
            Position := Position + 1;
         end loop;
         if Position > Data'Last then
            return "";
         elsif Data (Position) = '#' then
            while Position <= Data'Last and then Data (Position) /= ASCII.LF loop
               Position := Position + 1;
            end loop;
         else
            Fields := Fields + 1;
            while Position <= Data'Last and then Data (Position) in '0' .. '9' loop
               Values (Fields) := Values (Fields) * 10 + Character'Pos (Data (Position)) - Character'Pos ('0');
               Position := Position + 1;
            end loop;
         end if;
      end loop;
      Position := Position + 1;   --  the single whitespace before the raster
      if Values (1) /= Width or else Values (2) /= Height
        or else Data'Last - Position + 1 /= (Width + 7) / 8 * Height
      then
         return "";
      end if;
      return Data (Position .. Data'Last);
   end PBM_Rows;

   function Expected_Rows (I : Enc.Image) return String is
      Rows   : constant Jpeglib.Streams.Byte_Array := Enc.Packed (I);
      Result : String (1 .. Rows'Length);
   begin
      for K in Rows'Range loop
         Result (K - Rows'First + 1) := Character'Val (Natural (Rows (K)));
      end loop;
      return Result;
   end Expected_Rows;

   Work : constant String :=
     (if Ada.Command_Line.Argument_Count >= 1 then Ada.Command_Line.Argument (1)
      else Project_Tools.Files.Join (Project_Tools.Files.Temp_Dir, "jpeglib_jbig2_oracle"));
   Poppler  : constant String := Project_Tools.Processes.Locate_Command ("pdfimages");
   MuPDF    : constant String := Project_Tools.Processes.Locate_Command ("mutool");
   Poppler_Failures, MuPDF_Failures : Natural := 0;
   Checked  : Natural := 0;
   All_Cases : constant Cases.Case_Vectors.Vector := Cases.All_Cases;

   --  Runs Program with Arguments and returns whether Output is the
   --  expected PBM bitmap.
   function Agrees
     (Program  : String;
      Items    : Project_Tools.Processes.Argument_Items;
      Output   : String;
      Expected : Enc.Image) return Boolean
   is
      Status : Integer;
   begin
      Project_Tools.Files.Delete_File_If_Present (Output);
      Status := Project_Tools.Processes.Run_Status
        (Program, Work, Program, Project_Tools.Processes.Arguments (Items), Quiet => True);
      return Status = 0 and then Ada.Directories.Exists (Output)
        and then PBM_Rows (Output, Expected.Width, Expected.Height) = Expected_Rows (Expected);
   end Agrees;

   use Project_Tools.Processes;
begin
   if Poppler = "" or else MuPDF = "" then
      Ada.Text_IO.Put_Line (Ada.Text_IO.Standard_Error,
                            "jpeglib_jbig2_oracle: pdfimages (Poppler) and mutool (MuPDF) are required");
      Ada.Command_Line.Set_Exit_Status
        (Ada.Command_Line.Exit_Status (Jpeglib_Tools.Code (Jpeglib_Tools.Conformance_Failure)));
      return;
   end if;
   if not Ada.Directories.Exists (Work) then
      Ada.Directories.Create_Path (Work);
   end if;
   for K in All_Cases.First_Index .. All_Cases.Last_Index loop
      declare
         Item   : constant Cases.Case_Item := All_Cases (K);
         Name   : constant String := To_String (Item.Name);
         Stem   : constant String := "case" & Image (K);
         File   : constant String := Project_Tools.Files.Join (Work, Stem & ".pdf");
         Prefix : constant String := Project_Tools.Files.Join (Work, Stem);
         By_Poppler, By_MuPDF : Boolean;
      begin
         Project_Tools.Files.Write_Raw_File (File, PDF (Item));
         --  Poppler: the image itself; MuPDF: the page rendered at 72 dpi,
         --  one device pixel per image sample, without anti-aliasing.
         By_Poppler := Agrees (Poppler, [Argument (File), Argument (Prefix)], Prefix & "-000.pbm", Item.Expected);
         By_MuPDF := Agrees
           (MuPDF, [Argument ("draw"), Argument ("-q"), Argument ("-r"), Argument ("72"), Argument ("-c"),
                    Argument ("mono"), Argument ("-o"), Argument (Prefix & "-mupdf.pbm"), Argument (File)],
            Prefix & "-mupdf.pbm", Item.Expected);
         Checked := Checked + 1;
         declare
            Poppler_Note : constant String := To_String (Item.Poppler_Note);
            MuPDF_Note   : constant String := To_String (Item.MuPDF_Note);
            Poppler_Ok   : constant Boolean := By_Poppler = (Poppler_Note = "");
            MuPDF_Ok     : constant Boolean := By_MuPDF = (MuPDF_Note = "");
         begin
            Poppler_Failures := Poppler_Failures + (if Poppler_Ok then 0 else 1);
            MuPDF_Failures := MuPDF_Failures + (if MuPDF_Ok then 0 else 1);
            Ada.Text_IO.Put_Line
              ((if Poppler_Ok and then MuPDF_Ok then "ok   " else "FAIL ") & Name
               & ": MuPDF " & (if By_MuPDF then "agrees" else "differs")
               & (if MuPDF_Note /= "" then " (known: " & MuPDF_Note & ")" else "")
               & "; Poppler " & (if By_Poppler then "agrees" else "differs")
               & (if Poppler_Note /= "" then " (known: " & Poppler_Note & ")" else ""));
         end;
      end;
   end loop;
   Ada.Text_IO.Put_Line ("jpeglib_jbig2_oracle:" & Checked'Image & " cases; unexpected MuPDF outcomes:"
                         & MuPDF_Failures'Image & ", unexpected Poppler outcomes:" & Poppler_Failures'Image);
   if MuPDF_Failures + Poppler_Failures > 0 then
      Ada.Command_Line.Set_Exit_Status
        (Ada.Command_Line.Exit_Status (Jpeglib_Tools.Code (Jpeglib_Tools.Conformance_Failure)));
   end if;
end Jpeglib_JBIG2_Oracle;
