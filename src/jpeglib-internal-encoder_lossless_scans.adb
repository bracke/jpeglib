with Interfaces;

with Jpeglib.Errors;
with Jpeglib.Internal.Arithmetic;
with Jpeglib.Internal.Bit_Streams;
with Jpeglib.Internal.Coefficients;
with Jpeglib.Internal.Colors;
with Jpeglib.Internal.Lossless_Coding;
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

   --  The scan writer behind every public scan function. One pixel is one MCU; Components samples a
   --  pixel, each the image sample divided by 2 ** Point_Transform. Huffman coding when Use_Arithmetic
   --  is False, with DC_Definition; arithmetic coding with the two-dimensional model otherwise.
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
      Width : constant Natural := Natural (Input.Descriptor.Width);
      Height : constant Natural := Natural (Input.Descriptor.Height);
      Total : constant Pixel_Count := Pixel_Count (Width) * Pixel_Count (Height);
      Divisor : constant Positive := 2 ** Natural (Point_Transform);
      Initial : constant Positive := Coding.Initial_Prediction (Precision, Natural (Point_Transform));

      type Difference_Row is array (Component_Index range 1 .. Components, Natural range 0 .. Width - 1)
        of Coding.Coded_Difference;

      Restart_State : Restarts.Restart_State;
      Encoded : Pixel_Count := 0;
      First_Row : Natural := 0;
      Above : Difference_Row := [others => [others => 0]];
      Current : Difference_Row := [others => [others => 0]];
      Arithmetic_Encoder : Arithmetic.Encoder (Output'Unchecked_Access);
      --  Every component uses table 0, so all share its statistics area (T.81 B.2.3).
      Bins : Coding.Bin_Array := Coding.Initial_Bins;
      Bits : Bit_Streams.Bit_Writer (Output'Unchecked_Access);
      DC_Compile : Huffman.Compile_Result;
      Outcome : Results.Result;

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
         return Natural (Value) / Divisor;
      end Sample;

      function Prediction (Component : Component_Index; Column, Row : Natural) return Integer is
         use type Coding.Sample_Position;
         Where : constant Coding.Sample_Position := Coding.Position (Row, Column, First_Row);
      begin
         return
           Coding.Predict_At
             (Predictor_Selection,
              Where,
              Initial,
              Ra => (if Column > 0 then Sample (Component, Column - 1, Row) else 0),
              Rb => (if Where in Coding.Line_Start | Coding.Inside then Sample (Component, Column, Row - 1) else 0),
              Rc => (if Where = Coding.Inside then Sample (Component, Column - 1, Row - 1) else 0));
      end Prediction;

      function Code
        (Component : Component_Index;
         Column, Row : Natural;
         Value : Coding.Coded_Difference) return Results.Result is
      begin
         if not Use_Arithmetic then
            return Coefficients.Encode_Lossless_Difference (Bits, DC_Compile.Table, Interfaces.Integer_32 (Value));
         end if;

         return
           Coding.Encode_Difference
             (Arithmetic_Encoder,
              Bins,
              Da => (if Column = 0 then 0 else Current (Component, Column - 1)),
              Db => (if Row = First_Row then 0 else Above (Component, Column)),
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
         if Results.Succeeded (Restart_Outcome) then
            --  T.81 H.1.1 and H.1.2.3.4: the prediction and the statistics are reset. The interval
            --  is a whole number of rows, so it begins the next row.
            First_Row := Natural (Encoded / Pixel_Count (Width));
            if Use_Arithmetic then
               Arithmetic.Reset (Arithmetic_Encoder);
               Bins := Coding.Initial_Bins;
            end if;
         end if;
         return Restart_Outcome;
      end Write_Restart_When_Due;
   begin
      if not Coding.Restart_Allowed (Restart, Width) then
         return Restart_Not_Allowed (Restart);
      end if;

      if not Use_Arithmetic then
         DC_Compile := Huffman.Compile (DC_Definition);
         if not Results.Succeeded (DC_Compile.Outcome) then
            return DC_Compile.Outcome;
         end if;
      end if;

      Restarts.Configure (Restart_State, Restart);
      for Row in 0 .. Height - 1 loop
         for Column in 0 .. Width - 1 loop
            for Component in Component_Index range 1 .. Components loop
               Current (Component, Column) :=
                 Coding.Difference (Sample (Component, Column, Row), Prediction (Component, Column, Row));
               Outcome := Code (Component, Column, Row, Current (Component, Column));
               if not Results.Succeeded (Outcome) then
                  return Outcome;
               end if;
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
         Above := Current;
      end loop;

      return (if Use_Arithmetic then Arithmetic.Finish (Arithmetic_Encoder) else Bit_Streams.Flush_Byte (Bits));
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
