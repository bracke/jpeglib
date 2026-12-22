with Jpeglib.Errors;

package body Jpeglib.Internal.JBIG2_Text is

   --  Coordinates beyond this are garbage, whatever the region size.
   Coordinate_Limit : constant Long_Long_Integer := 2 ** 40;

   function Refine_Symbol
     (S         : in out Support.Session;
      C         : in out Arith.Coder;
      R         : in out Support.Reader;
      Size      : Long_Long_Integer;
      Template  : Generic_Region.Refinement_Template;
      Pixels    : Generic_Region.AT_Pixels;
      Reference : Support.Bitmap;
      Width     : Long_Long_Integer;
      Height    : Long_Long_Integer;
      DX        : Long_Long_Integer;
      DY        : Long_Long_Integer) return Support.Bitmap
   is
      Result : Support.Bitmap;
   begin
      if Width < 0 or else Height < 0 then
         Support.Fail (S, Errors.Entropy_Invalid_Category, "refinement.negative_size", Width);
      end if;
      if Size >= 0 then
         Support.Align (R);
         if Size > Long_Long_Integer (Support.Remaining (R)) then
            Support.Fail (S, Errors.Source_Unexpected_EOI, "refinement.size", Size);
         end if;
         if Arith.Is_Started (C) then
            Arith.Restart (C, R.Data, R.Next, R.Next + Natural (Size) - 1);
         else
            Arith.Start (S, C, R.Data, R.Next, R.Next + Natural (Size) - 1);
         end if;
      end if;
      Result := Support.New_Bitmap (S, Width, Height);
      Generic_Region.Refine (S, C, Template, Reference, DX, DY, False, Pixels, Result);
      if Size >= 0 then
         Support.Skip (S, R, Size);
      end if;
      return Result;
   end Refine_Symbol;

   procedure Decode
     (S       : in out Support.Session;
      P       : Parameters;
      Symbols : Support.Bitmap_Vectors.Vector;
      Tables  : Table_Set;
      Codes   : Huffman.Table;
      C       : in out Arith.Coder;
      R       : in out Support.Reader;
      Result  : Support.Bitmap)
   is
      Strips     : constant Long_Long_Integer := 2 ** P.Log_Strips;
      Symbol_Count : constant Long_Long_Integer := Long_Long_Integer (Symbols.Length);

      --  A value that must not be OOB, from the table or the IAx procedure.
      function Number (Table : Huffman.Table; Kind : Arith.Integer_Kind; What : String) return Long_Long_Integer is
      begin
         if P.Huffman_Coded then
            return Huffman.Decode_Number (S, R, Table);
         else
            declare
               Item : constant Arith.Integer_Value := Arith.Decode_Integer (S, C, Kind);
            begin
               if Item.OOB then
                  Support.Fail (S, Errors.Entropy_Invalid_Category, "text." & What & "_oob");
               end if;
               return Item.Value;
            end;
         end if;
      end Number;

      procedure Check_Coordinate (Value : Long_Long_Integer) is
      begin
         if abs Value > Coordinate_Limit then
            Support.Fail (S, Errors.Entropy_Invalid_Category, "text.coordinate", Value);
         end if;
      end Check_Coordinate;

      Strip_T   : Long_Long_Integer;
      First_S   : Long_Long_Integer := 0;
      Placed    : Long_Long_Integer := 0;
   begin
      if P.Instances > Long_Long_Integer (Support.Options_Of (S).Max_Symbol_Instances) then
         Support.Fail (S, Errors.Metadata_Limit_Exceeded, "limit.symbol_instances", P.Instances);
      end if;
      Strip_T := -(Number (Tables.DT, Arith.IADT, "dt") * Strips);
      Check_Coordinate (Strip_T);
      while Placed < P.Instances loop
         Strip_T := Strip_T + Number (Tables.DT, Arith.IADT, "dt") * Strips;
         Check_Coordinate (Strip_T);
         declare
            Current_S : Long_Long_Integer := 0;
            First     : Boolean := True;
         begin
            loop
               if First then
                  First_S := First_S + Number (Tables.FS, Arith.IAFS, "fs");
                  Check_Coordinate (First_S);
                  Current_S := First_S;
                  First := False;
               else
                  declare
                     Delta_S : Long_Long_Integer;
                  begin
                     if P.Huffman_Coded then
                        declare
                           Item : constant Huffman.Value := Huffman.Decode (S, R, Tables.DS);
                        begin
                           exit when Item.OOB;
                           Delta_S := Item.Value;
                        end;
                     else
                        declare
                           Item : constant Arith.Integer_Value := Arith.Decode_Integer (S, C, Arith.IADS);
                        begin
                           exit when Item.OOB;
                           Delta_S := Item.Value;
                        end;
                     end if;
                     Current_S := Current_S + Delta_S + Long_Long_Integer (P.DS_Offset);
                     Check_Coordinate (Current_S);
                  end;
               end if;
               if Placed >= P.Instances then
                  Support.Fail (S, Errors.Entropy_Invalid_Category, "text.too_many_instances", Placed);
               end if;
               Support.Poll (S);
               declare
                  Current_T : Long_Long_Integer := 0;
                  ID        : Long_Long_Integer;
                  Refined   : Boolean := False;
                  Instance  : Support.Bitmap;
                  T_I, S_I  : Long_Long_Integer;
                  X, Y      : Long_Long_Integer;
                  W, H      : Long_Long_Integer;
               begin
                  if Strips > 1 then
                     if P.Huffman_Coded then
                        Current_T := Support.Read_Bits (S, R, P.Log_Strips);
                     else
                        Current_T := Number (Tables.DT, Arith.IAIT, "it");
                     end if;
                  end if;
                  T_I := Strip_T + Current_T;
                  Check_Coordinate (T_I);
                  if P.Huffman_Coded then
                     if P.Fixed_Codes then
                        ID := Support.Read_Bits (S, R, P.Fixed_Code_Length);
                     else
                        ID := Huffman.Decode_Number (S, R, Codes);
                     end if;
                  else
                     ID := Arith.Decode_Symbol_ID (S, C);
                  end if;
                  if ID < 0 or else ID >= Symbol_Count then
                     Support.Fail (S, Errors.Entropy_Invalid_Category, "text.symbol_id", ID);
                  end if;
                  if P.Refine then
                     if P.Huffman_Coded then
                        Refined := Support.Read_Bits (S, R, 1) = 1;
                     else
                        declare
                           RI : constant Long_Long_Integer := Number (Tables.DT, Arith.IARI, "ri");
                        begin
                           if RI not in 0 .. 1 then
                              Support.Fail (S, Errors.Entropy_Invalid_Category, "text.ri", RI);
                           end if;
                           Refined := RI = 1;
                        end;
                     end if;
                  end if;
                  if Refined then
                     declare
                        Base : constant Support.Bitmap := Symbols (Natural (ID));
                        RDW  : constant Long_Long_Integer := Number (Tables.RDW, Arith.IARDW, "rdw");
                        RDH  : constant Long_Long_Integer := Number (Tables.RDH, Arith.IARDH, "rdh");
                        RDX  : constant Long_Long_Integer := Number (Tables.RDX, Arith.IARDX, "rdx");
                        RDY  : constant Long_Long_Integer := Number (Tables.RDY, Arith.IARDY, "rdy");
                        Size : Long_Long_Integer := -1;
                     begin
                        if P.Huffman_Coded then
                           Size := Huffman.Decode_Number (S, R, Tables.RSIZE);
                           if Size < 0 then
                              --  A user RSIZE table may hold negative values.
                              Support.Fail (S, Errors.Entropy_Invalid_Category, "refinement.negative_rsize", Size);
                           end if;
                        end if;
                        Instance := Refine_Symbol
                          (S, C, R, Size, P.R_Template, P.R_Pixels, Base,
                           Long_Long_Integer (Base.Width) + RDW, Long_Long_Integer (Base.Height) + RDH,
                           Half (RDW) + RDX, Half (RDH) + RDY);
                     end;
                  else
                     Instance := Symbols (Natural (ID));
                  end if;
                  W := Long_Long_Integer (Instance.Width);
                  H := Long_Long_Integer (Instance.Height);
                  --  Step 3 c) vi): move to the reference corner.
                  if not P.Transposed and then P.Reference in Top_Right | Bottom_Right then
                     Current_S := Current_S + W - 1;
                  elsif P.Transposed and then P.Reference in Bottom_Left | Bottom_Right then
                     Current_S := Current_S + H - 1;
                  end if;
                  S_I := Current_S;
                  --  Step 3 c) viii): the top left pixel's place.
                  if P.Transposed then
                     X := T_I;
                     Y := S_I;
                  else
                     X := S_I;
                     Y := T_I;
                  end if;
                  if P.Reference in Top_Right | Bottom_Right then
                     X := X - W + 1;
                  end if;
                  if P.Reference in Bottom_Left | Bottom_Right then
                     Y := Y - H + 1;
                  end if;
                  Support.Compose (S, Result, Instance, X, Y, P.Operator);
                  if Refined then
                     Support.Release (S, Instance);
                  end if;
                  --  Step 3 c) x): move past the symbol.
                  if not P.Transposed and then P.Reference in Top_Left | Bottom_Left then
                     Current_S := Current_S + W - 1;
                  elsif P.Transposed and then P.Reference in Top_Left | Top_Right then
                     Current_S := Current_S + H - 1;
                  end if;
                  Placed := Placed + 1;
               end;
            end loop;
         end;
      end loop;
   end Decode;

end Jpeglib.Internal.JBIG2_Text;
