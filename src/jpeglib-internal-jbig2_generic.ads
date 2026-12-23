with Jpeglib.Internal.JBIG2_Arith;
with Jpeglib.Internal.JBIG2_Support;

--  The generic region decoding procedure (T.88 6.2.5: arithmetic coding with
--  templates 0 to 3, typical prediction TPGD, adaptive template pixels and
--  skipped pixels, and the extended template of T.88 Amendment 2 (2003):
--  GBTEMPLATE 0 with EXTTEMPLATE 1 and twelve adaptive pixels) and the generic refinement region decoding procedure
--  (6.3: templates 0 and 1, typical prediction TPGR, adaptive template
--  pixels, reference offsets). MMR generic regions are decoded by
--  Jpeglib.Internal.JBIG2_MMR.
--
--  Contexts are gathered in reading order (rows top to bottom, left to right
--  within a row, an adaptive pixel in its nominal place, the refined bitmap's
--  pixels before the reference bitmap's), the most significant bit first: the
--  order of T.88's examples, in which the contexts reused to decode SLTP are
--  those of Figures 8 to 11, 14 and 15.
package Jpeglib.Internal.JBIG2_Generic is

   package Support renames Jpeglib.Internal.JBIG2_Support;
   package Arith renames Jpeglib.Internal.JBIG2_Arith;

   type AT_Pixel is record
      X : Integer := 0;
      Y : Integer := 0;
   end record;

   type AT_Pixels is array (1 .. 4) of AT_Pixel;

   subtype Template_Number is Natural range 0 .. 3;

   --  The nominal adaptive pixels of Table 5.
   function Nominal (Template : Template_Number) return AT_Pixels;

   --  Fails unless the adaptive pixels the template uses lie in the field of
   --  Figure 7 (above the current row, or left of the current pixel in it).
   procedure Check_AT (S : in out Support.Session; Template : Template_Number; Pixels : AT_Pixels);

   --  Decodes Result (all 0 on entry) with GBTEMPLATE Template. Skip, when
   --  Use_Skip, is a bitmap of Result's size whose 1 pixels are not decoded.
   procedure Decode
     (S        : in out Support.Session;
      C        : in out Arith.Coder;
      Template : Template_Number;
      TPGDON   : Boolean;
      Pixels   : AT_Pixels;
      Result   : Support.Bitmap;
      Use_Skip : Boolean := False;
      Skip     : Support.Bitmap := (others => <>));

   --  The twelve adaptive pixels A1 .. A12 of the extended template
   --  (GBTEMPLATE 0, EXTTEMPLATE 1; T.88 (08/2018) 6.2.5.3 Figure 3(b)).
   type Extended_AT_Pixels is array (1 .. 12) of AT_Pixel;

   --  Their nominal locations (T.88 (08/2018) Table 5, first column).
   Extended_Nominal : constant Extended_AT_Pixels :=
     [(-2, 0), (0, -2), (-2, -1), (-1, -2), (1, -2), (2, -1), (-3, 0), (-4, 0), (2, -2), (3, -1), (-2, -2), (-3, -1)];

   --  Decodes Result (all 0 on entry) with the extended template: the four
   --  fixed pixels (-1, -1), (0, -1), (1, -1), (-1, 0) of Figure 3(b) and the
   --  twelve adaptive pixels, each of which must lie in the field of Figure 7.
   --  Typical prediction is not offered: T.88 defines its SLTP context
   --  (Figure 8) for the Figure 3(a) template only.
   procedure Decode_Extended
     (S      : in out Support.Session;
      C      : in out Arith.Coder;
      Pixels : Extended_AT_Pixels;
      Result : Support.Bitmap);

   subtype Refinement_Template is Natural range 0 .. 1;

   --  The nominal refinement adaptive pixels RA1 and RA2 (Figure 12).
   Refinement_Nominal : constant AT_Pixels := [(-1, -1), (-1, -1), (0, 0), (0, 0)];

   --  Fails unless RA1 lies in the field of Figure 7 (template 0 only).
   procedure Check_Refinement_AT (S : in out Support.Session; Template : Refinement_Template; Pixels : AT_Pixels);

   --  Decodes Result (all 0 on entry) as a refinement of Reference, whose
   --  pixel (X - DX, Y - DY) corresponds to Result's pixel (X, Y). Pixels (1)
   --  and Pixels (2) are RA1 and RA2.
   procedure Refine
     (S         : in out Support.Session;
      C         : in out Arith.Coder;
      Template  : Refinement_Template;
      Reference : Support.Bitmap;
      DX        : Long_Long_Integer;
      DY        : Long_Long_Integer;
      TPGRON    : Boolean;
      Pixels    : AT_Pixels;
      Result    : Support.Bitmap);

end Jpeglib.Internal.JBIG2_Generic;
