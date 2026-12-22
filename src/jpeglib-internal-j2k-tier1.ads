with Jpeglib.Streams;

--  EBCOT tier-1 decoding of one code-block (ISO/IEC 15444-1 Annex D): the
--  significance propagation, magnitude refinement and cleanup passes with
--  the 19 MQ contexts, run-length mode and sign coding, and the code-block
--  styles (selective arithmetic coding bypass, context reset, termination on
--  each pass, vertically causal contexts, predictable termination,
--  segmentation symbols).
package Jpeglib.Internal.J2K.Tier1 is
   pragma Preelaborate;

   Max_Planes : constant := 61;

   --  Sub-band orientation; HL is horizontally high-pass.
   type Orientation is (LL, HL, LH, HH);

   --  One codeword segment: Data (First .. Last) codes Passes passes.
   type Segment is record
      First  : Positive := 1;
      Last   : Natural := 0;
      Passes : Natural := 0;
   end record;
   type Segment_Array is array (Positive range <>) of Segment;

   --  Decoded coefficients, row-major: sign times the magnitude in units of
   --  one half of the least significant bit-plane (a set bit-plane p adds
   --  2 ** (p + 1), and the lowest decoded plane carries the midpoint).
   type Coefficient_Array is array (Natural range <>) of Int64;

   --  Decodes the passes of Segments (in order) into Output (0 .. Width *
   --  Height - 1). Planes is the number of magnitude bit-planes, counting the
   --  region-of-interest shift. Passes beyond 3 * Planes - 2 fail.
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
