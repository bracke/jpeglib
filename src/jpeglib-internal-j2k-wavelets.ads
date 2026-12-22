--  Inverse discrete wavelet transform (ISO/IEC 15444-1 Annex F): the
--  reversible 5/3 filter in exact integer lifting and the irreversible 9/7
--  filter in floating-point lifting, with whole-sample symmetric extension,
--  odd lengths and odd origins (F.3.7, F.3.8).
--
--  A tile-component is held in the interleaved-band ("Mallat") layout: the
--  resolution-r image occupies the top-left Width (r) x Height (r) samples
--  of a row-major plane with Stride columns, its low-pass half (resolution
--  r - 1) in the top-left corner, the horizontally high-pass band to its
--  right and the vertically high-pass bands below.
package Jpeglib.Internal.J2K.Wavelets is
   pragma Preelaborate;

   type Int64_Plane is array (Int64 range <>) of Int64;
   type Real_Plane is array (Int64 range <>) of Long_Float;

   --  The extent of one resolution on its own grid: U0 .. U1 - 1 by
   --  V0 .. V1 - 1.
   type Extent is record
      U0, U1, V0, V1 : Int64 := 0;
   end record;
   type Extent_Array is array (Natural range <>) of Extent;

   --  Synthesises resolutions 1 .. Levels'Last from resolution 0 upward.
   --  Line is scratch storage of at least Max (width, height) + 8 samples.
   procedure Inverse_53
     (S : in out Session; Plane : in out Int64_Plane; Stride : Int64; Levels : Extent_Array;
      Line : in out Int64_Plane);

   procedure Inverse_97
     (S : in out Session; Plane : in out Real_Plane; Stride : Int64; Levels : Extent_Array;
      Line : in out Real_Plane);

end Jpeglib.Internal.J2K.Wavelets;
