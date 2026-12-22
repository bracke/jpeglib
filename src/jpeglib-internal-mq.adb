package body Jpeglib.Internal.MQ is

   use type Interfaces.Unsigned_32;

   type Qe_Row is record
      Qe     : Interfaces.Unsigned_32;
      NMPS   : State_Index;
      NLPS   : State_Index;
      Switch : Boolean;
   end record;

   --  ISO/IEC 15444-1 Table C.2, ITU-T T.88 Table E.1.
   Table : constant array (State_Index) of Qe_Row :=
     [(16#5601#, 1, 1, True), (16#3401#, 2, 6, False), (16#1801#, 3, 9, False), (16#0AC1#, 4, 12, False),
      (16#0521#, 5, 29, False), (16#0221#, 38, 33, False), (16#5601#, 7, 6, True), (16#5401#, 8, 14, False),
      (16#4801#, 9, 14, False), (16#3801#, 10, 14, False), (16#3001#, 11, 17, False), (16#2401#, 12, 18, False),
      (16#1C01#, 13, 20, False), (16#1601#, 29, 21, False), (16#5601#, 15, 14, True), (16#5401#, 16, 14, False),
      (16#5101#, 17, 15, False), (16#4801#, 18, 16, False), (16#3801#, 19, 17, False), (16#3401#, 20, 18, False),
      (16#3001#, 21, 19, False), (16#2801#, 22, 19, False), (16#2401#, 23, 20, False), (16#2201#, 24, 21, False),
      (16#1C01#, 25, 22, False), (16#1801#, 26, 23, False), (16#1601#, 27, 24, False), (16#1401#, 28, 25, False),
      (16#1201#, 29, 26, False), (16#1101#, 30, 27, False), (16#0AC1#, 31, 28, False), (16#09C1#, 32, 29, False),
      (16#08A1#, 33, 30, False), (16#0521#, 34, 31, False), (16#0441#, 35, 32, False), (16#02A1#, 36, 33, False),
      (16#0221#, 37, 34, False), (16#0141#, 38, 35, False), (16#0111#, 39, 36, False), (16#0085#, 40, 37, False),
      (16#0049#, 41, 38, False), (16#0025#, 42, 39, False), (16#0015#, 43, 40, False), (16#0009#, 44, 41, False),
      (16#0005#, 45, 42, False), (16#0001#, 45, 43, False), (16#5601#, 46, 46, False)];

   procedure Reset (Contexts : in out Context_Array; Index : State_Index := 0) is
   begin
      for Item of Contexts loop
         Item := (Index => Index, MPS => 0);
      end loop;
   end Reset;

   --  The byte at Position, or 0xFF past the end.
   function Byte_At (Object : Decoder; Position : Positive) return Interfaces.Unsigned_32 is
     (if Position <= Object.Last then Interfaces.Unsigned_32 (Object.Data (Position)) else 16#FF#);

   --  BYTEIN (T.88 Figure E.19).
   procedure Byte_In (Object : in out Decoder) is
   begin
      if Byte_At (Object, Object.Next) = 16#FF# then
         if Object.Next = Positive'Last or else Byte_At (Object, Object.Next + 1) > 16#8F# then
            Object.C := Object.C + 16#FF00#;   --  a marker or the end: feed 1-bits, stay
            Object.CT := 8;
         else
            Object.Next := Object.Next + 1;
            Object.C := Object.C + Interfaces.Shift_Left (Byte_At (Object, Object.Next), 9);
            Object.CT := 7;
         end if;
      else
         if Object.Next <= Object.Last then
            Object.Next := Object.Next + 1;
         end if;
         Object.C := Object.C + Interfaces.Shift_Left (Byte_At (Object, Object.Next), 8);
         Object.CT := 8;
      end if;
   end Byte_In;

   procedure Initialize
     (Object : out Decoder;
      Data   : not null Streams.Const_Byte_Array_Access;
      First  : Positive;
      Last   : Natural) is
   begin
      Object.Data := Data;
      Object.Next := First;
      Object.Last := Natural'Min (Last, Data'Last);
      Object.C := Interfaces.Shift_Left (Byte_At (Object, First), 16);
      Object.CT := 0;
      Byte_In (Object);
      Object.C := Interfaces.Shift_Left (Object.C, 7);
      Object.CT := Object.CT - 7;
      Object.A := 16#8000#;
   end Initialize;

   procedure Renormalize (Object : in out Decoder) is
   begin
      loop
         if Object.CT = 0 then
            Byte_In (Object);
         end if;
         Object.A := Interfaces.Shift_Left (Object.A, 1);
         Object.C := Interfaces.Shift_Left (Object.C, 1);
         Object.CT := Object.CT - 1;
         exit when (Object.A and 16#8000#) /= 0;
      end loop;
   end Renormalize;

   --  DECODE (T.88 Figure E.15): the LPS sub-interval is the lower one.
   procedure Decode (Object : in out Decoder; Item : in out Context; Bit : out Natural) is
      Row : constant Qe_Row := Table (Item.Index);
   begin
      Object.A := Object.A - Row.Qe;
      if Interfaces.Shift_Right (Object.C, 16) < Row.Qe then
         --  LPS_EXCHANGE
         if Object.A < Row.Qe then
            Bit := Item.MPS;
            Item.Index := Row.NMPS;
         else
            Bit := 1 - Item.MPS;
            if Row.Switch then
               Item.MPS := 1 - Item.MPS;
            end if;
            Item.Index := Row.NLPS;
         end if;
         Object.A := Row.Qe;
      else
         Object.C := Object.C - Interfaces.Shift_Left (Row.Qe, 16);
         if (Object.A and 16#8000#) /= 0 then
            Bit := Item.MPS;
            return;
         end if;
         --  MPS_EXCHANGE
         if Object.A < Row.Qe then
            Bit := 1 - Item.MPS;
            if Row.Switch then
               Item.MPS := 1 - Item.MPS;
            end if;
            Item.Index := Row.NLPS;
         else
            Bit := Item.MPS;
            Item.Index := Row.NMPS;
         end if;
      end if;
      Renormalize (Object);
   end Decode;

   function Position (Object : Decoder) return Natural is (Object.Next);

end Jpeglib.Internal.MQ;
