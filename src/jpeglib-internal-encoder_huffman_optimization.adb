with Jpeglib.Internal.Encoder_Progressive_Scans;

package body Jpeglib.Internal.Encoder_Huffman_Optimization is
   use type Huffman.Symbol_Frequency;

   Zigzag_To_Natural : constant array (Coefficient_Index) of Coefficient_Index :=
     [0, 1, 8, 16, 9, 2, 3, 10,
      17, 24, 32, 25, 18, 11, 4, 5,
      12, 19, 26, 33, 40, 48, 41, 34,
      27, 20, 13, 6, 7, 14, 21, 28,
      35, 42, 49, 56, 57, 50, 43, 36,
      29, 22, 15, 23, 30, 37, 44, 51,
      58, 59, 52, 45, 38, 31, 39, 46,
      53, 60, 61, 54, 47, 55, 62, 63];

   --  The largest AC magnitude category an AC symbol RRRRSSSS can carry (T.81 F.1.2.2.1, Table F.2):
   --  a category of 16 would alias the next run length, so it is never counted; the coder rejects
   --  it with Coefficient_Invalid_Encoding.
   Largest_AC_Category : constant := 15;

   --  The restart bookkeeping of one scan as the scan encoders keep it (T.81 E.1.4 and F.1.1.5.1):
   --  after every Interval MCUs the DC predictions are reset to 0. A zero Interval disables restarts.
   --  @field Interval MCUs per restart interval; 0 disables restarts.
   --  @field Coded MCUs counted in the current interval.
   type Restart_Counter is record
      Interval : Restart_Interval := 0;
      Coded : Natural := 0;
   end record;

   --  Count one MCU and report whether it completes a restart interval.
   --  @param Counter The scan's restart bookkeeping.
   --  @param Reset Set to True when the MCU ends a restart interval, so the next MCU, if any, is coded
   --  after a restart marker with the DC predictions at 0.
   procedure End_MCU (Counter : in out Restart_Counter; Reset : out Boolean) is
   begin
      Reset := False;
      if Counter.Interval /= 0 then
         Counter.Coded := Counter.Coded + 1;
         if Counter.Coded = Natural (Counter.Interval) then
            Counter.Coded := 0;
            Reset := True;
         end if;
      end if;
   end End_MCU;

   --  The magnitude category SSSS of a value (T.81 F.1.2.1.1, Table F.1).
   --  @param Value The difference or coefficient.
   --  @return The number of bits of its magnitude.
   function Entropy_Category_For (Value : Long_Long_Integer) return Natural is
      Magnitude : Long_Long_Integer := Value;
      Limit : Long_Long_Integer := 1;
      Category : Natural := 0;
   begin
      if Magnitude < 0 then
         Magnitude := -Magnitude;
      end if;

      while Limit <= Magnitude loop
         Category := Category + 1;
         Limit := Limit * 2;
      end loop;

      return Category;
   end Entropy_Category_For;

   --  Count one occurrence of Symbol.
   --  @param Frequencies The counts.
   --  @param Symbol The symbol emitted.
   procedure Add (Frequencies : in out Huffman.Symbol_Frequencies; Symbol : Byte) is
   begin
      Frequencies (Symbol) := Frequencies (Symbol) + 1;
   end Add;

   --  The AC point transform of T.81 G.1.1.1.1 as the AC scans apply it: the value divided by
   --  2 ** Al, rounded towards zero.
   --  @param Value The coefficient.
   --  @param Al The point transform.
   --  @return The transformed coefficient.
   function AC_Value (Value : Jpeglib.Coefficients.Quantized_Coefficient; Al : Natural) return Long_Long_Integer is
     (Long_Long_Integer (Value) / 2 ** Al);

   --  The DC point transform as the DC first scans apply it: an arithmetic shift right by Al.
   --  @param Value The DC coefficient.
   --  @param Al The point transform.
   --  @return The transformed coefficient, rounded towards minus infinity.
   function DC_Value (Value : Jpeglib.Coefficients.Quantized_Coefficient; Al : Natural) return Long_Long_Integer is
     ((Long_Long_Integer (Value) - Long_Long_Integer (Value) mod 2 ** Al) / 2 ** Al);

   --  Count the DC category a sequential scan (Al = 0) or a DC first scan emits for Block and update
   --  the component's prediction (T.81 F.1.2.1 and G.1.2.1).
   --  @param Frequencies The DC counts.
   --  @param Predictor The component's prediction: the previous transformed DC of the scan.
   --  @param Block The block.
   --  @param Al The point transform of the scan.
   procedure Count_DC
     (Frequencies : in out Huffman.Symbol_Frequencies;
      Predictor : in out Long_Long_Integer;
      Block : Jpeglib.Coefficients.DCT_Block;
      Al : Natural)
   is
      Value : constant Long_Long_Integer := DC_Value (Block (0), Al);
      Category : constant Natural := Entropy_Category_For (Value - Predictor);
   begin
      if Category <= Natural (Byte'Last) then
         Add (Frequencies, Byte (Category));
      end if;
      Predictor := Value;
   end Count_DC;

   --  Count the AC symbols a sequential scan (Al = 0) or a progressive AC first scan of
   --  coefficients 1 .. 63 emits for Block: RRRRSSSS run/size symbols, ZRL (16#F0#) for each run of
   --  16 zeros before a nonzero coefficient and EOB (16#00#) after the last one (T.81 F.1.2.2.1 and
   --  G.1.2.2; the scans end every block with its own EOB, so no longer EOB run is coded).
   --  @param Frequencies The AC counts.
   --  @param Block The block.
   --  @param Al The point transform of the scan.
   procedure Count_AC_First
     (Frequencies : in out Huffman.Symbol_Frequencies;
      Block : Jpeglib.Coefficients.DCT_Block;
      Al : Natural)
   is
      Run : Natural := 0;
      Value : Long_Long_Integer;
      Category : Natural;
   begin
      for Zigzag_Index in Coefficient_Index range 1 .. 63 loop
         Value := AC_Value (Block (Zigzag_To_Natural (Zigzag_Index)), Al);
         if Value = 0 then
            Run := Run + 1;
         else
            while Run >= 16 loop
               Add (Frequencies, 16#F0#);
               Run := Run - 16;
            end loop;

            Category := Entropy_Category_For (Value);
            if Category in 1 .. Largest_AC_Category then
               Add (Frequencies, Byte (Run * 16 + Category));
            end if;
            Run := 0;
         end if;
      end loop;

      if Run > 0 then
         Add (Frequencies, 0);
      end if;
   end Count_AC_First;

   --  Count the AC symbols a progressive AC refinement scan of coefficients 1 .. 63 with Ah = Al + 1
   --  emits for Block, following Coefficients.Encode_Progressive_AC_Refine_Block (T.81 G.1.2.3): a
   --  coefficient that becomes nonzero at bit Al is coded as RRRR0001, where RRRR counts the
   --  coefficients before it with a zero history (zero after the earlier scans); ZRL is coded for
   --  every 16 such coefficients; one EOB ends the block when no newly nonzero coefficient remains.
   --  The correction bits of coefficients with a nonzero history are raw bits, not symbols.
   --  @param Frequencies The AC counts.
   --  @param Block The block.
   --  @param Al The bit position the scan sends.
   procedure Count_AC_Refine
     (Frequencies : in out Huffman.Symbol_Frequencies;
      Block : Jpeglib.Coefficients.DCT_Block;
      Al : Natural)
   is
      K : Natural := 1;
      Run : Natural := 0;
      Target : Natural;

      function Existing_Nonzero (Zigzag_Index : Natural) return Boolean is
        (AC_Value (Block (Zigzag_To_Natural (Coefficient_Index (Zigzag_Index))), Al + 1) /= 0);

      function Newly_Significant (Zigzag_Index : Natural) return Boolean is
        (not Existing_Nonzero (Zigzag_Index)
         and then AC_Value (Block (Zigzag_To_Natural (Coefficient_Index (Zigzag_Index))), Al) /= 0);
   begin
      while K <= 63 loop
         Target := K;
         while Target <= 63 and then not Newly_Significant (Target) loop
            if not Existing_Nonzero (Target) then
               Run := Run + 1;
            end if;
            Target := Target + 1;
         end loop;

         if Target > 63 then
            Add (Frequencies, 0);
            return;
         end if;

         while Run >= 16 loop
            Add (Frequencies, 16#F0#);
            declare
               Zero_Count : Natural := 0;
               Stop : Natural := K;
            begin
               while Stop <= 63 and then Zero_Count < 16 loop
                  if not Existing_Nonzero (Stop) then
                     Zero_Count := Zero_Count + 1;
                  end if;
                  Stop := Stop + 1;
               end loop;
               K := Stop;
               Run := Run - 16;
            end;
         end loop;

         Add (Frequencies, Byte (Run * 16 + 1));
         K := Target + 1;
         Run := 0;
      end loop;
   end Count_AC_Refine;

   --  Count every AC symbol the AC scans of a block emit: the sequential coding when not Refine;
   --  otherwise the AC first scan at Encoder_Progressive_Scans.First_Point_Transform (True) and
   --  each AC refinement scan after it.
   --  @param Frequencies The AC counts.
   --  @param Block The block.
   --  @param Refine Whether the progression has refinement scans.
   procedure Count_AC_Scans
     (Frequencies : in out Huffman.Symbol_Frequencies;
      Block : Jpeglib.Coefficients.DCT_Block;
      Refine : Boolean)
   is
      First_Al : constant Natural := Natural (Encoder_Progressive_Scans.First_Point_Transform (Refine));
   begin
      Count_AC_First (Frequencies, Block, First_Al);
      if Refine then
         for Al in reverse 0 .. First_Al - 1 loop
            Count_AC_Refine (Frequencies, Block, Al);
         end loop;
      end if;
   end Count_AC_Scans;

   --  Add what a zero-residual frame over Count blocks emits: every block codes DC category 0 (the
   --  prediction and the coefficient are both 0) and an EOB.
   --  @param DC_Frequencies The DC counts.
   --  @param AC_Frequencies The AC counts.
   --  @param Count The blocks of the frame.
   procedure Count_Zero_Residual_Blocks
     (DC_Frequencies : in out Huffman.Symbol_Frequencies;
      AC_Frequencies : in out Huffman.Symbol_Frequencies;
      Count : Natural)
   is
   begin
      DC_Frequencies (0) := DC_Frequencies (0) + Huffman.Symbol_Frequency (Count);
      AC_Frequencies (0) := AC_Frequencies (0) + Huffman.Symbol_Frequency (Count);
   end Count_Zero_Residual_Blocks;

   procedure Optimized_Definitions_For_Blocks
     (Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval;
      DC_Definition : out Huffman.Huffman_Definition;
      AC_Definition : out Huffman.Huffman_Definition;
      Refine : Boolean := False;
      Zero_Residual_Frame : Boolean := False)
   is
      DC_Frequencies : Huffman.Symbol_Frequencies := [others => 0];
      AC_Frequencies : Huffman.Symbol_Frequencies := [others => 0];
      First_Al : constant Natural := Natural (Encoder_Progressive_Scans.First_Point_Transform (Refine));
      Predictor : Long_Long_Integer := 0;
      Counter : Restart_Counter := (Interval => Restart, Coded => 0);
      Reset : Boolean;
   begin
      for Block of Blocks loop
         Count_DC (DC_Frequencies, Predictor, Block, First_Al);
         Count_AC_Scans (AC_Frequencies, Block, Refine);
         End_MCU (Counter, Reset);
         if Reset then
            Predictor := 0;
         end if;
      end loop;

      if Zero_Residual_Frame then
         Count_Zero_Residual_Blocks (DC_Frequencies, AC_Frequencies, Blocks'Length);
      end if;

      DC_Definition := Huffman.Optimized_Definition (DC_Frequencies);
      AC_Definition := Huffman.Optimized_Definition (AC_Frequencies);
   end Optimized_Definitions_For_Blocks;

   --  Count the DC categories of an interleaved Y, Cb, Cr scan at point transform Al, MCU by MCU,
   --  with one prediction per component, all reset at every restart (T.81 A.2.3, E.1.4, F.1.1.5.1).
   --  @param Luma_Frequencies The luma DC counts.
   --  @param Chroma_Frequencies The DC counts Cb and Cr share.
   --  @param Y_Blocks The luma blocks, row-major with Y_Block_Columns blocks a row.
   --  @param Cb_Blocks The Cb blocks, row-major with C_Block_Columns blocks a row.
   --  @param Cr_Blocks The Cr blocks, row-major with C_Block_Columns blocks a row.
   --  @param Y_Block_Columns Luma blocks a row.
   --  @param C_Block_Columns Chroma blocks a row.
   --  @param MCU_Columns MCUs a row.
   --  @param MCU_Rows MCU rows.
   --  @param Layout The chroma subsampling factors, which give the luma blocks an MCU.
   --  @param Restart MCUs per restart interval; 0 disables restarts.
   --  @param Al The point transform of the scan.
   procedure Count_YCbCr_DC
     (Luma_Frequencies : in out Huffman.Symbol_Frequencies;
      Chroma_Frequencies : in out Huffman.Symbol_Frequencies;
      Y_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Cb_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Cr_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Y_Block_Columns : Positive;
      C_Block_Columns : Positive;
      MCU_Columns : Positive;
      MCU_Rows : Positive;
      Layout : Image_Blocks.Subsampling_Layout;
      Restart : Restart_Interval;
      Al : Natural)
   is
      Y_Predictor : Long_Long_Integer := 0;
      Cb_Predictor : Long_Long_Integer := 0;
      Cr_Predictor : Long_Long_Integer := 0;
      Counter : Restart_Counter := (Interval => Restart, Coded => 0);
      Reset : Boolean;
   begin
      for MCU_Row in 0 .. MCU_Rows - 1 loop
         for MCU_Column in 0 .. MCU_Columns - 1 loop
            for V in 0 .. Layout.Chroma_Vertical_Factor - 1 loop
               for H in 0 .. Layout.Chroma_Horizontal_Factor - 1 loop
                  Count_DC
                    (Luma_Frequencies,
                     Y_Predictor,
                     Y_Blocks
                       (Y_Blocks'First
                        + (MCU_Row * Layout.Chroma_Vertical_Factor + V) * Y_Block_Columns
                        + MCU_Column * Layout.Chroma_Horizontal_Factor
                        + H),
                     Al);
               end loop;
            end loop;

            Count_DC
              (Chroma_Frequencies,
               Cb_Predictor,
               Cb_Blocks (Cb_Blocks'First + MCU_Row * C_Block_Columns + MCU_Column),
               Al);
            Count_DC
              (Chroma_Frequencies,
               Cr_Predictor,
               Cr_Blocks (Cr_Blocks'First + MCU_Row * C_Block_Columns + MCU_Column),
               Al);

            End_MCU (Counter, Reset);
            if Reset then
               Y_Predictor := 0;
               Cb_Predictor := 0;
               Cr_Predictor := 0;
            end if;
         end loop;
      end loop;
   end Count_YCbCr_DC;

   --  Count the AC symbols of the Columns x Rows blocks at the top left of a row-major raster of
   --  Source_Columns blocks a row.
   --  @param Frequencies The AC counts.
   --  @param Blocks The raster.
   --  @param Source_Columns Blocks a row of the raster.
   --  @param Columns Blocks a row to count.
   --  @param Rows Rows to count.
   --  @param Refine Whether the progression has refinement scans.
   procedure Count_Grid_AC
     (Frequencies : in out Huffman.Symbol_Frequencies;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Source_Columns : Positive;
      Columns : Positive;
      Rows : Positive;
      Refine : Boolean)
   is
   begin
      for Row in 0 .. Rows - 1 loop
         for Column in 0 .. Columns - 1 loop
            Count_AC_Scans (Frequencies, Blocks (Blocks'First + Row * Source_Columns + Column), Refine);
         end loop;
      end loop;
   end Count_Grid_AC;

   procedure Optimized_Definitions_For_YCbCr_Blocks
     (Y_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Cb_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Cr_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Y_Block_Columns : Positive;
      C_Block_Columns : Positive;
      MCU_Columns : Positive;
      MCU_Rows : Positive;
      Layout : Image_Blocks.Subsampling_Layout;
      Restart : Restart_Interval;
      Luma_DC_Definition : out Huffman.Huffman_Definition;
      Luma_AC_Definition : out Huffman.Huffman_Definition;
      Chroma_DC_Definition : out Huffman.Huffman_Definition;
      Chroma_AC_Definition : out Huffman.Huffman_Definition;
      Zero_Residual_Frame : Boolean := False)
   is
      Luma_DC_Frequencies : Huffman.Symbol_Frequencies := [others => 0];
      Luma_AC_Frequencies : Huffman.Symbol_Frequencies := [others => 0];
      Chroma_DC_Frequencies : Huffman.Symbol_Frequencies := [others => 0];
      Chroma_AC_Frequencies : Huffman.Symbol_Frequencies := [others => 0];
      Luma_Rows : constant Positive := MCU_Rows * Layout.Chroma_Vertical_Factor;
      Luma_Columns : constant Positive := MCU_Columns * Layout.Chroma_Horizontal_Factor;
   begin
      Count_YCbCr_DC
        (Luma_DC_Frequencies,
         Chroma_DC_Frequencies,
         Y_Blocks,
         Cb_Blocks,
         Cr_Blocks,
         Y_Block_Columns,
         C_Block_Columns,
         MCU_Columns,
         MCU_Rows,
         Layout,
         Restart,
         Al => 0);
      Count_Grid_AC (Luma_AC_Frequencies, Y_Blocks, Y_Block_Columns, Luma_Columns, Luma_Rows, Refine => False);
      Count_Grid_AC (Chroma_AC_Frequencies, Cb_Blocks, C_Block_Columns, MCU_Columns, MCU_Rows, Refine => False);
      Count_Grid_AC (Chroma_AC_Frequencies, Cr_Blocks, C_Block_Columns, MCU_Columns, MCU_Rows, Refine => False);

      if Zero_Residual_Frame then
         Count_Zero_Residual_Blocks (Luma_DC_Frequencies, Luma_AC_Frequencies, Luma_Columns * Luma_Rows);
         Count_Zero_Residual_Blocks (Chroma_DC_Frequencies, Chroma_AC_Frequencies, 2 * MCU_Columns * MCU_Rows);
      end if;

      Luma_DC_Definition := Huffman.Optimized_Definition (Luma_DC_Frequencies);
      Luma_AC_Definition := Huffman.Optimized_Definition (Luma_AC_Frequencies);
      Chroma_DC_Definition := Huffman.Optimized_Definition (Chroma_DC_Frequencies);
      Chroma_AC_Definition := Huffman.Optimized_Definition (Chroma_AC_Frequencies);
   end Optimized_Definitions_For_YCbCr_Blocks;

   procedure Optimized_Definitions_For_Progressive_YCbCr_Blocks
     (Y_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Cb_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Cr_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Y_Block_Columns : Positive;
      C_Block_Columns : Positive;
      Y_Component_Block_Columns : Positive;
      Y_Component_Block_Rows : Positive;
      Chroma_Component_Block_Columns : Positive;
      Chroma_Component_Block_Rows : Positive;
      MCU_Columns : Positive;
      MCU_Rows : Positive;
      Layout : Image_Blocks.Subsampling_Layout;
      Restart : Restart_Interval;
      Refine : Boolean;
      Luma_DC_Definition : out Huffman.Huffman_Definition;
      Luma_AC_Definition : out Huffman.Huffman_Definition;
      Chroma_DC_Definition : out Huffman.Huffman_Definition;
      Chroma_AC_Definition : out Huffman.Huffman_Definition)
   is
      Luma_DC_Frequencies : Huffman.Symbol_Frequencies := [others => 0];
      Luma_AC_Frequencies : Huffman.Symbol_Frequencies := [others => 0];
      Chroma_DC_Frequencies : Huffman.Symbol_Frequencies := [others => 0];
      Chroma_AC_Frequencies : Huffman.Symbol_Frequencies := [others => 0];
   begin
      Count_YCbCr_DC
        (Luma_DC_Frequencies,
         Chroma_DC_Frequencies,
         Y_Blocks,
         Cb_Blocks,
         Cr_Blocks,
         Y_Block_Columns,
         C_Block_Columns,
         MCU_Columns,
         MCU_Rows,
         Layout,
         Restart,
         Al => Natural (Encoder_Progressive_Scans.First_Point_Transform (Refine)));
      Count_Grid_AC
        (Luma_AC_Frequencies, Y_Blocks, Y_Block_Columns, Y_Component_Block_Columns, Y_Component_Block_Rows, Refine);
      Count_Grid_AC
        (Chroma_AC_Frequencies,
         Cb_Blocks,
         C_Block_Columns,
         Chroma_Component_Block_Columns,
         Chroma_Component_Block_Rows,
         Refine);
      Count_Grid_AC
        (Chroma_AC_Frequencies,
         Cr_Blocks,
         C_Block_Columns,
         Chroma_Component_Block_Columns,
         Chroma_Component_Block_Rows,
         Refine);

      Luma_DC_Definition := Huffman.Optimized_Definition (Luma_DC_Frequencies);
      Luma_AC_Definition := Huffman.Optimized_Definition (Luma_AC_Frequencies);
      Chroma_DC_Definition := Huffman.Optimized_Definition (Chroma_DC_Frequencies);
      Chroma_AC_Definition := Huffman.Optimized_Definition (Chroma_AC_Frequencies);
   end Optimized_Definitions_For_Progressive_YCbCr_Blocks;

   procedure Optimized_Definitions_For_CMYK_Blocks
     (C_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      M_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Y_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      K_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Block_Columns : Positive;
      Block_Rows : Positive;
      Restart : Restart_Interval;
      DC_Definition : out Huffman.Huffman_Definition;
      AC_Definition : out Huffman.Huffman_Definition;
      Refine : Boolean := False;
      Zero_Residual_Frame : Boolean := False)
   is
      DC_Frequencies : Huffman.Symbol_Frequencies := [others => 0];
      AC_Frequencies : Huffman.Symbol_Frequencies := [others => 0];
      First_Al : constant Natural := Natural (Encoder_Progressive_Scans.First_Point_Transform (Refine));
      C_Predictor : Long_Long_Integer := 0;
      M_Predictor : Long_Long_Integer := 0;
      Y_Predictor : Long_Long_Integer := 0;
      K_Predictor : Long_Long_Integer := 0;
      Counter : Restart_Counter := (Interval => Restart, Coded => 0);
      Reset : Boolean;
   begin
      for Block_Row in 0 .. Block_Rows - 1 loop
         for Block_Column in 0 .. Block_Columns - 1 loop
            declare
               Offset : constant Natural := Block_Row * Block_Columns + Block_Column;
               C_Block : Jpeglib.Coefficients.DCT_Block renames C_Blocks (C_Blocks'First + Offset);
               M_Block : Jpeglib.Coefficients.DCT_Block renames M_Blocks (M_Blocks'First + Offset);
               Y_Block : Jpeglib.Coefficients.DCT_Block renames Y_Blocks (Y_Blocks'First + Offset);
               K_Block : Jpeglib.Coefficients.DCT_Block renames K_Blocks (K_Blocks'First + Offset);
            begin
               Count_DC (DC_Frequencies, C_Predictor, C_Block, First_Al);
               Count_DC (DC_Frequencies, M_Predictor, M_Block, First_Al);
               Count_DC (DC_Frequencies, Y_Predictor, Y_Block, First_Al);
               Count_DC (DC_Frequencies, K_Predictor, K_Block, First_Al);
               Count_AC_Scans (AC_Frequencies, C_Block, Refine);
               Count_AC_Scans (AC_Frequencies, M_Block, Refine);
               Count_AC_Scans (AC_Frequencies, Y_Block, Refine);
               Count_AC_Scans (AC_Frequencies, K_Block, Refine);
            end;

            --  One block of each component an MCU: the interleaved sequential scan and the four
            --  non-interleaved progressive scans restart after the same blocks of each component.
            End_MCU (Counter, Reset);
            if Reset then
               C_Predictor := 0;
               M_Predictor := 0;
               Y_Predictor := 0;
               K_Predictor := 0;
            end if;
         end loop;
      end loop;

      if Zero_Residual_Frame then
         Count_Zero_Residual_Blocks
           (DC_Frequencies,
            AC_Frequencies,
            C_Blocks'Length + M_Blocks'Length + Y_Blocks'Length + K_Blocks'Length);
      end if;

      DC_Definition := Huffman.Optimized_Definition (DC_Frequencies);
      AC_Definition := Huffman.Optimized_Definition (AC_Frequencies);
   end Optimized_Definitions_For_CMYK_Blocks;

   procedure Optimized_Definitions_For_Gray_Alpha_Blocks
     (Gray_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Alpha_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval;
      DC_Definition : out Huffman.Huffman_Definition;
      AC_Definition : out Huffman.Huffman_Definition;
      Refine : Boolean := False;
      Zero_Residual_Frame : Boolean := False)
   is
      DC_Frequencies : Huffman.Symbol_Frequencies := [others => 0];
      AC_Frequencies : Huffman.Symbol_Frequencies := [others => 0];
      First_Al : constant Natural := Natural (Encoder_Progressive_Scans.First_Point_Transform (Refine));
      Gray_Predictor : Long_Long_Integer := 0;
      Alpha_Predictor : Long_Long_Integer := 0;
      Counter : Restart_Counter := (Interval => Restart, Coded => 0);
      Reset : Boolean;
   begin
      for Offset in 0 .. Gray_Blocks'Length - 1 loop
         declare
            Gray_Block : Jpeglib.Coefficients.DCT_Block renames Gray_Blocks (Gray_Blocks'First + Offset);
            Alpha_Block : Jpeglib.Coefficients.DCT_Block renames Alpha_Blocks (Alpha_Blocks'First + Offset);
         begin
            Count_DC (DC_Frequencies, Gray_Predictor, Gray_Block, First_Al);
            Count_DC (DC_Frequencies, Alpha_Predictor, Alpha_Block, First_Al);
            Count_AC_Scans (AC_Frequencies, Gray_Block, Refine);
            Count_AC_Scans (AC_Frequencies, Alpha_Block, Refine);
         end;

         --  One block of each component an MCU: the interleaved sequential scan and the two
         --  non-interleaved progressive scans restart after the same blocks of each component.
         End_MCU (Counter, Reset);
         if Reset then
            Gray_Predictor := 0;
            Alpha_Predictor := 0;
         end if;
      end loop;

      if Zero_Residual_Frame then
         Count_Zero_Residual_Blocks (DC_Frequencies, AC_Frequencies, Gray_Blocks'Length + Alpha_Blocks'Length);
      end if;

      DC_Definition := Huffman.Optimized_Definition (DC_Frequencies);
      AC_Definition := Huffman.Optimized_Definition (AC_Frequencies);
   end Optimized_Definitions_For_Gray_Alpha_Blocks;
end Jpeglib.Internal.Encoder_Huffman_Optimization;
