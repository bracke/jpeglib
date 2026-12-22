with Jpeglib_Testing.J2K_Writer;

--  The parameter sets the test encoder is run with. The Fixture cases are
--  also committed as codestreams under tests/fixtures/jpeg2000 (see its
--  MANIFEST.md); a test checks that encoding them again reproduces the
--  committed bytes exactly.
package Jpeglib_Testing.J2K_Cases is

   type Case_Id is
     (Bypass,
      Reset_Contexts,
      Terminate_All,
      Vertically_Causal,
      Predictable,
      Segmentation_Symbols,
      All_Styles_Layers,
      Bypass_Terminate_Layers,
      Bypass_Causal_16_Bit,
      Region_Of_Interest,
      PPM_Tiles,
      PPT_Interleaved_Parts,
      Progression_Changes,
      MCT_Markers_Offsets,
      Signed_16_Bit,
      Subsampled_Tiles,
      Subsampled_411,
      --  Not committed as fixtures: no installed decoder handles them.
      Precision_38_Bit,
      Signed_20_Bit,
      Precision_1_Bit,
      Mixed_Subsampling_Signed,
      Plain_Gray,
      Single_Level_Zero);

   subtype Fixture_Case is Case_Id range Bypass .. Subsampled_411;

   function Params_For (Id : Case_Id) return J2K_Writer.Params;
   function Seed_For (Id : Case_Id) return Natural is (Case_Id'Pos (Id) + 1);

   --  The fixture file name (without directory) of a fixture case.
   function File_Name (Id : Fixture_Case) return String;

end Jpeglib_Testing.J2K_Cases;
