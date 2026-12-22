with Ada.Characters.Handling;

package body Jpeglib_Testing.J2K_Cases is

   package W renames Jpeglib_Testing.J2K_Writer;

   function Params_For (Id : Case_Id) return J2K_Writer.Params is
      P : W.Params;
   begin
      P.Width := 37;
      P.Height := 29;
      case Id is
         when Bypass => P.Style := 1;
         when Reset_Contexts => P.Style := 2;
         when Terminate_All => P.Style := 4;
         when Vertically_Causal => P.Style := 8;
         when Predictable => P.Style := 16;
         when Segmentation_Symbols => P.Style := 32;
         when All_Styles_Layers =>
            P.Style := 63;
            P.Layers := 3;
         when Bypass_Terminate_Layers =>
            P.Style := 5;
            P.Layers := 4;
         when Bypass_Causal_16_Bit =>
            P.Style := 1 + 4 + 8;
            P.Block_W := 3;
            P.Block_H := 5;
            P.Comp (1).Precision := 16;
            P.Layers := 5;
         when Region_Of_Interest =>
            P.Comp (1).ROI := True;
         when PPM_Tiles =>
            P.Packed := W.PPM_Headers;
            P.Components := 2;
            P.Layers := 2;
            P.Tile_W := 16;
            P.Tile_H := 16;
         when PPT_Interleaved_Parts =>
            P.Packed := W.PPT_Headers;
            P.Components := 2;
            P.Layers := 2;
            P.Tile_W := 16;
            P.Tile_H := 16;
            P.Parts_Per_Tile := 3;
            P.Interleave_Parts := True;
         when Progression_Changes =>
            P.Components := 3;
            P.Layers := 3;
            P.Changes := 2;
            P.Change_Table (1) := (RS => 0, CS => 0, LYE => 1, RE => 2, CE => 3, Order => W.LRCP);
            P.Change_Table (2) := (RS => 0, CS => 0, LYE => 3, RE => 3, CE => 3, Order => W.RPCL);
         when MCT_Markers_Offsets =>
            P.Components := 3;
            P.MCT := True;
            P.Extra_Markers := True;
            P.SOP := True;
            P.EPH := True;
            P.Tile_W := 10;
            P.Tile_H := 12;
            P.Tile_X0 := 1;
            P.Tile_Y0 := 2;
            P.X0 := 3;
            P.Y0 := 4;
            P.Parts_Per_Tile := 2;
            P.Interleave_Parts := True;
         when Signed_16_Bit =>
            P.Comp (1).Precision := 16;
            P.Comp (1).Signed := True;
            P.Layers := 2;
         when Subsampled_Tiles =>
            P.Components := 3;
            P.Comp (2).XR := 2;
            P.Comp (2).YR := 2;
            P.Comp (3).XR := 2;
            P.Comp (3).YR := 2;
            P.Width := 38;
            P.Height := 30;
            P.Order := W.RPCL;
            P.Tile_W := 16;
            P.Tile_H := 12;
         when Subsampled_411 =>
            P.Components := 3;
            P.Comp (2).XR := 4;
            P.Comp (3).XR := 4;
            P.Width := 40;
            P.Height := 30;
            P.Order := W.PCRL;
            P.Layers := 2;
         when Precision_38_Bit =>
            P.Comp (1).Precision := 38;
            P.Levels := 0;
            P.Guard := 7;
            P.Layers := 2;
         when Signed_20_Bit =>
            P.Comp (1).Precision := 20;
            P.Comp (1).Signed := True;
            P.Layers := 2;
         when Precision_1_Bit =>
            P.Comp (1).Precision := 1;
            P.Levels := 1;
         when Mixed_Subsampling_Signed =>
            P.Components := 3;
            P.Comp (2).XR := 2;
            P.Comp (2).YR := 3;
            P.Comp (3).XR := 3;
            P.Comp (3).YR := 1;
            P.Comp (2).Signed := True;
            P.Comp (3).Precision := 12;
            P.X0 := 5;
            P.Y0 := 7;
            P.Order := W.CPRL;
         when Plain_Gray =>
            null;
         when Single_Level_Zero =>
            P.Levels := 0;
            P.Width := 5;
            P.Height := 3;
      end case;
      return P;
   end Params_For;

   function File_Name (Id : Fixture_Case) return String is
      Name : String := Ada.Characters.Handling.To_Lower (Case_Id'Image (Id));
   begin
      for C of Name loop
         if C = '_' then
            C := '-';
         end if;
      end loop;
      return "writer-" & Name & ".j2k";
   end File_Name;

end Jpeglib_Testing.J2K_Cases;
