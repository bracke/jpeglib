with Jpeglib.Streams;

--  @summary
--  EBCOT tier-1 decoding of one code-block (ISO/IEC 15444-1 Annex D).
--  @description
--  The significance propagation, magnitude refinement and cleanup passes with
--  the 19 MQ contexts, run-length mode and sign coding, and the code-block
--  styles (selective arithmetic coding bypass, context reset, termination on
--  each pass, vertically causal contexts, predictable termination,
--  segmentation symbols).
package Jpeglib.Internal.J2K.Tier1 is
   pragma Preelaborate;

   --  The most magnitude bit-planes Decode accepts; more fail with Unsupported_Feature.
   Max_Planes : constant := 61;

   --  Sub-band orientation; HL is horizontally high-pass.
   --  @enum LL Low-pass in both directions.
   --  @enum HL Horizontally high-pass, vertically low-pass.
   --  @enum LH Horizontally low-pass, vertically high-pass.
   --  @enum HH High-pass in both directions.
   type Orientation is (LL, HL, LH, HH);

   --  One codeword segment: Data (First .. Last) codes Passes passes.
   --  @field First Index in Data of the segment's first byte.
   --  @field Last Index in Data of the segment's last byte; below First for an empty segment.
   --  @field Passes Number of coding passes the segment codes; 0 skips it.
   type Segment is record
      First  : Positive := 1;
      Last   : Natural := 0;
      Passes : Natural := 0;
   end record;
   --  The codeword segments of a code-block, in coding order.
   type Segment_Array is array (Positive range <>) of Segment;

   --  Decoded coefficients, row-major: sign times the magnitude in units of
   --  one half of the least significant bit-plane (a set bit-plane p adds
   --  2 ** (p + 1), and the lowest decoded plane carries the midpoint).
   type Coefficient_Array is array (Natural range <>) of Int64;

   --  Decodes the passes of Segments (in order) into Output (0 .. Width *
   --  Height - 1). Planes is the number of magnitude bit-planes, counting the
   --  region-of-interest shift. Passes beyond 3 * Planes - 2 fail.
   --  @param S The decode session; failures are recorded in it and raise Decode_Failure.
   --  @param Data The bytes holding the segments; bytes past a segment's Last read as 16#FF#.
   --  @param Segments The codeword segments in coding order.
   --  @param Width Code-block width in samples.
   --  @param Height Code-block height in samples.
   --  @param Band The orientation of the sub-band the code-block belongs to (selects the contexts).
   --  @param Planes Number of magnitude bit-planes, 0 .. Max_Planes; 0 with any pass fails.
   --  @param Style The code-block style byte (Codestream.Style_* bits).
   --  @param Output The decoded coefficients; all 0 where no pass set them.
   procedure Decode
     (S        : in out Session;
      Data     : not null Streams.Const_Byte_Array_Access;
      Segments : Segment_Array;
      Width    : Positive;
      Height   : Positive;
      Band     : Orientation;
      Planes   : Natural;
      Style    : Natural;
      Output   : out Coefficient_Array)
   with Pre => Output'First = 0 and then Output'Length = Width * Height and then Width * Height <= 4_096;

end Jpeglib.Internal.J2K.Tier1;
