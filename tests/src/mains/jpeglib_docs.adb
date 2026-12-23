with Ada.Command_Line;
with Ada.Directories;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with Ada.Text_IO;

with Jpeglib_Tools;
with Project_Tools.Files;
with Project_Tools.Processes;
with Project_Tools.Release_Checks;

procedure Jpeglib_Docs is
   Root : constant String :=
     Project_Tools.Files.Find_Root_Upward
       (Ada.Directories.Current_Directory, "alire.toml");
   Errors : Natural := 0;

   procedure Require_File (Path : String) is
   begin
      if Root = "" or else not Project_Tools.Files.File_Exists (Project_Tools.Files.Join (Root, Path)) then
         Errors := Errors + 1;
         Ada.Text_IO.Put_Line (Ada.Text_IO.Standard_Error, "jpeglib_docs: missing " & Path);
      end if;
   end Require_File;

   procedure Require_Text (Path : String; Text : String) is
   begin
      if Root = "" or else not Project_Tools.Files.File_Contains (Project_Tools.Files.Join (Root, Path), Text) then
         Errors := Errors + 1;
         Ada.Text_IO.Put_Line
           (Ada.Text_IO.Standard_Error,
            "jpeglib_docs: " & Path & " does not mention " & Text);
      end if;
   end Require_Text;

   --  GNATdoc over every specification of the library: no warning and no error may remain. Lines that start
   --  with "<" are gnatdoc's debug dumps of a construct; they report nothing.
   procedure Require_GNATdoc_Clean is
      package P renames Project_Tools.Processes;
      Alr    : constant String := P.Locate_Command ("alr");
      Status : aliased Integer := -1;
      --  The start of GNATdoc's output, shown when it fails without a warning.
      Said   : Ada.Strings.Unbounded.Unbounded_String;
      Bad    : Natural := 0;
   begin
      if Alr = "" then
         Errors := Errors + 1;
         Ada.Text_IO.Put_Line (Ada.Text_IO.Standard_Error, "jpeglib_docs: alr not found for GNATdoc");
         return;
      end if;
      Project_Tools.Files.Delete_Tree (Project_Tools.Files.Join (Root, "obj/gnatdoc"));
      Ada.Directories.Set_Directory (Root);
      declare
         Output : constant String :=
           P.Command_Output
             (Alr,
              P.Arguments
                ([P.Argument ("-n"), P.Argument ("exec"), P.Argument ("--"), P.Argument ("gnatdoc"),
                  P.Argument ("-P"), P.Argument ("jpeglib.gpr"), P.Argument ("--style"), P.Argument ("leading"),
                  P.Argument ("--generate"), P.Argument ("private"), P.Argument ("--backend"),
                  P.Argument ("html"), P.Argument ("--warnings"), P.Argument ("-O"),
                  P.Argument ("obj/gnatdoc")]),
              Status => Status'Access, Err_To_Out => True);
         First : Positive := Output'First;
      begin
         Said := Ada.Strings.Unbounded.To_Unbounded_String
           (Output (Output'First .. Natural'Min (Output'Last, Output'First + 999)));
         while First <= Output'Last loop
            declare
               Last : Natural := Ada.Strings.Fixed.Index (Output (First .. Output'Last), [ASCII.LF]);
            begin
               if Last = 0 then
                  Last := Output'Last + 1;
               end if;
               declare
                  Line : constant String := Output (First .. Last - 1);
               begin
                  if not (Line'Length > 0 and then Line (Line'First) = '<')
                    and then (Ada.Strings.Fixed.Index (Line, ": warning:") > 0
                              or else Ada.Strings.Fixed.Index (Line, ": error:") > 0
                              or else Ada.Strings.Fixed.Index (Line, "internal error") > 0)
                  then
                     Bad := Bad + 1;
                     if Bad <= 20 then
                        Ada.Text_IO.Put_Line (Ada.Text_IO.Standard_Error, "jpeglib_docs: gnatdoc: " & Line);
                     end if;
                  end if;
               end;
               First := Last + 1;
            end;
         end loop;
      end;
      if Status /= 0 or else Bad > 0 then
         Errors := Errors + 1;
         Ada.Text_IO.Put_Line
           (Ada.Text_IO.Standard_Error,
            "jpeglib_docs: GNATdoc exit" & Integer'Image (Status) & "," & Natural'Image (Bad)
            & " warning(s) or error(s)");
         if Bad = 0 then
            --  A failure without a warning (gnatdoc missing, a project error): show what it said.
            Ada.Text_IO.Put_Line
              (Ada.Text_IO.Standard_Error,
               "jpeglib_docs: gnatdoc output: " & Ada.Strings.Unbounded.To_String (Said));
         end if;
      end if;
   end Require_GNATdoc_Clean;

   Stale : constant String :=
     (if Root = "" then "" else Project_Tools.Release_Checks.Stale_Doc_Scaffolding (Root));
begin
   if Root = "" then
      Ada.Text_IO.Put_Line (Ada.Text_IO.Standard_Error, "jpeglib_docs: run below the jpeglib tree");
      Ada.Command_Line.Set_Exit_Status
        (Ada.Command_Line.Exit_Status (Jpeglib_Tools.Code (Jpeglib_Tools.Invalid_Command)));
      return;
   end if;

   Require_File ("README.md");
   Require_File ("CONTRIBUTING.md");
   Require_File ("docs/ai_implementation_guide.md");
   Require_File ("docs/coefficient_decoding.md");
   Require_File ("docs/competitive_gap_matrix.md");
   Require_File ("docs/external_reference_matrix.md");
   Require_File ("docs/implementation_plan.md");
   Require_File ("docs/invariants.md");
   Require_File ("docs/proof_profile.md");
   Require_File ("docs/limits_and_safety.md");
   Require_File ("proof/jpeglib_proof.gpr");

   Require_Text ("README.md", "alr exec -- tests/bin/jpeglib_check");
   Require_Text ("README.md", "alr exec -- tests/bin/jpeglib_fuzz");
   Require_Text ("README.md", "alr exec -- tests/bin/jpeglib_benchmark");
   Require_Text ("README.md", "magick");
   Require_Text ("README.md", "ffmpeg");
   Require_Text ("README.md", "external_reference_matrix.md");
   Require_Text ("README.md", "jpeglib_decode_raw");
   Require_Text ("README.md", "ImageMagick-backed conformance");
   Require_Text ("README.md", "descriptor-only image view");
   Require_Text ("README.md", "Descriptor_Is_Valid");
   Require_Text ("README.md", "limits_and_safety.md");
   Require_Text ("README.md", "jpeglib_prove --run");
   Require_Text ("README.md", "jpeglib_complete");
   Require_Text ("README.md", "jpeglib_complete_plus");
   Require_Text ("README.md", "jpeglib_external_matrix");
   Require_Text ("README.md", "jpeglib_real_world --allow-empty");
   Require_Text ("README.md", "jpeglib_policy_matrix --allow-open");
   Require_Text ("README.md", "jpeglib_proof_matrix --allow-open");
   Require_Text ("README.md", "jpeglib_stress_matrix --allow-open");
   Require_Text ("README.md", "`project_tools` manifest checks");
   Require_Text ("README.md", "`Project_Tools.Release_Checks` tests GPR main inventory");
   Require_Text ("README.md", "../hostkit");
   Require_Text ("CONTRIBUTING.md", "alr exec -- tests/bin/jpeglib_check");
   Require_Text ("docs/external_reference_matrix.md", "Required native process oracle");
   Require_Text ("docs/external_reference_matrix.md", "required third-party `ffmpeg` oracle");
   Require_Text ("docs/external_reference_matrix.md", "required third-party `ffmpeg` RGB-conversion oracle");
   Require_Text ("docs/external_reference_matrix.md", "required compatibility-boundary check");
   Require_Text ("docs/external_reference_matrix.md", "Every external row has a final");
   Require_Text ("docs/external_reference_matrix.md", "jpeglib_decode_raw");
   Require_Text ("docs/external_reference_matrix.md", "oracle_matrix.txt");
   Require_Text ("docs/external_reference_matrix.md", "jpeglib_external_matrix");
   Require_Text ("docs/external_reference_matrix.md", "Arithmetic sequential/progressive DCT encode");
   Require_Text ("docs/external_reference_matrix.md", "including restarted artifacts");
   Require_Text ("docs/external_reference_matrix.md", "emitted restart markers");
   Require_Text
     ("docs/external_reference_matrix.md",
      "Differential DCT, hierarchical DCT, and hierarchical lossless encode");
   Require_Text ("docs/proof_profile.md", "alr exec -- tests/bin/jpeglib_prove --run");
   Require_Text ("docs/proof_profile.md", "current proof boundary");
   Require_Text ("docs/proof_profile.md", "Jpeglib.Internal.Checked_Arithmetic");
   Require_Text ("docs/proof_profile.md", "Jpeglib.Images");
   Require_Text ("docs/proof_profile.md", "Descriptor_Is_Valid");
   Require_Text ("docs/proof_profile.md", "overflow-safe row-span rejection");
   Require_Text ("docs/proof_profile.md", "jpeglib_release");
   Require_Text ("docs/proof_profile.md", "Jpeglib.Internal.Ownership");
   Require_Text ("docs/proof_profile.md", "Reserve_State");
   Require_Text ("docs/proof_profile.md", "Jpeglib.Capabilities");
   Require_Text ("docs/proof_profile.md", "Jpeglib.Internal.Markers");
   Require_Text ("docs/proof_profile.md", "Jpeglib.Internal.Restarts");
   Require_Text ("docs/proof_profile.md", "Jpeglib.Internal.Library_Policy");
   Require_Text ("docs/proof_profile.md", "library-complete proof expansion matrix is closed");
   Require_Text ("docs/proof_profile.md", "unproved checks");
   Require_Text ("docs/proof_profile.md", "docs/limits_and_safety.md");
   Require_Text ("docs/proof_profile.md", "proof_expansion_matrix.txt");
   Require_Text ("docs/proof_profile.md", "jpeglib_proof_matrix --allow-open");
   Require_Text ("docs/limits_and_safety.md", "SPARK-proved descriptor arithmetic");
   Require_Text ("docs/limits_and_safety.md", "runtime-checked access-bearing views");
   Require_Text ("docs/limits_and_safety.md", "Unchecked_Access");
   Require_Text ("docs/limits_and_safety.md", "configured output byte limits");
   Require_Text ("docs/implementation_plan.md", "Jpeglib.Capabilities.Baseline_Encode");
   Require_Text ("docs/implementation_plan.md", "jpeglib_conformance");
   Require_Text ("docs/implementation_plan.md", "native process oracle");
   Require_Text ("docs/implementation_plan.md", "ffmpeg");
   Require_Text ("docs/implementation_plan.md", "baseline/progressive CMYK/YCCK rows require `ffmpeg`");
   Require_Text ("docs/implementation_plan.md", "lossless Huffman grayscale/RGB rows");
   Require_Text ("docs/implementation_plan.md", "including restarted artifacts");
   Require_Text ("docs/implementation_plan.md", "ImageMagick-generated baseline/progressive");
   Require_Text ("docs/implementation_plan.md", "RGB 4x3/5x2/17x9/9x17");
   Require_Text ("docs/implementation_plan.md", "grayscale 5x3/4x4/17x1/2x17");
   Require_Text ("docs/implementation_plan.md", "Jpeglib.Images");
   Require_Text ("docs/implementation_plan.md", "Jpeglib.Internal.Ownership");
   Require_Text ("docs/implementation_plan.md", "Jpeglib.Capabilities");
   Require_Text ("docs/implementation_plan.md", "Jpeglib.Internal.Markers");
   Require_Text ("docs/implementation_plan.md", "Jpeglib.Internal.Restarts");
   Require_Text ("docs/implementation_plan.md", "skipped declared SPARK bodies");
   Require_Text ("docs/implementation_plan.md", "Library-Complete Status");
   Require_Text ("docs/implementation_plan.md", "real-world interoperability corpus");
   Require_Text ("docs/implementation_plan.md", "Library-Complete Roadmap");
   Require_Text ("docs/implementation_plan.md", "Phase LC1: External Oracle Closure");
   Require_Text ("docs/implementation_plan.md", "jpeglib_external_matrix");
   Require_Text ("docs/implementation_plan.md", "Phase LC2: Real-World Corpus");
   Require_Text ("docs/implementation_plan.md", "jpeglib_real_world --allow-empty");
   Require_Text ("docs/implementation_plan.md", "Phase LC3: Complete Public API Policy Matrix");
   Require_Text ("docs/implementation_plan.md", "jpeglib_policy_matrix --allow-open");
   Require_Text ("docs/implementation_plan.md", "Phase LC4: Proof Expansion");
   Require_Text ("docs/implementation_plan.md", "jpeglib_proof_matrix --allow-open");
   Require_Text ("docs/implementation_plan.md", "Phase LC5: Streaming and Large-Image Completeness");
   Require_Text ("docs/implementation_plan.md", "jpeglib_stress_matrix --allow-open");
   Require_Text ("docs/implementation_plan.md", "Phase LC6: Release Completeness Gate");
   Require_Text ("docs/implementation_plan.md", "Maintain `jpeglib_complete`");
   Require_Text ("docs/implementation_plan.md", "pin-free root Alire manifest");
   Require_Text ("docs/implementation_plan.md", "../project_tools");
   Require_Text ("docs/implementation_plan.md", "tests GPR main inventory");
   Require_Text ("docs/invariants.md", "RELEASE-MANIFEST-001");
   Require_Text ("docs/invariants.md", "RELEASE-TOOLS-001");
   Require_Text ("docs/proof_profile.md", "Jpeglib.Internal.Segments");
   Require_Text ("docs/implementation_plan.md", "jpeglib_fuzz");
   Require_Text ("docs/implementation_plan.md", "jpeglib_benchmark");
   Require_Text ("docs/implementation_plan.md", "jpeglib_complete_plus");
   Require_Text ("docs/competitive_gap_matrix.md", "explicitly out of scope");
   Require_Text ("docs/competitive_gap_matrix.md", "tests/fixtures/complete_plus/gap_matrix.txt");
   Require_Text ("docs/competitive_gap_matrix.md", "Jpeglib.Transforms");
   Require_Text ("docs/implementation_plan.md", "Jpeglib.Encoding.Add_Metadata_Segment");
   Require_Text ("docs/invariants.md", "ARITH-001");
   Require_Text ("docs/invariants.md", "ARITH-002");
   Require_Text ("docs/invariants.md", "ARITH-003");
   Require_Text ("docs/invariants.md", "ARITH-004");
   Require_Text ("docs/invariants.md", "ARITH-005");
   Require_Text ("docs/invariants.md", "ARITH-006");
   Require_Text ("docs/invariants.md", "ARITH-007");
   Require_Text ("docs/invariants.md", "ARITH-008");
   Require_Text ("docs/invariants.md", "ARITH-009");
   Require_Text ("docs/invariants.md", "ARITH-010");
   Require_Text ("docs/invariants.md", "ARITH-011");
   Require_Text ("docs/invariants.md", "ARITH-012");
   Require_Text ("docs/invariants.md", "ARITH-013");
   Require_Text ("docs/invariants.md", "ARITH-014");
   Require_Text ("docs/invariants.md", "ARITH-015");
   Require_Text ("docs/invariants.md", "ARITH-016");
   Require_Text ("docs/invariants.md", "ARITH-017");
   Require_Text ("docs/invariants.md", "ARITH-018");
   Require_Text ("docs/invariants.md", "IMAGE-VALID-001");
   Require_Text ("docs/invariants.md", "POLICY-001");
   Require_Text ("docs/invariants.md", "foundation.images.descriptor_overflow");
   Require_Text ("docs/invariants.md", "ENCODE-011");
   Require_Text ("docs/invariants.md", "COEFF-007");
   Require_Text ("docs/invariants.md", "IMAGE-010");
   Require_Text ("docs/invariants.md", "IMAGE-013");
   Require_Text ("docs/invariants.md", "IMAGE-014");
   Require_Text ("docs/invariants.md", "IMAGE-015");
   Require_Text ("docs/invariants.md", "META-009");
   Require_Text ("docs/invariants.md", "META-010");
   Require_Text ("docs/invariants.md", "ADV-001");
   Require_Text ("docs/invariants.md", "MEM-OWNER-001");
   Require_Text ("README.md", "YCCK");
   Require_Text ("README.md", "V1 mode/format matrix");
   Require_Text ("README.md", "SOF zero-height/DNL-defined images");
   Require_Text ("CHANGELOG.md", "public V1 encode mode/format matrix");
   Require_Text ("CHANGELOG.md", "Photoshop_APP13");
   Require_Text ("README.md", "APP13 Photoshop");
   Require_Text ("docs/invariants.md", "APP13 Photoshop");
   Require_Text ("docs/implementation_plan.md", "Photoshop APP13");
   Require_Text ("docs/invariants.md", "foundation.encoder.encode_rgb_roundtrip");
   Require_Text ("docs/coefficient_decoding.md", "Jpeglib.Capabilities.Coefficients");

   Require_GNATdoc_Clean;

   if Stale /= "" then
      Errors := Errors + 1;
      Ada.Text_IO.Put_Line
        (Ada.Text_IO.Standard_Error,
         "jpeglib_docs: stale documentation scaffolding remains:");
      Ada.Text_IO.Put_Line (Ada.Text_IO.Standard_Error, Stale);
   end if;

   if Errors = 0 then
      Ada.Text_IO.Put_Line ("jpeglib_docs: documentation checks passed");
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Success);
   else
      Ada.Text_IO.Put_Line
        (Ada.Text_IO.Standard_Error,
         "jpeglib_docs: " & Natural'Image (Errors) & " documentation issue(s)");
      Ada.Command_Line.Set_Exit_Status
        (Ada.Command_Line.Exit_Status (Jpeglib_Tools.Code (Jpeglib_Tools.Documentation_Failure)));
   end if;
end Jpeglib_Docs;
