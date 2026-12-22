with Ada.Finalization;
with Jpeglib.Internal.JBIG2_Support;
with Jpeglib.Internal.MQ;
with Jpeglib.Streams;

--  The arithmetic decoding state of one JBIG2 segment: the MQ decoder
--  (T.88 Annex E, shared with JPEG 2000) over the segment's coded data, the
--  generic region (GB) and generic refinement region (GR) contexts, and the
--  integer arithmetic decoding procedures of Annex A (IAx and IAID).
package Jpeglib.Internal.JBIG2_Arith is

   package Support renames Jpeglib.Internal.JBIG2_Support;
   package MQ renames Jpeglib.Internal.MQ;

   type Integer_Kind is (IAAI, IADH, IADS, IADT, IADW, IAEX, IAFS, IAIT, IARDH, IARDW, IARDX, IARDY, IARI);

   type Context_Access is access MQ.Context_Array;

   Generic_Contexts    : constant := 65_536;
   Refinement_Contexts : constant := 8_192;

   type Coder is limited private;

   --  Allocates the contexts (all reset) and starts decoding Data (First ..
   --  Last).
   procedure Start
     (S     : in out Support.Session;
      C     : in out Coder;
      Data  : not null Streams.Const_Byte_Array_Access;
      First : Positive;
      Last  : Natural);

   --  Whether Start has allocated the contexts.
   function Is_Started (C : Coder) return Boolean;

   --  Restarts the MQ decoder on new data, keeping every context.
   procedure Restart
     (C     : in out Coder;
      Data  : not null Streams.Const_Byte_Array_Access;
      First : Positive;
      Last  : Natural);

   --  Sizes and resets the IAID contexts for codes of Length bits.
   procedure Set_Symbol_Code_Length (S : in out Support.Session; C : in out Coder; Length : Natural);

   function Symbol_Code_Length (C : Coder) return Natural;

   --  Returns the IAID contexts' working memory to the session. The GB, GR
   --  and integer contexts (about 600 KB) are not counted against
   --  Max_Working_Bytes: a decode holds at most two coders at once.
   procedure Finish (S : in out Support.Session; C : in out Coder);

   --  Decodes one binary decision with a GB or GR context.
   function Decode_Generic (S : in out Support.Session; C : in out Coder; Context : Natural) return Support.Bit
   with Inline;
   function Decode_Refinement (S : in out Support.Session; C : in out Coder; Context : Natural) return Support.Bit
   with Inline;

   type Integer_Value is record
      OOB   : Boolean := False;
      Value : Long_Long_Integer := 0;
   end record;

   --  An integer arithmetic decoding procedure of A.2.
   function Decode_Integer (S : in out Support.Session; C : in out Coder; Kind : Integer_Kind) return Integer_Value;

   --  The IAID decoding procedure of A.3.
   function Decode_Symbol_ID (S : in out Support.Session; C : in out Coder) return Long_Long_Integer;

   --  Copies of the GB and GR contexts, kept by a symbol dictionary whose
   --  "bitmap coding context retained" flag is set (E.3.8).
   type Saved_Contexts is record
      Generic_Part    : Context_Access := null;
      Refinement_Part : Context_Access := null;
   end record;

   procedure Save (S : in out Support.Session; C : Coder; Into : out Saved_Contexts);
   procedure Load (C : in out Coder; From : Saved_Contexts);

   --  Frees saved contexts (the session does not own them).
   procedure Free (Item : in out Saved_Contexts);

private

   type Coder is new Ada.Finalization.Limited_Controlled with record
      Decoder     : MQ.Decoder;
      GB          : Context_Access := null;
      GR          : Context_Access := null;
      Integers    : Context_Access := null;   --  512 per Integer_Kind
      IAID        : Context_Access := null;
      Code_Length : Natural := 0;
   end record;

   overriding procedure Finalize (C : in out Coder);

end Jpeglib.Internal.JBIG2_Arith;
