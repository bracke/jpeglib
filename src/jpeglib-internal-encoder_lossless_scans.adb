with Interfaces;

with Jpeglib.Errors;
with Jpeglib.Internal.Arithmetic;
with Jpeglib.Internal.Bit_Streams;
with Jpeglib.Internal.Coefficients;
with Jpeglib.Internal.Colors;
with Jpeglib.Internal.Lossless_Coding;
with Jpeglib.Internal.Lossless_Heap;
with Jpeglib.Internal.Restarts;
with Jpeglib.Internal.Writers;

package body Jpeglib.Internal.Encoder_Lossless_Scans is
   package Coding renames Lossless_Coding;

   --  The DAC conditioning value the encoder headers write for DC (lossless) table 0: L = 5, U = 10.
   Conditioning : constant Arithmetic.Conditioning_Value := 16#A5#;

   --  The precision of the samples this package codes.
   Precision : constant := 8;

   --  How the samples of a pixel are read from the image.
   --  @enum Gray One byte a pixel.
   --  @enum Gray_Alpha Two bytes a pixel, grey then alpha.
   --  @enum RGB Colors.Read_RGB.
   --  @enum CMYK Colors.Read_CMYK: CMYK_32 and YCCK_32 as stored.
   type Sample_Mode is (Gray, Gray_Alpha, RGB, CMYK);

   function Restart_Not_Allowed (Restart : Restart_Interval) return Results.Result is
     (Results.Failure
        (Errors.Make (Errors.Restart_Invalid_State, (Detail => Long_Long_Integer (Restart), others => <>))));

   --  The Huffman category of a difference (T.81 Table H.2): the bit length of its magnitude, 16 for 32768.
   function Category (Value : Coding.Coded_Difference) return Byte is
      Magnitude : constant Natural := abs Value;
      Result : Natural := 0;
   begin
      while Result < 16 and then Magnitude >= 2 ** Result loop
         Result := Result + 1;
      end loop;
      return Byte (Result);
   end Category;

   package body Sample_Scans is
      function Encode_Sample_Scan
        (Output : in out Streams.Destination'Class;
         Width : Image_Width;
         Height : Image_Height;
         Components : Component_Index;
         Precision : Sample_Precision;
         Use_Arithmetic : Boolean;
         DC_Definition : Huffman.Huffman_Definition;
         Restart : Restart_Interval;
         Predictor_Selection : Lossless_Predictor_Selection;
         Point_Transform : Lossless_Point_Transform_Value;
         Count_Only : Boolean;
         Frequencies : in out Huffman.Symbol_Frequencies) return Results.Result
      is
         use type Huffman.Symbol_Frequency;

         Columns : constant Natural := Natural (Width);
         Rows : constant Natural := Natural (Height);
         Total : constant Pixel_Count := Pixel_Count (Width) * Pixel_Count (Height);
         Divisor : constant Positive := 2 ** Natural (Point_Transform);
         Largest_Sample : constant Positive := 2 ** Natural (Precision) - 1;
         Initial : constant Positive := Coding.Initial_Prediction (Natural (Precision), Natural (Point_Transform));

         --  Only the arithmetic model conditions on the neighbouring differences (Da, Db).
         Keeps_Rows : constant Boolean := Use_Arithmetic and then not Count_Only;

         Restart_State : Restarts.Restart_State;
         Encoded : Pixel_Count := 0;
         First_Row : Natural := 0;
         --  The differences of the row above and of the current row, Column + 1 for Column; up to four
         --  bytes x 4 components x 65535 columns each, so on the heap, not the stack, zeroed and freed on
         --  every exit. Empty unless Keeps_Rows.
         Above : Lossless_Heap.Sample_Holder (Components, (if Keeps_Rows then Columns else 0));
         Current : Lossless_Heap.Sample_Holder (Components, (if Keeps_Rows then Columns else 0));
         Arithmetic_Encoder : Arithmetic.Encoder (Output'Unchecked_Access);
         --  Every component uses table 0, so all share its statistics area (T.81 B.2.3).
         Bins : Coding.Bin_Array := Coding.Initial_Bins;
         Bits : Bit_Streams.Bit_Writer (Output'Unchecked_Access);
         DC_Compile : Huffman.Compile_Result;
         Outcome : Results.Result;

         --  The point-transformed sample; a sample above 2 ** P - 1 fails the range check.
         function Shifted (Component : Component_Index; Column, Row : Natural) return Natural is
            Value : constant Natural range 0 .. Largest_Sample := Sample (Component, Column, Row);
         begin
            return Value / Divisor;
         end Shifted;

         function Prediction (Component : Component_Index; Column, Row : Natural) return Integer is
            use type Coding.Sample_Position;
            Where : constant Coding.Sample_Position := Coding.Position (Row, Column, First_Row);
         begin
            return
              Coding.Predict_At
                (Predictor_Selection,
                 Where,
                 Initial,
                 Ra => (if Column > 0 then Shifted (Component, Column - 1, Row) else 0),
                 Rb => (if Where in Coding.Line_Start | Coding.Inside then Shifted (Component, Column, Row - 1) else 0),
                 Rc => (if Where = Coding.Inside then Shifted (Component, Column - 1, Row - 1) else 0));
         end Prediction;

         function Code
           (Component : Component_Index;
            Column, Row : Natural;
            Value : Coding.Coded_Difference) return Results.Result is
         begin
            if Count_Only then
               Frequencies (Category (Value)) := Frequencies (Category (Value)) + 1;
               return Results.Success;
            elsif not Use_Arithmetic then
               return Coefficients.Encode_Lossless_Difference (Bits, DC_Compile.Table, Interfaces.Integer_32 (Value));
            end if;

            return
              Coding.Encode_Difference
                (Arithmetic_Encoder,
                 Bins,
                 Da => (if Column = 0 then 0 else Current.Data (Component, Column)),
                 Db => (if Row = First_Row then 0 else Above.Data (Component, Column + 1)),
                 Conditioning => Conditioning,
                 Value => Value);
         end Code;

         function Write_Restart_When_Due return Results.Result is
            Marker : Marker_Code;
            Restart_Outcome : Results.Result;
         begin
            if Restart = 0 or else Restarts.MCUs_Until_Restart (Restart_State) /= 0 or else Encoded = Total then
               return Results.Success;
            end if;

            Marker := Restarts.Expected_Marker (Restart_State);
            if Count_Only then
               Restart_Outcome := Results.Success;
            elsif Use_Arithmetic then
               Restart_Outcome := Arithmetic.Finish (Arithmetic_Encoder);
               if Results.Succeeded (Restart_Outcome) then
                  Restart_Outcome := Writers.Write_Marker (Output, Marker);
               end if;
            else
               Restart_Outcome := Bit_Streams.Write_Restart_Marker (Bits, Marker);
            end if;
            if not Results.Succeeded (Restart_Outcome) then
               return Restart_Outcome;
            end if;

            Restart_Outcome := Restarts.Accept_Restart (Restart_State, Marker, 0);
            if Results.Succeeded (Restart_Outcome) then
               --  T.81 H.1.1 and H.1.2.3.4: the prediction and the statistics are reset. The interval
               --  is a whole number of rows, so it begins the next row.
               First_Row := Natural (Encoded / Pixel_Count (Width));
               if Use_Arithmetic and then not Count_Only then
                  Arithmetic.Reset (Arithmetic_Encoder);
                  Bins := Coding.Initial_Bins;
               end if;
            end if;
            return Restart_Outcome;
         end Write_Restart_When_Due;
      begin
         if not Coding.Restart_Allowed (Restart, Columns) then
            return Restart_Not_Allowed (Restart);
         end if;

         if not Use_Arithmetic and then not Count_Only then
            DC_Compile := Huffman.Compile (DC_Definition);
            if not Results.Succeeded (DC_Compile.Outcome) then
               return DC_Compile.Outcome;
            end if;
         end if;

         Restarts.Configure (Restart_State, Restart);
         for Row in 0 .. Rows - 1 loop
            for Column in 0 .. Columns - 1 loop
               for Component in Component_Index range 1 .. Components loop
                  declare
                     Value : constant Coding.Coded_Difference :=
                       Coding.Difference (Shifted (Component, Column, Row), Prediction (Component, Column, Row));
                  begin
                     Outcome := Code (Component, Column, Row, Value);
                     if not Results.Succeeded (Outcome) then
                        return Outcome;
                     end if;
                     if Keeps_Rows then
                        Current.Data (Component, Column + 1) := Value;
                     end if;
                  end;
               end loop;

               Outcome := Restarts.Advance_MCU (Restart_State);
               if not Results.Succeeded (Outcome) then
                  return Outcome;
               end if;

               Encoded := Encoded + 1;
               Outcome := Write_Restart_When_Due;
               if not Results.Succeeded (Outcome) then
                  return Outcome;
               end if;
            end loop;
            --  The current row becomes the row above; the old row above is overwritten column by column
            --  before it is read again.
            declare
               Previous : constant Lossless_Heap.Sample_Array_Access := Above.Data;
            begin
               Above.Data := Current.Data;
               Current.Data := Previous;
            end;
         end loop;

         if Count_Only then
            return Results.Success;
         end if;
         return (if Use_Arithmetic then Arithmetic.Finish (Arithmetic_Encoder) else Bit_Streams.Flush_Byte (Bits));
      exception
         when Constraint_Error =>
            return Results.Failure (Errors.Internal_Invariant_Failed);
      end Encode_Sample_Scan;
   end Sample_Scans;

   --  The scan writer behind every 8-bit scan function. One pixel is one MCU; Components samples a
   --  pixel, read from Input as Mode says. Huffman coding when Use_Arithmetic is False, with
   --  DC_Definition; arithmetic coding with the two-dimensional model otherwise.
   function Encode_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Use_Arithmetic : Boolean;
      DC_Definition : Huffman.Huffman_Definition;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value;
      Components : Component_Index;
      Mode : Sample_Mode) return Results.Result
   is
      function Sample (Component : Component_Index; Column, Row : Natural) return Natural is
         Value : Byte;
      begin
         case Mode is
            when Gray =>
               Value := Input.Storage (Input.Storage'First + Row * Natural (Input.Descriptor.Stride) + Column);
            when Gray_Alpha =>
               Value :=
                 Input.Storage
                   (Input.Storage'First + Row * Natural (Input.Descriptor.Stride) + Column * 2
                    + Natural (Component) - 1);
            when RGB =>
               declare
                  Pixel : constant Colors.RGB_Sample := Colors.Read_RGB (Input, Column, Row);
               begin
                  Value := (case Component is when 1 => Pixel.R, when 2 => Pixel.G, when others => Pixel.B);
               end;
            when CMYK =>
               declare
                  Pixel : constant Colors.CMYK_Sample := Colors.Read_CMYK (Input, Column, Row);
               begin
                  Value :=
                    (case Component is
                        when 1 => Pixel.C, when 2 => Pixel.M, when 3 => Pixel.Y, when others => Pixel.K);
               end;
         end case;
         return Natural (Value);
      end Sample;

      package Scans is new Sample_Scans (Sample);
      Unused : Huffman.Symbol_Frequencies := [others => 0];
   begin
      if Natural (Point_Transform) >= Precision then
         --  An 8-bit sample keeps no bit (T.81 A.4); the SOS writer refuses the same.
         return Results.Failure (Errors.Scan_Invalid_Definition);
      end if;

      return
        Scans.Encode_Sample_Scan
          (Output,
           Input.Descriptor.Width,
           Input.Descriptor.Height,
           Components,
           Precision,
           Use_Arithmetic,
           DC_Definition,
           Restart,
           Predictor_Selection,
           Point_Transform,
           Count_Only => False,
           Frequencies => Unused);
   exception
      when Constraint_Error =>
         return Results.Failure (Errors.Internal_Invariant_Failed);
   end Encode_Scan;

   --  Arithmetic scans do not use a Huffman table; they pass this empty one.
   No_Table : Huffman.Huffman_Definition;

   function Encode_Lossless_Gray_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      DC_Definition : Huffman.Huffman_Definition;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value) return Results.Result is
     (Encode_Scan
        (Output, Input, False, DC_Definition, Restart, Predictor_Selection, Point_Transform, 1, Gray));

   function Encode_Lossless_RGB_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      DC_Definition : Huffman.Huffman_Definition;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value) return Results.Result is
     (Encode_Scan
        (Output, Input, False, DC_Definition, Restart, Predictor_Selection, Point_Transform, 3, RGB));

   function Encode_Lossless_CMYK_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      DC_Definition : Huffman.Huffman_Definition;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value) return Results.Result is
     (Encode_Scan
        (Output, Input, False, DC_Definition, Restart, Predictor_Selection, Point_Transform, 4, CMYK));

   function Encode_Lossless_Gray_Alpha_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      DC_Definition : Huffman.Huffman_Definition;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value) return Results.Result is
     (Encode_Scan
        (Output, Input, False, DC_Definition, Restart, Predictor_Selection, Point_Transform, 2, Gray_Alpha));

   function Encode_Arithmetic_Lossless_Gray_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value) return Results.Result is
     (Encode_Scan (Output, Input, True, No_Table, Restart, Predictor_Selection, Point_Transform, 1, Gray));

   function Encode_Arithmetic_Lossless_RGB_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value) return Results.Result is
     (Encode_Scan (Output, Input, True, No_Table, Restart, Predictor_Selection, Point_Transform, 3, RGB));

   function Encode_Arithmetic_Lossless_CMYK_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value) return Results.Result is
     (Encode_Scan (Output, Input, True, No_Table, Restart, Predictor_Selection, Point_Transform, 4, CMYK));

   function Encode_Arithmetic_Lossless_Gray_Alpha_Scan
     (Output : in out Streams.Destination'Class;
      Input : Images.Image_View;
      Restart : Restart_Interval;
      Predictor_Selection : Lossless_Predictor_Selection;
      Point_Transform : Lossless_Point_Transform_Value) return Results.Result is
     (Encode_Scan (Output, Input, True, No_Table, Restart, Predictor_Selection, Point_Transform, 2, Gray_Alpha));

   --  The writer of both zero-residual scans: Components zero differences for each pixel.
   function Encode_Zero_Residual_Scan
     (Output : in out Streams.Destination'Class;
      Use_Arithmetic : Boolean;
      DC_Definition : Huffman.Huffman_Definition;
      Restart : Restart_Interval;
      Width : Image_Width;
      Height : Image_Height;
      Components : Component_Index) return Results.Result
   is
      Total : constant Pixel_Count := Pixel_Count (Width) * Pixel_Count (Height);
      Restart_State : Restarts.Restart_State;
      Remaining : Pixel_Count := Total;
      Arithmetic_Encoder : Arithmetic.Encoder (Output'Unchecked_Access);
      Bins : Coding.Bin_Array := Coding.Initial_Bins;
      Bits : Bit_Streams.Bit_Writer (Output'Unchecked_Access);
      DC_Compile : Huffman.Compile_Result;
      Outcome : Results.Result;

      function Write_Restart_When_Due return Results.Result is
         Marker : Marker_Code;
         Restart_Outcome : Results.Result;
      begin
         if Restart = 0 or else Restarts.MCUs_Until_Restart (Restart_State) /= 0 or else Remaining = 0 then
            return Results.Success;
         end if;

         Marker := Restarts.Expected_Marker (Restart_State);
         if Use_Arithmetic then
            Restart_Outcome := Arithmetic.Finish (Arithmetic_Encoder);
            if Results.Succeeded (Restart_Outcome) then
               Restart_Outcome := Writers.Write_Marker (Output, Marker);
            end if;
         else
            Restart_Outcome := Bit_Streams.Write_Restart_Marker (Bits, Marker);
         end if;
         if not Results.Succeeded (Restart_Outcome) then
            return Restart_Outcome;
         end if;

         Restart_Outcome := Restarts.Accept_Restart (Restart_State, Marker, 0);
         if Results.Succeeded (Restart_Outcome) and then Use_Arithmetic then
            Arithmetic.Reset (Arithmetic_Encoder);
            Bins := Coding.Initial_Bins;
         end if;
         return Restart_Outcome;
      end Write_Restart_When_Due;
   begin
      if not Coding.Restart_Allowed (Restart, Positive (Width)) then
         return Restart_Not_Allowed (Restart);
      end if;

      if not Use_Arithmetic then
         DC_Compile := Huffman.Compile (DC_Definition);
         if not Results.Succeeded (DC_Compile.Outcome) then
            return DC_Compile.Outcome;
         end if;
      end if;

      Restarts.Configure (Restart_State, Restart);
      while Remaining > 0 loop
         for Component in Component_Index range 1 .. Components loop
            --  Every difference, and so every Da and Db, is zero.
            Outcome :=
              (if Use_Arithmetic
               then Coding.Encode_Difference (Arithmetic_Encoder, Bins, 0, 0, Conditioning, 0)
               else Coefficients.Encode_Lossless_Difference (Bits, DC_Compile.Table, 0));
            if not Results.Succeeded (Outcome) then
               return Outcome;
            end if;
         end loop;

         Outcome := Restarts.Advance_MCU (Restart_State);
         if not Results.Succeeded (Outcome) then
            return Outcome;
         end if;

         Remaining := Remaining - 1;
         Outcome := Write_Restart_When_Due;
         if not Results.Succeeded (Outcome) then
            return Outcome;
         end if;
      end loop;

      return (if Use_Arithmetic then Arithmetic.Finish (Arithmetic_Encoder) else Bit_Streams.Flush_Byte (Bits));
   exception
      when Constraint_Error =>
         return Results.Failure (Errors.Internal_Invariant_Failed);
   end Encode_Zero_Residual_Scan;

   function Encode_Huffman_Zero_Residual_Scan
     (Output : in out Streams.Destination'Class;
      DC_Definition : Huffman.Huffman_Definition;
      Restart : Restart_Interval;
      Width : Image_Width;
      Height : Image_Height;
      Components : Component_Index) return Results.Result is
     (Encode_Zero_Residual_Scan (Output, False, DC_Definition, Restart, Width, Height, Components));

   function Encode_Arithmetic_Zero_Residual_Scan
     (Output : in out Streams.Destination'Class;
      Restart : Restart_Interval;
      Width : Image_Width;
      Height : Image_Height;
      Components : Component_Index) return Results.Result is
     (Encode_Zero_Residual_Scan (Output, True, No_Table, Restart, Width, Height, Components));

end Jpeglib.Internal.Encoder_Lossless_Scans;
