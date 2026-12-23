with Jpeglib.Decoding;
with Jpeglib.Encoding;
with Jpeglib.Metadata;

package Jpeglib.Internal.Library_Policy is
   --  @summary Policy predicates that model the library's state, metadata, scan and output-span rules
   --  for the proof profile.
   --  @description Expression functions with postconditions, proved by GNATprove under SPARK_Mode (see
   --  docs/proof_profile.md). The encoder's frame and scan header writers (Internal.Writers,
   --  Internal.Encoder_Headers) check Frame_Precision_Is_Legal and Scan_Header_Is_Legal before writing;
   --  the other predicates model rules that the decoder and encoder bodies state again in their own code.

   pragma Preelaborate;
   pragma SPARK_Mode (On);
   use type Metadata.Metadata_Kind;

   --  Whether a decode entry point may run in a decoder state.
   --  @param State The decoder's current state.
   --  @return True only for Initialized and Header_Ready; in particular False for Cancelled, Failed and
   --  Finalized.
   function Decode_Entry_Allowed
     (State : Decoding.Decoder_State) return Boolean is
     (State in Decoding.Initialized | Decoding.Header_Ready)
     with Post =>
       (if State in Decoding.Cancelled | Decoding.Failed | Decoding.Finalized
        then not Decode_Entry_Allowed'Result);

   --  Whether an encode entry point may run in an encoder state.
   --  @param State The encoder's current state.
   --  @return True only for Image_Defined and Accepting_Metadata; in particular False for Cancelled, Failed
   --  and Finalized.
   function Encode_Entry_Allowed
     (State : Encoding.Encoder_State) return Boolean is
     (State in Encoding.Image_Defined | Encoding.Accepting_Metadata)
     with Post =>
       (if State in Encoding.Cancelled | Encoding.Failed | Encoding.Finalized
        then not Encode_Entry_Allowed'Result);

   --  Whether adding a metadata payload keeps the running total within a limit, without overflow.
   --  @param Current Metadata bytes already counted.
   --  @param Payload Bytes of the payload to add.
   --  @param Limit The total byte limit.
   --  @return True when Current <= Limit and Payload <= Limit - Current, which implies
   --  Current + Payload <= Limit.
   function Metadata_Total_Is_Bounded
     (Current : Byte_Count;
      Payload : Byte_Count;
      Limit : Byte_Count) return Boolean is
     (Current <= Limit and then Payload <= Limit - Current)
     with Post =>
       (if Metadata_Total_Is_Bounded'Result then Current + Payload <= Limit);

   --  Whether one metadata segment's payload is within the per-segment limit.
   --  @param Payload Bytes of the segment payload.
   --  @param Segment_Limit The per-segment byte limit.
   --  @return True when Payload <= Segment_Limit.
   function Metadata_Segment_Is_Bounded
     (Payload : Byte_Count;
      Segment_Limit : Byte_Count) return Boolean is
     (Payload <= Segment_Limit);

   --  Whether one more metadata callback is within the callback limit.
   --  @param Current_Callbacks Callbacks already made.
   --  @param Callback_Limit The most callbacks allowed.
   --  @return True when Current_Callbacks < Callback_Limit, so one more call stays within the limit.
   function Metadata_Callback_Is_Bounded
     (Current_Callbacks : Natural;
      Callback_Limit : Natural) return Boolean is
     (Current_Callbacks < Callback_Limit)
     with Post =>
       (if Metadata_Callback_Is_Bounded'Result then Current_Callbacks + 1 <= Callback_Limit);

   --  Whether the decoder keeps a segment's payload in its metadata buffer under a metadata policy: the
   --  proved model of the decoder's payload-retention rule (without its check that a buffer was given).
   --  Summaries are not covered: Parse_Known_Without_Retention and Stream_To_Callback keep summaries of
   --  known kinds but no payload, and Stream_To_Callback passes each payload to the callback instead.
   --  @param Policy The decoder's metadata policy.
   --  @param Kind The segment's kind.
   --  @param Selected The kinds selected for Preserve_Selected; ignored by the other policies.
   --  @return True for Preserve_All_Bounded; for Preserve_Known, True unless Kind is Unknown_APP; for
   --  Preserve_Selected, Selected (Kind); False for Discard_All, Parse_Known_Without_Retention and
   --  Stream_To_Callback.
   function Retains_Metadata
     (Policy : Metadata.Metadata_Policy;
      Kind : Metadata.Metadata_Kind;
      Selected : Metadata.Kind_Set) return Boolean is
     (case Policy is
        when Metadata.Preserve_All_Bounded => True,
        when Metadata.Preserve_Known => Kind /= Metadata.Unknown_APP,
        when Metadata.Preserve_Selected => Selected (Kind),
        when others => False);

   --  Whether a frame's sample precision is legal for its coding process (T.81 B.2.2, Table B.2: P is 8
   --  for baseline, 8 or 12 for the other DCT processes, 2 .. 16 for lossless). The encoder's frame
   --  header writers check it before writing.
   --  @param Mode The frame's coding process.
   --  @param Precision The sample precision P.
   --  @return True for Baseline_DCT with P = 8; for Extended_Sequential_DCT, Progressive_DCT,
   --  Differential_Sequential_DCT and Differential_Progressive_DCT with P = 8 or 12; for Lossless and
   --  Differential_Lossless with any P of the type (2 .. 16, T.81 Table B.2); False for Unsupported_Frame.
   function Frame_Precision_Is_Legal
     (Mode : Frame_Mode;
      Precision : Sample_Precision) return Boolean is
     (case Mode is
        when Baseline_DCT => Precision = 8,
        when Extended_Sequential_DCT | Progressive_DCT | Differential_Sequential_DCT
           | Differential_Progressive_DCT =>
          Precision = 8 or else Precision = 12,
        when Lossless | Differential_Lossless => True,
        when Unsupported_Frame => False)
     with Post =>
       (if Frame_Precision_Is_Legal'Result and then Mode /= Lossless and then Mode /= Differential_Lossless
        then Precision = 8 or else Precision = 12);

   --  Whether a scan header's parameters are legal for a frame (T.81 B.2.3 and Table B.3, G.1.1.1,
   --  H.1.1 and Table H.1). This is the single statement of the scan rules the encoder's scan header
   --  writers apply before writing.
   --  @param Mode The frame's coding process.
   --  @param Precision The frame's sample precision P; it bounds a lossless point transform.
   --  @param Component_Total Components in the frame (Nf).
   --  @param Scan_Components Components in the scan (Ns).
   --  @param Spectral_Start Ss: start of spectral selection, or the predictor for lossless.
   --  @param Spectral_End Se: end of spectral selection.
   --  @param Successive_High Ah: previous successive approximation bit position.
   --  @param Successive_Low Al: successive approximation bit position, or the point transform for lossless.
   --  @return False unless 1 <= Ns <= 4 and Ns <= Nf (B.2.3), and otherwise: for Baseline_DCT,
   --  Extended_Sequential_DCT and Differential_Sequential_DCT, True only when Ss = 0, Se = 63, Ah = 0 and
   --  Al = 0 (Table B.3); for Progressive_DCT and Differential_Progressive_DCT, True when the scan is a DC
   --  scan (Ss = Se = 0) or a one-component AC scan (1 <= Ss <= Se <= 63, Ns = 1; G.1.1.1.1), and Ah is 0
   --  (a first scan) or Al + 1 (a refinement scan; G.1.1.1.2), and Ah and Al are at most 13 (Table B.3); for
   --  Lossless, True when Ss (the predictor) is in 1 .. 7, and for Differential_Lossless when Ss is 0 (Table B.3
   --  note b; J.1.3.2: "The prediction selection parameter in the scan header shall be set to zero"), Se = 0,
   --  Ah = 0 and Al (the point transform Pt, A.4) is below P, so that every sample keeps a bit; False for
   --  Unsupported_Frame.
   function Scan_Header_Is_Legal
     (Mode : Frame_Mode;
      Precision : Sample_Precision;
      Component_Total : Component_Count;
      Scan_Components : Component_Count;
      Spectral_Start : Spectral_Selection_Index;
      Spectral_End : Spectral_Selection_Index;
      Successive_High : Successive_Approximation_Value;
      Successive_Low : Successive_Approximation_Value) return Boolean is
     (Scan_Components <= 4
      and then Scan_Components <= Component_Total
      and then
        (case Mode is
           when Baseline_DCT | Extended_Sequential_DCT | Differential_Sequential_DCT =>
             Spectral_Start = 0
             and then Spectral_End = 63
             and then Successive_High = 0
             and then Successive_Low = 0,
           when Progressive_DCT | Differential_Progressive_DCT =>
             ((Spectral_Start = 0 and then Spectral_End = 0)
              or else (Spectral_Start >= 1
                       and then Spectral_End >= Spectral_Start
                       and then Scan_Components = 1))
             and then Successive_Low <= 13 and then Successive_High <= 13
             and then (Successive_High = 0
                       or else Natural (Successive_High) = Natural (Successive_Low) + 1),
           when Lossless | Differential_Lossless =>
             (if Mode = Differential_Lossless then Spectral_Start = 0 else Spectral_Start in 1 .. 7)
             and then Spectral_End = 0
             and then Successive_High = 0
             and then Natural (Successive_Low) < Natural (Precision),
           when Unsupported_Frame =>
             False))
     with Post =>
       (if Scan_Header_Is_Legal'Result
        then Scan_Components <= Component_Total
             and then Scan_Components <= 4
             and then (if Mode in Progressive_DCT | Differential_Progressive_DCT and then Spectral_Start > 0
                       then Scan_Components = 1)
             and then (if Mode in Lossless | Differential_Lossless
                       then Spectral_End = 0 and then Successive_High = 0));

   --  Whether an output buffer described by height, row bytes and stride fits the accessible bytes and the
   --  limit, with every intermediate product free of overflow.
   --  @param Height Rows of output.
   --  @param Row_Bytes Bytes written per row.
   --  @param Stride Bytes from the start of one row to the start of the next.
   --  @param Accessible Bytes of the buffer the caller may write.
   --  @param Limit The upper bound on Accessible.
   --  @return True when Stride > 0, Row_Bytes <= Stride, Stride * (Height - 1) + Row_Bytes does not overflow
   --  and is at most Accessible, and Accessible <= Limit.
   function Output_Span_Is_Bounded
     (Height : Image_Height;
      Row_Bytes : Byte_Count;
     Stride : Row_Stride;
     Accessible : Byte_Count;
     Limit : Byte_Count) return Boolean is
     (Byte_Count (Stride) > 0
      and then Row_Bytes <= Byte_Count (Stride)
      and then Byte_Count (Height - 1) <= Byte_Count'Last / Byte_Count (Stride)
      and then Byte_Count (Stride) * Byte_Count (Height - 1) <= Byte_Count'Last - Row_Bytes
      and then Byte_Count (Stride) * Byte_Count (Height - 1) + Row_Bytes <= Accessible
      and then Accessible <= Limit)
     with Post =>
       (if Output_Span_Is_Bounded'Result then
          Row_Bytes <= Byte_Count (Stride)
          and then Byte_Count (Stride) * Byte_Count (Height - 1) + Row_Bytes <= Limit);
end Jpeglib.Internal.Library_Policy;
