with Ada.Containers;
with Ada.Strings.Fixed;
with Jpeglib.Streams;

package body Jpeglib_Testing.JBIG2_Cases is

   use Enc;
   use Ada.Strings.Unbounded;
   use type Byte_Vectors.Vector;
   use type Bit_Vectors.Vector;

   type Image_Array is array (Positive range <>) of Image;

   Symbol_Dictionary_Type     : constant := 0;
   Immediate_Text_Type        : constant := 6;
   Pattern_Dictionary_Type    : constant := 16;
   Immediate_Halftone_Type    : constant := 22;
   Intermediate_Generic_Type  : constant := 36;
   Immediate_Generic_Type     : constant := 38;
   Immediate_Lossless_Generic_Type : constant := 39;
   Intermediate_Refinement_Type : constant := 40;
   Immediate_Refinement_Type  : constant := 42;
   Page_Information_Type      : constant := 48;
   End_Of_Page_Type           : constant := 49;
   End_Of_Stripe_Type         : constant := 50;
   Tables_Type                : constant := 53;

   function Page_Stream
     (Width, Height : Natural;
      Segments      : Enc.Bytes;
      Default_Pixel : Enc.Bit := 0;
      Height_Field  : Long_Long_Integer := -1;
      Striped       : Boolean := False;
      Max_Stripe    : Natural := 0) return Enc.Bytes
   is
      Result : Bytes :=
        Segment (10, Page_Information_Type, 1,
                 Page_Info_Data (Long_Long_Integer (Width),
                                 (if Height_Field >= 0 then Height_Field else Long_Long_Integer (Height)),
                                 Default_Pixel => Default_Pixel, Striped => Striped, Max_Stripe => Max_Stripe));
   begin
      Append (Result, Segments);
      Append (Result, Segment (99, End_Of_Page_Type, 1, Byte_Vectors.Empty_Vector));
      return Result;
   end Page_Stream;

   function Images (Items : Image_Array) return Image_Vectors.Vector is
      Result : Image_Vectors.Vector;
   begin
      for Item of Items loop
         Result.Append (Item);
      end loop;
      return Result;
   end Images;

   --  Small distinct glyphs for the symbol tests.
   function Glyph (N : Natural) return Image is
     (case N mod 6 is
         when 0 => From_Text (".##." & "#..#" & "#..#" & "####" & "#..#" & "#..#", 4),
         when 1 => From_Text ("###." & "#..#" & "###." & "#..#" & "#..#" & "###.", 4),
         when 2 => From_Text (".###" & "#..." & "#..." & "#..." & "#..." & ".###", 4),
         when 3 => From_Text ("#####" & "..#.." & "..#.." & "..#..", 5),
         when 4 => From_Text ("#...#" & ".#.#." & "..#.." & ".#.#." & "#...#", 5),
         when others => From_Text ("##" & "##" & "##" & "##" & "##" & "##" & "##", 2));

   --  A variant of B with a few pixels changed and one more column.
   function Variant (B : Image) return Image is
      Result : Image := Blank (B.Width + 1, B.Height);
   begin
      Draw (Result, B, 0, 0, 4);
      Set (Result, B.Width, 0, 1);
      Set (Result, 0, B.Height - 1, 1 - Get (B, 0, B.Height - 1));
      Set (Result, B.Width / 2, B.Height / 2, 1 - Get (B, B.Width / 2, B.Height / 2));
      return Result;
   end Variant;

   function Flags (Items : Jpeglib.Streams.Byte_Array) return Bit_Vectors.Vector is
      Result : Bit_Vectors.Vector;
   begin
      for Item of Items loop
         Result.Append (Bit (Item));
      end loop;
      return Result;
   end Flags;

   function All_Exported (Count : Natural) return Bit_Vectors.Vector is
      Result : Bit_Vectors.Vector;
   begin
      Result.Append (1, Ada.Containers.Count_Type (Count));
      return Result;
   end All_Exported;

   function New_Symbols (Items : Image_Vectors.Vector) return New_Symbol_Vectors.Vector is
      Result : New_Symbol_Vectors.Vector;
   begin
      for Item of Items loop
         Result.Append (New_Symbol'(Bitmap => Item, others => <>));
      end loop;
      return Result;
   end New_Symbols;

   --  Symbol dictionary encodings sort new symbols by height classes; the
   --  glyph order here is already one height class after another.
   function Sorted_Glyphs return Image_Vectors.Vector is
     (Images ([Glyph (3), Glyph (4), Glyph (0), Glyph (1), Glyph (2), Glyph (5)]));

   --  Instances of the glyph set on a line of text for a region of the given
   --  size, with each instance's reference corner coordinates.
   function Line_Of_Text
     (O       : Text_Options;
      Symbols : Image_Vectors.Vector;
      Count   : Natural;
      T_Base  : Integer;
      Refine  : Boolean := False) return Instance_Vectors.Vector
   is
      Result : Instance_Vectors.Vector;
      S      : Integer := 2;
   begin
      for K in 0 .. Count - 1 loop
         declare
            ID   : constant Natural := (K * 5 + 1) mod Natural (Symbols.Length);
            Item : Instance := (ID => ID, S => 0, T => T_Base + (K mod 3) * (2 ** O.Log_Strips) / 2, others => <>);
            B    : Image;
         begin
            if Refine and then K mod 3 = 1 then
               Item.Refine := True;
               Item.Refined := Variant (Symbols (ID));
               Item.RDX := (if K mod 2 = 0 then 1 else -1);
               Item.RDY := (if K mod 4 = 1 then 0 else 1);
            end if;
            B := (if Item.Refine then Item.Refined else Symbols (ID));
            --  The reference corner: S advances along the line by each
            --  symbol's extent plus a gap that varies.
            declare
               Extent : constant Integer := (if O.Transposed then B.Height else B.Width);
               Right  : constant Boolean :=
                 (if O.Transposed then O.Corner in 0 | 2 else O.Corner in 2 | 3);
            begin
               Item.S := (if Right then S + Extent - 1 else S);
               S := S + Extent + 1 + K mod 3;
            end;
            --  T is the reference corner's T coordinate: for a bottom corner
            --  (or right corner, transposed) it is the far edge.
            declare
               Extent : constant Integer := (if O.Transposed then B.Width else B.Height);
               Far    : constant Boolean :=
                 (if O.Transposed then O.Corner in 2 | 3 else O.Corner in 0 | 2);
            begin
               if Far then
                  Item.T := Item.T + Extent - 1;
               end if;
            end;
            Result.Append (Item);
         end;
      end loop;
      return Result;
   end Line_Of_Text;

   function Contains (Name, Part : String) return Boolean is (Ada.Strings.Fixed.Index (Name, Part) > 0);

   --  The known defects of the oracles that these cases exercise (see the
   --  comment on Case_Item and docs/external_reference_matrix.md).
   function Poppler_Note (Name : String) return String is
     (if Contains (Name, "generic.extended") then "EXTTEMPLATE (T.88 Amendment 2) not implemented"
      elsif Contains (Name, "tpgron") then "TPGRON: decodes the SLTP bit before every pixel"
      elsif Name in "generic.mmr.pass_white" | "generic.mmr" | "generic.mmr.no_eofb" | "generic.unknown_length.mmr"
        | "page.operators_and_clipping" | "halftone.variant 5" | "page.striped_unknown_height"
      then "MMR: a white run after pass modes takes the reference line's colour"
      elsif Name in "halftone.variant 3" | "halftone.variant 4"
      then "HSKIP: adds the pattern size in 1/256 pixel units"
      elsif Name = "text.arith.op 1" then "AND combination of overlapping symbol instances"
      elsif Name = "refinement.chain" then "REPLACE composition of a 32-pixel-wide region at x = 0"
      else "");

   function MuPDF_Note (Name : String) return String is
     (if Contains (Name, "generic.extended") then "EXTTEMPLATE (T.88 Amendment 2) not implemented"
      elsif Contains (Name, "template 1.tpgron") then "TPGRON, template 1: SLTP context 0x40, not 0x08 (Figure 15)"
      elsif Contains (Name, "refinement.page.") then "refinement of the page: reference offset ignored"
      elsif Contains (Name, "refinement.intermediate") then "intermediate generic regions are not kept"
      elsif Contains (Name, "text.huffman.variant") and then Name /= "text.huffman.variant 0"
        and then Name /= "text.huffman.variant 1" and then Name /= "text.huffman.variant 2"
      then "Huffman text refinement: MQ decoder not restarted on the RSIZE bytes"
      elsif Name = "text.huffman.user_tables" or else Contains (Name, "refagg.huffman")
      then "Huffman text refinement: MQ decoder not restarted on the RSIZE bytes"
      elsif Name = "symbols.refagg.arith.rtemplate 0" then "aggregate refinement ignores SDRAT"
      elsif Name = "halftone.default_pixel" then "HDEFPIXEL 1 fills bytes with 0x01"
      else "");

   function All_Cases return Case_Vectors.Vector is
      Result : Case_Vectors.Vector;

      procedure Add (Name : String; Data : Bytes; Expected : Image; Globals : Bytes := Byte_Vectors.Empty_Vector) is
      begin
         Result.Append (Case_Item'(To_Unbounded_String (Name), Data, Globals, Expected,
                                   To_Unbounded_String (Poppler_Note (Name)),
                                   To_Unbounded_String (MuPDF_Note (Name))));
      end Add;

      --  A page with one immediate generic region.
      procedure Add_Generic
        (Name     : String;
         I        : Image;
         MMR      : Boolean := False;
         Template : Natural := 0;
         TPGDON   : Boolean := False;
         Pixels   : AT_Pixels := Nominal (0);
         EOFB     : Boolean := True;
         Unknown  : Boolean := False)
      is
         Page : Image := Blank (I.Width + 7, I.Height + 4);
      begin
         Draw (Page, I, 3, 2, 0);
         Add (Name,
              Page_Stream (Page.Width, Page.Height,
                           Segment (11, Immediate_Generic_Type, 1,
                                    Generic_Region_Data (I, 3, 2, 0, MMR, Template, TPGDON, Pixels, Unknown, EOFB),
                                    Unknown_Length => Unknown)),
              Page);
      end Add_Generic;

      type Arith_Access is access Arith;
      A : constant Arith_Access := new Arith;
   begin
      ------------------------------------------------------------------
      --  Generic regions

      for Template in 0 .. 3 loop
         for TP in Boolean loop
            Add_Generic ("generic.arith.template" & Template'Image & (if TP then ".tpgdon" else ""),
                         Pattern (37, 23, Template + 1), Template => Template, TPGDON => TP,
                         Pixels => Nominal (Template));
         end loop;
      end loop;
      Add_Generic ("generic.arith.at.template 0", Pattern (41, 19, 9), Template => 0, TPGDON => True,
                   Pixels => [(4, -1), (-5, -1), (-1, -3), (3, -4)]);
      Add_Generic ("generic.arith.at.template 1", Pattern (41, 19, 10), Template => 1,
                   Pixels => [(-6, 0), (0, 0), (0, 0), (0, 0)]);
      Add_Generic ("generic.arith.at.template 2", Pattern (41, 19, 11), Template => 2, TPGDON => True,
                   Pixels => [(0, -3), (0, 0), (0, 0), (0, 0)]);
      Add_Generic ("generic.arith.at.template 3", Pattern (41, 19, 12), Template => 3,
                   Pixels => [(-8, -2), (0, 0), (0, 0), (0, 0)]);
      Add_Generic ("generic.arith.blank", Blank (30, 10), TPGDON => True);
      Add_Generic ("generic.arith.black", Blank (30, 10, 1), Template => 2);
      Add_Generic ("generic.mmr.pass_white", From_Text ("..##..##........" & "................", 16), MMR => True);
      Add_Generic ("generic.mmr.pass_white_start", From_Text ("##......" & "........", 8), MMR => True);
      Add_Generic ("generic.mmr.pass_black", From_Text ("..##..##........" & "################", 16), MMR => True);
      Add_Generic ("generic.mmr", Pattern (100, 40, 3), MMR => True);
      Add_Generic ("generic.mmr.no_eofb", Pattern (61, 17, 4), MMR => True, EOFB => False);
      declare
         Wide : Image := Blank (5_300, 4);
      begin
         for X in 100 .. 2_800 loop
            Set (Wide, X, 0, 1);
         end loop;
         for X in 0 .. 5_299 loop
            Set (Wide, X, 1, (if X in 1_800 .. 1_900 | 4_000 .. 5_299 then 1 else 0));
            Set (Wide, X, 2, (if X mod 640 < 70 then 1 else 0));
            Set (Wide, X, 3, (if X < 2_600 then 1 else 0));
         end loop;
         Add_Generic ("generic.mmr.long_runs", Wide, MMR => True);
      end;
      Add_Generic ("generic.unknown_length.arith", Pattern (33, 15, 5), TPGDON => True, Unknown => True);
      --  The extended template (T.88 Amendment 2): nominal and moved AT
      --  pixels, and an immediate region of unknown length.
      declare
         procedure Add_Extended (Name : String; I : Image; Pixels : Extended_AT_Pixels; Unknown : Boolean := False) is
            Page : Image := Blank (I.Width + 7, I.Height + 4);
         begin
            Draw (Page, I, 3, 2, 0);
            Add (Name,
                 Page_Stream (Page.Width, Page.Height,
                              Segment (11, Immediate_Generic_Type, 1,
                                       Extended_Generic_Region_Data (I, 3, 2, Pixels, Unknown_Length => Unknown),
                                       Unknown_Length => Unknown)),
                 Page);
         end Add_Extended;
      begin
         Add_Extended ("generic.extended.nominal", Pattern (45, 21, 13), Extended_Nominal);
         Add_Extended ("generic.extended.at", Pattern (45, 21, 14),
                       [(-5, 0), (0, -4), (-7, -1), (-1, -6), (4, -3), (6, -1), (-3, -2), (-12, 0), (2, -5),
                        (9, -2), (-2, -9), (-30, -3)]);
         Add_Extended ("generic.extended.unknown_length", Pattern (33, 15, 15), Extended_Nominal, Unknown => True);
      end;
      Add_Generic ("generic.unknown_length.mmr", Pattern (33, 15, 6), MMR => True, Unknown => True);

      --  Region composition: every operator over a default-black page,
      --  overlapping regions and regions clipped at the page edges.
      declare
         Page     : Image := Blank (40, 30, 1);
         Segments : Bytes;
      begin
         for Op in 0 .. 4 loop
            declare
               I : constant Image := Pattern (15, 11, 20 + Op, 50);
               X : constant Natural := Op * 7;
               Y : constant Natural := Op * 4;
            begin
               Append (Segments, Segment (Long_Long_Integer (11 + Op), Immediate_Generic_Type, 1,
                                          Generic_Region_Data (I, Long_Long_Integer (X), Long_Long_Integer (Y), Op,
                                                               Template => Op mod 4,
                                                               Pixels => Nominal (Op mod 4))));
               Draw (Page, I, X, Y, Op);
            end;
         end loop;
         declare
            I : constant Image := Pattern (20, 20, 30);
         begin
            Append (Segments, Segment (16, Immediate_Lossless_Generic_Type, 1,
                                       Generic_Region_Data (I, 30, 22, 2, MMR => True)));
            Draw (Page, I, 30, 22, 2);
         end;
         Add ("page.operators_and_clipping", Page_Stream (40, 30, Segments, Default_Pixel => 1), Page);
      end;

      ------------------------------------------------------------------
      --  Refinement

      --  Refining the page (no referred segment), at the page origin and
      --  away from it, and refining an intermediate region.
      for Origin in Boolean loop
         for Template in 0 .. 1 loop
            for TP in Boolean loop
               declare
                  X       : constant Natural := (if Origin then 0 else 5);
                  Y       : constant Natural := (if Origin then 0 else 3);
                  Base    : constant Image := Pattern (30, 20, 40 + Template);
                  Refined : Image := Base;
                  Page    : Image := Blank (40, 26);
                  Pixels  : constant AT_Pixels :=
                    (if Template = 0 and then TP then [(-2, -1), (1, -2), (0, 0), (0, 0)] else Refinement_Nominal);
               begin
                  for K in 0 .. 25 loop
                     Set (Refined, (K * 7) mod 30, (K * 3) mod 20,
                          1 - Get (Refined, (K * 7) mod 30, (K * 3) mod 20));
                  end loop;
                  Draw (Page, Base, X, Y, 0);
                  declare
                     Reference : constant Image := Sub_Image (Page, X, Y, 30, 20);
                  begin
                     Draw (Page, Refined, X, Y, 4);
                     Add ("refinement." & (if Origin then "page_origin" else "page") & ".template" & Template'Image
                          & (if TP then ".tpgron" else ""),
                          Page_Stream (40, 26,
                                       Segment (11, Immediate_Generic_Type, 1,
                                                Generic_Region_Data (Base, Long_Long_Integer (X),
                                                                     Long_Long_Integer (Y)))
                                       & Segment (12, Immediate_Refinement_Type, 1,
                                                  Refinement_Region_Data (Refined, Reference, Long_Long_Integer (X),
                                                                          Long_Long_Integer (Y), 4, Template, TP,
                                                                          Pixels))),
                          Page);
                  end;
               end;
            end loop;
         end loop;
      end loop;
      --  An intermediate refinement of the page (at its origin), refined
      --  again by an immediate refinement that refers to it.
      declare
         Base   : constant Image := Pattern (32, 21, 47);
         First  : Image := Base;
         Second : Image;
         Page   : Image := Blank (36, 24);
      begin
         for K in 0 .. 30 loop
            Set (First, (K * 13) mod 32, (K * 7) mod 21, 1 - Get (First, (K * 13) mod 32, (K * 7) mod 21));
         end loop;
         Second := First;
         for K in 0 .. 30 loop
            Set (Second, (K * 5) mod 32, (K * 11) mod 21, 1);
         end loop;
         Draw (Page, Base, 0, 0, 0);
         Draw (Page, Second, 0, 0, 4);
         Add ("refinement.chain",
              Page_Stream (36, 24,
                           Segment (11, Immediate_Generic_Type, 1, Generic_Region_Data (Base, 0, 0))
                           & Segment (12, Intermediate_Refinement_Type, 1,
                                      Refinement_Region_Data (First, Base, 0, 0, 4, 0, False))
                           & Segment (13, Immediate_Refinement_Type, 1,
                                      Refinement_Region_Data (Second, First, 0, 0, 4, 1, False), [1 => 12])),
              Page);
      end;
      for Template in 0 .. 1 loop
         for TP in Boolean loop
            declare
               Base    : constant Image := Pattern (25, 18, 44 + Template);
               Refined : Image := Base;
               Page    : Image := Blank (40, 30);
            begin
               for K in 0 .. 40 loop
                  Set (Refined, (K * 11) mod 25, (K * 5) mod 18, 1);
               end loop;
               Draw (Page, Refined, 9, 7, 0);
               Add ("refinement.intermediate.template" & Template'Image & (if TP then ".tpgron" else ""),
                    Page_Stream (40, 30,
                                 Segment (11, Intermediate_Generic_Type, 1, Generic_Region_Data (Base, 9, 7))
                                 & Segment (12, Immediate_Refinement_Type, 1,
                                            Refinement_Region_Data (Refined, Base, 9, 7, 0, Template, TP),
                                            [1 => 11])),
                    Page);
            end;
         end loop;
      end loop;

      ------------------------------------------------------------------
      --  Symbol dictionaries and text regions, arithmetic

      declare
         Syms  : constant Image_Vectors.Vector := Sorted_Glyphs;
         News  : New_Symbol_Vectors.Vector := New_Symbols (Syms);
         Dict  : Bytes;
         D     : Dictionary_Options;
      begin
         D.Template := 1;
         D.Pixels := Nominal (1);
         Dict := Symbol_Dictionary_Data (A.all, D, Image_Vectors.Empty_Vector, News, All_Exported (6));
         for Transposed in Boolean loop
            for Corner in 0 .. 3 loop
               declare
                  O     : Text_Options;
                  Inst  : Instance_Vectors.Vector;
                  Width : constant Natural := (if Transposed then 30 else 60);
                  Hgt   : constant Natural := (if Transposed then 60 else 30);
                  Page  : Image;
               begin
                  O.Corner := Corner;
                  O.Transposed := Transposed;
                  O.Log_Strips := Corner mod 3;
                  O.DS_Offset := (if Corner = 2 then -3 else Corner);
                  Inst := Line_Of_Text (O, Syms, 9, 4);
                  Inst.Append (Line_Of_Text (O, Syms, 5, 17));
                  Page := Render_Text (Width, Hgt, O, Syms, Inst);
                  Add ("text.arith.corner" & Corner'Image & (if Transposed then ".transposed" else ""),
                       Page_Stream (Width, Hgt,
                                    Segment (11, Immediate_Text_Type, 1,
                                             Text_Region_Data (Long_Long_Integer (Width), Long_Long_Integer (Hgt),
                                                               0, 0, 0, O, Syms, Inst), [1 => 1])),
                       Page, Globals => Segment (1, Symbol_Dictionary_Type, 0, Dict));
               end;
            end loop;
         end loop;
         --  Combination operators, default pixel, refinement.
         for Op in 0 .. 3 loop
            declare
               O    : Text_Options;
               Inst : Instance_Vectors.Vector;
               Page : Image := Blank (70, 30);
            begin
               O.Op := Op;
               O.Default_Pixel := (if Op in 1 | 3 then 1 else 0);
               O.Refine := Op >= 2;
               O.R_Template := Op mod 2;
               if Op = 2 then
                  O.R_Pixels := [(-1, -2), (1, -1), (0, 0), (0, 0)];
               end if;
               O.Log_Strips := 1;
               Inst := Line_Of_Text (O, Syms, 12, 6, Refine => O.Refine);
               --  Overlap: the line is drawn twice, shifted.
               for K in 1 .. 4 loop
                  declare
                     Item : Instance := Inst (K);
                  begin
                     Item.S := Item.S + 1;
                     Inst.Append (Item);
                  end;
               end loop;
               Draw (Page, Render_Text (70, 30, O, Syms, Inst), 0, 0, 4);
               Add ("text.arith.op" & Op'Image & (if O.Refine then ".refine" else ""),
                    Page_Stream (70, 30,
                                 Segment (11, Immediate_Text_Type, 1,
                                          Text_Region_Data (70, 30, 0, 0, 0, O, Syms, Inst), [1 => 1])),
                    Page, Globals => Segment (1, Symbol_Dictionary_Type, 0, Dict));
            end;
         end loop;
         --  Large coordinates: integer values with 8-, 12- and 32-bit
         --  payloads (A.2, PREV beyond 8 bits), in a wide, sparse page.
         declare
            O    : Text_Options;
            Inst : Instance_Vectors.Vector;
         begin
            Inst.Append (Instance'(ID => 0, S => 2, T => 3, others => <>));
            Inst.Append (Instance'(ID => 1, S => 90, T => 3, others => <>));
            Inst.Append (Instance'(ID => 2, S => 500, T => 3, others => <>));
            Inst.Append (Instance'(ID => 3, S => 5_100, T => 3, others => <>));
            Inst.Append (Instance'(ID => 4, S => 17, T => 95, others => <>));
            Inst.Append (Instance'(ID => 5, S => 4_000, T => 400, others => <>));
            Inst.Append (Instance'(ID => 2, S => 5_150, T => 4_500, others => <>));
            Add ("text.arith.large_coordinates",
                 Page_Stream (5_200, 4_520,
                              Segment (11, Immediate_Text_Type, 1,
                                       Text_Region_Data (5_200, 4_520, 0, 0, 0, O, Syms, Inst), [1 => 1])),
                 Render_Text (5_200, 4_520, O, Syms, Inst), Globals => Segment (1, Symbol_Dictionary_Type, 0, Dict));
         end;
      end;

      --  Dictionaries: every template with AT pixels, height classes, export
      --  flags and input symbols from a referred dictionary.
      for Template in 0 .. 3 loop
         declare
            First  : New_Symbol_Vectors.Vector := New_Symbols (Sorted_Glyphs);
            Second : New_Symbol_Vectors.Vector;
            D      : Dictionary_Options;
            Inputs : Image_Vectors.Vector;
            All_S  : Image_Vectors.Vector;
            Dict_1, Dict_2 : Bytes;
            O      : Text_Options;
            Inst   : Instance_Vectors.Vector;
         begin
            D.Template := Template;
            D.Pixels := (if Template = 0 then [(2, -1), (-2, -1), (1, -2), (-3, -2)] else Nominal (Template));
            --  Export symbols 0, 2, 3, 5 of the first dictionary.
            Dict_1 := Symbol_Dictionary_Data (A.all, D, Image_Vectors.Empty_Vector, First,
                                              Flags ([1, 0, 1, 1, 0, 1]));
            for K of Jpeglib.Streams.Byte_Array'[0, 2, 3, 5] loop
               Inputs.Append (First (Natural (K) + 1).Bitmap);
            end loop;
            Second.Append (New_Symbol'(Bitmap => Pattern (7, 9, 50 + Template), others => <>));
            Second.Append (New_Symbol'(Bitmap => Pattern (3, 9, 51 + Template), others => <>));
            Second.Append (New_Symbol'(Bitmap => Pattern (8, 3, 52 + Template), others => <>));
            --  Re-export the second input and the new ones.
            Dict_2 := Symbol_Dictionary_Data (A.all, D, Inputs, Second, Flags ([0, 1, 0, 0, 1, 1, 1]));
            All_S.Append (Inputs (1));
            for Item of Second loop
               All_S.Append (Item.Bitmap);
            end loop;
            for K in 0 .. 11 loop
               Inst.Append (Instance'(ID => K mod 4, S => 1 + K * 9, T => 2 + (K rem 2) * 12, others => <>));
            end loop;
            O.Log_Strips := 2;
            Add ("symbols.arith.template" & Template'Image,
                 Page_Stream (110, 30,
                              Segment (11, Immediate_Text_Type, 1,
                                       Text_Region_Data (110, 30, 0, 0, 0, O, All_S, Inst), [1 => 2])),
                 Render_Text (110, 30, O, All_S, Inst),
                 Globals => Segment (1, Symbol_Dictionary_Type, 0, Dict_1)
                            & Segment (2, Symbol_Dictionary_Type, 0, Dict_2, [1 => 1]));
         end;
      end loop;

      --  Refinement/aggregate symbol dictionaries, arithmetic and Huffman.
      for Huffman in Boolean loop
         for R_Template in 0 .. 1 loop
            declare
               Base   : constant Image_Vectors.Vector := Images ([Glyph (3), Glyph (0), Glyph (1), Glyph (2)]);
               First  : New_Symbol_Vectors.Vector := New_Symbols (Base);
               Second : New_Symbol_Vectors.Vector;
               D      : Dictionary_Options;
               Dict_1, Dict_2 : Bytes;
               All_S  : Image_Vectors.Vector := Base;
               O      : Text_Options;
               Inst   : Instance_Vectors.Vector;
               Agg    : Instance_Vectors.Vector;
               Combined : constant Image := Blank (15, 7);
            begin
               D.Huffman := Huffman;
               D.MMR_Collective := R_Template = 0;
               Dict_1 := Symbol_Dictionary_Data (A.all, D, Image_Vectors.Empty_Vector, First, All_Exported (4));
               D.Ref_Agg := True;
               D.R_Template := R_Template;
               if R_Template = 0 then
                  D.R_Pixels := [(0, -1), (-1, -1), (0, 0), (0, 0)];
               end if;
               --  A refinement of input symbol 2, then an aggregation of
               --  three symbols (one of them refined), then a refinement of
               --  the new aggregate.
               Second.Append (New_Symbol'(Bitmap => Variant (Base (2)), Refine_ID => 2, RDX => 0, RDY => 0,
                                          others => <>));
               Agg.Append (Instance'(ID => 0, S => 0, T => 0, others => <>));
               Agg.Append (Instance'(ID => 1, S => 5, T => 0, others => <>));
               Agg.Append (Instance'(ID => 4, S => 9, T => 1, Refine => True, Refined => Variant (Variant (Base (2))),
                            RDX => 1, RDY => -1, others => <>));
               Second.Append (New_Symbol'(Bitmap => Combined, Aggregate => Agg, others => <>));
               Dict_2 := Symbol_Dictionary_Data (A.all, D, Base, Second, Bit_Vectors.Empty_Vector & All_Exported (4)
                                                                         & Flags ([1, 1]));
               for Item of Second loop
                  All_S.Append (Item.Bitmap);
               end loop;
               declare
                  Third : New_Symbol_Vectors.Vector;
                  Dict_3 : Bytes;
               begin
                  Third.Append (New_Symbol'(Bitmap => Variant (All_S (5)), Refine_ID => 5, RDX => -1, RDY => 0,
                                            others => <>));
                  Dict_3 := Symbol_Dictionary_Data (A.all, D, All_S, Third, All_Exported (7));
                  All_S.Append (Third (1).Bitmap);
                  for K in 0 .. 6 loop
                     Inst.Append (Instance'(ID => K, S => 1 + K * 17, T => 1, others => <>));
                  end loop;
                  O.Huffman := Huffman;
                  Add ("symbols.refagg" & (if Huffman then ".huffman" else ".arith") & ".rtemplate" & R_Template'Image,
                       Page_Stream (125, 12,
                                    Segment (11, Immediate_Text_Type, 1,
                                             Text_Region_Data (125, 12, 0, 0, 0, O, All_S, Inst), [1 => 3])),
                       Render_Text (125, 12, O, All_S, Inst),
                       Globals => Segment (1, Symbol_Dictionary_Type, 0, Dict_1)
                                  & Segment (2, Symbol_Dictionary_Type, 0, Dict_2, [1 => 1])
                                  & Segment (3, Symbol_Dictionary_Type, 0, Dict_3, [1 => 2]));
               end;
            end;
         end loop;
      end loop;

      ------------------------------------------------------------------
      --  Huffman symbol dictionaries and text regions

      declare
         Syms : constant Image_Vectors.Vector := Sorted_Glyphs;
      begin
         for Variant_Number in 0 .. 5 loop
            declare
               News : New_Symbol_Vectors.Vector := New_Symbols (Syms);
               D    : Dictionary_Options;
               O    : Text_Options;
               Dict : Bytes;
               Inst : Instance_Vectors.Vector;
               Page : Image;
            begin
               D.Huffman := True;
               D.MMR_Collective := Variant_Number mod 2 = 0;
               D.DH_Sel := Variant_Number mod 2;
               D.DW_Sel := Variant_Number / 2 mod 2;
               Dict := Symbol_Dictionary_Data (A.all, D, Image_Vectors.Empty_Vector, News, All_Exported (6));
               O.Huffman := True;
               O.FS_Sel := Variant_Number mod 2;
               O.DS_Sel := Variant_Number mod 3;
               O.DT_Sel := Variant_Number / 2 mod 3;
               O.Log_Strips := Variant_Number mod 4;
               O.Corner := Variant_Number mod 4;
               O.Refine := Variant_Number >= 3;
               O.R_Template := Variant_Number mod 2;
               O.RDW_Sel := Variant_Number mod 2;
               O.RDH_Sel := 1 - Variant_Number mod 2;
               O.RDX_Sel := Variant_Number mod 2;
               O.RDY_Sel := Variant_Number mod 2;
               if Variant_Number in 1 | 4 then
                  --  Unequal symbol ID code lengths.
                  for Length of Jpeglib.Streams.Byte_Array'[1, 2, 3, 4, 5, 5] loop
                     O.Code_Lengths.Append (Natural (Length));
                  end loop;
               end if;
               Inst := Line_Of_Text (O, Syms, 10, 3, Refine => O.Refine);
               Inst.Append (Line_Of_Text (O, Syms, 6, 19, Refine => O.Refine));
               Page := Render_Text (80, 34, O, Syms, Inst);
               Add ("text.huffman.variant" & Variant_Number'Image,
                    Page_Stream (80, 34,
                                 Segment (11, Immediate_Text_Type, 1,
                                          Text_Region_Data (80, 34, 0, 0, 0, O, Syms, Inst), [1 => 1])),
                    Page, Globals => Segment (1, Symbol_Dictionary_Type, 0, Dict));
            end;
         end loop;

         --  User tables (tables segments) for every selection.
         declare
            News   : New_Symbol_Vectors.Vector := New_Symbols (Syms);
            D      : Dictionary_Options;
            O      : Text_Options;
            Dict   : Bytes;
            Inst   : Instance_Vectors.Vector;
            Signed : constant Table := User_Table (-8, [3, 2, 2, 3], [3, 2, 0, 4], 4, 4, 4);
            Wide   : constant Table := User_Table (0, [2, 2, 3], [1, 3, 8], 4, 3);
            Small  : constant Table := User_Table (1, [1, 2, 3], [0, 1, 4], 4, 4);
            Delta_Table : constant Table := User_Table (-2, [2, 2, 2], [0, 1, 1], 3, 3);
            Users  : Table_Vectors.Vector;
            Tables : Bytes;
         begin
            D.Huffman := True;
            D.DH_Sel := 3;
            D.DW_Sel := 3;
            D.BMSIZE_Sel := 1;
            Users.Append (Small);   --  DH
            Users.Append (Signed);  --  DW (with OOB)
            Users.Append (Wide);    --  BMSIZE
            Dict := Symbol_Dictionary_Data (A.all, D, Image_Vectors.Empty_Vector, News, All_Exported (6), Users);
            O.Huffman := True;
            O.Refine := True;
            O.FS_Sel := 3;
            O.DS_Sel := 3;
            O.DT_Sel := 3;
            O.RDW_Sel := 3;
            O.RDH_Sel := 3;
            O.RDX_Sel := 3;
            O.RDY_Sel := 3;
            O.RSIZE_Sel := 1;
            O.Log_Strips := 1;
            Users.Clear;
            Users.Append (Wide);         --  FS
            Users.Append (Signed);       --  DS (with OOB)
            Users.Append (Small);        --  DT
            for K in 1 .. 4 loop
               Users.Append (Delta_Table);   --  RDW, RDH, RDX, RDY
            end loop;
            Users.Append (Wide);         --  RSIZE
            Inst := Line_Of_Text (O, Syms, 8, 3, Refine => True);
            Tables := Segment (2, Tables_Type, 0, Table_Segment_Data (Small, 2, 3))
                      & Segment (3, Tables_Type, 0, Table_Segment_Data (Signed, 3, 3))
                      & Segment (4, Tables_Type, 0, Table_Segment_Data (Wide, 2, 4))
                      & Segment (5, Tables_Type, 0, Table_Segment_Data (Delta_Table, 2, 1));
            Add ("text.huffman.user_tables",
                 Page_Stream (60, 20,
                              Segment (11, Immediate_Text_Type, 1,
                                       Text_Region_Data (60, 20, 0, 0, 0, O, Syms, Inst, Users),
                                       [6, 4, 3, 2, 5, 5, 5, 5, 4])),
                 Render_Text (60, 20, O, Syms, Inst),
                 Globals => Tables & Segment (6, Symbol_Dictionary_Type, 0, Dict, [2, 3, 4]));
         end;
      end;

      ------------------------------------------------------------------
      --  Patterns and halftone regions

      for Number in 0 .. 5 loop
         declare
            Size     : constant Natural := 4 + Number mod 2;
            Count    : constant Natural := (case Number is when 0 => 1, when 1 => 2, when others => 4 * Number);
            Patterns : Image_Vectors.Vector;
            O        : Halftone_Options;
            Values   : Natural_Vectors.Vector;
            Page     : Image;
         begin
            for K in 0 .. Count - 1 loop
               declare
                  P : Image := Blank (Size, Size);
               begin
                  --  With one pattern (zero bits per grid value) it is half filled, so the page is not blank.
                  for J in 0 .. (if Count = 1 then Size * Size / 2 else K * Size * Size / (Count - 1)) - 1 loop
                     Set (P, (J * 3) mod Size, J / Size, 1);
                  end loop;
                  Patterns.Append (P);
               end;
            end loop;
            O.MMR := Number in 2 | 5;
            O.Template := Number mod 4;
            O.Enable_Skip := Number in 3 | 4;
            O.Op := (if Number = 4 then 2 else 0);
            O.Default_Pixel := 0;
            O.Grid_Width := 12;
            O.Grid_Height := 9;
            if Number >= 3 then
               --  A rotated grid that leaves the region on two sides.
               O.Grid_X := -12 * 256;
               O.Grid_Y := 6 * 256;
               O.Step_X := Long_Long_Integer (Size) * 230;
               O.Step_Y := Long_Long_Integer (Size) * 110;
            else
               O.Grid_X := 256;
               O.Grid_Y := 2 * 256 + 128;
               O.Step_X := Long_Long_Integer (Size) * 256;
               O.Step_Y := 0;
            end if;
            for K in 0 .. 12 * 9 - 1 loop
               Values.Append ((K * 7 + K / 12) mod Count);
            end loop;
            Page := Render_Halftone (60, 50, O, Patterns, Values);
            Add ("halftone.variant" & Number'Image,
                 Page_Stream (60, 50,
                              Segment (11, Pattern_Dictionary_Type, 1,
                                       Pattern_Dictionary_Data (Patterns, O.MMR, (Number + 1) mod 4))
                              & Segment (12, Immediate_Halftone_Type, 1,
                                         Halftone_Region_Data (60, 50, 0, 0, 0, O, Count, Size, Size, Values),
                                         [1 => 11])),
                 Page);
         end;
      end loop;

      --  HDEFPIXEL 1: the region starts black, patterns are drawn with XOR.
      declare
         Patterns : Image_Vectors.Vector;
         O        : Halftone_Options;
         Values   : Natural_Vectors.Vector;
      begin
         Patterns.Append (Blank (4, 4));
         Patterns.Append (From_Text ("#..#" & ".##." & ".##." & "#..#", 4));
         O.Default_Pixel := 1;
         O.Op := 2;
         O.Grid_Width := 5;
         O.Grid_Height := 4;
         O.Grid_X := 2 * 256;
         O.Grid_Y := 256;
         O.Step_X := 4 * 256;
         for K in 0 .. 19 loop
            Values.Append (K mod 3 mod 2);
         end loop;
         Add ("halftone.default_pixel",
              Page_Stream (26, 20,
                           Segment (11, Pattern_Dictionary_Type, 1, Pattern_Dictionary_Data (Patterns, False))
                           & Segment (12, Immediate_Halftone_Type, 1,
                                      Halftone_Region_Data (26, 20, 0, 0, 0, O, 2, 4, 4, Values), [1 => 11])),
              Render_Halftone (26, 20, O, Patterns, Values));
      end;

      ------------------------------------------------------------------
      --  Striped page of unknown height

      declare
         Top    : constant Image := Pattern (50, 16, 60);
         Bottom : constant Image := Pattern (50, 9, 61);
         Page   : Image := Blank (50, 25);
      begin
         Draw (Page, Top, 0, 0, 0);
         Draw (Page, Bottom, 0, 16, 0);
         declare
            Rows_1, Rows_2 : Bytes;
         begin
            Put_U32 (Rows_1, 15);
            Put_U32 (Rows_2, 24);
            Add ("page.striped_unknown_height",
                 Page_Stream (50, 25,
                              Segment (11, Immediate_Generic_Type, 1, Generic_Region_Data (Top, 0, 0, TPGDON => True))
                              & Segment (12, End_Of_Stripe_Type, 1, Rows_1)
                              & Segment (13, Immediate_Generic_Type, 1,
                                         Generic_Region_Data (Bottom, 0, 16, MMR => True))
                              & Segment (14, End_Of_Stripe_Type, 1, Rows_2),
                              Height_Field => 16#FFFF_FFFF#, Striped => True, Max_Stripe => 16),
                 Page);
         end;
      end;
      return Result;
   end All_Cases;

end Jpeglib_Testing.JBIG2_Cases;
