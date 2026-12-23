with Jpeglib.Coefficients;
with Jpeglib.Internal.Arithmetic;
with Jpeglib.Results;
with Jpeglib.Streams;

package Jpeglib.Internal.Encoder_Arithmetic_Scans is
   pragma Preelaborate;

   --  The DC conditioning value Cs = L + 16 * U (T.81 B.2.4.3) the coders use for a DC conditioning
   --  table: 16#A5# (L = 5, U = 10) for tables 0 and 1, the value Encoder_Headers declares for them in
   --  its DAC segments, and T.81's default L = 0, U = 1 (16#10#) for the tables it declares none for.
   --  @param Table The DC conditioning table selector (Td) of the scan component.
   --  @return The conditioning value a decoder reading the encoder's DAC segments uses for Table.
   function DC_Conditioning_For (Table : Huffman_Table_Index) return Arithmetic.Conditioning_Value is
     (if Table <= 1 then 16#A5# else 16#10#);

   --  The AC conditioning value Kx (T.81 B.2.4.3) the coders use for an AC conditioning table: 5, both
   --  the value Encoder_Headers declares for tables 0 and 1 and T.81's default for the others.
   --  @param Table The AC conditioning table selector (Ta) of the scan component.
   --  @return The conditioning value a decoder reading the encoder's DAC segments uses for Table.
   function AC_Conditioning_For (Table : Huffman_Table_Index) return Arithmetic.Conditioning_Value;

   --  Whether the arithmetic scan encoders accept a block sequence: every coefficient must lie in
   --  -32767 .. 32767, and a restart interval needs at least one block.
   --  @param Blocks The quantized blocks to check.
   --  @param Restart MCUs per restart interval; 0 disables restarts.
   --  @return False when Restart > 0 and Blocks is empty, or when any coefficient is outside
   --  -16#7FFF# .. 16#7FFF#; True otherwise.
   function Arithmetic_Blocks_Supported
     (Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval) return Boolean;

   --  Write the arithmetic-coded entropy data of one sequential, single-component scan (no SOS; the
   --  caller writes it). Each block is one MCU, coded with DC_Conditioning_For (DC_Table) and
   --  AC_Conditioning_For (AC_Table), the conditioning the encoder's DAC segments give those tables.
   --  When Restart > 0, after every Restart blocks except after the last block the coder is flushed,
   --  the next RST0 .. RST7 marker is written, and the coder, statistics bins, DC context and
   --  predictor are reset. The coder is flushed after the last block.
   --  @param Output The destination the entropy data and restart markers are appended to.
   --  @param Blocks The quantized blocks, natural coefficient order, in scan order.
   --  @param Restart MCUs per restart interval; 0 disables restarts.
   --  @param DC_Table The DC conditioning table selector the SOS gives the component.
   --  @param AC_Table The AC conditioning table selector the SOS gives the component.
   --  @return Success; Unsupported_Feature when Arithmetic_Blocks_Supported rejects the blocks
   --  (nothing is written); Coefficient_Invalid_Encoding for a value the coder cannot code; or the
   --  failure of writing to Output.
   function Encode_Arithmetic_Blocks
     (Output : in out Streams.Destination'Class;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval;
      DC_Table : Huffman_Table_Index := 0;
      AC_Table : Huffman_Table_Index := 0) return Results.Result;

   --  Write one sequential arithmetic-coded scan of a single component: an SOS segment naming
   --  Component with Ss = 0, Se = 63, Ah = Al = 0 and the given table selectors, followed by
   --  Encode_Arithmetic_Blocks with the same selectors, so the coding uses the conditioning the
   --  encoder's DAC segments give the tables the SOS names.
   --  @param Output The destination the SOS segment and the entropy data are appended to.
   --  @param Component The component identifier written in the SOS.
   --  @param Blocks The component's quantized blocks, natural coefficient order, in scan order.
   --  @param Restart MCUs per restart interval; 0 disables restarts.
   --  @param DC_Table The DC conditioning table selector (Td) written in the SOS.
   --  @param AC_Table The AC conditioning table selector (Ta) written in the SOS.
   --  @return Success, the failure of writing the SOS, or a failure of Encode_Arithmetic_Blocks
   --  (Unsupported_Feature, Coefficient_Invalid_Encoding or a write failure). On Unsupported_Feature
   --  the SOS has already been written.
   function Encode_Arithmetic_Component_Blocks
     (Output : in out Streams.Destination'Class;
      Component : Component_Identifier;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval;
      DC_Table : Huffman_Table_Index;
      AC_Table : Huffman_Table_Index) return Results.Result;

   --  Write a progressive arithmetic-coded sequence of single-component scans, each preceded by its
   --  SOS segment: a DC first scan (Ss = Se = 0, Ah = 0, Al = A) and an AC first scan (Ss = 1,
   --  Se = 63, Ah = 0, Al = A), where A is Refinement_Bitplanes when Refine is True and 0 otherwise;
   --  then, when Refine is True, for each Al from A - 1 down to 0 a DC refinement scan and an AC
   --  refinement scan with Ah = Al + 1. Every scan restarts its coder and statistics, writes restart
   --  markers as Encode_Arithmetic_Blocks does, and is flushed at its end. The DC point transform
   --  rounds towards minus infinity (arithmetic shift). The scans code with DC_Conditioning_For
   --  (DC_Table) and AC_Conditioning_For (AC_Table).
   --  @param Output The destination the SOS segments, entropy data and restart markers are appended
   --  to.
   --  @param Blocks The component's quantized blocks, natural coefficient order, in scan order.
   --  @param Restart MCUs per restart interval; 0 disables restarts.
   --  @param Refine True to send the low Refinement_Bitplanes bits in refinement scans; False for
   --  just the two first scans with Al = 0.
   --  @param Grayscale True to write grayscale SOS segments (component 1); False to write SOS
   --  segments naming Component.
   --  @param Component The component identifier for the SOS segments when Grayscale is False.
   --  @param DC_Table The DC conditioning table selector written in every SOS and coded with.
   --  @param AC_Table The AC conditioning table selector written in every SOS and coded with.
   --  @param Refinement_Bitplanes The point transform of the first scans when Refine is True, and so
   --  the number of DC and AC refinement scan pairs; ignored when Refine is False.
   --  @return Success; Unsupported_Feature when Arithmetic_Blocks_Supported rejects the blocks
   --  (nothing is written); Coefficient_Invalid_Encoding for a value the coder cannot code;
   --  Internal_Invariant_Failed when a scan's arithmetic overflows (Constraint_Error);
   --  Restart_Invalid_State from the restart bookkeeping; or the failure of writing to Output. Scans
   --  written before a failure stay in Output.
   function Encode_Arithmetic_Progressive_Fast_Preview_Blocks
     (Output : in out Streams.Destination'Class;
      Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval;
      Refine : Boolean;
      Grayscale : Boolean := True;
      Component : Component_Identifier := 1;
      DC_Table : Huffman_Table_Index := 0;
      AC_Table : Huffman_Table_Index := 0;
      Refinement_Bitplanes : Successive_Approximation_Value := 1) return Results.Result;

   --  Write the progressive arithmetic-coded scans of a two-component (gray, alpha) image, each scan
   --  non-interleaved and preceded by its SOS segment (table selectors 0): DC first scans of
   --  component 1 then 2, AC first scans (Ss = 1, Se = 63) of component 1 then 2, all with Al = 2
   --  when Refine is True and Al = 0 otherwise; then, when Refine is True, for Al = 1 and then 0 the
   --  DC refinement scans and AC refinement scans of component 1 then 2, with Ah = Al + 1. Coding uses
   --  DC_Conditioning_For (0) and AC_Conditioning_For (0); each scan starts with fresh statistics and
   --  writes restart markers as Encode_Arithmetic_Blocks does.
   --  @param Output The destination the SOS segments, entropy data and restart markers are appended
   --  to.
   --  @param Gray_Blocks The gray component's quantized blocks (component 1), natural order.
   --  @param Alpha_Blocks The alpha component's quantized blocks (component 2), natural order.
   --  @param Restart MCUs per restart interval; 0 disables restarts.
   --  @param Refine True to send the low two bits in refinement scans; False for first scans only.
   --  @return Success; Unsupported_Feature when Arithmetic_Blocks_Supported rejects either block
   --  sequence (nothing is written); Coefficient_Invalid_Encoding for a value the coder cannot code;
   --  Internal_Invariant_Failed when a scan's arithmetic overflows (Constraint_Error);
   --  Restart_Invalid_State from the restart bookkeeping; or the failure of writing to Output.
   function Encode_Arithmetic_Progressive_Gray_Alpha_Blocks
     (Output : in out Streams.Destination'Class;
      Gray_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Alpha_Blocks : Jpeglib.Coefficients.DCT_Block_Array;
      Restart : Restart_Interval;
      Refine : Boolean) return Results.Result;
end Jpeglib.Internal.Encoder_Arithmetic_Scans;
