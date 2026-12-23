with Jpeglib.Errors;
with Jpeglib.Internal.Restarts;
with Jpeglib.Results;

package body Jpeglib_Testing.Baseline_Scan_Encoder is
   use Jpeglib;

   package Bit_Streams renames Jpeglib.Internal.Bit_Streams;
   package Coefficients renames Jpeglib.Internal.Coefficients;
   package Frames renames Jpeglib.Internal.Frames;
   package Huffman renames Jpeglib.Internal.Huffman;
   package Restarts renames Jpeglib.Internal.Restarts;
   package Scans renames Jpeglib.Internal.Scans;

   subtype Block_Array is Coefficients.Block_Array;
   subtype Scan_Result is Coefficients.Scan_Result;

   function Invalid (Detail : Long_Long_Integer := 0) return Results.Result is
     (Results.Failure (Errors.Make (Errors.Coefficient_Invalid_Encoding, (Detail => Detail, others => <>))));

   function Missing_Table return Results.Result is
     (Results.Failure (Errors.Make (Errors.Huffman_Invalid_Definition, (others => <>))));

   --  Codes Blocks (Next_Block) with the tables of Scan_Component and advances Next_Block.
   function Encode_Component_Block
     (Bits : in out Bit_Streams.Bit_Writer;
      Tables : Huffman.Huffman_State;
      Scan_Component : Scans.Scan_Component;
      Predictors : in out Coefficients.Predictor_Array;
      Blocks : Block_Array;
      Next_Block : in out Natural) return Results.Result
   is
      DC_Compile : Huffman.Compile_Result;
      AC_Compile : Huffman.Compile_Result;
   begin
      if Next_Block > Blocks'Last then
         return Invalid (Detail => Long_Long_Integer (Next_Block));
      elsif not Huffman.Has_Table (Tables, Huffman.DC, Scan_Component.DC_Table)
        or else not Huffman.Has_Table (Tables, Huffman.AC, Scan_Component.AC_Table)
      then
         return Missing_Table;
      end if;

      DC_Compile := Huffman.Compile (Huffman.Definition (Tables, Huffman.DC, Scan_Component.DC_Table));
      if not Results.Succeeded (DC_Compile.Outcome) then
         return DC_Compile.Outcome;
      end if;

      AC_Compile := Huffman.Compile (Huffman.Definition (Tables, Huffman.AC, Scan_Component.AC_Table));
      if not Results.Succeeded (AC_Compile.Outcome) then
         return AC_Compile.Outcome;
      end if;

      declare
         Outcome : constant Results.Result :=
           Coefficients.Encode_Baseline_Block
             (Bits,
              DC_Compile.Table,
              AC_Compile.Table,
              Predictors (Scan_Component.Frame_Component),
              Blocks (Next_Block));
      begin
         if not Results.Succeeded (Outcome) then
            return Outcome;
         end if;
      end;

      Next_Block := Next_Block + 1;
      return Results.Success;
   end Encode_Component_Block;

   function Encode_Baseline_Scan
     (Frame : Jpeglib.Internal.Frames.Frame;
      Scan : Jpeglib.Internal.Scans.Scan;
      Tables : Jpeglib.Internal.Huffman.Huffman_State;
      Bits : in out Jpeglib.Internal.Bit_Streams.Bit_Writer;
      Blocks : Jpeglib.Internal.Coefficients.Block_Array;
      Restart : Jpeglib.Restart_Interval := 0) return Jpeglib.Internal.Coefficients.Scan_Result
   is
      Result : Scan_Result;
      Outcome : Results.Result;
      Scan_Component : Scans.Scan_Component;
      Frame_Component : Frames.Frame_Component;
      Predictors : Coefficients.Predictor_Array := [others => 0];
      Next_Block : Natural := Blocks'First;
      Restart_State : Restarts.Restart_State;

      function Write_Restart_When_Due (More_MCUs : Boolean) return Results.Result is
         Marker : Marker_Code;
         Restart_Outcome : Results.Result;
      begin
         if Restart = 0 or else Restarts.MCUs_Until_Restart (Restart_State) /= 0 or else not More_MCUs then
            return Results.Success;
         end if;

         Marker := Restarts.Expected_Marker (Restart_State);
         Restart_Outcome := Bit_Streams.Write_Restart_Marker (Bits, Marker);
         if not Results.Succeeded (Restart_Outcome) then
            return Restart_Outcome;
         end if;

         Restart_Outcome := Restarts.Accept_Restart (Restart_State, Marker, 0);
         if Results.Succeeded (Restart_Outcome) then
            Predictors := [others => 0];
         end if;

         return Restart_Outcome;
      end Write_Restart_When_Due;
   begin
      if not Results.Succeeded (Frames.Status (Frame)) then
         Result.Outcome := Frames.Status (Frame);
         return Result;
      elsif not Results.Succeeded (Scans.Status (Scan)) then
         Result.Outcome := Scans.Status (Scan);
         return Result;
      end if;

      Restarts.Configure (Restart_State, Restart);

      if Scans.Components (Scan) = 1 then
         Scan_Component := Scans.Component (Scan, 1);
         Frame_Component := Frames.Component (Frame, Scan_Component.Frame_Component);
         for Row in 1 .. Natural (Frame_Component.Block_Rows) loop
            for Column in 1 .. Natural (Frame_Component.Block_Columns) loop
               Outcome :=
                 Encode_Component_Block
                   (Bits, Tables, Scan_Component, Predictors, Blocks, Next_Block);
               if not Results.Succeeded (Outcome) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;

               Outcome := Restarts.Advance_MCU (Restart_State);
               if not Results.Succeeded (Outcome) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;

               Outcome :=
                 Write_Restart_When_Due
                   (Row /= Natural (Frame_Component.Block_Rows)
                    or else Column /= Natural (Frame_Component.Block_Columns));
               if not Results.Succeeded (Outcome) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;
            end loop;
         end loop;
      else
         for MCU_R in 1 .. Natural (Frames.MCU_Rows (Frame)) loop
            for MCU_C in 1 .. Natural (Frames.MCU_Columns (Frame)) loop
               for Scan_Index in Component_Index range 1 .. Component_Index (Scans.Components (Scan)) loop
                  Scan_Component := Scans.Component (Scan, Scan_Index);
                  Frame_Component := Frames.Component (Frame, Scan_Component.Frame_Component);
                  for V in 1 .. Natural (Frame_Component.Vertical_Sampling) loop
                     for H in 1 .. Natural (Frame_Component.Horizontal_Sampling) loop
                        Outcome :=
                          Encode_Component_Block
                            (Bits, Tables, Scan_Component, Predictors, Blocks, Next_Block);
                        if not Results.Succeeded (Outcome) then
                           Result.Outcome := Outcome;
                           return Result;
                        end if;
                     end loop;
                  end loop;
               end loop;

               Outcome := Restarts.Advance_MCU (Restart_State);
               if not Results.Succeeded (Outcome) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;

               Outcome :=
                 Write_Restart_When_Due
                   (MCU_R /= Natural (Frames.MCU_Rows (Frame)) or else MCU_C /= Natural (Frames.MCU_Columns (Frame)));
               if not Results.Succeeded (Outcome) then
                  Result.Outcome := Outcome;
                  return Result;
               end if;
            end loop;
         end loop;
      end if;

      Outcome := Bit_Streams.Flush_Byte (Bits);
      if not Results.Succeeded (Outcome) then
         Result.Outcome := Outcome;
         return Result;
      end if;

      Result.Blocks_Decoded := Block_Count (Next_Block - Blocks'First);
      return Result;
   end Encode_Baseline_Scan;

end Jpeglib_Testing.Baseline_Scan_Encoder;
