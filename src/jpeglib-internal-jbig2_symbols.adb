with Ada.Containers;
with Interfaces;
with Jpeglib.Errors;
with Jpeglib.Internal.JBIG2_MMR;
with Jpeglib.Internal.JBIG2_Text;
with Jpeglib.JBIG2;

package body Jpeglib.Internal.JBIG2_Symbols is

   package Text renames Jpeglib.Internal.JBIG2_Text;

   use type Interfaces.Unsigned_8;

   procedure Decode
     (S        : in out Support.Session;
      P        : Parameters;
      Inputs   : Support.Bitmap_Vectors.Vector;
      C        : in out Arith.Coder;
      R        : in out Support.Reader;
      Exported : out Support.Bitmap_Vectors.Vector)
   is
      Input_Count : constant Long_Long_Integer := Long_Long_Integer (Inputs.Length);
      Total       : constant Long_Long_Integer := Input_Count + P.New_Symbols;
      --  SBSYMS of 6.5.8.2.4: the inputs, then the new symbols decoded so far.
      Available   : Support.Bitmap_Vectors.Vector;
      Widths      : Support.Bitmap_Vectors.Vector;   --  Huffman collective coding: widths only
      Decoded     : Long_Long_Integer := 0;
      Class_Height : Long_Long_Integer := 0;
      Classes     : Long_Long_Integer := 0;
      Code_Length : constant Natural :=
        (if P.Huffman_Coded then Natural'Max (Support.Ceiling_Log2 (Total), 1) else Support.Ceiling_Log2 (Total));
      Aggregate_Tables : Text.Table_Set;
      No_Codes    : Huffman.Table;
      Limits      : constant Jpeglib.JBIG2.Options := Support.Options_Of (S);

      function Number (Table : Huffman.Table; Kind : Arith.Integer_Kind; What : String) return Long_Long_Integer is
      begin
         if P.Huffman_Coded then
            return Huffman.Decode_Number (S, R, Table);
         else
            declare
               Item : constant Arith.Integer_Value := Arith.Decode_Integer (S, C, Kind);
            begin
               if Item.OOB then
                  Support.Fail (S, Errors.Entropy_Invalid_Category, "symbols." & What & "_oob");
               end if;
               return Item.Value;
            end;
         end if;
      end Number;

      --  The bitmap of one refinement/aggregate-coded symbol (6.5.8.2).
      function Aggregate (Width, Height : Long_Long_Integer) return Support.Bitmap is
         Instances : constant Long_Long_Integer := Number (P.AGGINST, Arith.IAAI, "agginst");
      begin
         if Instances < 1 then
            Support.Fail (S, Errors.Entropy_Invalid_Category, "symbols.aggregate_instances", Instances);
         elsif Instances > Long_Long_Integer (Limits.Max_Aggregation_Instances) then
            Support.Fail (S, Errors.Metadata_Limit_Exceeded, "limit.aggregation_instances", Instances);
         end if;
         if Instances = 1 then
            declare
               ID   : Long_Long_Integer;
               RDX, RDY : Long_Long_Integer;
               Size : Long_Long_Integer := -1;
            begin
               if P.Huffman_Coded then
                  ID := Support.Read_Bits (S, R, Code_Length);
                  RDX := Huffman.Decode_Number (S, R, Aggregate_Tables.RDX);
                  RDY := Huffman.Decode_Number (S, R, Aggregate_Tables.RDY);
                  Size := Huffman.Decode_Number (S, R, Aggregate_Tables.RSIZE);
                  if Size < 0 then
                     --  A user RSIZE table may hold negative values.
                     Support.Fail (S, Errors.Entropy_Invalid_Category, "refinement.negative_rsize", Size);
                  end if;
               else
                  ID := Arith.Decode_Symbol_ID (S, C);
                  RDX := Number (No_Codes, Arith.IARDX, "rdx");
                  RDY := Number (No_Codes, Arith.IARDY, "rdy");
               end if;
               if ID < 0 or else ID >= Long_Long_Integer (Available.Length) then
                  Support.Fail (S, Errors.Entropy_Invalid_Category, "symbols.symbol_id", ID);
               end if;
               return Text.Refine_Symbol
                 (S, C, R, Size, P.R_Template, P.R_Pixels, Available (Natural (ID)), Width, Height, RDX, RDY);
            end;
         else
            declare
               Result : constant Support.Bitmap := Support.New_Bitmap (S, Width, Height);
               Params : constant Text.Parameters :=
                 (Huffman_Coded     => P.Huffman_Coded,
                  Refine            => True,
                  Instances         => Instances,
                  Log_Strips        => 0,
                  Default_Pixel     => 0,
                  Operator          => Support.Op_Or,
                  Transposed        => False,
                  Reference         => Text.Top_Left,
                  DS_Offset         => 0,
                  R_Template        => P.R_Template,
                  R_Pixels          => P.R_Pixels,
                  Fixed_Codes       => True,
                  Fixed_Code_Length => Code_Length);
            begin
               Text.Decode (S, Params, Available, Aggregate_Tables, No_Codes, C, R, Result);
               return Result;
            end;
         end if;
      end Aggregate;

      --  The height class collective bitmap of 6.5.9 and its symbols.
      procedure Collective (First : Long_Long_Integer; Total_Width : Long_Long_Integer) is
         Size   : constant Long_Long_Integer := Huffman.Decode_Number (S, R, P.BMSIZE);
         Bitmap : Support.Bitmap;
      begin
         Support.Align (R);
         Bitmap := Support.New_Bitmap (S, Total_Width, Class_Height);
         if Size = 0 then
            declare
               Row_Bytes : constant Long_Long_Integer := (Total_Width + 7) / 8;
            begin
               if Row_Bytes * Class_Height > Long_Long_Integer (Support.Remaining (R)) then
                  Support.Fail (S, Errors.Source_Unexpected_EOI, "symbols.uncompressed_size");
               end if;
               for Row in 0 .. Bitmap.Height - 1 loop
                  Support.Poll (S);
                  for K in 1 .. Bitmap.Stride loop
                     Bitmap.Data (Row * Bitmap.Stride + K) := R.Data (R.Next + Row * Bitmap.Stride + K - 1);
                  end loop;
                  if Bitmap.Width mod 8 /= 0 then
                     declare
                        Last : Byte renames Bitmap.Data (Row * Bitmap.Stride + Bitmap.Stride);
                     begin
                        Last := Byte (Interfaces.Unsigned_8 (Last)
                                      and Interfaces.Shift_Left (16#FF#, 8 - Bitmap.Width mod 8));
                     end;
                  end if;
               end loop;
               Support.Skip (S, R, Row_Bytes * Class_Height);
            end;
         else
            if Size < 0 or else Size > Long_Long_Integer (Support.Remaining (R)) then
               Support.Fail (S, Errors.Source_Unexpected_EOI, "symbols.bmsize", Size);
            end if;
            declare
               Sub : Support.Reader := Support.Make_Reader (R.Data, R.Next, R.Next + Natural (Size) - 1);
            begin
               JBIG2_MMR.Decode (S, Sub, Bitmap);
            end;
            Support.Skip (S, R, Size);
         end if;
         declare
            X : Long_Long_Integer := 0;
         begin
            for Index in Natural (First) .. Natural (Decoded) - 1 loop
               declare
                  Width : constant Long_Long_Integer := Long_Long_Integer (Widths (Index).Width);
               begin
                  Available.Replace_Element
                    (Natural (Input_Count) + Index, Support.Extract (S, Bitmap, X, 0, Width, Class_Height));
                  X := X + Width;
               end;
            end loop;
         end;
         Support.Release (S, Bitmap);
      end Collective;

   begin
      if P.New_Symbols < 0 or else P.Exported < 0 or else Total > Long_Long_Integer (Limits.Max_Symbols) then
         Support.Fail (S, Errors.Metadata_Limit_Exceeded, "limit.symbols", Total);
      end if;
      Support.Count_Symbols (S, P.New_Symbols);
      if P.Exported > Total then
         Support.Fail (S, Errors.Segment_Invalid_Length, "symbols.exported_count", P.Exported);
      end if;
      Available.Reserve_Capacity (Ada.Containers.Count_Type (Total));
      for Item of Inputs loop
         Available.Append (Item);
      end loop;
      if P.Ref_Agg then
         if P.Huffman_Coded then
            Aggregate_Tables.FS := Huffman.Standard (S, 6);
            Aggregate_Tables.DS := Huffman.Standard (S, 8);
            Aggregate_Tables.DT := Huffman.Standard (S, 11);
            Aggregate_Tables.RDW := Huffman.Standard (S, 15);
            Aggregate_Tables.RDH := Huffman.Standard (S, 15);
            Aggregate_Tables.RDX := Huffman.Standard (S, 15);
            Aggregate_Tables.RDY := Huffman.Standard (S, 15);
            Aggregate_Tables.RSIZE := Huffman.Standard (S, 1);
         else
            Arith.Set_Symbol_Code_Length (S, C, Code_Length);
         end if;
      end if;
      while Decoded < P.New_Symbols loop
         Classes := Classes + 1;
         if Classes > P.New_Symbols then
            Support.Fail (S, Errors.Entropy_Invalid_Category, "symbols.empty_height_classes");
         end if;
         Class_Height := Class_Height + Number (P.DH, Arith.IADH, "dh");
         if Class_Height < 0 or else Class_Height > Support.Max_Dimension then
            Support.Fail (S, Errors.Entropy_Invalid_Category, "symbols.height", Class_Height);
         end if;
         declare
            Symbol_Width : Long_Long_Integer := 0;
            Total_Width  : Long_Long_Integer := 0;
            First        : constant Long_Long_Integer := Decoded;
         begin
            loop
               declare
                  Delta_Width : Long_Long_Integer;
               begin
                  if P.Huffman_Coded then
                     declare
                        Item : constant Huffman.Value := Huffman.Decode (S, R, P.DW);
                     begin
                        exit when Item.OOB;
                        Delta_Width := Item.Value;
                     end;
                  else
                     declare
                        Item : constant Arith.Integer_Value := Arith.Decode_Integer (S, C, Arith.IADW);
                     begin
                        exit when Item.OOB;
                        Delta_Width := Item.Value;
                     end;
                  end if;
                  if Decoded >= P.New_Symbols then
                     Support.Fail (S, Errors.Entropy_Invalid_Category, "symbols.too_many", Decoded);
                  end if;
                  Support.Poll (S);
                  Symbol_Width := Symbol_Width + Delta_Width;
                  Total_Width := Total_Width + Symbol_Width;
                  if Symbol_Width < 0 or else Symbol_Width > Support.Max_Dimension
                    or else Total_Width > Support.Max_Dimension
                  then
                     Support.Fail (S, Errors.Entropy_Invalid_Category, "symbols.width", Symbol_Width);
                  end if;
                  if P.Huffman_Coded and then not P.Ref_Agg then
                     Widths.Append (Support.Bitmap'(Width => Natural (Symbol_Width), others => <>));
                     Available.Append (Support.Bitmap'(others => <>));
                  elsif P.Ref_Agg then
                     Available.Append (Aggregate (Symbol_Width, Class_Height));
                  else
                     declare
                        Symbol : constant Support.Bitmap :=
                          Support.New_Bitmap (S, Symbol_Width, Class_Height);
                     begin
                        Generic_Region.Decode (S, C, P.Template, False, P.Pixels, Symbol);
                        Available.Append (Symbol);
                     end;
                  end if;
                  Decoded := Decoded + 1;
               end;
            end loop;
            if P.Huffman_Coded and then not P.Ref_Agg then
               Collective (First, Total_Width);
            end if;
         end;
      end loop;
      --  The export flags (6.5.10).
      declare
         Index : Long_Long_Integer := 0;
         Flag  : Boolean := False;
         Runs  : Natural := 0;
         B1    : constant Huffman.Table := (if P.Huffman_Coded then Huffman.Standard (S, 1) else No_Codes);
      begin
         Exported.Clear;
         while Index < Total loop
            Runs := Runs + 1;
            if Long_Long_Integer (Runs) > 2 * Total + 2 then
               Support.Fail (S, Errors.Entropy_Invalid_Category, "symbols.export_runs");
            end if;
            declare
               Run : constant Long_Long_Integer := Number (B1, Arith.IAEX, "exrunlength");
            begin
               if Run < 0 or else Run > Total - Index then
                  Support.Fail (S, Errors.Entropy_Invalid_Category, "symbols.export_run", Run);
               end if;
               if Flag then
                  for K in Natural (Index) .. Natural (Index + Run) - 1 loop
                     Exported.Append (Available (K));
                  end loop;
               end if;
               Index := Index + Run;
               Flag := not Flag;
            end;
         end loop;
         if Long_Long_Integer (Exported.Length) /= P.Exported then
            Support.Fail (S, Errors.Entropy_Invalid_Category, "symbols.export_count",
                          Long_Long_Integer (Exported.Length));
         end if;
      end;
      if not P.Huffman_Coded and then P.Ref_Agg then
         Arith.Finish (S, C);
      end if;
   end Decode;

end Jpeglib.Internal.JBIG2_Symbols;
