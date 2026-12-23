with Ada.Finalization;
with Jpeglib.Internal.JBIG2_Support;
with Jpeglib.Internal.MQ;
with Jpeglib.Streams;

package Jpeglib.Internal.JBIG2_Arith is
   --  The arithmetic decoding state of one JBIG2 segment: the MQ decoder
   --  (T.88 Annex E, shared with JPEG 2000) over the segment's coded data, the
   --  generic region (GB) and generic refinement region (GR) contexts, and the
   --  integer arithmetic decoding procedures of Annex A (IAx and IAID).

   --  The shared JBIG2 session, bitmap and reader primitives.
   package Support renames Jpeglib.Internal.JBIG2_Support;
   --  The MQ arithmetic decoder.
   package MQ renames Jpeglib.Internal.MQ;

   --  The integer arithmetic decoding procedures of T.88 A.2, each with its
   --  own 512 contexts.
   --  @enum IAAI Number of symbol instances in an aggregation.
   --  @enum IADH Difference in height class (symbol dictionary).
   --  @enum IADS Difference in S coordinate (text region).
   --  @enum IADT Difference in strip T coordinate (text region).
   --  @enum IADW Difference in symbol width (symbol dictionary).
   --  @enum IAEX Export flag runs (symbol dictionary).
   --  @enum IAFS First S coordinate of a strip (text region).
   --  @enum IAIT T coordinate within a strip (text region).
   --  @enum IARDH Refinement delta height.
   --  @enum IARDW Refinement delta width.
   --  @enum IARDX Refinement X offset.
   --  @enum IARDY Refinement Y offset.
   --  @enum IARI Refinement flag of a symbol instance (text region).
   type Integer_Kind is (IAAI, IADH, IADS, IADT, IADW, IAEX, IAFS, IAIT, IARDH, IARDW, IARDX, IARDY, IARI);

   --  Heap storage of MQ contexts.
   type Context_Access is access MQ.Context_Array;

   --  The number of GB contexts (16-bit context numbers).
   Generic_Contexts    : constant := 65_536;
   --  The number of GR contexts (13-bit context numbers).
   Refinement_Contexts : constant := 8_192;

   --  The decoder and its contexts; the contexts are freed when it is finalized.
   type Coder is limited private;

   --  Allocates the contexts (all reset) and starts decoding Data (First ..
   --  Last).
   --  @param S The session (not charged for the GB, GR and integer contexts).
   --  @param C The coder; contexts allocated by an earlier Start are reused and
   --  reset.
   --  @param Data The coded data, which must stay valid while C decodes it.
   --  @param First The index of the first coded byte.
   --  @param Last The index of the last coded byte.
   procedure Start
     (S     : in out Support.Session;
      C     : in out Coder;
      Data  : not null Streams.Const_Byte_Array_Access;
      First : Positive;
      Last  : Natural);

   --  Whether Start has allocated the contexts.
   --  @param C The coder.
   --  @return True after the first Start.
   function Is_Started (C : Coder) return Boolean;

   --  Restarts the MQ decoder on new data, keeping every context.
   --  @param C A started coder.
   --  @param Data The coded data, which must stay valid while C decodes it.
   --  @param First The index of the first coded byte.
   --  @param Last The index of the last coded byte.
   procedure Restart
     (C     : in out Coder;
      Data  : not null Streams.Const_Byte_Array_Access;
      First : Positive;
      Last  : Natural);

   --  Sizes and resets the IAID contexts for codes of Length bits.
   --  @param S The session; the 2 ** Length contexts are reserved against
   --  Max_Working_Bytes, and a Length above 30 fails with Metadata_Limit_Exceeded.
   --  @param C The coder; its previous IAID contexts are released.
   --  @param Length The symbol code length (SBSYMCODELEN).
   procedure Set_Symbol_Code_Length (S : in out Support.Session; C : in out Coder; Length : Natural);

   --  The symbol code length Set_Symbol_Code_Length set.
   --  @param C The coder.
   --  @return The length in bits; 0 initially and after Finish.
   function Symbol_Code_Length (C : Coder) return Natural;

   --  Returns the IAID contexts' working memory to the session. The GB, GR
   --  and integer contexts (about 600 KB) are not counted against
   --  Max_Working_Bytes: a decode holds at most two coders at once.
   --  @param S The session.
   --  @param C The coder; its IAID contexts are freed and its code length set to 0.
   procedure Finish (S : in out Support.Session; C : in out Coder);

   --  Decodes one binary decision with a GB context.
   --  @param S The session, ticked once.
   --  @param C A started coder.
   --  @param Context The context number, 0 .. Generic_Contexts - 1.
   --  @return The decoded pixel.
   function Decode_Generic (S : in out Support.Session; C : in out Coder; Context : Natural) return Support.Bit
   with Inline;
   --  Decodes one binary decision with a GR context.
   --  @param S The session, ticked once.
   --  @param C A started coder.
   --  @param Context The context number, 0 .. Refinement_Contexts - 1.
   --  @return The decoded pixel.
   function Decode_Refinement (S : in out Support.Session; C : in out Coder; Context : Natural) return Support.Bit
   with Inline;

   --  A decoded integer, or out-of-band.
   --  @field OOB Whether the out-of-band value was decoded.
   --  @field Value The integer; 0 when OOB.
   type Integer_Value is record
      OOB   : Boolean := False;
      Value : Long_Long_Integer := 0;
   end record;

   --  An integer arithmetic decoding procedure of A.2.
   --  @param S The session, ticked once per decision.
   --  @param C A started coder.
   --  @param Kind The procedure, which selects its contexts.
   --  @return The integer or OOB.
   function Decode_Integer (S : in out Support.Session; C : in out Coder; Kind : Integer_Kind) return Integer_Value;

   --  The IAID decoding procedure of A.3.
   --  @param S The session, ticked once per decision.
   --  @param C A started coder with Set_Symbol_Code_Length called.
   --  @return The symbol ID, 0 .. 2 ** Symbol_Code_Length - 1.
   function Decode_Symbol_ID (S : in out Support.Session; C : in out Coder) return Long_Long_Integer;

   --  Copies of the GB and GR contexts, kept by a symbol dictionary whose
   --  "bitmap coding context retained" flag is set (E.3.8).
   --  @field Generic_Part The GB contexts; null when none were saved.
   --  @field Refinement_Part The GR contexts; null when none were saved.
   type Saved_Contexts is record
      Generic_Part    : Context_Access := null;
      Refinement_Part : Context_Access := null;
   end record;

   --  Copies C's GB and GR contexts.
   --  @param S The session; the copies are reserved against Max_Working_Bytes.
   --  @param C A started coder.
   --  @param Into The new copies, owned by the caller (see Free).
   procedure Save (S : in out Support.Session; C : Coder; Into : out Saved_Contexts);
   --  Replaces C's GB and GR contexts with saved copies.
   --  @param C A started coder.
   --  @param From Contexts from Save.
   procedure Load (C : in out Coder; From : Saved_Contexts);

   --  Frees saved contexts (the session does not own them) and returns the working memory Save reserved.
   --  @param S The session the contexts were saved in.
   --  @param Item The contexts; both parts become null.
   procedure Free (S : in out Support.Session; Item : in out Saved_Contexts);

private

   --  The decoder and its contexts.
   --  @field Decoder The MQ decoder.
   --  @field GB The generic region contexts.
   --  @field GR The generic refinement region contexts.
   --  @field Integers The integer decoding contexts, 512 per Integer_Kind.
   --  @field IAID The IAID contexts, 2 ** Code_Length of them.
   --  @field Code_Length The symbol code length.
   type Coder is new Ada.Finalization.Limited_Controlled with record
      Decoder     : MQ.Decoder;
      GB          : Context_Access := null;
      GR          : Context_Access := null;
      Integers    : Context_Access := null;   --  512 per Integer_Kind
      IAID        : Context_Access := null;
      Code_Length : Natural := 0;
   end record;

   --  Frees every context C holds.
   --  @param C The coder.
   overriding procedure Finalize (C : in out Coder);

end Jpeglib.Internal.JBIG2_Arith;
