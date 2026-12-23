with Ada.Unchecked_Deallocation;
with Jpeglib.Errors;

package body Jpeglib.Internal.JBIG2_Arith is

   procedure Release is new Ada.Unchecked_Deallocation (MQ.Context_Array, Context_Access);

   Context_Bytes : constant := 8;

   procedure Start
     (S     : in out Support.Session;
      C     : in out Coder;
      Data  : not null Streams.Const_Byte_Array_Access;
      First : Positive;
      Last  : Natural) is
   begin
      if C.GB = null then
         C.GB := new MQ.Context_Array (0 .. Generic_Contexts - 1);
         C.GR := new MQ.Context_Array (0 .. Refinement_Contexts - 1);
         C.Integers := new MQ.Context_Array (0 .. 13 * 512 - 1);
      end if;
      MQ.Reset (C.GB.all);
      MQ.Reset (C.GR.all);
      MQ.Reset (C.Integers.all);
      MQ.Initialize (C.Decoder, Data, First, Last);
   end Start;

   function Is_Started (C : Coder) return Boolean is (C.GB /= null);

   procedure Restart
     (C     : in out Coder;
      Data  : not null Streams.Const_Byte_Array_Access;
      First : Positive;
      Last  : Natural) is
   begin
      MQ.Initialize (C.Decoder, Data, First, Last);
   end Restart;

   procedure Set_Symbol_Code_Length (S : in out Support.Session; C : in out Coder; Length : Natural) is
   begin
      if Length > 30 then
         Support.Fail (S, Errors.Metadata_Limit_Exceeded, "limit.symbol_code_length", Long_Long_Integer (Length));
      end if;
      if C.IAID /= null then
         Support.Unreserve (S, Long_Long_Integer (C.IAID'Length) * Context_Bytes);
         Release (C.IAID);
      end if;
      Support.Reserve (S, Long_Long_Integer (2 ** Length) * Context_Bytes);
      C.IAID := new MQ.Context_Array (0 .. 2 ** Length - 1);
      MQ.Reset (C.IAID.all);
      C.Code_Length := Length;
   end Set_Symbol_Code_Length;

   function Symbol_Code_Length (C : Coder) return Natural is (C.Code_Length);

   procedure Finish (S : in out Support.Session; C : in out Coder) is
   begin
      if C.IAID /= null then
         Support.Unreserve (S, Long_Long_Integer (C.IAID'Length) * Context_Bytes);
         Release (C.IAID);
      end if;
      C.Code_Length := 0;
   end Finish;

   function Decode_Generic (S : in out Support.Session; C : in out Coder; Context : Natural) return Support.Bit is
      Bit : Natural;
   begin
      Support.Tick (S);
      MQ.Decode (C.Decoder, C.GB (Context), Bit);
      return Bit;
   end Decode_Generic;

   function Decode_Refinement (S : in out Support.Session; C : in out Coder; Context : Natural) return Support.Bit is
      Bit : Natural;
   begin
      Support.Tick (S);
      MQ.Decode (C.Decoder, C.GR (Context), Bit);
      return Bit;
   end Decode_Refinement;

   function Decode_Integer (S : in out Support.Session; C : in out Coder; Kind : Integer_Kind) return Integer_Value is
      Base : constant Natural := Integer_Kind'Pos (Kind) * 512;
      Prev : Natural := 1;

      function Next_Bit return Natural is
         Bit : Natural;
      begin
         Support.Tick (S);
         MQ.Decode (C.Decoder, C.Integers (Base + Prev), Bit);
         if Prev < 256 then
            Prev := Prev * 2 + Bit;
         else
            Prev := ((Prev * 2 + Bit) mod 256) + 256;  --  ((PREV << 1) | D) & 511) | 256
         end if;
         return Bit;
      end Next_Bit;

      function Next_Bits (Count : Natural) return Long_Long_Integer is
         Value : Long_Long_Integer := 0;
      begin
         for K in 1 .. Count loop
            Value := Value * 2 + Long_Long_Integer (Next_Bit);
         end loop;
         return Value;
      end Next_Bits;

      Sign  : constant Natural := Next_Bit;
      Value : Long_Long_Integer;
   begin
      if Next_Bit = 0 then
         Value := Next_Bits (2);
      elsif Next_Bit = 0 then
         Value := Next_Bits (4) + 4;
      elsif Next_Bit = 0 then
         Value := Next_Bits (6) + 20;
      elsif Next_Bit = 0 then
         Value := Next_Bits (8) + 84;
      elsif Next_Bit = 0 then
         Value := Next_Bits (12) + 340;
      else
         Value := Next_Bits (32) + 4436;
      end if;
      if Sign = 0 then
         return (OOB => False, Value => Value);
      elsif Value = 0 then
         return (OOB => True, Value => 0);
      else
         return (OOB => False, Value => -Value);
      end if;
   end Decode_Integer;

   function Decode_Symbol_ID (S : in out Support.Session; C : in out Coder) return Long_Long_Integer is
      Prev : Natural := 1;
      Bit  : Natural;
   begin
      for K in 1 .. C.Code_Length loop
         Support.Tick (S);
         MQ.Decode (C.Decoder, C.IAID (Prev), Bit);
         Prev := Prev * 2 + Bit;
      end loop;
      return Long_Long_Integer (Prev) - 2 ** C.Code_Length;
   end Decode_Symbol_ID;

   procedure Save (S : in out Support.Session; C : Coder; Into : out Saved_Contexts) is
   begin
      Support.Reserve (S, (Generic_Contexts + Refinement_Contexts) * Context_Bytes);
      Into.Generic_Part := new MQ.Context_Array'(C.GB.all);
      Into.Refinement_Part := new MQ.Context_Array'(C.GR.all);
   end Save;

   procedure Load (C : in out Coder; From : Saved_Contexts) is
   begin
      C.GB.all := From.Generic_Part.all;
      C.GR.all := From.Refinement_Part.all;
   end Load;

   procedure Free (S : in out Support.Session; Item : in out Saved_Contexts) is
   begin
      if Item.Generic_Part /= null then
         Release (Item.Generic_Part);
         Support.Unreserve (S, Generic_Contexts * Context_Bytes);
      end if;
      if Item.Refinement_Part /= null then
         Release (Item.Refinement_Part);
         Support.Unreserve (S, Refinement_Contexts * Context_Bytes);
      end if;
   end Free;

   overriding procedure Finalize (C : in out Coder) is
   begin
      if C.GB /= null then
         Release (C.GB);
      end if;
      if C.GR /= null then
         Release (C.GR);
      end if;
      if C.Integers /= null then
         Release (C.Integers);
      end if;
      if C.IAID /= null then
         Release (C.IAID);
      end if;
   end Finalize;

end Jpeglib.Internal.JBIG2_Arith;
