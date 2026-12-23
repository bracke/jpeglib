package body Jpeglib.Internal.J2K is

   procedure Fail (S : in out Session; Code : Errors.Error_Code; Offset : Int64 := 0; Detail : Int64 := 0) is
      Context : Errors.Diagnostic_Context;
   begin
      if S.Error.Code = Errors.No_Error then
         Context.Source := Source_Offset (Int64'Max (Offset, 0));
         Context.Detail := Long_Long_Integer (Detail);
         S.Error := Errors.Make (Code, Context);
      end if;
      raise Decode_Failure;
   end Fail;

   procedure Poll (S : in out Session) is
   begin
      if S.Cancelled then
         Fail (S, Errors.Operation_Cancelled);
      elsif S.Opts.Continue /= null and then not S.Opts.Continue.all then
         S.Cancelled := True;
         Fail (S, Errors.Operation_Cancelled);
      end if;
   end Poll;

   procedure Advance (S : in out Session; Bytes : Int64) is
   begin
      S.Pending := S.Pending + Int64'Max (Bytes, 0);
      while S.Pending >= Poll_Bytes loop
         S.Pending := S.Pending - Poll_Bytes;
         Poll (S);
      end loop;
   end Advance;

   procedure Reserve (S : in out Session; Bytes : Int64) is
      Limit : constant Int64 := Int64 (S.Opts.Max_Working_Bytes);
   begin
      if Bytes < 0 or else Bytes > Limit or else S.Working > Limit - Bytes then
         Fail (S, Errors.Output_Limit_Exceeded, Detail => Bytes);
      end if;
      S.Working := S.Working + Bytes;
      S.Peak := Int64'Max (S.Peak, S.Working);
   end Reserve;

   procedure Release (S : in out Session; Bytes : Int64) is
   begin
      S.Working := Int64'Max (0, S.Working - Bytes);
   end Release;

   function Add (S : in out Session; Left, Right : Int64) return Int64 is
   begin
      if (Right > 0 and then Left > Int64'Last - Right) or else (Right < 0 and then Left < Int64'First - Right) then
         Fail (S, Errors.Integer_Overflow);
      end if;
      return Left + Right;
   end Add;

   function Mul (S : in out Session; Left, Right : Int64) return Int64 is
   begin
      if Left < 0 or else Right < 0 then
         Fail (S, Errors.Integer_Overflow);
      elsif Left /= 0 and then Right > Int64'Last / Left then
         Fail (S, Errors.Integer_Overflow);
      end if;
      return Left * Right;
   end Mul;

   function Floor_Div (A, B : Int64) return Int64 is
      Q : constant Int64 := A / B;
   begin
      return (if A rem B < 0 then Q - 1 else Q);
   end Floor_Div;

   function Ceil_Div (A, B : Int64) return Int64 is
      Q : constant Int64 := A / B;
   begin
      return (if A rem B > 0 then Q + 1 else Q);
   end Ceil_Div;

   function Pow2 (N : Natural) return Int64 is (Int64 (2) ** N);

   function U8 (S : in out Session; Data : Streams.Byte_Array; Pos : Int64; Last : Int64) return Int64 is
   begin
      if Pos > Last or else Pos < Int64 (Data'First) or else Pos > Int64 (Data'Last) then
         Fail (S, Errors.Source_Unexpected_EOI, Pos);
      end if;
      return Int64 (Data (Positive (Pos)));
   end U8;

   function U16 (S : in out Session; Data : Streams.Byte_Array; Pos : Int64; Last : Int64) return Int64 is
      High : constant Int64 := U8 (S, Data, Pos, Last);
   begin
      return High * 256 + U8 (S, Data, Pos + 1, Last);
   end U16;

   function U32 (S : in out Session; Data : Streams.Byte_Array; Pos : Int64; Last : Int64) return Int64 is
      High : constant Int64 := U16 (S, Data, Pos, Last);
   begin
      return High * 65_536 + U16 (S, Data, Pos + 2, Last);
   end U32;

end Jpeglib.Internal.J2K;
