with Interfaces;
with Jpeglib.Coefficients;
with Jpeglib.Streams;
with Jpeglib.Internal.Segments;
with Jpeglib.Internal.Bit_Streams;
with Jpeglib.Results;

--  @summary
--  JPEG arithmetic coding (ITU-T T.81 Annexes D and F.1.4, G.1.3): the QM coder, DAC conditioning
--  tables, and the coding of DC differences and of sequential and progressive blocks, following libjpeg's
--  jdarith.c and jcarith.c.
package Jpeglib.Internal.Arithmetic is
   pragma Preelaborate;

   --  The class of a conditioning table (the Tc of a DAC segment).
   --  @enum DC Tables for DC coefficients: L and U bounds.
   --  @enum AC Tables for AC coefficients: the Kx threshold.
   type Conditioning_Class is (DC, AC);
   --  The Cs byte of a DAC segment: for DC, L in the low and U in the high nibble; for AC, Kx.
   type Conditioning_Value is new Byte;

   --  The conditioning tables the DAC segments of an image defined.
   type Arithmetic_State is private;
   --  One adaptive probability estimate: a state of T.81 Table D.2 and its more probable symbol.
   type Probability_Bin is private;
   --  Statistics bins, indexed as libjpeg indexes dc_stats and ac_stats.
   type Probability_Bin_Array is array (Natural range <>) of Probability_Bin;
   --  A QM decoder reading the entropy-coded data of a scan through Entropy.
   type Decoder (Entropy : not null access Bit_Streams.Entropy_Reader) is limited private;
   --  A QM encoder writing entropy-coded data, with byte stuffing, to Output.
   type Encoder (Output : not null access Streams.Destination'Class) is limited private;
   --  A DC difference or DC prediction.
   type DC_Difference is new Interfaces.Integer_32;
   --  The first bin of the DC statistics a difference is coded with (T.81 F.1.4.4.1.2): 0 after a zero
   --  difference, 4 or 8 after a small positive or negative one, 12 or 16 after a large one.
   subtype DC_Context_Index is Natural range 0 .. 16;
   --  One DC context per component.
   type DC_Context_Array is array (Component_Index) of DC_Context_Index;
   --  Position of a decision in the coding of one DC difference.
   subtype DC_Difference_Decision_Index is Positive range 1 .. 64;
   --  The binary decisions that code one DC difference, in coding order.
   type DC_Difference_Decision_Array is array (DC_Difference_Decision_Index range <>) of
     Bit_Streams.Bit_Value;

   --  The decisions coding a DC difference, without their bins.
   --  @field Outcome Success, or Coefficient_Invalid_Encoding for a difference beyond 15 bits.
   --  @field Length The number of decisions; 0 on failure.
   --  @field Decisions The decisions in 1 .. Length.
   type DC_Difference_Decision_Result is record
      Outcome : Results.Result := Results.Success;
      Length : Natural range 0 .. 64 := 0;
      Decisions : DC_Difference_Decision_Array (1 .. 64) := [others => 0];
   end record;

   --  One binary decision and the statistics bin it is coded with.
   --  @field Bin_Index The bin, an index into the DC statistics.
   --  @field Decision The decision.
   type DC_Difference_Event is record
      Bin_Index : Natural range 0 .. 48 := 0;
      Decision : Bit_Streams.Bit_Value := 0;
   end record;

   --  The decisions that code one DC difference, in coding order.
   type DC_Difference_Event_Array is array (DC_Difference_Decision_Index range <>) of
     DC_Difference_Event;

   --  The decisions and bins coding a DC difference.
   --  @field Outcome Success, or Coefficient_Invalid_Encoding for a difference beyond 15 bits.
   --  @field Length The number of decisions; 0 on failure.
   --  @field Events The decisions in 1 .. Length.
   --  @field Final_Context The DC context for the component's next difference; unchanged on failure.
   type DC_Difference_Event_Result is record
      Outcome : Results.Result := Results.Success;
      Length : Natural range 0 .. 64 := 0;
      Events : DC_Difference_Event_Array (1 .. 64) := [others => <>];
      Final_Context : DC_Context_Index := 0;
   end record;

   --  One decoded decision.
   --  @field Outcome Success, or why the data could not be read.
   --  @field Source Input offset of the last byte read, or of the failure.
   --  @field Decision The decision; 0 on failure.
   type Decision_Result is record
      Outcome : Results.Result := Results.Success;
      Source : Source_Offset := 0;
      Decision : Bit_Streams.Bit_Value := 0;
   end record;

   --  One decoded DC difference.
   --  @field Outcome Success, or why it could not be decoded.
   --  @field Source Input offset of the last byte read, or of the failure.
   --  @field Difference The difference; 0 on failure.
   type DC_Result is record
      Outcome : Results.Result := Results.Success;
      Source : Source_Offset := 0;
      Difference : DC_Difference := 0;
   end record;

   --  One decoded end-of-block decision.
   --  @field Outcome Success, or why it could not be decoded.
   --  @field Source Input offset of the last byte read, or of the failure.
   --  @field End_Of_Block Whether the decision was end of block; False on failure.
   type AC_EOB_Result is record
      Outcome : Results.Result := Results.Success;
      Source : Source_Offset := 0;
      End_Of_Block : Boolean := False;
   end record;

   --  One decoded block.
   --  @field Outcome Success, or why it could not be decoded.
   --  @field Block The quantized coefficients in natural order; not meaningful on failure.
   type Block_Result is record
      Outcome : Results.Result := Results.Success;
      Block : Jpeglib.Coefficients.DCT_Block := [others => 0];
   end record;

   --  The bin every statistics bin starts from: state 0, MPS 0.
   --  @return The initial bin.
   function Initial_Probability_Bin return Probability_Bin;

   --  The fixed bin of T.81 (state 113, probability one half, never
   --  adapted) that the signs of AC coefficients, newly significant
   --  coefficients and DC correction bits are coded with, as libjpeg's
   --  fixed_bin.
   --  @return The bin.
   function Fixed_Probability_Bin return Probability_Bin;

   --  The statistics bins of one conditioning table: DC tables use bins
   --  0 .. 48 and AC tables 0 .. 245 of a 256-bin array, as libjpeg's
   --  dc_stats and ac_stats.
   subtype DC_Bin_Array is Probability_Bin_Array (0 .. 63);
   --  The AC statistics bins of one conditioning table (see DC_Bin_Array).
   subtype AC_Bin_Array is Probability_Bin_Array (0 .. 255);
   --  The DC statistics of every table.
   type DC_Bin_Tables is array (Table_Index) of DC_Bin_Array;
   --  The AC statistics of every table.
   type AC_Bin_Tables is array (Table_Index) of AC_Bin_Array;
   --  The more probable symbol of a bin.
   --  @param Bin The probability bin.
   --  @return The more probable symbol, 0 or 1.
   function MPS_Sense (Bin : Probability_Bin) return Bit_Streams.Bit_Value;
   --  The probability state of a bin.
   --  @param Bin The probability bin.
   --  @return The state in T.81 Table D.2, or 113 for the fixed bin.
   function State_Index (Bin : Probability_Bin) return Natural;

   --  Whether a DAC segment has defined a conditioning table.
   --  @param State The tables defined.
   --  @param Class DC or AC.
   --  @param Index The table.
   --  @return True if a DAC segment defined the table.
   function Has_Table
     (State : Arithmetic_State;
      Class : Conditioning_Class;
      Index : Table_Index) return Boolean;

   --  The conditioning value a DAC segment defined for a table.
   --  @param State The tables defined.
   --  @param Class DC or AC.
   --  @param Index The table, which must be defined.
   --  @return The conditioning value the last DAC segment gave the table.
   function Value
     (State : Arithmetic_State;
      Class : Conditioning_Class;
      Index : Table_Index) return Conditioning_Value
     with Pre => Has_Table (State, Class, Index);

   --  The conditioning value of a table: the one a DAC segment defined, or
   --  the default of T.81 B.2.4.3 (L = 0 and U = 1 for DC, Kx = 5 for AC).
   --  @param State The tables defined.
   --  @param Class DC or AC.
   --  @param Index The table.
   --  @return The conditioning value.
   function Conditioning
     (State : Arithmetic_State;
      Class : Conditioning_Class;
      Index : Table_Index) return Conditioning_Value;

   --  The lower bound L of a DC conditioning value (its low nibble).
   --  @param Definition A DC conditioning value.
   --  @return L, in 0 .. 15.
   function DC_Lower_Bound (Definition : Conditioning_Value) return Natural
     with Pre => Definition <= 16#FF#;
   --  The upper bound U of a DC conditioning value (its high nibble).
   --  @param Definition A DC conditioning value.
   --  @return U, in 0 .. 15.
   function DC_Upper_Bound (Definition : Conditioning_Value) return Natural
     with Pre => Definition <= 16#FF#;

   --  Reads a DAC segment, recording each conditioning table it defines.
   --  @param State The tables defined, updated.
   --  @param Segment The DAC segment, read to its end on success.
   --  @return Success, a read failure, or Table_Invalid_Definition for an odd or empty length, a class above 1, a
   --  table above 3, or a DC lower bound above the upper.
   function Parse_DAC
     (State : in out Arithmetic_State;
      Segment : in out Segments.Segment_Reader) return Results.Result;

   --  Decodes one binary decision with a bin (DECODE), adapting the bin.
   --  @param Object The decoder.
   --  @param Bin The probability bin, updated.
   --  @return The decision, or the read failure.
   function Decode_Bit
     (Object : in out Decoder;
      Bin : in out Probability_Bin) return Decision_Result;

   --  Restarts the decoder for new entropy-coded data, at the start of a scan or after a restart
   --  marker (INITDEC); the read-ahead setting is kept.
   --  @param Object The decoder.
   procedure Reset (Object : in out Decoder);

   --  Have the decoder take its data bytes through Bit_Streams.Take_Data_Byte,
   --  which reads up to eight of them ahead, instead of one Read_Byte each.
   --  The decisions, results and failures are the same either way; only the
   --  source is read further ahead, so enable it only where every later read
   --  of the scan goes through the same entropy reader. Reset keeps it.
   --  @param Object The decoder.
   --  @param Enabled Whether to read ahead.
   procedure Set_Read_Ahead (Object : in out Decoder; Enabled : Boolean);

   --  Why the last procedure below that gave Read_Failed failed: the
   --  Outcome the matching function would have returned.
   --  @param Object The decoder.
   --  @return The failure.
   function Failure (Object : Decoder) return Results.Result;

   --  Decode one decision, as Decode_Bit does, without a result record.
   --  @param Object The decoder.
   --  @param Bin The probability bin, updated.
   --  @param Decision The decision decoded; 0 on a failure.
   --  @param Status Read_Ok, or Read_Failed with Failure set.
   procedure Decode_Decision
     (Object : in out Decoder;
      Bin : in out Probability_Bin;
      Decision : out Bit_Streams.Bit_Value;
      Status : out Bit_Streams.Read_Status)
     with Inline;

   --  Restarts the encoder for new entropy-coded data (INITENC).
   --  @param Object The encoder.
   procedure Reset (Object : in out Encoder);

   --  Codes one binary decision with a bin (ENCODE), adapting the bin.
   --  @param Object The encoder.
   --  @param Bin The probability bin, updated.
   --  @param Decision The decision to code.
   --  @return Success, or the failure of writing a completed byte.
   function Encode_Bit
     (Object : in out Encoder;
      Bin : in out Probability_Bin;
      Decision : Bit_Streams.Bit_Value) return Results.Result;

   --  Terminates the entropy-coded data (FLUSH) and writes the pending bytes;
   --  trailing zero bytes are dropped.
   --  @param Object The encoder.
   --  @return Success, or the write failure.
   function Finish (Object : in out Encoder) return Results.Result;

   --  Decodes one DC difference (T.81 F.1.4.4.1).
   --  @param Object The decoder.
   --  @param Bins The DC statistics bins.
   --  @param Context The DC context of the component, updated.
   --  @param Conditioning The DC conditioning value of the table.
   --  @return The difference, or the failure (Coefficient_Invalid_Encoding for a magnitude that does not fit).
   function Decode_DC_Difference
     (Object : in out Decoder;
      Bins : in out Probability_Bin_Array;
      Context : in out DC_Context_Index;
      Conditioning : Conditioning_Value) return DC_Result
     with Pre => Bins'First <= 0 and then Bins'Last >= 48;

   --  Decode a DC difference, as Decode_DC_Difference does, without a result
   --  record.
   --  @param Object The decoder.
   --  @param Bins The DC statistics bins.
   --  @param Context The DC context of the component, updated.
   --  @param Conditioning The DC conditioning value of the table.
   --  @param Difference The difference decoded; 0 on a failure.
   --  @param Status Read_Ok, or Read_Failed with Failure set.
   procedure Decode_DC_Difference_Into
     (Object : in out Decoder;
      Bins : in out Probability_Bin_Array;
      Context : in out DC_Context_Index;
      Conditioning : Conditioning_Value;
      Difference : out DC_Difference;
      Status : out Bit_Streams.Read_Status)
     with Pre => Bins'First <= 0 and then Bins'Last >= 48;

   --  The binary decisions that code a DC difference in context 0 with conditioning value 0.
   --  @param Difference The DC difference.
   --  @return The decisions, or Coefficient_Invalid_Encoding beyond 15 bits.
   function Encode_DC_Difference_Decisions
     (Difference : DC_Difference) return DC_Difference_Decision_Result;

   --  The binary decisions and bins that code a DC difference (T.81 F.1.4.1), and the next DC context.
   --  @param Difference The DC difference.
   --  @param Context The DC context of the component.
   --  @param Conditioning The DC conditioning value of the table.
   --  @return The decisions with their bins, or Coefficient_Invalid_Encoding beyond 15 bits.
   function Encode_DC_Difference_Events
     (Difference : DC_Difference;
      Context : DC_Context_Index;
      Conditioning : Conditioning_Value) return DC_Difference_Event_Result;

   --  Codes one DC difference (T.81 F.1.4.1).
   --  @param Object The encoder.
   --  @param Bins The DC statistics bins, updated.
   --  @param Context The DC context of the component, updated on success.
   --  @param Conditioning The DC conditioning value of the table.
   --  @param Difference The DC difference.
   --  @return Success, Coefficient_Invalid_Encoding beyond 15 bits, or a write failure.
   function Encode_DC_Difference
     (Object : in out Encoder;
      Bins : in out Probability_Bin_Array;
      Context : in out DC_Context_Index;
      Conditioning : Conditioning_Value;
      Difference : DC_Difference) return Results.Result
     with Pre => Bins'First <= 0 and then Bins'Last >= 48;

   --  Codes a block of a sequential scan: its DC difference from Predictor, then its AC coefficients.
   --  @param Object The encoder.
   --  @param DC_Bins The DC statistics bins, updated.
   --  @param AC_Bins The AC statistics bins, updated.
   --  @param Fixed_Bin The bin the AC signs are coded with.
   --  @param DC_Context The DC context of the component, updated.
   --  @param Predictor The DC prediction of the component; the block's DC value once it is coded.
   --  @param DC_Conditioning The DC conditioning value of the table.
   --  @param AC_Conditioning The AC conditioning value (Kx) of the table.
   --  @param Block The quantized coefficients in natural order.
   --  @return Success, Coefficient_Invalid_Encoding for a value that cannot be coded, or a write failure.
   function Encode_Sequential_Block
     (Object : in out Encoder;
      DC_Bins : in out Probability_Bin_Array;
      AC_Bins : in out Probability_Bin_Array;
      Fixed_Bin : in out Probability_Bin;
      DC_Context : in out DC_Context_Index;
      Predictor : in out DC_Difference;
      DC_Conditioning : Conditioning_Value;
      AC_Conditioning : Conditioning_Value;
      Block : Jpeglib.Coefficients.DCT_Block) return Results.Result
     with Pre => DC_Bins'First <= 0 and then DC_Bins'Last >= 48
                 and then AC_Bins'First <= 0 and then AC_Bins'Last >= 245;

   --  Codes the band of a block in a first AC scan, as libjpeg's encode_mcu_AC_first.
   --  @param Object The encoder.
   --  @param Bins The AC statistics bins, updated.
   --  @param Fixed_Bin The bin the signs are coded with.
   --  @param AC_Conditioning The AC conditioning value (Kx) of the table.
   --  @param Spectral_Start The first coefficient of the band, in zigzag order.
   --  @param Spectral_End The last coefficient of the band, in zigzag order.
   --  @param Successive_Low The point transform Al; coefficients are divided by 2 ** Al.
   --  @param Block The coefficients in natural order, before the point transform.
   --  @return Success, Coefficient_Invalid_Encoding for a value that cannot be coded, or a write failure.
   function Encode_Progressive_AC_First
     (Object : in out Encoder;
      Bins : in out Probability_Bin_Array;
      Fixed_Bin : in out Probability_Bin;
      AC_Conditioning : Conditioning_Value;
      Spectral_Start : Coefficient_Index;
      Spectral_End : Coefficient_Index;
      Successive_Low : Natural;
      Block : Jpeglib.Coefficients.DCT_Block) return Results.Result
     with Pre => Bins'First <= 0 and then Bins'Last >= 245
                 and then Spectral_Start in 1 .. 63
                 and then Spectral_End in Spectral_Start .. 63;

   --  Codes the DC refinement bit of a block: bit Successive_Low of its DC coefficient.
   --  @param Object The encoder.
   --  @param Bin The bin the bit is coded with (the fixed bin).
   --  @param Block The coefficients; only the DC coefficient is used.
   --  @param Successive_Low The point transform Al of this scan.
   --  @return Success, or a write failure.
   function Encode_Progressive_DC_Refine
     (Object : in out Encoder;
      Bin : in out Probability_Bin;
      Block : Jpeglib.Coefficients.DCT_Block;
      Successive_Low : Natural) return Results.Result;

   --  Encode a block of a refining AC scan, as libjpeg's
   --  encode_mcu_AC_refine: Block holds the coefficients unscaled, those
   --  significant before this scan (nonzero at Successive_Low + 1) take a
   --  correction bit, the newly significant ones their sign.
   --  @param Object The encoder.
   --  @param Bins The AC statistics bins, updated.
   --  @param Fixed_Bin The bin the correction bits and signs are coded with.
   --  @param Spectral_Start The first coefficient of the band, in zigzag order.
   --  @param Spectral_End The last coefficient of the band, in zigzag order.
   --  @param Successive_Low The point transform Al of this scan.
   --  @param Block The coefficients in natural order, unscaled.
   --  @return Success, Coefficient_Invalid_Encoding for a value that cannot be coded, or a write failure.
   function Encode_Progressive_AC_Refine
     (Object : in out Encoder;
      Bins : in out Probability_Bin_Array;
      Fixed_Bin : in out Probability_Bin;
      Spectral_Start : Coefficient_Index;
      Spectral_End : Coefficient_Index;
      Successive_Low : Natural;
      Block : Jpeglib.Coefficients.DCT_Block) return Results.Result
     with Pre => Bins'First <= 0 and then Bins'Last >= 245
                 and then Spectral_Start in 1 .. 63
                 and then Spectral_End in Spectral_Start .. 63;

   --  Decodes the end-of-block decision after the DC coefficient, with bin 0 (SE for K = 0): decision 1
   --  ends the block, 0 means an AC coefficient follows (T.81 F.1.4.2, Figure F.5).
   --  @param Object The decoder.
   --  @param Bins The AC statistics bins; only bin 0 is used.
   --  @return Whether the block ends there, or the read failure.
   function Decode_AC_EOB
     (Object : in out Decoder;
      Bins : in out Probability_Bin_Array) return AC_EOB_Result
     with Pre => Bins'First <= 0 and then Bins'Last >= 0;

   --  Decodes the band of a block in a first AC scan, as libjpeg's decode_mcu_AC_first.
   --  @param Object The decoder.
   --  @param Bins The AC statistics bins, updated.
   --  @param Fixed_Bin The bin the signs are decoded with.
   --  @param AC_Conditioning The AC conditioning value (Kx) of the table.
   --  @param Spectral_Start The first coefficient of the band, in zigzag order.
   --  @param Spectral_End The last coefficient of the band, in zigzag order.
   --  @param Successive_Low The point transform Al; values are multiplied by 2 ** Al.
   --  @param Block The block; the band's coefficients are written, up to a failure.
   --  @return Success, or the failure (a read failure or Coefficient_Invalid_Encoding).
   function Decode_Progressive_AC_First
     (Object : in out Decoder;
      Bins : in out Probability_Bin_Array;
      Fixed_Bin : in out Probability_Bin;
      AC_Conditioning : Conditioning_Value;
      Spectral_Start : Coefficient_Index;
      Spectral_End : Coefficient_Index;
      Successive_Low : Natural;
      Block : in out Jpeglib.Coefficients.DCT_Block) return Results.Result
     with Pre => Bins'First <= 0 and then Bins'Last >= 245
                 and then Spectral_Start in 1 .. 63
                 and then Spectral_End in Spectral_Start .. 63;

   --  Decode a block of a first AC scan, as Decode_Progressive_AC_First
   --  does, without a result record. It writes Block as the function does,
   --  up to a failure.
   --  @param Object The decoder.
   --  @param Bins The AC statistics bins.
   --  @param Fixed_Bin The bin the signs are decoded with.
   --  @param AC_Conditioning The AC conditioning value of the table.
   --  @param Spectral_Start The first coefficient of the band, in zigzag order.
   --  @param Spectral_End The last coefficient of the band, in zigzag order.
   --  @param Successive_Low The point transform.
   --  @param Block The block.
   --  @param Status Read_Ok, or Read_Failed with Failure set.
   procedure Decode_Progressive_AC_First_Into
     (Object : in out Decoder;
      Bins : in out Probability_Bin_Array;
      Fixed_Bin : in out Probability_Bin;
      AC_Conditioning : Conditioning_Value;
      Spectral_Start : Coefficient_Index;
      Spectral_End : Coefficient_Index;
      Successive_Low : Natural;
      Block : in out Jpeglib.Coefficients.DCT_Block;
      Status : out Bit_Streams.Read_Status)
     with Pre => Bins'First <= 0 and then Bins'Last >= 245
                 and then Spectral_Start in 1 .. 63
                 and then Spectral_End in Spectral_Start .. 63;

   --  Decode a block of a refining AC scan, as libjpeg's
   --  decode_mcu_AC_refine: coefficients already nonzero take a correction
   --  bit, newly significant ones become plus or minus 2 ** Successive_Low.
   --  @param Object The decoder.
   --  @param Bins The AC statistics bins, updated.
   --  @param Fixed_Bin The bin the signs of newly significant coefficients are decoded with.
   --  @param Spectral_Start The first coefficient of the band, in zigzag order.
   --  @param Spectral_End The last coefficient of the band, in zigzag order.
   --  @param Successive_Low The point transform Al of this scan.
   --  @param Block The block, refined in place up to a failure.
   --  @return Success, or the failure (a read failure or Coefficient_Invalid_Encoding).
   function Decode_Progressive_AC_Refine
     (Object : in out Decoder;
      Bins : in out Probability_Bin_Array;
      Fixed_Bin : in out Probability_Bin;
      Spectral_Start : Coefficient_Index;
      Spectral_End : Coefficient_Index;
      Successive_Low : Natural;
      Block : in out Jpeglib.Coefficients.DCT_Block) return Results.Result
     with Pre => Bins'First <= 0 and then Bins'Last >= 188
                 and then Spectral_Start in 1 .. 63
                 and then Spectral_End in Spectral_Start .. 63;

   --  Decode a block of a refining AC scan, as Decode_Progressive_AC_Refine
   --  does, without a result record. It writes Block as the function does,
   --  up to a failure.
   --  @param Object The decoder.
   --  @param Bins The AC statistics bins.
   --  @param Fixed_Bin The bin the signs of newly significant coefficients are decoded with.
   --  @param Spectral_Start The first coefficient of the band, in zigzag order.
   --  @param Spectral_End The last coefficient of the band, in zigzag order.
   --  @param Successive_Low The point transform.
   --  @param Block The block.
   --  @param Status Read_Ok, or Read_Failed with Failure set.
   procedure Decode_Progressive_AC_Refine_Into
     (Object : in out Decoder;
      Bins : in out Probability_Bin_Array;
      Fixed_Bin : in out Probability_Bin;
      Spectral_Start : Coefficient_Index;
      Spectral_End : Coefficient_Index;
      Successive_Low : Natural;
      Block : in out Jpeglib.Coefficients.DCT_Block;
      Status : out Bit_Streams.Read_Status)
     with Pre => Bins'First <= 0 and then Bins'Last >= 188
                 and then Spectral_Start in 1 .. 63
                 and then Spectral_End in Spectral_Start .. 63;

   --  Decodes a block that holds only a DC coefficient: its DC difference, then an end-of-block decision.
   --  @param Object The decoder.
   --  @param DC_Bins The DC statistics bins, updated.
   --  @param AC_Bins The AC statistics bins; only bin 0 is used.
   --  @param DC_Context The DC context of the component, updated.
   --  @param Predictor The DC prediction of the component, updated.
   --  @param DC_Conditioning The DC conditioning value of the table.
   --  @return The block, or Coefficient_Invalid_Encoding if an AC coefficient follows, or the read failure.
   function Decode_DC_EOB_Block
     (Object : in out Decoder;
      DC_Bins : in out Probability_Bin_Array;
      AC_Bins : in out Probability_Bin_Array;
      DC_Context : in out DC_Context_Index;
      Predictor : in out DC_Difference;
      DC_Conditioning : Conditioning_Value) return Block_Result
     with Pre => DC_Bins'First <= 0 and then DC_Bins'Last >= 48
                 and then AC_Bins'First <= 0 and then AC_Bins'Last >= 0;

   --  Decodes a block of a sequential scan: its DC difference, then its AC coefficients.
   --  @param Object The decoder.
   --  @param DC_Bins The DC statistics bins, updated.
   --  @param AC_Bins The AC statistics bins, updated.
   --  @param Fixed_Bin The bin the AC signs are decoded with.
   --  @param DC_Context The DC context of the component, updated.
   --  @param Predictor The DC prediction of the component, updated.
   --  @param DC_Conditioning The DC conditioning value of the table.
   --  @param AC_Conditioning The AC conditioning value (Kx) of the table.
   --  @return The block, or the failure (a read failure or Coefficient_Invalid_Encoding).
   function Decode_Sequential_Block
     (Object : in out Decoder;
      DC_Bins : in out Probability_Bin_Array;
      AC_Bins : in out Probability_Bin_Array;
      Fixed_Bin : in out Probability_Bin;
      DC_Context : in out DC_Context_Index;
      Predictor : in out DC_Difference;
      DC_Conditioning : Conditioning_Value;
      AC_Conditioning : Conditioning_Value) return Block_Result
     with Pre => DC_Bins'First <= 0 and then DC_Bins'Last >= 48
                 and then AC_Bins'First <= 0 and then AC_Bins'Last >= 245;

   --  Decode a block of a sequential scan, as Decode_Sequential_Block does,
   --  without a result record. Block is the block the function would return
   --  on success; Predictor and DC_Context change as the function changes
   --  them, also on a failure.
   --  @param Object The decoder.
   --  @param DC_Bins The DC statistics bins.
   --  @param AC_Bins The AC statistics bins.
   --  @param Fixed_Bin The bin the signs are decoded with.
   --  @param DC_Context The DC context of the component, updated.
   --  @param Predictor The DC predictor of the component, updated.
   --  @param DC_Conditioning The DC conditioning value of the table.
   --  @param AC_Conditioning The AC conditioning value of the table.
   --  @param Block The block decoded.
   --  @param Status Read_Ok, or Read_Failed with Failure set.
   procedure Decode_Sequential_Block_Into
     (Object : in out Decoder;
      DC_Bins : in out Probability_Bin_Array;
      AC_Bins : in out Probability_Bin_Array;
      Fixed_Bin : in out Probability_Bin;
      DC_Context : in out DC_Context_Index;
      Predictor : in out DC_Difference;
      DC_Conditioning : Conditioning_Value;
      AC_Conditioning : Conditioning_Value;
      Block : out Jpeglib.Coefficients.DCT_Block;
      Status : out Bit_Streams.Read_Status)
     with Pre => DC_Bins'First <= 0 and then DC_Bins'Last >= 48
                 and then AC_Bins'First <= 0 and then AC_Bins'Last >= 245;

private
   --  One adaptive probability estimate.
   --  @field MPS The more probable symbol.
   --  @field Index The state in T.81 Table D.2, or 113 for the fixed bin of probability one half.
   type Probability_Bin is record
      MPS : Bit_Streams.Bit_Value := 0;
      Index : Natural range 0 .. 113 := 0;
   end record;

   --  The decoder registers of T.81 D.2 as libjpeg keeps them.
   --  @field Entropy The scan's entropy-coded data; markers read as zero bytes.
   --  @field C The code register.
   --  @field A The interval register.
   --  @field CT The bit counter; -16 after Reset, before the first bytes are read.
   --  @field Last_Source Input offset of the last byte read.
   --  @field Read_Ahead Whether data bytes are taken through Bit_Streams.Take_Data_Byte.
   --  @field Failure Why the last procedure that gave Read_Failed failed.
   --  @field Failure_Source Where it failed.
   type Decoder (Entropy : not null access Bit_Streams.Entropy_Reader) is limited record
      C : Interfaces.Integer_64 := 0;
      A : Interfaces.Integer_64 := 0;
      CT : Integer range -17 .. 8 := -16;
      Last_Source : Source_Offset := 0;
      Read_Ahead : Boolean := False;
      Failure : Results.Result := Results.Success;
      Failure_Source : Source_Offset := 0;
   end record;

   --  The encoder registers of T.81 D.1 as libjpeg's jcarith.c keeps them.
   --  @field Output Where the coded bytes go.
   --  @field C The code register.
   --  @field A The interval register.
   --  @field SC Stacked 0xFF bytes not yet written, awaiting a possible carry.
   --  @field ZC Zero bytes not yet written, dropped if the data ends.
   --  @field CT Bits until the next byte is complete.
   --  @field Buffer The byte held back for a possible carry; -1 before the first.
   type Encoder (Output : not null access Streams.Destination'Class) is limited record
      C : Interfaces.Integer_64 := 0;
      A : Interfaces.Integer_64 := 16#1_0000#;
      SC : Interfaces.Integer_64 := 0;
      ZC : Interfaces.Integer_64 := 0;
      CT : Integer range 0 .. 11 := 11;
      Buffer : Integer range -1 .. 255 := -1;
   end record;

   --  Which tables of one class a DAC segment defined.
   type Presence_By_Index is array (Table_Index) of Boolean;
   --  The conditioning values of one class's tables.
   type Value_By_Index is array (Table_Index) of Conditioning_Value;
   --  Which tables of each class a DAC segment defined.
   type Presence_By_Class is array (Conditioning_Class) of Presence_By_Index;
   --  The conditioning values of each class's tables.
   type Value_By_Class is array (Conditioning_Class) of Value_By_Index;

   --  The conditioning tables the DAC segments defined.
   --  @field Present Which tables were defined.
   --  @field Tables Their values; meaningful only where Present.
   type Arithmetic_State is record
      Present : Presence_By_Class := [others => [others => False]];
      Tables : Value_By_Class := [others => [others => 0]];
   end record;
end Jpeglib.Internal.Arithmetic;
