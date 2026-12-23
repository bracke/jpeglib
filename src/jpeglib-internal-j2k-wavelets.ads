with Interfaces;

--  @summary
--  Inverse discrete wavelet transform (ISO/IEC 15444-1 Annex F).
--  @description
--  The reversible 5/3 filter in exact integer lifting and the irreversible 9/7
--  filter in floating-point lifting, with whole-sample symmetric extension,
--  odd lengths and odd origins (F.3.7, F.3.8).
--
--  A tile-component is held in the interleaved-band ("Mallat") layout: the
--  resolution-r image occupies the top-left Width (r) x Height (r) samples
--  of a row-major plane with Stride columns, its low-pass half (resolution
--  r - 1) in the top-left corner, the horizontally high-pass band to its
--  right and the vertically high-pass bands below.
--
--  Each transform is generic in the plane's element type, so that a
--  tile-component can be held in 32-bit elements when its values fit them
--  (Jpeglib.Internal.J2K.Tiles decides). The 5/3 lifting steps compute in
--  64 bits and store the result in the element type, a checked conversion.
package Jpeglib.Internal.J2K.Wavelets is
   pragma Preelaborate;

   --  A tile-component plane of 32-bit integers (5/3).
   type Int32_Plane is array (Int64 range <>) of Interfaces.Integer_32;
   --  A tile-component plane of 64-bit integers (5/3).
   type Int64_Plane is array (Int64 range <>) of Int64;
   --  A tile-component plane of single-precision reals (9/7).
   type Real32_Plane is array (Int64 range <>) of Float;
   --  A tile-component plane of double-precision reals (9/7).
   type Real_Plane is array (Int64 range <>) of Long_Float;

   --  The extent of one resolution on its own grid: U0 .. U1 - 1 by
   --  V0 .. V1 - 1.
   --  @field U0 First column (canvas coordinate at this resolution); its parity selects the filter phase.
   --  @field U1 One past the last column.
   --  @field V0 First row; its parity selects the filter phase.
   --  @field V1 One past the last row.
   type Extent is record
      U0, U1, V0, V1 : Int64 := 0;
   end record;
   --  The extents of resolutions 0 .. N, lowest first.
   type Extent_Array is array (Natural range <>) of Extent;

   generic
      type Element is range <>;
      type Plane_Type is array (Int64 range <>) of Element;
   package Filter_53 is
      --  @summary
      --  The inverse 5/3 wavelet for one plane element type.
      --  @formal Element The integer sample type of the plane.
      --  @formal Plane_Type The plane array type, indexed by sample position.

      --  Synthesises resolutions 1 .. Levels'Last from resolution 0 upward with the 5/3 filter.
      --  Line is scratch storage of at least Max (width, height) + 8 samples.
      --  @param S The decode session; the work is accounted (and cancellation polled) through Advance.
      --  @param Plane The tile-component, indexed from 0 with sample (X, Y) at Y * Stride + X; transformed in
      --  place.
      --  @param Stride Elements from one row of Plane to the next.
      --  @param Levels The extent of each resolution, resolution 0 first.
      --  @param Line Scratch storage; its contents on return are unspecified.
      procedure Inverse
        (S : in out Session; Plane : in out Plane_Type; Stride : Int64; Levels : Extent_Array;
         Line : in out Plane_Type);

   end Filter_53;

   generic
      type Element is digits <>;
      type Plane_Type is array (Int64 range <>) of Element;
   package Filter_97 is
      --  @summary
      --  The inverse 9/7 wavelet for one plane element type.
      --  @formal Element The floating-point sample type of the plane.
      --  @formal Plane_Type The plane array type, indexed by sample position.

      --  Synthesises resolutions 1 .. Levels'Last from resolution 0 upward with the 9/7 filter.
      --  Line is scratch storage of at least Max (width, height) + 8 samples.
      --  @param S The decode session; the work is accounted (and cancellation polled) through Advance.
      --  @param Plane The tile-component, indexed from 0 with sample (X, Y) at Y * Stride + X; transformed in
      --  place.
      --  @param Stride Elements from one row of Plane to the next.
      --  @param Levels The extent of each resolution, resolution 0 first.
      --  @param Line Scratch storage; its contents on return are unspecified.
      procedure Inverse
        (S : in out Session; Plane : in out Plane_Type; Stride : Int64; Levels : Extent_Array;
         Line : in out Plane_Type);

   end Filter_97;

end Jpeglib.Internal.J2K.Wavelets;
