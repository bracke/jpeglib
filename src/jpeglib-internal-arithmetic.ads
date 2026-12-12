with Interfaces;
with Jpeglib.Coefficients;
with Jpeglib.Streams;
with Jpeglib.Internal.Segments;
with Jpeglib.Internal.Bit_Streams;
with Jpeglib.Results;

package Jpeglib.Internal.Arithmetic is
   pragma Preelaborate;

   type Conditioning_Class is (DC, AC);
   type Conditioning_Value is new Byte;

   type Arithmetic_State is private;
   type Probability_Bin is private;
   type Probability_Bin_Array is array (Natural range <>) of Probability_Bin;
   type Decoded_Coefficient_Map is array (Positive range <>, Coefficient_Index range <>) of Boolean;
   type Decoder (Entropy : not null access Bit_Streams.Entropy_Reader) is limited private;
   type Encoder (Output : not null access Streams.Destination'Class) is limited private;
   type DC_Difference is new Interfaces.Integer_32;
   subtype DC_Context_Index is Natural range 0 .. 16;
   type DC_Context_Array is array (Component_Index) of DC_Context_Index;
   subtype DC_Difference_Decision_Index is Positive range 1 .. 64;
   type DC_Difference_Decision_Array is array (DC_Difference_Decision_Index range <>) of
     Bit_Streams.Bit_Value;

   type DC_Difference_Decision_Result is record
      Outcome : Results.Result := Results.Success;
      Length : Natural range 0 .. 64 := 0;
      Decisions : DC_Difference_Decision_Array (1 .. 64) := [others => 0];
   end record;

   type DC_Difference_Event is record
      Bin_Index : Natural range 0 .. 48 := 0;
      Decision : Bit_Streams.Bit_Value := 0;
   end record;

   type DC_Difference_Event_Array is array (DC_Difference_Decision_Index range <>) of
     DC_Difference_Event;

   type DC_Difference_Event_Result is record
      Outcome : Results.Result := Results.Success;
      Length : Natural range 0 .. 64 := 0;
      Events : DC_Difference_Event_Array (1 .. 64) := [others => <>];
      Final_Context : DC_Context_Index := 0;
   end record;

   type Decision_Result is record
      Outcome : Results.Result := Results.Success;
      Source : Source_Offset := 0;
      Decision : Bit_Streams.Bit_Value := 0;
   end record;

   type DC_Result is record
      Outcome : Results.Result := Results.Success;
      Source : Source_Offset := 0;
      Difference : DC_Difference := 0;
   end record;

   type AC_EOB_Result is record
      Outcome : Results.Result := Results.Success;
      Source : Source_Offset := 0;
      End_Of_Block : Boolean := False;
   end record;

   type Block_Result is record
      Outcome : Results.Result := Results.Success;
      Block : Jpeglib.Coefficients.DCT_Block := [others => 0];
   end record;

   --  Initial probability bin.
   --  @return Operation result.
   function Initial_Probability_Bin return Probability_Bin;
   --  Mps sense.
   --  @param Bin See package contract for this parameter.
   --  @return Operation result.
   function MPS_Sense (Bin : Probability_Bin) return Bit_Streams.Bit_Value;
   --  State index.
   --  @param Bin See package contract for this parameter.
   --  @return Operation result.
   function State_Index (Bin : Probability_Bin) return Natural;

   --  Has table.
   --  @param State See package contract for this parameter.
   --  @param Class See package contract for this parameter.
   --  @param Index See package contract for this parameter.
   --  @return Operation result.
   function Has_Table
     (State : Arithmetic_State;
      Class : Conditioning_Class;
      Index : Table_Index) return Boolean;

   --  Value.
   --  @param State See package contract for this parameter.
   --  @param Class See package contract for this parameter.
   --  @param Index See package contract for this parameter.
   --  @return Operation result.
   function Value
     (State : Arithmetic_State;
      Class : Conditioning_Class;
      Index : Table_Index) return Conditioning_Value
     with Pre => Has_Table (State, Class, Index);

   --  Dc lower bound.
   --  @param Definition See package contract for this parameter.
   --  @return Operation result.
   function DC_Lower_Bound (Definition : Conditioning_Value) return Natural
     with Pre => Definition <= 16#FF#;
   --  Dc upper bound.
   --  @param Definition See package contract for this parameter.
   --  @return Operation result.
   function DC_Upper_Bound (Definition : Conditioning_Value) return Natural
     with Pre => Definition <= 16#FF#;

   --  Parse dac.
   --  @param State See package contract for this parameter.
   --  @param Segment See package contract for this parameter.
   --  @return Operation result.
   function Parse_DAC
     (State : in out Arithmetic_State;
      Segment : in out Segments.Segment_Reader) return Results.Result;

   --  Decode bit.
   --  @param Object See package contract for this parameter.
   --  @param Bin See package contract for this parameter.
   --  @return Operation result.
   function Decode_Bit
     (Object : in out Decoder;
      Bin : in out Probability_Bin) return Decision_Result;

   --  Reset.
   --  @param Object See package contract for this parameter.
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

   --  Reset.
   --  @param Object See package contract for this parameter.
   procedure Reset (Object : in out Encoder);

   --  Encode bit.
   --  @param Object See package contract for this parameter.
   --  @param Bin See package contract for this parameter.
   --  @param Decision See package contract for this parameter.
   --  @return Operation result.
   function Encode_Bit
     (Object : in out Encoder;
      Bin : in out Probability_Bin;
      Decision : Bit_Streams.Bit_Value) return Results.Result;

   --  Finish.
   --  @param Object See package contract for this parameter.
   --  @return Operation result.
   function Finish (Object : in out Encoder) return Results.Result;

   --  Decode dc difference.
   --  @param Object See package contract for this parameter.
   --  @param Bins See package contract for this parameter.
   --  @param Context See package contract for this parameter.
   --  @param Conditioning See package contract for this parameter.
   --  @return Operation result.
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

   --  Encode dc difference decisions.
   --  @param Difference See package contract for this parameter.
   --  @return Operation result.
   function Encode_DC_Difference_Decisions
     (Difference : DC_Difference) return DC_Difference_Decision_Result;

   --  Encode dc difference events.
   --  @param Difference See package contract for this parameter.
   --  @param Context See package contract for this parameter.
   --  @param Conditioning See package contract for this parameter.
   --  @return Operation result.
   function Encode_DC_Difference_Events
     (Difference : DC_Difference;
      Context : DC_Context_Index;
      Conditioning : Conditioning_Value) return DC_Difference_Event_Result;

   --  Encode dc difference.
   --  @param Object See package contract for this parameter.
   --  @param Bins See package contract for this parameter.
   --  @param Context See package contract for this parameter.
   --  @param Conditioning See package contract for this parameter.
   --  @param Difference See package contract for this parameter.
   --  @return Operation result.
   function Encode_DC_Difference
     (Object : in out Encoder;
      Bins : in out Probability_Bin_Array;
      Context : in out DC_Context_Index;
      Conditioning : Conditioning_Value;
      Difference : DC_Difference) return Results.Result
     with Pre => Bins'First <= 0 and then Bins'Last >= 48;

   --  Encode sequential block.
   --  @param Object See package contract for this parameter.
   --  @param DC_Bins See package contract for this parameter.
   --  @param AC_Bins See package contract for this parameter.
   --  @param Fixed_Bin See package contract for this parameter.
   --  @param DC_Context See package contract for this parameter.
   --  @param Predictor See package contract for this parameter.
   --  @param DC_Conditioning See package contract for this parameter.
   --  @param AC_Conditioning See package contract for this parameter.
   --  @param Block See package contract for this parameter.
   --  @return Operation result.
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

   --  Encode progressive ac first.
   --  @param Object See package contract for this parameter.
   --  @param Bins See package contract for this parameter.
   --  @param Fixed_Bin See package contract for this parameter.
   --  @param AC_Conditioning See package contract for this parameter.
   --  @param Spectral_Start See package contract for this parameter.
   --  @param Spectral_End See package contract for this parameter.
   --  @param Successive_Low See package contract for this parameter.
   --  @param Block See package contract for this parameter.
   --  @return Operation result.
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

   --  Encode progressive dc refine.
   --  @param Object See package contract for this parameter.
   --  @param Bin See package contract for this parameter.
   --  @param Block See package contract for this parameter.
   --  @param Successive_Low See package contract for this parameter.
   --  @return Operation result.
   function Encode_Progressive_DC_Refine
     (Object : in out Encoder;
      Bin : in out Probability_Bin;
      Block : Jpeglib.Coefficients.DCT_Block;
      Successive_Low : Natural) return Results.Result;

   --  Encode progressive ac refine.
   --  @param Object See package contract for this parameter.
   --  @param Bins See package contract for this parameter.
   --  @param Fixed_Bin See package contract for this parameter.
   --  @param AC_Conditioning See package contract for this parameter.
   --  @param Spectral_Start See package contract for this parameter.
   --  @param Spectral_End See package contract for this parameter.
   --  @param Successive_Low See package contract for this parameter.
   --  @param Decoded_Coefficients See package contract for this parameter.
   --  @param Block_Number See package contract for this parameter.
   --  @param Block See package contract for this parameter.
   --  @return Operation result.
   function Encode_Progressive_AC_Refine
     (Object : in out Encoder;
      Bins : in out Probability_Bin_Array;
      Fixed_Bin : in out Probability_Bin;
      AC_Conditioning : Conditioning_Value;
      Spectral_Start : Coefficient_Index;
      Spectral_End : Coefficient_Index;
      Successive_Low : Natural;
      Decoded_Coefficients : in out Decoded_Coefficient_Map;
      Block_Number : Positive;
      Block : Jpeglib.Coefficients.DCT_Block) return Results.Result
     with Pre => Bins'First <= 0 and then Bins'Last >= 245
                 and then Spectral_Start in 1 .. 63
                 and then Spectral_End in Spectral_Start .. 63
                 and then Block_Number in Decoded_Coefficients'Range (1)
                 and then Decoded_Coefficients'First (2) <= Spectral_Start
                 and then Decoded_Coefficients'Last (2) >= Spectral_End;

   --  Decode ac eob.
   --  @param Object See package contract for this parameter.
   --  @param Bins See package contract for this parameter.
   --  @return Operation result.
   function Decode_AC_EOB
     (Object : in out Decoder;
      Bins : in out Probability_Bin_Array) return AC_EOB_Result
     with Pre => Bins'First <= 0 and then Bins'Last >= 0;

   --  Decode progressive ac first.
   --  @param Object See package contract for this parameter.
   --  @param Bins See package contract for this parameter.
   --  @param Fixed_Bin See package contract for this parameter.
   --  @param AC_Conditioning See package contract for this parameter.
   --  @param Spectral_Start See package contract for this parameter.
   --  @param Spectral_End See package contract for this parameter.
   --  @param Successive_Low See package contract for this parameter.
   --  @param Decoded_Coefficients See package contract for this parameter.
   --  @param Block_Number See package contract for this parameter.
   --  @param Block See package contract for this parameter.
   --  @return Operation result.
   function Decode_Progressive_AC_First
     (Object : in out Decoder;
      Bins : in out Probability_Bin_Array;
      Fixed_Bin : in out Probability_Bin;
      AC_Conditioning : Conditioning_Value;
      Spectral_Start : Coefficient_Index;
      Spectral_End : Coefficient_Index;
      Successive_Low : Natural;
      Decoded_Coefficients : in out Decoded_Coefficient_Map;
      Block_Number : Positive;
      Block : in out Jpeglib.Coefficients.DCT_Block) return Results.Result
     with Pre => Bins'First <= 0 and then Bins'Last >= 245
                 and then Spectral_Start in 1 .. 63
                 and then Spectral_End in Spectral_Start .. 63
                 and then Block_Number in Decoded_Coefficients'Range (1)
                 and then Decoded_Coefficients'First (2) <= Spectral_Start
                 and then Decoded_Coefficients'Last (2) >= Spectral_End;

   --  Decode a block of a first AC scan, as Decode_Progressive_AC_First
   --  does, without a result record. It writes Block and
   --  Decoded_Coefficients as the function does, up to a failure.
   --  @param Object The decoder.
   --  @param Bins The AC statistics bins.
   --  @param Fixed_Bin The bin the signs are decoded with.
   --  @param AC_Conditioning The AC conditioning value of the table.
   --  @param Spectral_Start The first coefficient of the band, in zigzag order.
   --  @param Spectral_End The last coefficient of the band, in zigzag order.
   --  @param Successive_Low The point transform.
   --  @param Decoded_Coefficients The coefficients decoded so far.
   --  @param Block_Number The block's row in Decoded_Coefficients.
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
      Decoded_Coefficients : in out Decoded_Coefficient_Map;
      Block_Number : Positive;
      Block : in out Jpeglib.Coefficients.DCT_Block;
      Status : out Bit_Streams.Read_Status)
     with Pre => Bins'First <= 0 and then Bins'Last >= 245
                 and then Spectral_Start in 1 .. 63
                 and then Spectral_End in Spectral_Start .. 63
                 and then Block_Number in Decoded_Coefficients'Range (1)
                 and then Decoded_Coefficients'First (2) <= Spectral_Start
                 and then Decoded_Coefficients'Last (2) >= Spectral_End;

   --  Decode progressive ac refine.
   --  @param Object See package contract for this parameter.
   --  @param Bins See package contract for this parameter.
   --  @param Fixed_Bin See package contract for this parameter.
   --  @param AC_Conditioning See package contract for this parameter.
   --  @param Spectral_Start See package contract for this parameter.
   --  @param Spectral_End See package contract for this parameter.
   --  @param Successive_Low See package contract for this parameter.
   --  @param Decoded_Coefficients See package contract for this parameter.
   --  @param Block_Number See package contract for this parameter.
   --  @param Block See package contract for this parameter.
   --  @return Operation result.
   function Decode_Progressive_AC_Refine
     (Object : in out Decoder;
      Bins : in out Probability_Bin_Array;
      Fixed_Bin : in out Probability_Bin;
      AC_Conditioning : Conditioning_Value;
      Spectral_Start : Coefficient_Index;
      Spectral_End : Coefficient_Index;
      Successive_Low : Natural;
      Decoded_Coefficients : in out Decoded_Coefficient_Map;
      Block_Number : Positive;
      Block : in out Jpeglib.Coefficients.DCT_Block) return Results.Result
     with Pre => Bins'First <= 0 and then Bins'Last >= 0
                 and then Spectral_Start in 1 .. 63
                 and then Spectral_End in Spectral_Start .. 63
                 and then Block_Number in Decoded_Coefficients'Range (1)
                 and then Decoded_Coefficients'First (2) <= Spectral_Start
                 and then Decoded_Coefficients'Last (2) >= Spectral_End;

   --  Decode a block of a refining AC scan, as Decode_Progressive_AC_Refine
   --  does, without a result record. It writes Block and
   --  Decoded_Coefficients as the function does, up to a failure.
   --  @param Object The decoder.
   --  @param Bins The AC statistics bins.
   --  @param Fixed_Bin The bin the signs and correction bits are decoded with.
   --  @param AC_Conditioning The AC conditioning value of the table.
   --  @param Spectral_Start The first coefficient of the band, in zigzag order.
   --  @param Spectral_End The last coefficient of the band, in zigzag order.
   --  @param Successive_Low The point transform.
   --  @param Decoded_Coefficients The coefficients decoded so far.
   --  @param Block_Number The block's row in Decoded_Coefficients.
   --  @param Block The block.
   --  @param Status Read_Ok, or Read_Failed with Failure set.
   procedure Decode_Progressive_AC_Refine_Into
     (Object : in out Decoder;
      Bins : in out Probability_Bin_Array;
      Fixed_Bin : in out Probability_Bin;
      AC_Conditioning : Conditioning_Value;
      Spectral_Start : Coefficient_Index;
      Spectral_End : Coefficient_Index;
      Successive_Low : Natural;
      Decoded_Coefficients : in out Decoded_Coefficient_Map;
      Block_Number : Positive;
      Block : in out Jpeglib.Coefficients.DCT_Block;
      Status : out Bit_Streams.Read_Status)
     with Pre => Bins'First <= 0 and then Bins'Last >= 0
                 and then Spectral_Start in 1 .. 63
                 and then Spectral_End in Spectral_Start .. 63
                 and then Block_Number in Decoded_Coefficients'Range (1)
                 and then Decoded_Coefficients'First (2) <= Spectral_Start
                 and then Decoded_Coefficients'Last (2) >= Spectral_End;

   --  Decode dc eob block.
   --  @param Object See package contract for this parameter.
   --  @param DC_Bins See package contract for this parameter.
   --  @param AC_Bins See package contract for this parameter.
   --  @param DC_Context See package contract for this parameter.
   --  @param Predictor See package contract for this parameter.
   --  @param DC_Conditioning See package contract for this parameter.
   --  @return Operation result.
   function Decode_DC_EOB_Block
     (Object : in out Decoder;
      DC_Bins : in out Probability_Bin_Array;
      AC_Bins : in out Probability_Bin_Array;
      DC_Context : in out DC_Context_Index;
      Predictor : in out DC_Difference;
      DC_Conditioning : Conditioning_Value) return Block_Result
     with Pre => DC_Bins'First <= 0 and then DC_Bins'Last >= 48
                 and then AC_Bins'First <= 0 and then AC_Bins'Last >= 0;

   --  Decode sequential block.
   --  @param Object See package contract for this parameter.
   --  @param DC_Bins See package contract for this parameter.
   --  @param AC_Bins See package contract for this parameter.
   --  @param Fixed_Bin See package contract for this parameter.
   --  @param DC_Context See package contract for this parameter.
   --  @param Predictor See package contract for this parameter.
   --  @param DC_Conditioning See package contract for this parameter.
   --  @param AC_Conditioning See package contract for this parameter.
   --  @return Operation result.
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
   type Probability_Bin is record
      MPS : Bit_Streams.Bit_Value := 0;
      Index : Natural range 0 .. 113 := 0;
   end record;

   type Decoder (Entropy : not null access Bit_Streams.Entropy_Reader) is limited record
      C : Interfaces.Integer_64 := 0;
      A : Interfaces.Integer_64 := 0;
      CT : Integer range -17 .. 8 := -16;
      Last_Source : Source_Offset := 0;
      --  Whether data bytes are taken through Bit_Streams.Take_Data_Byte.
      Read_Ahead : Boolean := False;
      --  Why, and where, the last procedure that gave Read_Failed failed.
      Failure : Results.Result := Results.Success;
      Failure_Source : Source_Offset := 0;
   end record;

   type Encoder (Output : not null access Streams.Destination'Class) is limited record
      C : Interfaces.Integer_64 := 0;
      A : Interfaces.Integer_64 := 16#1_0000#;
      SC : Interfaces.Integer_64 := 0;
      ZC : Interfaces.Integer_64 := 0;
      CT : Integer range 0 .. 11 := 11;
      Buffer : Integer range -1 .. 255 := -1;
   end record;

   type Presence_By_Index is array (Table_Index) of Boolean;
   type Value_By_Index is array (Table_Index) of Conditioning_Value;
   type Presence_By_Class is array (Conditioning_Class) of Presence_By_Index;
   type Value_By_Class is array (Conditioning_Class) of Value_By_Index;

   type Arithmetic_State is record
      Present : Presence_By_Class := [others => [others => False]];
      Tables : Value_By_Class := [others => [others => 0]];
   end record;
end Jpeglib.Internal.Arithmetic;
