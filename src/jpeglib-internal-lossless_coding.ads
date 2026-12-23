with Jpeglib.Internal.Arithmetic;
with Jpeglib.Results;

--  @summary
--  The coding model of lossless scans (ITU-T T.81 H.1.2), shared by the lossless encoder and decoder.
--  @description
--  Prediction (T.81 H.1.2.1, Table H.1): the predictor selected in the scan header is used inside
--  the image; "the one-dimensional horizontal predictor (prediction sample Ra) is used for the first
--  line of samples at the start of the scan and at the beginning of each restart interval", "the
--  sample from the line above (prediction sample Rb) is used at the start of each line, except for
--  the first line", and at the beginning of the first line of the scan and of each restart interval
--  the prediction is 2 ** (P - Pt - 1). The divide by 2 of predictors 5 and 6 "is done by an
--  arithmetic-right-shift of the integer values", and "the difference between the prediction value
--  and the input is calculated modulo 2 ** 16".
--
--  Arithmetic coding (T.81 H.1.2.3): the differences are coded with the decision tree of the DC
--  differences (T.81 F.1.4.1) but with the two-dimensional statistical model of Table H.3: 158 bins
--  a component, the first 100 four bins (S0, SS, SP, SN) for each of the 25 classifications of the
--  differences coded to the left (Da) and above (Db) (Figure H.2), then two sets of X1 .. X15 and
--  M2 .. M15, at 100 when Db is zero or small and at 129 when Db is large. The classification uses
--  the L and U bounds of the DAC conditioning value (T.81 F.1.4.4.1.2).
--
--  Restarts (T.81 H.1.1): "for the lossless processes the restart interval shall be an integer
--  multiple of the number of MCU in an MCU-row", so a restart interval always begins a line.
package Jpeglib.Internal.Lossless_Coding is
   pragma Preelaborate;

   --  The largest magnitude a coded difference can have: the modulo 2 ** 16 difference lies in
   --  -32767 .. 32768 (T.81 Table H.2).
   Largest_Difference : constant := 32_768;

   --  A difference as coded: the modulo 2 ** 16 representative.
   subtype Coded_Difference is Integer range -Largest_Difference .. Largest_Difference;

   --  Where a sample lies relative to the start of its scan or restart interval, which decides how it
   --  is predicted (T.81 H.1.2.1).
   --  @enum Interval_Start The first sample of the first line: predicted by 2 ** (P - Pt - 1).
   --  @enum First_Line Another sample of the first line: predicted by Ra.
   --  @enum Line_Start The first sample of a later line: predicted by Rb.
   --  @enum Inside Any other sample: predicted by the selected predictor.
   type Sample_Position is (Interval_Start, First_Line, Line_Start, Inside);

   --  The position of a sample.
   --  @param Row The sample's line in its component.
   --  @param Column The sample's column in its component.
   --  @param First_Row The first line of the current scan or restart interval in that component.
   --  @return The position.
   function Position (Row, Column, First_Row : Natural) return Sample_Position is
     (if Row = First_Row then (if Column = 0 then Interval_Start else First_Line)
      elsif Column = 0 then Line_Start
      else Inside)
     with Pre => Row >= First_Row;

   --  The prediction at the start of the scan and of each restart interval, 2 ** (P - Pt - 1).
   --  @param Precision The sample precision P.
   --  @param Point_Transform The point transform Pt; less than Precision.
   --  @return The prediction.
   function Initial_Prediction (Precision : Positive; Point_Transform : Natural) return Positive is
     (2 ** (Precision - Point_Transform - 1))
     with Pre => Precision <= 16 and then Point_Transform < Precision;

   --  The prediction of a sample by one of the predictors of Table H.1, in full integer precision.
   --  @param Selection The predictor, 1 .. 7.
   --  @param Ra The reconstructed sample to the left.
   --  @param Rb The reconstructed sample above.
   --  @param Rc The reconstructed sample above and to the left.
   --  @return The prediction.
   function Predict (Selection : Lossless_Predictor_Selection; Ra, Rb, Rc : Natural) return Integer
     with Pre => Ra < 2 ** 16 and then Rb < 2 ** 16 and then Rc < 2 ** 16;

   --  The prediction of a sample at a position.
   --  @param Selection The predictor of the scan.
   --  @param Where The sample's position.
   --  @param Initial The prediction at the start of an interval (Initial_Prediction).
   --  @param Ra The reconstructed sample to the left; ignored when Where is Interval_Start or Line_Start.
   --  @param Rb The reconstructed sample above; ignored when Where is Interval_Start or First_Line.
   --  @param Rc The reconstructed sample above and to the left; used only when Where is Inside.
   --  @return The prediction.
   function Predict_At
     (Selection : Lossless_Predictor_Selection;
      Where : Sample_Position;
      Initial : Positive;
      Ra, Rb, Rc : Natural) return Integer is
     (case Where is
         when Interval_Start => Initial,
         when First_Line => Ra,
         when Line_Start => Rb,
         when Inside => Predict (Selection, Ra, Rb, Rc))
     with Pre => Ra < 2 ** 16 and then Rb < 2 ** 16 and then Rc < 2 ** 16;

   --  The difference to code for a sample: Sample - Prediction modulo 2 ** 16, as -32767 .. 32768.
   --  @param Sample The (point-transformed) sample.
   --  @param Prediction Its prediction.
   --  @return The coded difference.
   function Difference (Sample : Natural; Prediction : Integer) return Coded_Difference
     with Pre => Sample < 2 ** 16 and then Prediction in -2 ** 17 .. 2 ** 17;

   --  The sample a decoder reconstructs: Prediction + Value modulo 2 ** 16.
   --  @param Prediction The prediction.
   --  @param Value The decoded difference.
   --  @return The reconstructed sample, 0 .. 65535.
   function Reconstruct (Prediction : Integer; Value : Coded_Difference) return Natural
     with Pre => Prediction in -2 ** 17 .. 2 ** 17,
          Post => Reconstruct'Result < 2 ** 16;

   --  The arithmetic statistics of one component (T.81 Table H.3).
   subtype Bin_Array is Arithmetic.Probability_Bin_Array (0 .. 157);

   --  Statistics in their initial state, for the start of a scan or restart interval (T.81 H.1.2.3.4).
   --  @return The bins.
   function Initial_Bins return Bin_Array;

   --  The statistics of each conditioning table a scan may use.
   type Bin_Tables is array (Table_Index) of Bin_Array;

   --  Statistics of every table in their initial state, as a decoder keeps them on the heap: five
   --  kilobytes.
   --  @field Tables Each table's bins, Initial_Bins to begin with.
   type Bin_Set is record
      Tables : Bin_Tables := [others => Initial_Bins];
   end record;

   --  The classification of a difference for conditioning: 0 zero, 1 small positive, 2 small negative,
   --  3 large positive, 4 large negative (T.81 F.1.4.4.1.2: small means a magnitude above 0 when
   --  L = 0 or 2 ** (L - 1) when L > 0, and at most 2 ** U).
   --  @param Value The difference.
   --  @param Conditioning The DAC conditioning value, L + 16 * U.
   --  @return The class.
   function Classify (Value : Coded_Difference; Conditioning : Arithmetic.Conditioning_Value) return Natural
     with Post => Classify'Result <= 4;

   --  Arithmetic-code one difference with the two-dimensional model.
   --  @param Object The arithmetic encoder.
   --  @param Bins The statistics of the component, updated.
   --  @param Da The difference coded for the sample to the left; 0 at the start of a line.
   --  @param Db The difference coded for the sample above; 0 on the first line of the scan or of a
   --  restart interval.
   --  @param Conditioning The DAC conditioning value of the component's table.
   --  @param Value The difference.
   --  @return Success, or the write failure.
   function Encode_Difference
     (Object : in out Arithmetic.Encoder;
      Bins : in out Bin_Array;
      Da, Db : Coded_Difference;
      Conditioning : Arithmetic.Conditioning_Value;
      Value : Coded_Difference) return Results.Result;

   --  One decoded difference.
   --  @field Outcome Success, or why it could not be decoded.
   --  @field Source Input offset of the last byte read, or of the failure.
   --  @field Value The difference; 0 on failure.
   type Decode_Result is record
      Outcome : Results.Result := Results.Success;
      Source : Source_Offset := 0;
      Value : Coded_Difference := 0;
   end record;

   --  Arithmetic-decode one difference with the two-dimensional model.
   --  @param Object The arithmetic decoder.
   --  @param Bins The statistics of the component, updated.
   --  @param Da The difference decoded for the sample to the left; 0 at the start of a line.
   --  @param Db The difference decoded for the sample above; 0 on the first line of the scan or of a
   --  restart interval.
   --  @param Conditioning The DAC conditioning value of the component's table.
   --  @return The difference, or the read failure, or Coefficient_Invalid_Encoding when the magnitude
   --  category exceeds 15.
   function Decode_Difference
     (Object : in out Arithmetic.Decoder;
      Bins : in out Bin_Array;
      Da, Db : Coded_Difference;
      Conditioning : Arithmetic.Conditioning_Value) return Decode_Result;

   --  Whether a restart interval is allowed in a lossless scan: 0 (no restarts) or a multiple of the
   --  MCUs in an MCU row (T.81 H.1.1).
   --  @param Interval The restart interval in MCUs.
   --  @param MCUs_Per_Row The MCUs in one MCU row of the scan.
   --  @return Whether the interval is allowed.
   function Restart_Allowed (Interval : Restart_Interval; MCUs_Per_Row : Positive) return Boolean is
     (Interval = 0 or else Natural (Interval) mod MCUs_Per_Row = 0);
end Jpeglib.Internal.Lossless_Coding;
