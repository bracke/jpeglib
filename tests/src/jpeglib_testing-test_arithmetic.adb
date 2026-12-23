with AUnit.Assertions;

with Jpeglib;
with Jpeglib.Coefficients;
with Jpeglib.Errors;
with Jpeglib.Internal.Arithmetic;
with Jpeglib.Internal.Bit_Streams;
with Jpeglib.Internal.Coefficients;
with Jpeglib.Internal.Frames;
with Jpeglib.Internal.Markers;
with Jpeglib.Internal.Scans;
with Jpeglib.Internal.Segments;
with Jpeglib.Results;
with Jpeglib.Streams;

package body Jpeglib_Testing.Test_Arithmetic is
   use AUnit.Assertions;
   use type Jpeglib.Marker_Code;
   use type Jpeglib.Block_Count;
   use type Jpeglib.Errors.Error_Code;
   use type Jpeglib.Internal.Bit_Streams.Bit_Value;
   use type Jpeglib.Internal.Arithmetic.Conditioning_Value;
   use type Jpeglib.Internal.Arithmetic.DC_Difference;
   use type Jpeglib.Coefficients.DCT_Block;
   use type Jpeglib.Coefficients.Quantized_Coefficient;

   SOF2_Gray_8x8_Storage : aliased constant Jpeglib.Streams.Byte_Array :=
     [0, 11,
      8, 0, 8, 0, 8, 1,
      1, 16#11#, 0];
   SOS_Gray_Storage : aliased constant Jpeglib.Streams.Byte_Array :=
     [0, 8,
      1,
      1, 16#00#,
      0, 63, 0];

   function Gray_Scan
     (Frame : Jpeglib.Internal.Frames.Frame) return Jpeglib.Internal.Scans.Scan;

   procedure Arithmetic_DAC_Parser_Stores_Tables (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Arithmetic_DAC_Parser_Rejects_Invalid_Definitions (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Arithmetic_Decoder_Decodes_Binary_Decisions (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Arithmetic_Encoder_Maps_DC_Difference_Decisions (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Arithmetic_Encoder_Maps_DC_Difference_Events (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Arithmetic_Encoder_Emits_DC_Differences (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Arithmetic_Encoder_Emits_Sequential_Blocks (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Arithmetic_Decoder_Decodes_DC_Difference (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Arithmetic_Decoder_Decodes_AC_EOB (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Arithmetic_Decoder_Decodes_Progressive_AC_Refine_Roundtrip
     (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Arithmetic_Decoder_Decodes_DC_EOB_Block (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Arithmetic_Decoder_Decodes_Sequential_Block (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Arithmetic_Decoder_Decodes_DC_EOB_Scan (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Arithmetic_Decoder_Decodes_Color_DC_EOB_Scan (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Arithmetic_DC_EOB_Scan_Layouts (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Arithmetic_Decoder_Decodes_Sequential_Scan (T : in out AUnit.Test_Cases.Test_Case'Class);
   procedure Arithmetic_Decoder_Decodes_Color_Sequential_Scan
     (T : in out AUnit.Test_Cases.Test_Case'Class);

   function Gray_Scan (Frame : Jpeglib.Internal.Frames.Frame) return Jpeglib.Internal.Scans.Scan is
      Source : aliased Jpeglib.Streams.Memory_Source;
   begin
      Jpeglib.Streams.Open (Source, SOS_Gray_Storage'Access);
      declare
         Segment : Jpeglib.Internal.Segments.Segment_Reader :=
           Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.SOS, 170);
      begin
         return Jpeglib.Internal.Scans.Parse_SOS (Frame, Segment, Progressive => False);
      end;
   end Gray_Scan;

   overriding function Name (T : Test) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("arithmetic");
   end Name;

   overriding procedure Register_Tests (T : in out Test) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Arithmetic_DAC_Parser_Stores_Tables'Access, "foundation.arithmetic.dac_parse");
      Register_Routine
        (T,
         Arithmetic_DAC_Parser_Rejects_Invalid_Definitions'Access,
         "foundation.arithmetic.dac_invalid");
      Register_Routine
        (T,
         Arithmetic_Decoder_Decodes_Binary_Decisions'Access,
         "foundation.arithmetic.decode_binary");
      Register_Routine
        (T,
         Arithmetic_Encoder_Maps_DC_Difference_Decisions'Access,
         "foundation.arithmetic.encode_dc_difference_decisions");
      Register_Routine
        (T,
         Arithmetic_Encoder_Maps_DC_Difference_Events'Access,
         "foundation.arithmetic.encode_dc_difference_events");
      Register_Routine
        (T,
         Arithmetic_Encoder_Emits_DC_Differences'Access,
         "foundation.arithmetic.emit_dc_difference");
      Register_Routine
        (T,
         Arithmetic_Encoder_Emits_Sequential_Blocks'Access,
         "foundation.arithmetic.emit_sequential_blocks");
      Register_Routine
        (T,
         Arithmetic_Decoder_Decodes_DC_Difference'Access,
         "foundation.arithmetic.decode_dc_difference");
      Register_Routine
        (T,
         Arithmetic_Decoder_Decodes_AC_EOB'Access,
         "foundation.arithmetic.decode_ac_eob");
      Register_Routine
        (T,
         Arithmetic_Decoder_Decodes_DC_EOB_Block'Access,
         "foundation.arithmetic.decode_dc_eob_block");
      Register_Routine
        (T,
         Arithmetic_Decoder_Decodes_Sequential_Block'Access,
         "foundation.arithmetic.decode_sequential_block");
      Register_Routine
        (T,
         Arithmetic_Decoder_Decodes_DC_EOB_Scan'Access,
         "foundation.arithmetic.decode_dc_eob_scan");
      Register_Routine
        (T,
         Arithmetic_Decoder_Decodes_Color_DC_EOB_Scan'Access,
         "foundation.arithmetic.decode_color_dc_eob_scan");
      Register_Routine
        (T, Arithmetic_DC_EOB_Scan_Layouts'Access, "foundation.arithmetic.decode_dc_eob_scan_layouts");
      Register_Routine
        (T,
         Arithmetic_Decoder_Decodes_Sequential_Scan'Access,
         "foundation.arithmetic.decode_sequential_scan");
      Register_Routine
        (T,
         Arithmetic_Decoder_Decodes_Color_Sequential_Scan'Access,
         "foundation.arithmetic.decode_color_sequential_scan");
      Register_Routine
        (T,
         Arithmetic_Decoder_Decodes_Progressive_AC_Refine_Roundtrip'Access,
         "foundation.arithmetic.decode_progressive_ac_refine_roundtrip");
   end Register_Tests;

   procedure Arithmetic_DAC_Parser_Stores_Tables (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Source : aliased Jpeglib.Streams.Memory_Source;
      State : Jpeglib.Internal.Arithmetic.Arithmetic_State;
      Outcome : Jpeglib.Results.Result;
      Storage : aliased constant Jpeglib.Streams.Byte_Array :=
        [0, 6,
         16#00#, 16#A5#,
         16#11#, 16#2A#];
   begin
      Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);

      declare
         Segment : Jpeglib.Internal.Segments.Segment_Reader :=
           Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.DAC, 0);
      begin
         Outcome := Jpeglib.Internal.Arithmetic.Parse_DAC (State, Segment);
      end;

      Assert (Jpeglib.Results.Succeeded (Outcome), "DAC parse failed");
      Assert
        (Jpeglib.Internal.Arithmetic.Has_Table (State, Jpeglib.Internal.Arithmetic.DC, 0),
         "DAC parser did not store DC table");
      Assert
        (Jpeglib.Internal.Arithmetic.Has_Table (State, Jpeglib.Internal.Arithmetic.AC, 1),
         "DAC parser did not store AC table");
      Assert
        (Jpeglib.Internal.Arithmetic.Value (State, Jpeglib.Internal.Arithmetic.DC, 0) = 16#A5#,
         "DAC parser stored wrong DC value");
      Assert
        (Jpeglib.Internal.Arithmetic.Value (State, Jpeglib.Internal.Arithmetic.AC, 1) = 16#2A#,
         "DAC parser stored wrong AC value");
      Assert
        (Jpeglib.Internal.Arithmetic.DC_Lower_Bound (16#A5#) = 5,
         "DAC DC lower bound mismatch");
      Assert
        (Jpeglib.Internal.Arithmetic.DC_Upper_Bound (16#A5#) = 10,
         "DAC DC upper bound mismatch");
      --  Tables no DAC defined take T.81's defaults: L = 0, U = 1, Kx = 5.
      Assert
        (Jpeglib.Internal.Arithmetic.Conditioning (State, Jpeglib.Internal.Arithmetic.DC, 1) = 16#10#,
         "DAC default DC conditioning mismatch");
      Assert
        (Jpeglib.Internal.Arithmetic.Conditioning (State, Jpeglib.Internal.Arithmetic.AC, 0) = 5,
         "DAC default AC conditioning mismatch");
      Assert
        (Jpeglib.Internal.Arithmetic.Conditioning (State, Jpeglib.Internal.Arithmetic.DC, 0) = 16#A5#,
         "DAC defined DC conditioning mismatch");
   end Arithmetic_DAC_Parser_Stores_Tables;

   procedure Arithmetic_DAC_Parser_Rejects_Invalid_Definitions (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      procedure Rejects (Storage : Jpeglib.Streams.Byte_Array; Label : String) is
         Local : aliased Jpeglib.Streams.Byte_Array := Storage;
         Source : aliased Jpeglib.Streams.Memory_Source;
         State : Jpeglib.Internal.Arithmetic.Arithmetic_State;
         Outcome : Jpeglib.Results.Result;
      begin
         Jpeglib.Streams.Open (Source, Local'Unchecked_Access);

         declare
            Segment : Jpeglib.Internal.Segments.Segment_Reader :=
              Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.DAC, 0);
         begin
            Outcome := Jpeglib.Internal.Arithmetic.Parse_DAC (State, Segment);
         end;

         Assert (not Jpeglib.Results.Succeeded (Outcome), Label & " DAC unexpectedly succeeded");
         Assert
           (Outcome.First_Error.Code = Jpeglib.Errors.Table_Invalid_Definition,
            Label & " DAC used wrong error");
      end Rejects;
   begin
      Rejects ([0, 3, 16#00#], "odd-length");
      Rejects ([0, 4, 16#20#, 0], "invalid-class");
      Rejects ([0, 4, 16#04#, 0], "invalid-index");
      --  A DC lower bound (low nibble) above the upper one, as libjpeg.
      Rejects ([0, 4, 16#00#, 16#5A#], "inverted-DC-bounds");
   end Arithmetic_DAC_Parser_Rejects_Invalid_Definitions;

   procedure Arithmetic_Decoder_Decodes_Binary_Decisions (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      procedure Check_Zero_Stream is
         Storage : aliased constant Jpeglib.Streams.Byte_Array := [0, 0, 0, 0];
         Source : aliased Jpeglib.Streams.Memory_Source;
         Entropy : aliased Jpeglib.Internal.Bit_Streams.Entropy_Reader (Source'Access);
         Decoder : Jpeglib.Internal.Arithmetic.Decoder (Entropy'Access);
         Bin : Jpeglib.Internal.Arithmetic.Probability_Bin :=
           Jpeglib.Internal.Arithmetic.Initial_Probability_Bin;
         Decision : Jpeglib.Internal.Arithmetic.Decision_Result;
      begin
         Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);

         Decision := Jpeglib.Internal.Arithmetic.Decode_Bit (Decoder, Bin);
         Assert (Jpeglib.Results.Succeeded (Decision.Outcome), "first arithmetic decision failed");
         Assert (Decision.Decision = 0, "first arithmetic decision mismatch");
         Assert (Jpeglib.Internal.Arithmetic.State_Index (Bin) = 0, "first arithmetic state mismatch");
         Assert (Jpeglib.Internal.Arithmetic.MPS_Sense (Bin) = 0, "first arithmetic MPS mismatch");

         Decision := Jpeglib.Internal.Arithmetic.Decode_Bit (Decoder, Bin);
         Assert (Jpeglib.Results.Succeeded (Decision.Outcome), "second arithmetic decision failed");
         Assert (Decision.Decision = 1, "second arithmetic decision mismatch");
         Assert (Jpeglib.Internal.Arithmetic.State_Index (Bin) = 1, "second arithmetic state mismatch");
         Assert (Jpeglib.Internal.Arithmetic.MPS_Sense (Bin) = 1, "second arithmetic MPS mismatch");

         Decision := Jpeglib.Internal.Arithmetic.Decode_Bit (Decoder, Bin);
         Assert (Jpeglib.Results.Succeeded (Decision.Outcome), "third arithmetic decision failed");
         Assert (Decision.Decision = 1, "third arithmetic decision mismatch");
         Assert (Jpeglib.Internal.Arithmetic.State_Index (Bin) = 2, "third arithmetic state mismatch");
         Assert (Jpeglib.Internal.Arithmetic.MPS_Sense (Bin) = 1, "third arithmetic MPS mismatch");
      end Check_Zero_Stream;

      procedure Check_Stuffed_And_Marker_Input is
         Storage : aliased constant Jpeglib.Streams.Byte_Array := [16#00#, 16#FF#, 16#00#, 16#FF#, 16#D9#];
         Source : aliased Jpeglib.Streams.Memory_Source;
         Entropy : aliased Jpeglib.Internal.Bit_Streams.Entropy_Reader (Source'Access);
         Decoder : Jpeglib.Internal.Arithmetic.Decoder (Entropy'Access);
         Bin : Jpeglib.Internal.Arithmetic.Probability_Bin :=
           Jpeglib.Internal.Arithmetic.Initial_Probability_Bin;
         Decision : Jpeglib.Internal.Arithmetic.Decision_Result;
      begin
         Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);

         for Index in 1 .. 20 loop
            Decision := Jpeglib.Internal.Arithmetic.Decode_Bit (Decoder, Bin);
            Assert (Jpeglib.Results.Succeeded (Decision.Outcome), "stuffed arithmetic decision failed");
            exit when Jpeglib.Internal.Bit_Streams.Has_Pending_Marker (Entropy);
         end loop;

         Assert
           (Jpeglib.Internal.Bit_Streams.Has_Pending_Marker (Entropy),
            "arithmetic decoder did not preserve pending marker");
         Assert
           (Jpeglib.Internal.Bit_Streams.Take_Pending_Marker (Entropy).Marker = Jpeglib.Internal.Markers.EOI,
            "arithmetic decoder preserved wrong marker");
      end Check_Stuffed_And_Marker_Input;
   begin
      Check_Zero_Stream;
      Check_Stuffed_And_Marker_Input;
   end Arithmetic_Decoder_Decodes_Binary_Decisions;

   procedure Arithmetic_Encoder_Maps_DC_Difference_Decisions (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      procedure Check
        (Difference : Jpeglib.Internal.Arithmetic.DC_Difference;
         Expected : Jpeglib.Internal.Arithmetic.DC_Difference_Decision_Array;
         Label : String)
      is
         Result : constant Jpeglib.Internal.Arithmetic.DC_Difference_Decision_Result :=
           Jpeglib.Internal.Arithmetic.Encode_DC_Difference_Decisions (Difference);
      begin
         Assert (Jpeglib.Results.Succeeded (Result.Outcome), Label & " decision encode failed");
         Assert (Result.Length = Expected'Length, Label & " decision length mismatch");
         for Index in Expected'Range loop
            Assert (Result.Decisions (Index) = Expected (Index), Label & " decision mismatch");
         end loop;
      end Check;

      Invalid : constant Jpeglib.Internal.Arithmetic.DC_Difference_Decision_Result :=
        Jpeglib.Internal.Arithmetic.Encode_DC_Difference_Decisions (16#8000#);
   begin
      Check (0, [1 => 0], "zero");
      Check (1, [1, 0, 0], "positive one");
      Check (-1, [1, 1, 0], "negative one");
      Check (2, [1, 0, 1, 0], "positive two");
      Check (3, [1, 0, 1, 1, 0, 0], "positive three");
      Check (4, [1, 0, 1, 1, 0, 1], "positive four");

      Assert (not Jpeglib.Results.Succeeded (Invalid.Outcome), "oversized arithmetic DC difference succeeded");
      Assert
        (Invalid.Outcome.First_Error.Code = Jpeglib.Errors.Coefficient_Invalid_Encoding,
         "oversized arithmetic DC difference used wrong error");
   end Arithmetic_Encoder_Maps_DC_Difference_Decisions;

   procedure Arithmetic_Encoder_Maps_DC_Difference_Events (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      type Expected_Event is record
         Bin_Index : Natural;
         Decision : Jpeglib.Internal.Bit_Streams.Bit_Value;
      end record;

      type Expected_Event_Array is array (Positive range <>) of Expected_Event;

      procedure Check
        (Difference : Jpeglib.Internal.Arithmetic.DC_Difference;
         Context : Jpeglib.Internal.Arithmetic.DC_Context_Index;
         Conditioning : Jpeglib.Internal.Arithmetic.Conditioning_Value;
         Expected : Expected_Event_Array;
         Expected_Context : Jpeglib.Internal.Arithmetic.DC_Context_Index;
         Label : String)
      is
         Result : constant Jpeglib.Internal.Arithmetic.DC_Difference_Event_Result :=
           Jpeglib.Internal.Arithmetic.Encode_DC_Difference_Events (Difference, Context, Conditioning);
      begin
         Assert (Jpeglib.Results.Succeeded (Result.Outcome), Label & " event encode failed");
         Assert (Result.Length = Expected'Length, Label & " event length mismatch");
         Assert (Result.Final_Context = Expected_Context, Label & " final context mismatch");
         for Index in Expected'Range loop
            Assert
              (Result.Events (Index).Bin_Index = Expected (Index).Bin_Index,
               Label & " event bin mismatch");
            Assert
              (Result.Events (Index).Decision = Expected (Index).Decision,
               Label & " event decision mismatch");
         end loop;
      end Check;

      Invalid : constant Jpeglib.Internal.Arithmetic.DC_Difference_Event_Result :=
        Jpeglib.Internal.Arithmetic.Encode_DC_Difference_Events (16#8000#, 4, 16#A5#);
   begin
      Check
        (0,
         4,
         16#A5#,
         [(4, 0)],
         0,
         "zero");
      Check
        (1,
         4,
         16#A5#,
         [(4, 1), (5, 0), (6, 0)],
         0,
         "positive one low-threshold");
      Check
        (-1,
         4,
         16#00#,
         [(4, 1), (5, 1), (7, 0)],
         8,
         "negative one mid-context");
      Check
        (3,
         4,
         16#00#,
         [(4, 1), (5, 0), (6, 1), (20, 1), (21, 0), (35, 0)],
         12,
         "positive three high-context");
      Check
        (4,
         12,
         16#A5#,
         [(12, 1), (13, 0), (14, 1), (20, 1), (21, 0), (35, 1)],
         0,
         "positive four reset-context");

      Assert (not Jpeglib.Results.Succeeded (Invalid.Outcome), "oversized arithmetic DC events succeeded");
      Assert
        (Invalid.Outcome.First_Error.Code = Jpeglib.Errors.Coefficient_Invalid_Encoding,
         "oversized arithmetic DC events used wrong error");
      Assert (Invalid.Final_Context = 4, "invalid arithmetic DC event changed context");
   end Arithmetic_Encoder_Maps_DC_Difference_Events;

   procedure Arithmetic_Encoder_Emits_DC_Differences (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      type DC_Difference_Array is array (Positive range <>) of
        Jpeglib.Internal.Arithmetic.DC_Difference;

      procedure Check
        (Differences : DC_Difference_Array;
         Expected_Length : Positive;
         Label : String)
      is
         Encoded_Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 64 => 0];
         Source_Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 64 => 0];
         Destination : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
         Source : aliased Jpeglib.Streams.Memory_Source;
         Entropy : aliased Jpeglib.Internal.Bit_Streams.Entropy_Reader (Source'Access);
         Encoder : Jpeglib.Internal.Arithmetic.Encoder (Destination'Access);
         Decoder : Jpeglib.Internal.Arithmetic.Decoder (Entropy'Access);
         Encode_Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 63) :=
           [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
         Decode_Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 63) :=
           [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
         Encode_Context : Jpeglib.Internal.Arithmetic.DC_Context_Index := 0;
         Decode_Context : Jpeglib.Internal.Arithmetic.DC_Context_Index := 0;
         Events : Jpeglib.Internal.Arithmetic.DC_Difference_Event_Result;
         Decoded : Jpeglib.Internal.Arithmetic.DC_Result;
         Outcome : Jpeglib.Results.Result;
      begin
         Jpeglib.Streams.Open (Destination, Encoded_Storage'Unchecked_Access);

         for Index in Differences'First .. Differences'First + Expected_Length - 1 loop
            Events :=
              Jpeglib.Internal.Arithmetic.Encode_DC_Difference_Events
                (Differences (Index),
                 Encode_Context,
                 16#A5#);
            Assert (Jpeglib.Results.Succeeded (Events.Outcome), Label & " event generation failed");

            for Event_Index in 1 .. Events.Length loop
               Outcome :=
                 Jpeglib.Internal.Arithmetic.Encode_Bit
                   (Encoder,
                    Encode_Bins (Events.Events (Event_Index).Bin_Index),
                    Events.Events (Event_Index).Decision);
               Assert (Jpeglib.Results.Succeeded (Outcome), Label & " arithmetic bit encode failed");
            end loop;
            Encode_Context := Events.Final_Context;
         end loop;

         Outcome := Jpeglib.Internal.Arithmetic.Finish (Encoder);
         Assert (Jpeglib.Results.Succeeded (Outcome), Label & " arithmetic finish failed");

         Source_Storage := Encoded_Storage;
         Jpeglib.Streams.Open (Source, Source_Storage'Unchecked_Access);
         for Index in Differences'First .. Differences'First + Expected_Length - 1 loop
            Decoded :=
              Jpeglib.Internal.Arithmetic.Decode_DC_Difference
                (Decoder,
                 Decode_Bins,
                 Decode_Context,
                 16#A5#);
            Assert (Jpeglib.Results.Succeeded (Decoded.Outcome), Label & " emitted DC decode failed");
            Assert
              (Decoded.Difference = Differences (Index),
               Label & " emitted DC difference mismatch at"
               & Positive'Image (Index)
               & ": expected"
               & Jpeglib.Internal.Arithmetic.DC_Difference'Image (Differences (Index))
               & " got"
               & Jpeglib.Internal.Arithmetic.DC_Difference'Image (Decoded.Difference));
         end loop;
      end Check;
   begin
      Check ([1 => 0], 1, "zero difference");
      Check ([1 => 1], 1, "positive one difference");
      Check ([1 => -1], 1, "negative one difference");
      Check ([1 => 17], 1, "positive category difference");
      Check ([1 => -33], 1, "negative category difference");
      Check ([1 => 127], 1, "positive edge byte difference");
      Check ([1 => -127], 1, "negative edge byte difference");
   end Arithmetic_Encoder_Emits_DC_Differences;

   procedure Arithmetic_Encoder_Emits_Sequential_Blocks (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      type Block_Array is array (Positive range <>) of Jpeglib.Coefficients.DCT_Block;

      procedure Check (Blocks : Block_Array; Label : String) is
         Encoded_Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 256 => 0];
         Source_Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 256 => 0];
         Destination : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
         Source : aliased Jpeglib.Streams.Memory_Source;
         Entropy : aliased Jpeglib.Internal.Bit_Streams.Entropy_Reader (Source'Access);
         Encoder : Jpeglib.Internal.Arithmetic.Encoder (Destination'Access);
         Decoder : Jpeglib.Internal.Arithmetic.Decoder (Entropy'Access);
         Encode_DC_Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 63) :=
           [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
         Encode_AC_Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 255) :=
           [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
         Decode_DC_Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 63) :=
           [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
         Decode_AC_Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 255) :=
           [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
         Encode_Fixed_Bin : Jpeglib.Internal.Arithmetic.Probability_Bin :=
           Jpeglib.Internal.Arithmetic.Initial_Probability_Bin;
         Decode_Fixed_Bin : Jpeglib.Internal.Arithmetic.Probability_Bin :=
           Jpeglib.Internal.Arithmetic.Initial_Probability_Bin;
         Encode_Context : Jpeglib.Internal.Arithmetic.DC_Context_Index := 0;
         Decode_Context : Jpeglib.Internal.Arithmetic.DC_Context_Index := 0;
         Encode_Predictor : Jpeglib.Internal.Arithmetic.DC_Difference := 0;
         Decode_Predictor : Jpeglib.Internal.Arithmetic.DC_Difference := 0;
         Decoded : Jpeglib.Internal.Arithmetic.Block_Result;
         Outcome : Jpeglib.Results.Result;
      begin
         Jpeglib.Streams.Open (Destination, Encoded_Storage'Unchecked_Access);

         for Index in Blocks'Range loop
            Outcome :=
              Jpeglib.Internal.Arithmetic.Encode_Sequential_Block
                (Encoder,
                 Encode_DC_Bins,
                 Encode_AC_Bins,
                 Encode_Fixed_Bin,
                 Encode_Context,
                 Encode_Predictor,
                 DC_Conditioning => 16#A5#,
                 AC_Conditioning => 0,
                 Block => Blocks (Index));
            Assert (Jpeglib.Results.Succeeded (Outcome), Label & " arithmetic block encode failed");
         end loop;

         Outcome := Jpeglib.Internal.Arithmetic.Finish (Encoder);
         Assert (Jpeglib.Results.Succeeded (Outcome), Label & " arithmetic block finish failed");

         Source_Storage := Encoded_Storage;
         Jpeglib.Streams.Open (Source, Source_Storage'Unchecked_Access);
         for Index in Blocks'Range loop
            Decoded :=
              Jpeglib.Internal.Arithmetic.Decode_Sequential_Block
                (Decoder,
                 Decode_DC_Bins,
                 Decode_AC_Bins,
                 Decode_Fixed_Bin,
                 Decode_Context,
                 Decode_Predictor,
                 DC_Conditioning => 16#A5#,
                 AC_Conditioning => 0);
            Assert (Jpeglib.Results.Succeeded (Decoded.Outcome), Label & " arithmetic block decode failed");
            Assert (Decoded.Block = Blocks (Index), Label & " arithmetic block roundtrip mismatch");
         end loop;
      end Check;

      First : constant Jpeglib.Coefficients.DCT_Block :=
        [0 => 5,
         1 => -2,
         5 => 3,
         63 => -1,
         others => 0];
      Second : constant Jpeglib.Coefficients.DCT_Block :=
        [0 => -7,
         2 => 4,
         10 => -3,
         20 => 2,
         others => 0];
   begin
      Check ([1 => First], "single nonzero block");
      Check ([First, Second], "multiple nonzero blocks");
   end Arithmetic_Encoder_Emits_Sequential_Blocks;

   procedure Arithmetic_Decoder_Decodes_DC_Difference (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Storage : aliased constant Jpeglib.Streams.Byte_Array := [0, 0, 0, 0];
      Source : aliased Jpeglib.Streams.Memory_Source;
      Entropy : aliased Jpeglib.Internal.Bit_Streams.Entropy_Reader (Source'Access);
      Decoder : Jpeglib.Internal.Arithmetic.Decoder (Entropy'Access);
      Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 63) :=
        [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
      Context : Jpeglib.Internal.Arithmetic.DC_Context_Index := 4;
      Result : Jpeglib.Internal.Arithmetic.DC_Result;
   begin
      Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
      Result :=
        Jpeglib.Internal.Arithmetic.Decode_DC_Difference
          (Decoder,
           Bins,
           Context,
           Conditioning => 16#A5#);

      Assert (Jpeglib.Results.Succeeded (Result.Outcome), "arithmetic DC difference decode failed");
      Assert (Result.Difference = 0, "arithmetic DC zero-difference mismatch");
      Assert (Context = 0, "arithmetic DC zero-difference did not reset context");
      Assert
        (Jpeglib.Internal.Arithmetic.State_Index (Bins (4)) = 0,
         "arithmetic DC zero-difference state mismatch");
   end Arithmetic_Decoder_Decodes_DC_Difference;

   --  One DC-only block of a DC/EOB stream: its component and DC difference.
   type DC_EOB_Item is record
      Component : Jpeglib.Component_Index;
      Difference : Jpeglib.Internal.Arithmetic.DC_Difference;
   end record;

   type DC_EOB_Item_List is array (Positive range <>) of DC_EOB_Item;

   --  Arithmetic-coded data of DC-only blocks, encoded with jpeglib's encoder: per block its DC difference
   --  (one DC context per component, statistics shared, conditioning 16#A5#) and an end-of-block decision
   --  1 in AC bin 0 (T.81 Figure F.5), then EOI.
   function DC_EOB_Entropy (Items : DC_EOB_Item_List) return Jpeglib.Streams.Byte_Array is
      package JA renames Jpeglib.Internal.Arithmetic;
      use type Jpeglib.Streams.Byte_Array;
      Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 256 => 0];
      Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Coder : JA.Encoder (Target'Access);
      DC_Bins : JA.Probability_Bin_Array (0 .. 63) := [others => JA.Initial_Probability_Bin];
      AC_Bins : JA.Probability_Bin_Array (0 .. 31) := [others => JA.Initial_Probability_Bin];
      Contexts : JA.DC_Context_Array := [others => 0];
      Outcome : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
      for Item of Items loop
         Outcome := JA.Encode_DC_Difference (Coder, DC_Bins, Contexts (Item.Component), 16#A5#, Item.Difference);
         Assert (Jpeglib.Results.Succeeded (Outcome), "DC/EOB stream: DC difference");
         Outcome := JA.Encode_Bit (Coder, AC_Bins (0), 1);
         Assert (Jpeglib.Results.Succeeded (Outcome), "DC/EOB stream: end of block");
      end loop;
      Outcome := JA.Finish (Coder);
      Assert (Jpeglib.Results.Succeeded (Outcome), "DC/EOB stream: finish");
      return Storage (1 .. Natural (Jpeglib.Streams.Offset (Target))) & [16#FF#, 16#D9#];
   end DC_EOB_Entropy;

   --  The SE decision after the DC coefficient: 1 ends the block, 0 means an AC coefficient follows
   --  (T.81 Figure F.5). Zero bytes decode as the initial more probable symbol, 0.
   procedure Arithmetic_Decoder_Decodes_AC_EOB (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      use type Jpeglib.Streams.Byte_Array;

      function Decode (Data : Jpeglib.Streams.Byte_Array) return Jpeglib.Internal.Arithmetic.AC_EOB_Result is
         Storage : aliased constant Jpeglib.Streams.Byte_Array := Data;
         Source : aliased Jpeglib.Streams.Memory_Source;
         Entropy : aliased Jpeglib.Internal.Bit_Streams.Entropy_Reader (Source'Access);
         Decoder : Jpeglib.Internal.Arithmetic.Decoder (Entropy'Access);
         Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 31) :=
           [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
      begin
         Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
         return Jpeglib.Internal.Arithmetic.Decode_AC_EOB (Decoder, Bins);
      end Decode;

      --  A stream holding only an end-of-block decision 1 in AC bin 0.
      function End_Of_Block_Stream return Jpeglib.Streams.Byte_Array is
         package JA renames Jpeglib.Internal.Arithmetic;
         Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 16 => 0];
         Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
         Coder : JA.Encoder (Target'Access);
         Bins : JA.Probability_Bin_Array (0 .. 31) := [others => JA.Initial_Probability_Bin];
         Outcome : Jpeglib.Results.Result;
      begin
         Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
         Outcome := JA.Encode_Bit (Coder, Bins (0), 1);
         Assert (Jpeglib.Results.Succeeded (Outcome), "arithmetic AC EOB encode failed");
         Outcome := JA.Finish (Coder);
         Assert (Jpeglib.Results.Succeeded (Outcome), "arithmetic AC EOB finish failed");
         return Storage (1 .. Natural (Jpeglib.Streams.Offset (Target)));
      end End_Of_Block_Stream;

      Zero : constant Jpeglib.Internal.Arithmetic.AC_EOB_Result := Decode ([0, 0, 0, 0]);
      Ended : constant Jpeglib.Internal.Arithmetic.AC_EOB_Result := Decode (End_Of_Block_Stream & [0, 0]);
   begin
      Assert (Jpeglib.Results.Succeeded (Zero.Outcome), "arithmetic AC EOB decode of zeros failed");
      Assert (not Zero.End_Of_Block, "arithmetic AC decision 0 taken as end of block");
      Assert (Jpeglib.Results.Succeeded (Ended.Outcome), "arithmetic AC EOB decode failed");
      Assert (Ended.End_Of_Block, "arithmetic AC decision 1 did not end the block");
   end Arithmetic_Decoder_Decodes_AC_EOB;

   procedure Arithmetic_Decoder_Decodes_Progressive_AC_Refine_Roundtrip
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);

      type Block_Array is array (Positive range <>) of Jpeglib.Coefficients.DCT_Block;

      --  Coefficients in natural order: some nonzero before the refining
      --  scan (magnitude 2 or more), some newly significant (magnitude 1),
      --  and a block with nothing to refine.
      Full : constant Block_Array :=
        [[1 => 3, 2 => -1, 8 => 2, 9 => -5, 20 => 1, others => 0],
         [others => 0],
         [16 => -2, 63 => 1, others => 0]];
      Encoded_Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 256 => 0];
      Source_Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 256 => 0];
      Destination : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
      Source : aliased Jpeglib.Streams.Memory_Source;
      Entropy : aliased Jpeglib.Internal.Bit_Streams.Entropy_Reader (Source'Access);
      Encoder : Jpeglib.Internal.Arithmetic.Encoder (Destination'Access);
      Decoder : Jpeglib.Internal.Arithmetic.Decoder (Entropy'Access);
      Encode_Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 255) :=
        [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
      Decode_Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 255) :=
        [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
      Encode_Fixed_Bin : Jpeglib.Internal.Arithmetic.Probability_Bin :=
        Jpeglib.Internal.Arithmetic.Fixed_Probability_Bin;
      Decode_Fixed_Bin : Jpeglib.Internal.Arithmetic.Probability_Bin :=
        Jpeglib.Internal.Arithmetic.Fixed_Probability_Bin;
      Block : Jpeglib.Coefficients.DCT_Block;
      Outcome : Jpeglib.Results.Result;
   begin
      Jpeglib.Streams.Open (Destination, Encoded_Storage'Unchecked_Access);
      for Item of Full loop
         Outcome :=
           Jpeglib.Internal.Arithmetic.Encode_Progressive_AC_Refine
             (Encoder,
              Encode_Bins,
              Encode_Fixed_Bin,
              Spectral_Start => 1,
              Spectral_End => 63,
              Successive_Low => 0,
              Block => Item);
         Assert (Jpeglib.Results.Succeeded (Outcome), "arithmetic AC refine encode failed");
      end loop;

      Outcome := Jpeglib.Internal.Arithmetic.Finish (Encoder);
      Assert (Jpeglib.Results.Succeeded (Outcome), "arithmetic AC refine finish failed");

      Source_Storage := Encoded_Storage;
      Jpeglib.Streams.Open (Source, Source_Storage'Unchecked_Access);
      for Item of Full loop
         --  What the earlier scan, at point transform 1, left.
         for Index in Item'Range loop
            Block (Index) := (if Item (Index) < 0 then -((-Item (Index)) / 2 * 2) else Item (Index) / 2 * 2);
         end loop;

         Outcome :=
           Jpeglib.Internal.Arithmetic.Decode_Progressive_AC_Refine
             (Decoder,
              Decode_Bins,
              Decode_Fixed_Bin,
              Spectral_Start => 1,
              Spectral_End => 63,
              Successive_Low => 0,
              Block => Block);
         Assert (Jpeglib.Results.Succeeded (Outcome), "arithmetic AC refine decode failed");
         Assert (Block = Item, "arithmetic AC refine roundtrip mismatch");
      end loop;
   end Arithmetic_Decoder_Decodes_Progressive_AC_Refine_Roundtrip;

   procedure Arithmetic_Decoder_Decodes_DC_EOB_Block (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Storage : aliased constant Jpeglib.Streams.Byte_Array := DC_EOB_Entropy ([1 => (1, 3)]);
      Source : aliased Jpeglib.Streams.Memory_Source;
      Entropy : aliased Jpeglib.Internal.Bit_Streams.Entropy_Reader (Source'Access);
      Decoder : Jpeglib.Internal.Arithmetic.Decoder (Entropy'Access);
      DC_Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 63) :=
        [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
      AC_Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 31) :=
        [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
      Context : Jpeglib.Internal.Arithmetic.DC_Context_Index := 0;
      Predictor : Jpeglib.Internal.Arithmetic.DC_Difference := 5;
      Result : Jpeglib.Internal.Arithmetic.Block_Result;
   begin
      Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
      Result :=
        Jpeglib.Internal.Arithmetic.Decode_DC_EOB_Block
          (Decoder,
           DC_Bins,
           AC_Bins,
           Context,
           Predictor,
           DC_Conditioning => 16#A5#);

      Assert (Jpeglib.Results.Succeeded (Result.Outcome), "arithmetic DC/EOB block decode failed");
      Assert (Predictor = 8, "arithmetic DC/EOB block predictor mismatch");
      Assert (Result.Block (0) = 8, "arithmetic DC/EOB block DC mismatch");

      for Index in Jpeglib.Coefficient_Index range 1 .. 63 loop
         Assert (Result.Block (Index) = 0, "arithmetic DC/EOB block AC coefficient mismatch");
      end loop;
   end Arithmetic_Decoder_Decodes_DC_EOB_Block;

   procedure Arithmetic_Decoder_Decodes_Sequential_Block (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Storage : aliased constant Jpeglib.Streams.Byte_Array := [126, 119, 0, 0, 0, 0];
      Source : aliased Jpeglib.Streams.Memory_Source;
      Entropy : aliased Jpeglib.Internal.Bit_Streams.Entropy_Reader (Source'Access);
      Decoder : Jpeglib.Internal.Arithmetic.Decoder (Entropy'Access);
      DC_Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 63) :=
        [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
      AC_Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 255) :=
        [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
      Fixed_Bin : Jpeglib.Internal.Arithmetic.Probability_Bin :=
        Jpeglib.Internal.Arithmetic.Initial_Probability_Bin;
      Context : Jpeglib.Internal.Arithmetic.DC_Context_Index := 0;
      Predictor : Jpeglib.Internal.Arithmetic.DC_Difference := 0;
      Result : Jpeglib.Internal.Arithmetic.Block_Result;
   begin
      Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
      Result :=
        Jpeglib.Internal.Arithmetic.Decode_Sequential_Block
          (Decoder,
           DC_Bins,
           AC_Bins,
           Fixed_Bin,
           Context,
           Predictor,
           DC_Conditioning => 16#A5#,
           AC_Conditioning => 0);

      Assert (Jpeglib.Results.Succeeded (Result.Outcome), "arithmetic sequential block decode failed");
      Assert (Predictor = 0, "arithmetic sequential block predictor mismatch");
      Assert (Context = 0, "arithmetic sequential block context mismatch");
      Assert (Result.Block (0) = 0, "arithmetic sequential block DC mismatch");
      Assert (Result.Block (1) = 1, "arithmetic sequential block AC coefficient mismatch");

      for Index in Jpeglib.Coefficient_Index range 2 .. 63 loop
         Assert (Result.Block (Index) = 0, "arithmetic sequential block AC tail mismatch");
      end loop;
   end Arithmetic_Decoder_Decodes_Sequential_Block;

   procedure Arithmetic_Decoder_Decodes_DC_EOB_Scan (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      function Gray_Frame_8x8 return Jpeglib.Internal.Frames.Frame is
         Source : aliased Jpeglib.Streams.Memory_Source;
      begin
         Jpeglib.Streams.Open (Source, SOF2_Gray_8x8_Storage'Access);
         declare
            Segment : Jpeglib.Internal.Segments.Segment_Reader :=
              Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.SOF0, 160);
         begin
            return Jpeglib.Internal.Frames.Parse_SOF (Segment, Jpeglib.Baseline_DCT);
         end;
      end Gray_Frame_8x8;

      function Arithmetic_Tables return Jpeglib.Internal.Arithmetic.Arithmetic_State is
         Storage : aliased constant Jpeglib.Streams.Byte_Array :=
           [0, 6,
            16#00#, 16#A5#,
            16#10#, 0];
         Source : aliased Jpeglib.Streams.Memory_Source;
         State : Jpeglib.Internal.Arithmetic.Arithmetic_State;
         Outcome : Jpeglib.Results.Result;
      begin
         Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
         declare
            Segment : Jpeglib.Internal.Segments.Segment_Reader :=
              Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.DAC, 0);
         begin
            Outcome := Jpeglib.Internal.Arithmetic.Parse_DAC (State, Segment);
         end;
         Assert (Jpeglib.Results.Succeeded (Outcome), "arithmetic scan DAC parse failed");
         return State;
      end Arithmetic_Tables;

      Frame : constant Jpeglib.Internal.Frames.Frame := Gray_Frame_8x8;
      Scan : constant Jpeglib.Internal.Scans.Scan := Gray_Scan (Frame);
      Tables : constant Jpeglib.Internal.Arithmetic.Arithmetic_State := Arithmetic_Tables;
      Storage : aliased constant Jpeglib.Streams.Byte_Array := DC_EOB_Entropy ([1 => (1, 12)]);
      Source : aliased Jpeglib.Streams.Memory_Source;
      Entropy : aliased Jpeglib.Internal.Bit_Streams.Entropy_Reader (Source'Access);
      Blocks : Jpeglib.Internal.Coefficients.Block_Array (1 .. 1) := [others => [others => 0]];
      Next_Block : Natural := Blocks'First;
      Predictors : Jpeglib.Internal.Coefficients.Predictor_Array := [others => 0];
      DC_Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 63) :=
        [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
      AC_Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 31) :=
        [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
      Contexts : Jpeglib.Internal.Arithmetic.DC_Context_Array := [others => 0];
      Result : Jpeglib.Internal.Coefficients.Scan_Result;
   begin
      Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
      Result :=
        Jpeglib.Internal.Coefficients.Decode_Arithmetic_DC_EOB_Scan
          (Frame,
           Scan,
           Tables,
           Entropy'Access,
           Blocks,
           Next_Block,
           Predictors,
           DC_Bins,
           AC_Bins,
           Contexts);

      Assert (Jpeglib.Results.Succeeded (Result.Outcome), "arithmetic DC/EOB scan decode failed");
      Assert (Result.Blocks_Decoded = 1, "arithmetic DC/EOB scan block count mismatch");
      Assert (Next_Block = 2, "arithmetic DC/EOB scan next block mismatch");
      Assert (Blocks (1) (0) = 12, "arithmetic DC/EOB scan DC mismatch");

      for Index in Jpeglib.Coefficient_Index range 1 .. 63 loop
         Assert (Blocks (1) (Index) = 0, "arithmetic DC/EOB scan AC coefficient mismatch");
      end loop;
   end Arithmetic_Decoder_Decodes_DC_EOB_Scan;

   procedure Arithmetic_Decoder_Decodes_Color_DC_EOB_Scan
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);

      function Color_Frame_8x8 return Jpeglib.Internal.Frames.Frame is
         Storage : aliased constant Jpeglib.Streams.Byte_Array :=
           [0, 17,
            8, 0, 8, 0, 8, 3,
            1, 16#11#, 0,
            2, 16#11#, 0,
            3, 16#11#, 0];
         Source : aliased Jpeglib.Streams.Memory_Source;
      begin
         Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
         declare
            Segment : Jpeglib.Internal.Segments.Segment_Reader :=
              Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.SOF9, 0);
         begin
            return Jpeglib.Internal.Frames.Parse_SOF (Segment, Jpeglib.Baseline_DCT);
         end;
      end Color_Frame_8x8;

      function Color_Scan (Frame : Jpeglib.Internal.Frames.Frame) return Jpeglib.Internal.Scans.Scan is
         Storage : aliased constant Jpeglib.Streams.Byte_Array :=
           [0, 12,
            3,
            1, 16#00#,
            2, 16#00#,
            3, 16#00#,
            0, 63, 0];
         Source : aliased Jpeglib.Streams.Memory_Source;
      begin
         Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
         declare
            Segment : Jpeglib.Internal.Segments.Segment_Reader :=
              Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.SOS, 0);
         begin
            return Jpeglib.Internal.Scans.Parse_SOS (Frame, Segment);
         end;
      end Color_Scan;

      function Arithmetic_Tables return Jpeglib.Internal.Arithmetic.Arithmetic_State is
         Storage : aliased constant Jpeglib.Streams.Byte_Array :=
           [0, 6,
            16#00#, 16#A5#,
            16#10#, 0];
         Source : aliased Jpeglib.Streams.Memory_Source;
         State : Jpeglib.Internal.Arithmetic.Arithmetic_State;
         Outcome : Jpeglib.Results.Result;
      begin
         Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
         declare
            Segment : Jpeglib.Internal.Segments.Segment_Reader :=
              Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.DAC, 0);
         begin
            Outcome := Jpeglib.Internal.Arithmetic.Parse_DAC (State, Segment);
         end;
         Assert (Jpeglib.Results.Succeeded (Outcome), "arithmetic color DC/EOB DAC parse failed");
         return State;
      end Arithmetic_Tables;

      Frame : constant Jpeglib.Internal.Frames.Frame := Color_Frame_8x8;
      Scan : constant Jpeglib.Internal.Scans.Scan := Color_Scan (Frame);
      Tables : constant Jpeglib.Internal.Arithmetic.Arithmetic_State := Arithmetic_Tables;
      Expected_DC : constant array (1 .. 3) of Jpeglib.Coefficients.Quantized_Coefficient := [4, -6, 9];
      Storage : aliased constant Jpeglib.Streams.Byte_Array := DC_EOB_Entropy ([(1, 4), (2, -6), (3, 9)]);
      Source : aliased Jpeglib.Streams.Memory_Source;
      Entropy : aliased Jpeglib.Internal.Bit_Streams.Entropy_Reader (Source'Access);
      Blocks : Jpeglib.Internal.Coefficients.Block_Array (1 .. 3) := [others => [others => 77]];
      Next_Block : Natural := Blocks'First;
      Predictors : Jpeglib.Internal.Coefficients.Predictor_Array := [others => 0];
      DC_Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 63) :=
        [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
      AC_Bins : Jpeglib.Internal.Arithmetic.Probability_Bin_Array (0 .. 31) :=
        [others => Jpeglib.Internal.Arithmetic.Initial_Probability_Bin];
      Contexts : Jpeglib.Internal.Arithmetic.DC_Context_Array := [others => 0];
      Result : Jpeglib.Internal.Coefficients.Scan_Result;
   begin
      Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
      Result :=
        Jpeglib.Internal.Coefficients.Decode_Arithmetic_DC_EOB_Scan
          (Frame,
           Scan,
           Tables,
           Entropy'Access,
           Blocks,
           Next_Block,
           Predictors,
           DC_Bins,
           AC_Bins,
           Contexts);

      Assert (Jpeglib.Results.Succeeded (Result.Outcome), "arithmetic color DC/EOB scan decode failed");
      Assert (Result.Blocks_Decoded = 3, "arithmetic color DC/EOB scan block count mismatch");
      Assert (Next_Block = 4, "arithmetic color DC/EOB scan next block mismatch");

      for Block_Index in Blocks'Range loop
         Assert
           (Blocks (Block_Index) (0) = Expected_DC (Block_Index), "arithmetic color DC/EOB scan DC mismatch");
         for Index in Jpeglib.Coefficient_Index range 1 .. 63 loop
            Assert (Blocks (Block_Index) (Index) = 0, "arithmetic color DC/EOB scan AC mismatch");
         end loop;
      end loop;
   end Arithmetic_Decoder_Decodes_Color_DC_EOB_Scan;

   --  Decode_Arithmetic_DC_EOB_Scan places its blocks as Layout says, as the other sequential scan
   --  decoders do: a 24 x 16 frame of C1 sampled 2 x 1 (3 x 2 blocks, 4 x 2 with the MCU padding) and C2
   --  1 x 1 (2 x 2 blocks), every block a distinct DC value. An interleaved scan in Scan_Order and MCU_Order
   --  (here the same: MCU after MCU, C1's two blocks then C2's), and in Component_Order (C1's six blocks
   --  row by row, its padding block dropped, then C2's four); a scan of C1 alone in MCU_Order, which fills
   --  C1's places in each MCU, clears its padding blocks and leaves C2's alone.
   procedure Arithmetic_DC_EOB_Scan_Layouts (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      package JA renames Jpeglib.Internal.Arithmetic;
      package JIC renames Jpeglib.Internal.Coefficients;
      use type JIC.Block_Layout;
      use type Jpeglib.Streams.Byte_Array;

      function Parse_Frame return Jpeglib.Internal.Frames.Frame is
         Storage : aliased constant Jpeglib.Streams.Byte_Array :=
           [0, 14, 8, 0, 16, 0, 24, 2, 1, 16#21#, 0, 2, 16#11#, 0];
         Source : aliased Jpeglib.Streams.Memory_Source;
      begin
         Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
         declare
            Segment : Jpeglib.Internal.Segments.Segment_Reader :=
              Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.SOF9, 0);
         begin
            return Jpeglib.Internal.Frames.Parse_SOF (Segment, Jpeglib.Baseline_DCT);
         end;
      end Parse_Frame;

      function Parse_Scan
        (Frame : Jpeglib.Internal.Frames.Frame;
         Storage : Jpeglib.Streams.Byte_Array) return Jpeglib.Internal.Scans.Scan
      is
         Bytes : aliased constant Jpeglib.Streams.Byte_Array := Storage;
         Source : aliased Jpeglib.Streams.Memory_Source;
      begin
         Jpeglib.Streams.Open (Source, Bytes'Unchecked_Access);
         declare
            Segment : Jpeglib.Internal.Segments.Segment_Reader :=
              Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.SOS, 0);
         begin
            return Jpeglib.Internal.Scans.Parse_SOS (Frame, Segment);
         end;
      end Parse_Scan;

      function Tables return JA.Arithmetic_State is
         Storage : aliased constant Jpeglib.Streams.Byte_Array := [0, 6, 16#00#, 16#A5#, 16#10#, 0];
         Source : aliased Jpeglib.Streams.Memory_Source;
         State : JA.Arithmetic_State;
         Outcome : Jpeglib.Results.Result;
      begin
         Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
         declare
            Segment : Jpeglib.Internal.Segments.Segment_Reader :=
              Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.DAC, 0);
         begin
            Outcome := JA.Parse_DAC (State, Segment);
         end;
         Assert (Jpeglib.Results.Succeeded (Outcome), "DAC");
         return State;
      end Tables;

      --  The DC value of the block at Row, Column of component C's grid, the MCU padding included.
      function Value (C : Positive; Row, Column : Natural) return Jpeglib.Coefficients.Quantized_Coefficient is
        (Jpeglib.Coefficients.Quantized_Coefficient (C * 40 + Row * 9 + Column * 3 - 50));

      type Position is record
         C : Positive;
         Row, Column : Natural;
      end record;
      type Position_List is array (Positive range <>) of Position;

      --  The blocks an interleaved scan codes, in order, and those of a scan of C1 alone.
      Interleaved : constant Position_List :=
        [(1, 0, 0), (1, 0, 1), (2, 0, 0), (1, 0, 2), (1, 0, 3), (2, 0, 1),
         (1, 1, 0), (1, 1, 1), (2, 1, 0), (1, 1, 2), (1, 1, 3), (2, 1, 1)];
      C1_Alone : constant Position_List := [(1, 0, 0), (1, 0, 1), (1, 0, 2), (1, 1, 0), (1, 1, 1), (1, 1, 2)];

      --  The entropy-coded data of DC-only blocks at Positions, each a DC difference and an end of block,
      --  all sharing one set of statistics, then EOI.
      function Entropy (Positions : Position_List) return Jpeglib.Streams.Byte_Array is
         Storage : aliased Jpeglib.Streams.Byte_Array := [1 .. 256 => 0];
         Target : aliased Jpeglib.Streams.Fixed_Buffer_Destination;
         Coder : JA.Encoder (Target'Access);
         DC_Bins : JA.Probability_Bin_Array (0 .. 63) := [others => JA.Initial_Probability_Bin];
         AC_Bins : JA.Probability_Bin_Array (0 .. 31) := [others => JA.Initial_Probability_Bin];
         Contexts : JA.DC_Context_Array := [others => 0];
         Previous : array (1 .. 2) of JA.DC_Difference := [others => 0];
         Outcome : Jpeglib.Results.Result;
      begin
         Jpeglib.Streams.Open (Target, Storage'Unchecked_Access);
         for Item of Positions loop
            declare
               DC : constant JA.DC_Difference := JA.DC_Difference (Value (Item.C, Item.Row, Item.Column));
            begin
               Outcome :=
                 JA.Encode_DC_Difference
                   (Coder, DC_Bins, Contexts (Jpeglib.Component_Index (Item.C)), 16#A5#, DC - Previous (Item.C));
               Assert (Jpeglib.Results.Succeeded (Outcome), "DC difference");
               Previous (Item.C) := DC;
               Outcome := JA.Encode_Bit (Coder, AC_Bins (0), 1);
               Assert (Jpeglib.Results.Succeeded (Outcome), "end of block");
            end;
         end loop;
         Outcome := JA.Finish (Coder);
         Assert (Jpeglib.Results.Succeeded (Outcome), "finish");
         return Storage (1 .. Natural (Jpeglib.Streams.Offset (Target))) & [16#FF#, 16#D9#];
      end Entropy;

      Frame : constant Jpeglib.Internal.Frames.Frame := Parse_Frame;
      Both : constant Jpeglib.Internal.Scans.Scan := Parse_Scan (Frame, [0, 10, 2, 1, 0, 2, 0, 0, 63, 0]);
      First : constant Jpeglib.Internal.Scans.Scan := Parse_Scan (Frame, [0, 8, 1, 1, 0, 0, 63, 0]);
      Untouched : constant Jpeglib.Coefficients.Quantized_Coefficient := 77;

      --  Decodes Data of Scan into Blocks (from 1) with Layout; Next is the Next_Block afterwards.
      procedure Decode
        (Scan : Jpeglib.Internal.Scans.Scan;
         Data : Jpeglib.Streams.Byte_Array;
         Layout : JIC.Block_Layout;
         Blocks : out JIC.Block_Array;
         Next : out Natural)
      is
         Storage : aliased constant Jpeglib.Streams.Byte_Array := Data;
         Source : aliased Jpeglib.Streams.Memory_Source;
         Reader : aliased Jpeglib.Internal.Bit_Streams.Entropy_Reader (Source'Access);
         Predictors : JIC.Predictor_Array := [others => 0];
         DC_Bins : JA.Probability_Bin_Array (0 .. 63) := [others => JA.Initial_Probability_Bin];
         AC_Bins : JA.Probability_Bin_Array (0 .. 31) := [others => JA.Initial_Probability_Bin];
         Contexts : JA.DC_Context_Array := [others => 0];
         Result : JIC.Scan_Result;
      begin
         Blocks := [others => [others => Untouched]];
         Next := Blocks'First;
         Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
         Result :=
           JIC.Decode_Arithmetic_DC_EOB_Scan
             (Frame, Scan, Tables, Reader'Access, Blocks, Next, Predictors, DC_Bins, AC_Bins, Contexts,
              Layout => Layout);
         Assert (Jpeglib.Results.Succeeded (Result.Outcome), JIC.Block_Layout'Image (Layout) & ": decode failed");
         Assert (Natural (Result.Blocks_Decoded) = Next - Blocks'First, "blocks decoded");
      end Decode;

      --  Asserts that Block holds the DC value of the block at Where and nothing else.
      procedure Expect (Label : String; Block : Jpeglib.Coefficients.DCT_Block; Where : Position) is
      begin
         Assert (Block (0) = Value (Where.C, Where.Row, Where.Column), Label & ": DC");
         Assert ((for all K in Jpeglib.Coefficient_Index range 1 .. 63 => Block (K) = 0), Label & ": AC");
      end Expect;

      Interleaved_Data : constant Jpeglib.Streams.Byte_Array := Entropy (Interleaved);
      Blocks : JIC.Block_Array (1 .. 12);
      Next : Natural;
   begin
      for Layout in JIC.Scan_Order .. JIC.MCU_Order loop
         if Layout /= JIC.Component_Order then
            Decode (Both, Interleaved_Data, Layout, Blocks, Next);
            Assert (Next = 13, JIC.Block_Layout'Image (Layout) & ": twelve blocks");
            for Index in Interleaved'Range loop
               Expect (JIC.Block_Layout'Image (Layout), Blocks (Index), Interleaved (Index));
            end loop;
         end if;
      end loop;

      Decode (Both, Interleaved_Data, JIC.Component_Order, Blocks, Next);
      Assert (Next = 11, "Component_Order: ten blocks, the padding dropped");
      for Index in C1_Alone'Range loop
         Expect ("Component_Order C1", Blocks (Index), C1_Alone (Index));
      end loop;
      for Index in 1 .. 4 loop
         Expect ("Component_Order C2", Blocks (6 + Index), (2, (Index - 1) / 2, (Index - 1) mod 2));
      end loop;
      Assert (Blocks (11) (0) = Untouched and then Blocks (12) (0) = Untouched, "Component_Order: beyond");

      Decode (First, Entropy (C1_Alone), JIC.MCU_Order, Blocks, Next);
      Assert (Next = 9, "MCU_Order of C1 alone: its eight padded blocks");
      for Index in Interleaved'Range loop
         if Interleaved (Index).C = 2 then
            Assert (Blocks (Index) (0) = Untouched, "MCU_Order of C1 alone: C2's places untouched");
         elsif Interleaved (Index).Column = 3 then
            Assert (Blocks (Index) = [0 .. 63 => 0], "MCU_Order of C1 alone: padding cleared");
         else
            Expect ("MCU_Order of C1 alone", Blocks (Index), Interleaved (Index));
         end if;
      end loop;
   end Arithmetic_DC_EOB_Scan_Layouts;

   procedure Arithmetic_Decoder_Decodes_Sequential_Scan (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      function Gray_Frame_8x8 return Jpeglib.Internal.Frames.Frame is
         Source : aliased Jpeglib.Streams.Memory_Source;
      begin
         Jpeglib.Streams.Open (Source, SOF2_Gray_8x8_Storage'Access);
         declare
            Segment : Jpeglib.Internal.Segments.Segment_Reader :=
              Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.SOF0, 160);
         begin
            return Jpeglib.Internal.Frames.Parse_SOF (Segment, Jpeglib.Baseline_DCT);
         end;
      end Gray_Frame_8x8;

      function Arithmetic_Tables return Jpeglib.Internal.Arithmetic.Arithmetic_State is
         Storage : aliased constant Jpeglib.Streams.Byte_Array :=
           [0, 6,
            16#00#, 16#A5#,
            16#10#, 0];
         Source : aliased Jpeglib.Streams.Memory_Source;
         State : Jpeglib.Internal.Arithmetic.Arithmetic_State;
         Outcome : Jpeglib.Results.Result;
      begin
         Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
         declare
            Segment : Jpeglib.Internal.Segments.Segment_Reader :=
              Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.DAC, 0);
         begin
            Outcome := Jpeglib.Internal.Arithmetic.Parse_DAC (State, Segment);
         end;
         Assert (Jpeglib.Results.Succeeded (Outcome), "arithmetic sequential scan DAC parse failed");
         return State;
      end Arithmetic_Tables;

      Frame : constant Jpeglib.Internal.Frames.Frame := Gray_Frame_8x8;
      Scan : constant Jpeglib.Internal.Scans.Scan := Gray_Scan (Frame);
      Tables : constant Jpeglib.Internal.Arithmetic.Arithmetic_State := Arithmetic_Tables;
      Storage : aliased constant Jpeglib.Streams.Byte_Array := [126, 119, 0, 0, 0, 0];
      Source : aliased Jpeglib.Streams.Memory_Source;
      Entropy : aliased Jpeglib.Internal.Bit_Streams.Entropy_Reader (Source'Access);
      Blocks : Jpeglib.Internal.Coefficients.Block_Array (1 .. 1) := [others => [others => 0]];
      Next_Block : Natural := Blocks'First;
      Predictors : Jpeglib.Internal.Coefficients.Predictor_Array := [others => 0];
      Result : Jpeglib.Internal.Coefficients.Scan_Result;
   begin
      Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
      Result :=
        Jpeglib.Internal.Coefficients.Decode_Arithmetic_Sequential_Scan
          (Frame,
           Scan,
           Tables,
           Entropy'Access,
           Blocks,
           Next_Block,
           Predictors);

      Assert (Jpeglib.Results.Succeeded (Result.Outcome), "arithmetic sequential scan decode failed");
      Assert (Result.Blocks_Decoded = 1, "arithmetic sequential scan block count mismatch");
      Assert (Next_Block = 2, "arithmetic sequential scan next block mismatch");
      Assert (Blocks (1) (0) = 0, "arithmetic sequential scan DC mismatch");
      Assert (Blocks (1) (1) = 1, "arithmetic sequential scan AC coefficient mismatch");

      for Index in Jpeglib.Coefficient_Index range 2 .. 63 loop
         Assert (Blocks (1) (Index) = 0, "arithmetic sequential scan AC tail mismatch");
      end loop;
   end Arithmetic_Decoder_Decodes_Sequential_Scan;

   procedure Arithmetic_Decoder_Decodes_Color_Sequential_Scan
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);

      function Color_Frame_8x8 return Jpeglib.Internal.Frames.Frame is
         Storage : aliased constant Jpeglib.Streams.Byte_Array :=
           [0, 17,
            8, 0, 8, 0, 8, 3,
            1, 16#11#, 0,
            2, 16#11#, 0,
            3, 16#11#, 0];
         Source : aliased Jpeglib.Streams.Memory_Source;
      begin
         Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
         declare
            Segment : Jpeglib.Internal.Segments.Segment_Reader :=
              Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.SOF9, 0);
         begin
            return Jpeglib.Internal.Frames.Parse_SOF (Segment, Jpeglib.Baseline_DCT);
         end;
      end Color_Frame_8x8;

      function Color_Scan (Frame : Jpeglib.Internal.Frames.Frame) return Jpeglib.Internal.Scans.Scan is
         Storage : aliased constant Jpeglib.Streams.Byte_Array :=
           [0, 12,
            3,
            1, 16#00#,
            2, 16#00#,
            3, 16#00#,
            0, 63, 0];
         Source : aliased Jpeglib.Streams.Memory_Source;
      begin
         Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
         declare
            Segment : Jpeglib.Internal.Segments.Segment_Reader :=
              Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.SOS, 0);
         begin
            return Jpeglib.Internal.Scans.Parse_SOS (Frame, Segment);
         end;
      end Color_Scan;

      function Arithmetic_Tables return Jpeglib.Internal.Arithmetic.Arithmetic_State is
         Storage : aliased constant Jpeglib.Streams.Byte_Array :=
           [0, 6,
            16#00#, 16#A5#,
            16#10#, 0];
         Source : aliased Jpeglib.Streams.Memory_Source;
         State : Jpeglib.Internal.Arithmetic.Arithmetic_State;
         Outcome : Jpeglib.Results.Result;
      begin
         Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
         declare
            Segment : Jpeglib.Internal.Segments.Segment_Reader :=
              Jpeglib.Internal.Segments.Open (Source'Access, Jpeglib.Internal.Markers.DAC, 0);
         begin
            Outcome := Jpeglib.Internal.Arithmetic.Parse_DAC (State, Segment);
         end;
         Assert (Jpeglib.Results.Succeeded (Outcome), "arithmetic color scan DAC parse failed");
         return State;
      end Arithmetic_Tables;

      Frame : constant Jpeglib.Internal.Frames.Frame := Color_Frame_8x8;
      Scan : constant Jpeglib.Internal.Scans.Scan := Color_Scan (Frame);
      Tables : constant Jpeglib.Internal.Arithmetic.Arithmetic_State := Arithmetic_Tables;
      Storage : aliased constant Jpeglib.Streams.Byte_Array :=
        [126, 119, 126, 119, 126, 119, 0, 0, 0, 0];
      Source : aliased Jpeglib.Streams.Memory_Source;
      Entropy : aliased Jpeglib.Internal.Bit_Streams.Entropy_Reader (Source'Access);
      Blocks : Jpeglib.Internal.Coefficients.Block_Array (1 .. 3) := [others => [others => 0]];
      Next_Block : Natural := Blocks'First;
      Predictors : Jpeglib.Internal.Coefficients.Predictor_Array := [others => 0];
      Result : Jpeglib.Internal.Coefficients.Scan_Result;
   begin
      Jpeglib.Streams.Open (Source, Storage'Unchecked_Access);
      Result :=
        Jpeglib.Internal.Coefficients.Decode_Arithmetic_Sequential_Scan
          (Frame,
           Scan,
           Tables,
           Entropy'Access,
           Blocks,
           Next_Block,
           Predictors);

      Assert (Jpeglib.Results.Succeeded (Result.Outcome), "arithmetic color sequential scan decode failed");
      Assert (Result.Blocks_Decoded = 3, "arithmetic color sequential scan block count mismatch");
      Assert (Next_Block = 4, "arithmetic color sequential scan next block mismatch");

      for Block_Index in Blocks'Range loop
         Assert (Blocks (Block_Index) (0) = 0, "arithmetic color sequential scan DC mismatch");
         Assert (Blocks (Block_Index) (1) = 1, "arithmetic color sequential scan AC mismatch");
         for Index in Jpeglib.Coefficient_Index range 2 .. 63 loop
            Assert (Blocks (Block_Index) (Index) = 0, "arithmetic color sequential scan AC tail mismatch");
         end loop;
      end loop;
   end Arithmetic_Decoder_Decodes_Color_Sequential_Scan;
end Jpeglib_Testing.Test_Arithmetic;
