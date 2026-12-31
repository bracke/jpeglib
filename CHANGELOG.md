# Changelog

## 0.1.0-dev

- Decoding passes over data left between a scan's last MCU and the next
  marker, as libjpeg does, for Huffman-coded scans too; it refused such a
  picture with `Marker_Unexpected`. Some scanners pad their pictures so.
- Decoding from a `Memory_Source` is faster: stuffed FF bytes no longer leave
  the entropy reader's fast path, which builds no result record any more, and
  `Decode_Raw_Components` stores 8-bit samples a row of a block at a time.
  New `Streams.Advance` passes over bytes seen by `Peek`. Decoding with
  `Options.Continue` set uses the fast path too, and asks as often as before.
- The library kind is selectable: `JPEGLIB_LIBRARY_TYPE`, else `LIBRARY_TYPE`,
  is `static` (the default), `static-pic` or `relocatable`. The new kinds
  build in their own object and library directories.
- The `stack_budget` tests measure each case's stack use instead of running
  it in a 64 KiB task: a case over the budget now fails with the size it
  needed. Before, an overflow could hang the test when it struck inside the
  allocator, or fail with an empty message.
- Decoding and encoding need much less stack: every public decode and encode
  path (JPEG of every process, JBIG2, JPEG 2000) now runs in a task with a
  64 KiB stack, with a measured peak of at most 40 KiB on x86_64 Linux. A
  baseline `Decode_Image` needed about 183 KiB, a hierarchical one 344 KiB
  and a JPEG 2000 decode 73 KiB, so decoding in a task with an ordinary
  stack could overflow it. Frame, scan, table and progressive state records
  inside headers and results are now heap values with value semantics
  (`Jpeglib.Internal.Heap_Values`); working headers, results and JPEG 2000
  containers and contexts are heap holders (`Heap_Boxes`); input-sized rows,
  difference rings, residual blocks, codestream headers and tile planes are
  heap arrays. They are freed on every exit path and, as fixed-size
  bookkeeping or width-bounded rows, not charged to `Max_Allocation_Bytes`.
  Results are unchanged. The `stack_budget` tests hold every path to the
  64 KiB budget, and `lossless_decode_fix.wide_frame_planes_on_heap` now
  runs in a 64 KiB task instead of 512 KiB.
- The test-only arithmetic DC/EOB block decoder (`Decode_DC_EOB_Block`, used
  by `Decode_Arithmetic_DC_EOB_Scan`) now takes an end-of-block decision 1
  as the end of the block, as T.81 Figure F.5 codes it and as the main AC
  decoder already did; it took 0. Its four tests encode their streams with
  jpeglib's arithmetic encoder instead of hand-written bytes that matched
  the inverted reading. Real images are unaffected.
- `Decode_Coefficients` of a progressive frame now clears the frame's blocks
  before its first scan, so coefficients no scan codes are zero (T.81 G.1.1)
  whatever the caller's storage held; they kept the caller's values, and a
  refinement scan over non-zero storage could fail with
  `Coefficient_Invalid_Encoding`. Seven tests that asserted the old values
  were updated.
- DCT components are dequantized with the table their destination held when
  the first scan containing them began (T.81 B.2.2), instead of the frame's
  first-scan tables (sequential and progressive images) or its last-scan
  tables (hierarchical images). A destination may be defined or redefined
  between scans for the components of later scans, which was refused or
  decoded with the old table, and a redefinition after a component's last
  scan no longer affects it. A DQT that changes the table of a component
  another scan of which follows is refused with `Table_Invalid_Definition`;
  identical repeats are accepted (libjpeg-turbo latches the same way but
  ignores such changes). The arithmetic sequential decoder now reads DQT
  segments between scans, which it skipped. The lossless scan writer keeps
  its two rows of differences on the heap, so wide lossless images encode on
  small task stacks. `Decode_Arithmetic_DC_EOB_Scan` takes the
  `Block_Layout` parameter of the other sequential scan decoders.
  `Decode_Image` of lossless frames with more than four components allocates
  its planes without aggregate allocators. Duplicate invariant IDs in
  docs/invariants.md were renumbered.
- `jpeglib_tests` takes arguments that select test routines: a routine runs
  when its name ("case : routine", as the report prints it) contains one of
  them, ignoring case. With no arguments the whole suite runs, as before;
  arguments that select nothing make the run fail.
- Fixed: sequential DCT frames (Huffman or arithmetic; baseline, extended,
  differential and hierarchical) whose scans code the components in another
  order or grouping than the frame header, such as C2 before C1, C1+C2 then
  C3, or C3 then C1+C2, decoded with their components swapped or scrambled,
  in pixels and in `Decode_Coefficients`; T.81 B.2.3 allows any order.
  Blocks are now stored by component and position: MCU order when the first
  scan is interleaved, frame component order otherwise, so
  `Decode_Coefficients` on a frame coded in separate scans returns the
  components in frame order, not scan order. libjpeg-turbo decodes every
  reordered stream tested to the same pixels. Fixed: a lossless or
  differential lossless scan header with Ah other than 0, which T.81 Table
  B.3 forbids, was accepted; it now fails with `Scan_Invalid_Definition`.
- Lossless encoding at every sample precision P = 2 .. 16 (T.81 Table B.2):
  the new `Jpeglib.Encoding.Encode_Raw_Lossless` encodes one to four
  two-byte component views as a Huffman (SOF3, with a table optimised for
  the image; the difference 32768 is SSSS = 16 without extra bits) or
  arithmetic (SOF11) lossless stream, with any predictor, a point transform
  below P and whole-row restart intervals. Samples above 2 ** P - 1 are
  refused with `Coefficient_Invalid_Encoding` before anything is written.
  `Lossless_Point_Transform_Value` is now 0 .. 15; `Encode_Image`, which
  codes 8-bit samples, refuses a point transform of 8 or more with
  `Scan_Invalid_Definition`. Test helpers read ffmpeg and ImageMagick output
  from files, so a decoded picture ending in a line-feed byte no longer
  comes back one byte short. The test-only `Encode_Baseline_Scan` moved from
  `Jpeglib.Internal.Coefficients` to the test package
  `Jpeglib_Testing.Baseline_Scan_Encoder`.
- Hierarchical decoding (T.81 Annex J) reconstructs images in the sample
  domain. It reads any number of differential frames, each with any number
  of sequential, progressive or lossless scans; EXP upsampling uses the
  J.1.1.2 filter; differences are added modulo 2^16, DCT differences without
  level shift and with DC unpredicted, lossless differences unpredicted and
  multiplied by 2^Pt. Separate scans and padding samples follow A.2.2 and
  A.2.4, lossless restart intervals must be whole MCU rows, each frame uses
  the quantization tables of its own scans, and every limit applies across
  all frames. A differential first frame, a DHP with Tq other than 0, a
  misplaced or repeated EXP, and a lossless scan header with the wrong Ss (0
  in differential frames, 1 to 7 otherwise) are rejected; differential
  lossless streams written by earlier jpeglib versions, which carried
  predictor 1, no longer decode. The encoder writes Ss = 0 in differential
  lossless scans and, for a differential mode with a progressive script
  (including the Photo and Small_File presets), a zero-coefficient SOF6 or
  SOF14 frame after the progressive one instead of failing. Coefficient
  output of a hierarchical DCT image whose differential frames are not all
  zero is `Unsupported_Feature`.
- `Optimize_Huffman`, and the Photo, Graphic and Small_File presets that set
  it, now take effect for grey+alpha and CMYK/YCCK Huffman DCT encodes,
  sequential and progressive; it was ignored there. All components share one
  DC and one AC table, as the frame declares, built with one DC prediction
  per component reset at every restart, refinement scans counted and, in
  hierarchical and differential encodes, the zero-residual frame included;
  grey and YCbCr sequential differential encodes now count that frame too
  (they failed with `Huffman_Invalid_Definition` on a picture with no zero
  DC difference). The one-component progressive scan-header writers refuse
  sequential scans (`Scan_Invalid_Definition`); arithmetic sequential
  encoders write theirs through a new sequential writer, with unchanged
  bytes. The progressive point-transform helpers no longer turn an
  arithmetic failure into a coded zero.
- Lossless decoding (T.81 Annex H) accepts every precision P = 2 .. 16 of
  Table B.2 and point transforms up to 15 (Table B.3), including the
  difference 32768 (SSSS = 16, no extra bits). `Sample_Precision` is now 2
  .. 16, `Successive_Approximation_Value` 0 .. 15 (DCT scans still refuse Ah
  or Al above 13) and `Raw_Sample_Value` 0 .. 65535; raw output uses one
  byte per sample up to 8 bits and two above, and `Raw_Sample_At` and
  `Try_Raw_Sample_At` reject a stored value above 2 ** P - 1. `Decode_Image`
  rescales lossless samples to 8 bits, rounding S x 255 / (2 ** P - 1) to
  nearest, whatever the raw precision options. Reconstructed samples are
  held on the heap, not the stack, and `Decode_Image` and
  `Decode_Raw_Components` no longer go through a 256-byte coefficient block
  per sample: a 4096 x 4096 grey picture, which failed
  `Max_Coefficient_Bytes`, decodes under the default limits in a task with a
  1 MiB stack. The samples, with `Decode_Image`'s planes, count against
  `Max_Allocation_Bytes` (`Output_Limit_Exceeded`). A sample count beyond
  Natural is `Integer_Overflow` instead of an escaping Constraint_Error, and
  a DNL-implied height beyond `Image_Height` is `Pixel_Count_Exceeded`
  instead of `Unsupported_Feature`.
- Encoder headers now conform to T.81. DHP carries the frame-header
  syntax (B.3.2). Differential modes produce hierarchical streams: DHP, a
  non-differential frame, then a zero-residual differential frame (Annex
  J), and the decoded header reports the first frame's mode. JFIF APP0 is
  written only for grey and YCbCr; RGB and CMYK get an Adobe APP14 with transform 0,
  YCCK transform 2, right after SOI, and grey+alpha no application segment.
  12-bit streams may carry 16-bit DQT tables (B.2.4.1). `Library_Policy`
  states the scan and frame rules once and the SOS and frame writers check
  them before writing (`Scan_Invalid_Definition`; `Frame_Invalid_Definition`
  for a DCT precision other than 8 or 12). `Jpeglib.Coefficients.Encoding`
  bounds its stream by `Max_Output_Bytes`, applies the metadata limits,
  rejects coefficients outside the F.1.2 categories of the precision with
  `Coefficient_Invalid_Encoding`, reports a wrong block count with
  `Frame_Invalid_Definition` (was `Output_Limit_Exceeded`) and checks YCbCr
  block grids against Width and Height (A.2.4). Eight unused internal frame
  writers were removed.
- DCT entropy coding fixed. Optimized Huffman tables reset DC prediction at
  every restart interval, cover progressive refinement scans
  (`Optimize_Huffman` was ignored with refinement, including in
  `Photo_Preset`) and the zero-residual frame of hierarchical encodes, and
  never assign the all-ones code, which libjpeg rejected. Grey+alpha scans
  keep one DC predictor per component and count restart intervals in MCUs.
  Progressive YCbCr coefficient encoding no longer codes MCU padding blocks
  in non-interleaved scans, which corrupted images whose size is not a
  multiple of the MCU. AC refinement scans check their table; arithmetic
  scans use the conditioning declared for their table and check
  coefficient ranges before writing; AC category 16 is rejected instead of
  being coded as ZRL; Gray_8 sequential encoding honours
  `Optimize_Huffman`; `Fill_CMYK_Planes` reports the samples of all four
  planes.
- Lossless JPEG now follows T.81 Annex H. Restarts reset the prediction as
  at the start of the scan, and a restart interval must be a whole number
  of MCU rows (`Restart_Invalid_State` otherwise, when encoding and
  decoding). Predictors 5, 6 and 7 halve by arithmetic right shift;
  differences are taken modulo 2**16; decoded samples are multiplied by
  2**Pt, and Pt >= P is rejected. Arithmetic lossless coding uses the
  two-dimensional Da/Db model with one statistics area per table; files
  written by earlier versions were not conformant and do not decode with
  this one. Separate scans of sampled components are read in raster order,
  and padding samples of interleaved scans are decoded and dropped. Huffman
  lossless output matches ffmpeg. The lossless CMYK scan writers no longer
  take the unused YCCK flag.
- The decoder infers the colour model in the order of IJG libjpeg 9: for
  three components, identifiers 1, 2, 3 are YCbCr and 'R', 'G', 'B' are
  RGB; otherwise a JFIF APP0 means YCbCr, an Adobe APP14 means RGB for
  transform 0 and YCbCr for any other, and YCbCr is assumed without either.
  Four components are YCCK under an Adobe APP14 with a nonzero transform
  and CMYK otherwise. Files with other component identifiers used to report
  Unknown and decode without colour conversion; only two-component and
  wider-than-four frames remain Unknown. The lossless sample count behind
  `Image_Info.Coefficient_Blocks` reports an overflow or an undefined
  height as a failure instead of a count of zero.
- Fixed: decoding into `Gray_8` or `Gray_Alpha_16` from colour data wrote
  the red channel; it now writes the luminance (T.871 Y; a YCbCr source
  writes its own Y, grey stays exact).
- Fixed: encoded metadata segments came between SOI and the JFIF APP0, so
  JFIF was not the first segment; they now follow the JFIF APP0, as libjpeg
  writes them.
- Decode limits now enforced: `Max_Width` and `Max_Height` (also a height a
  DNL marker defines; `Pixel_Count_Exceeded`) and `Max_Scans`, counted over
  every frame of a hierarchical image (`Metadata_Limit_Exceeded`); later
  hierarchical frames keep the first frame's limits. `Decode_Image` fails
  with `Invalid_State` unless the output view's format is
  `Decoding.Options.Output_Format`.
- Removed settings and types nothing read: `Decoding.Options.Strictness`
  and `Strictness_Mode`; `Encoding.Options.Metadata`; the `Limit_Set`
  fields `Max_Markers`, `Max_Segments`, `Max_Warning_Records`,
  `Max_Diagnostic_Events`, `Max_Recovery_Attempts`,
  `Max_Restart_Resync_Bytes` and `Max_Progressive_Scan_Work`; the encoder
  states `Accepting_Input` and `Preparing_Scans`; `Image_Completeness`;
  `Errors.Warning`, `Warning_Code` and `Warning_Severity`; and
  `Diagnostic_Context.Underlying_Code` / `Has_Underlying_Code`.
- `Raw_Sample_At` returns zero, and `Try_Raw_Sample_At` reports
  `Invalid_State`, for a stored two-byte value above 4095 instead of raising
  `Constraint_Error`.
- JBIG2: freeing saved coding contexts returns their working memory to the
  session. `Image_Blocks.Fill_YCbCr_Planes` reports the samples of all three
  planes, like the other plane fillers.
- Documentation: every specification now carries complete GNATdoc
  comments (GNATdoc 25 `--style leading --generate private` reports no
  warning, from 1,735 before), and placeholder comments were replaced with
  descriptions taken from the bodies. `jpeglib_docs`, and so
  `jpeglib_check`, now fails on any GNATdoc warning or error. To let
  GNATdoc document their generic formals, the inverse wavelets are now
  generic packages `Filter_53` and `Filter_97` with a procedure `Inverse`;
  the filter code is unchanged.
- JPEG 2000 working memory and tile output. Each tile-component plane is
  now held in 32-bit elements when the codestream's parameters prove its
  values fit: 5/3 planes are Integer_32 when a bound derived from the bands'
  magnitude bit counts (Mb + ROI shift, E-2), every lifting step of every
  kept level and the inverse RCT stays within Integer_32 (else Integer_64,
  and a tile whose bound exceeds even 64 bits reports an overflow as
  `Integer_Overflow`); 9/7 planes are Float for components of at most 16
  bits, as in OpenJPEG (else Long_Float). `Max_Working_Bytes` is charged by
  the element size allocated, so an 8-bit 4096 x 3072 RGB image in one tile
  needs 147 MiB (9/7) or 164 MiB (5/3) instead of about 292 and 308 MiB.
  5/3 output is unchanged; of the fixtures, only the 16-bit 9/7 one changes,
  by at most 1 in 21 of 1,536 samples, still within 1 of its oracles. New
  `Decode_Tiles` passes each decoded tile, in tile order, to a `Tile_Sink`
  as a `Tile_View` (`Channels`, `Tile_Index`, `First_X`, `First_Y`,
  `Last_X`, `Last_Y`, `Sample`) without any output buffer; `Decode` and
  `Decode_Wide` are built on the same tile loop, so all three agree exactly.
  New `Working_Bytes_Needed` reports, without decoding any code-block, the
  exact peak working memory a decode of the same data and options holds: the
  decode succeeds with that `Max_Working_Bytes` and fails with one byte
  less. Per-tile packed packet headers are now charged while the tile
  decodes, and a region-of-interest shift above 61 no longer reaches an
  out-of-range power of two. `Capabilities.JPEG2000_Tile_Output` advertises
  it.

- JPX (ISO/IEC 15444-2 Annex M, ITU-T T.801 (06/2021)) for the first
  codestream: brand `jpx ` (or `jpx `/`jpxb` compatibility without brand
  `jp2 `) selects the JPX rules; several colr boxes are chosen by PREC, then
  APPROX (M.3.1, M.11.7.2) among methods 1-3, skipping vendor (4),
  parameterized (5) and reserved methods; the CIELab and CIEJab EP
  parameters are reported (M.11.7.4); the first Codestream Header box
  (ihdr, pclr, cmap) and Compositing Layer Header box (cgrp, cdef, opct,
  pxfm) override the jp2h box, which may follow the codestream or be absent
  (M.5.2.1, M.8, M.11.5-M.11.7); the Opacity box is reported (M.11.7.6);
  Fragment Table boxes are assembled from fragments in the file (M.4,
  M.11.3), while external fragments are refused without any I/O; the
  Reader Requirements box is checked for consistency (M.11.1). Refused:
  layers of other or several codestreams, cross-references to header
  boxes, headers only in Compositing Layer Extensions boxes, a first
  codestream in a Multiple Codestream box, non-integer pixel formats.
  `Header_Info` gains `JPX`, `Fragmented`, `Colour_Precedence`,
  `Colour_Approximation`, `Colour_Parameter_Count`, `Colour_Parameters`
  and `Opacity`, `Channel_Info` gains `Chroma_Key`, and Table M.25 colour
  space constants are added. `Capabilities.JPX_First_Codestream`
  advertises it.

- JPEG 2000 resolution reduction: `JPEG2000.Options.Reduce` (default 0)
  discards that many of the highest resolution levels of every
  tile-component, as OpenJPEG's `-r` does. Each tile-component shrinks to
  ceil (tcx0 / 2 ** N) .. ceil (tcx1 / 2 ** N) (ISO/IEC 15444-1 B.5, B.6,
  B-15); the discarded resolutions' packets are parsed for their headers but
  their code-block data is neither kept nor decoded, and the inverse wavelet
  runs only over the kept levels. The new `Read_Reduced_Header` parses every
  tile-part header and reports the reduced geometry, which `Required_Length`
  and `Channel_Offset` then use; `Read_Header` keeps its meaning.
  `Header_Info` gains `Reduce` and `Levels` (the smallest number of
  decomposition levels of any tile-component, the largest reduction
  accepted); a larger `Reduce` fails with `Invalid_State` (detail: that
  number) before any sample is written. Every reduction of 16 fixtures
  (tiles, precincts, offsets, sub-sampling, palette, 9/7, signed 16-bit)
  matches OpenJPEG 2.5.0 (9/7 within 1). `Capabilities.JPEG2000_Resolution_Reduction`
  advertises it.

- JBIG2: the extended generic region template of ITU-T T.88 Amendment 2
  (EXTTEMPLATE, GBTEMPLATE 0 with twelve adaptive template pixels; T.88
  (08/2018) 6.2.5.3, 7.4.6.2, 7.4.6.3) in immediate, immediate lossless and
  intermediate generic regions, and the D.4.2 file header flag that announces
  it. EXTTEMPLATE with TPGDON, whose SLTP context T.88 defines for the
  Figure 3(a) template only, is refused with `Unsupported_Feature`
  (`jbig2.generic.extended_template_tpgdon`). Checked against template-0
  streams re-labelled as extended streams over the same pixels and against
  extended streams of the test encoder. (The T.88 Annex K conformance data
  was used during development but is not committed: its notice does not
  clearly permit redistribution.)
  `Capabilities.JBIG2_Extended_Template` advertises it.

- JPEG 2000 Part 1 decoding (ISO/IEC 15444-1 / ITU-T T.800), new public
  package `Jpeglib.JPEG2000`: `Read_Header`, `Copy_ICC_Profile`,
  `Required_Length`, `Channel_Offset`, `Decode` (Integer_32 samples) and
  `Decode_Wide` (Integer_64, for precisions above 31 bits). Raw codestreams
  and JP2 files: colr (enumerated and ICC, the profile bytes copied out),
  pclr/cmap applied, cdef reported (opacity for PDF `/SMaskInData`), bpcc
  and res ignored (SIZ gives the precisions), superboxes bounded by `Max_Box_Depth`, XLBox and to-the-end box lengths.
  Every Part 1 marker (SIZ, COD/COC, QCD/QCC, RGN, POC, TLM, PLM, PLT, PPM,
  PPT, CRG, COM, SOT/SOD tile-parts in any order, SOP, EPH), tier-2 packet
  headers, EBCOT tier-1 with all code-block styles, ROI max-shift,
  dequantization, the 5/3 and 9/7 wavelets, RCT/ICT, DC shift and clamping.
  Limits for components, samples, tiles, layers, code-blocks, precincts,
  packets, working memory and box depth are checked before allocating;
  `Options.Continue` is polled per 4,096 input bytes, code-block and output
  row. Reversible decodes match OpenJPEG 2.5.0 and ffmpeg exactly; 9/7
  decodes within 1. `Capabilities.JPEG2000_Decode` advertises it. The test
  crate gains a lossless test encoder (`Jpeglib_Testing.J2K_Writer`) for the
  features no installed encoder writes, fixtures with oracle decodes in
  `tests/fixtures/jpeg2000`, and JPEG 2000 cases in `jpeglib_fuzz`.
- JBIG2 decoding: `Jpeglib.JBIG2` decodes one page of a JBIG2 stream (ITU-T
  T.88 | ISO/IEC 14492, generic decoding procedures, bi-level) in the
  embedded organisation PDF's `/JBIG2Decode` uses, with optional globals, or
  from a sequential or random-access file. It covers generic regions
  (arithmetic templates 0-3 with TPGDON and AT pixels, MMR through a new T.6
  decoder, unknown data length), generic refinement regions (templates 0 and
  1, TPGRON), symbol dictionaries (arithmetic and Huffman, height classes,
  collective bitmaps, refinement and aggregation, export flags, input
  dictionaries), text regions (every corner, transposition, strips,
  combination operator, refinement, symbol ID code tables), pattern
  dictionaries and halftone regions (Gray-coded planes, HSKIP, grid vectors),
  tables B.1-B.15 and user tables, and page composition (five combination
  operators, clipping, default pixel, intermediate regions, striped pages of
  unknown height). `Read_Page_Info` reports the page; `Decode` writes packed
  rows, MSB first, 1 = black, into caller storage of `Required_Length` bytes.
  `Options` bounds pages, regions, symbols, instances, segments, table lines,
  patterns, aggregation, working memory and work, and `Continue` cancels.
  The extended template, colour palettes and colour extensions and
  necessary extension segments return `Unsupported_Feature`.
  `Jpeglib.Capabilities.JBIG2_Decode` advertises it. The tests crate gets a
  T.88 encoder and 72 known-answer streams, organisation, API, malformed
  input, limit and cancellation tests, JBIG2 streams in `jpeglib_fuzz`, and
  `jpeglib_jbig2_oracle`, which `jpeglib_check` runs: it decodes every
  stream with Poppler and MuPDF and pins the defects found in each (see
  `docs/external_reference_matrix.md`).
- A decode can be cancelled while it runs: `Decoding.Options.Continue`, a
  caller function, is called at least once per 4,096 bytes of input read by
  `Decode_Image`, `Decode_Coefficients` and `Decode_Raw_Components`, and in
  `Decode_Image` once per MCU row and output row of reconstruction. When it
  answers False the call ends with `Operation_Cancelled` and the decoder is
  `Cancelled`; it is never called again in that call. Without it nothing
  changes. `decoder.continue.*` stops a baseline, progressive, arithmetic
  and lossless decode at every poll.
- Arithmetic coding follows T.81 as libjpeg does, in the decoder and the
  encoder; it was a private dialect that read libjpeg's files wrongly and
  wrote files libjpeg refused. Signs, DC correction bits and newly
  significant coefficients are coded with the fixed bin (state 113); a DC
  conditioning value has its lower bound in the low nibble, and one whose
  lower bound is above its upper bound is refused; tables no DAC segment
  defines take the default conditioning (L = 0, U = 1, Kx = 5) instead of
  failing; each DC and AC table keeps its own statistics, started afresh
  with every scan; in a progressive AC first scan a 1 ends the band; AC
  refinement scans code a correction bit for every coefficient nonzero
  before and any number of newly significant ones (the encoder coded at
  most one, losing the rest); and a scan of one component covers the
  blocks its samples reach, not the MCU padding. The encoder writes DC
  conditioning L = 5, U = 10 and Kx = 5. libjpeg-turbo's arithmetic files
  now decode to libjpeg-turbo's samples, and libjpeg-turbo decodes the
  encoder's files to jpeglib's. The progressive decoder no longer keeps a
  map of the coefficients decoded.
- A 12-megapixel progressive JPEG (4000x3000 4:2:0, as a phone or PIL
  writes it) decodes on an ordinary stack. The progressive decoder kept a
  map of the arithmetic coefficients decoded, one Boolean per coefficient
  of every block, on the stack for Huffman pictures too: 96 MB for this
  size, so the decode died of a stack overflow. Huffman scans now get an
  empty map.
- Arithmetic-coded scans decode without a result record for every
  decision, byte and block: the decisions are procedures that build a
  `Results.Result` only when one fails, the decoder takes its data bytes
  from the entropy reader's read-ahead buffer (`Bit_Streams.Take_Data_Byte`,
  new), the scans look up their conditioning values once and skip the
  restart bookkeeping when there is no restart interval. A 2000x2000 4:2:0
  picture decodes in 0.34 s sequential (was 1.64 s) and 0.24 s progressive
  (was 0.95 s); output and failures are unchanged.
- Progressive Huffman scans decode through the baseline path's bit buffer
  and lookahead tables: DC first and refinement scans, AC first and
  refinement scans, end-of-band runs and correction bits are read several
  bits at a time with no result record for every bit, symbol and block, and
  a DC scan compiles each component's table once, not once a block. A
  2000x2000 progressive 4:2:0 picture decodes in 0.21 s where it took
  0.85 s; output and failures are unchanged.
- Decoding from a memory source is cheaper: `Errors.Make` copies its
  identifier from a static table instead of building it through the
  secondary stack, and the entropy reader takes every data byte up to the
  next FF from a `Memory_Source` with one look (`Streams.Peek`, new) and
  one `Skip`, instead of one `Read` per byte.
- Subsampled components are upsampled with libjpeg's fancy upsampling by
  default: the triangle filter of `jdsample.c` for h2v1, h2v2 and h1v2
  components, where each sample used to be repeated. Pictures with hard
  colour edges differed from libjpeg by up to 84 levels; with the integer
  IDCT, baseline and progressive 4:2:0, 4:2:2, 4:4:0 and 4:4:4 pictures now
  decode to exactly libjpeg-turbo's pixels, which the new
  `tests/fixtures/libjpeg` fixtures pin. `Decoding.Options.Upsampling`
  (`Fancy_Upsampling`, the default, or `Replicate_Samples`) selects the
  method. The output stage also upsamples a whole row at a time instead of
  mapping every pixel of every component through the frame.
- Entropy-coded data is read ahead into a 64-bit bit buffer, up to the next
  marker and never past it, and a Huffman code of up to eight bits is decoded
  with one lookup in a 256-entry table built when the table is compiled.
  A baseline scan compiles each component's tables once, not once a block,
  and decodes its blocks without building a result record for every bit,
  byte and block. Bytes read ahead stay readable through `Read_Byte`, so
  restart and scan-ending markers are met where they were.
- The inverse DCT is libjpeg's accurate integer method (`jidctint.c`, the
  "islow" default): a separable LLM transform, about 80 multiplications a
  block where the direct double sum took 4,096. Decoded samples now match
  libjpeg's exactly -- a DC that lands on .5 rounds up as libjpeg rounds it,
  so a few flat test blocks decode to 129 where they gave 128 -- and a
  2000x2000 4:4:4 photo decodes identically to libjpeg-turbo.
- `Decoding.Options.Color_Model` names the colour model `Decode_Image`
  converts from, for a container that knows it better than the stream's
  component identifiers say: TIFF's photometric tag says whether a
  three-component JPEG strip is YCbCr or RGB, and writes neither a JFIF nor an
  Adobe marker. `Unknown`, the default, infers the model as before; a model
  whose component count is not the frame's is ignored.
- A Huffman code is decoded from its length's first code, first entry and
  count, one comparison a bit, instead of by scanning the whole table for
  every bit read: a crafted 256-symbol table with 16-bit codes made each
  symbol cost about 4,000 steps, so a small JPEG could take minutes.
- `Max_Pixels` and `Max_MCUs` are checked when a frame header is read, before
  anything is set aside for the frame, and again when a height a DNL marker
  or the caller's output gives later is defined; they fail with
  `Pixel_Count_Exceeded` with the pixels or MCUs as the detail, whichever
  path defined the height. The decoder used to check neither.
- A lossless Huffman scan's compiled tables are held on the heap
  (`Jpeglib.Internal.Huffman_Heap`): a table is about 190 KB and the scan held
  one for each component in its frame, 775 KB for four -- a third of a task's
  default stack. Both decoders' frames went from 775 KB to under 30 KB.
- The baseline encoder's component planes are held on the heap as well --
  the padded, full and actual planes of every layout, gray, alpha and CMYK
  among them -- so a large picture encodes on an ordinary stack too; the
  suite's 2560x1440 picture now encodes on an 8 MB task stack as it decodes.
- A picture's coefficient blocks and component planes are held on the heap
  rather than the stack (`Jpeglib.Internal.Block_Heap`, `Plane_Heap`): a
  block is 256 bytes for every 64 samples of every component, so a 3840x2160
  wallpaper in full colour needed about 100 MB of stack and failed with a
  stack overflow -- reported as an internal invariant failure -- on any
  stack a caller would think to give it; even 1920x1080 needed more than a
  default 8 MB stack. A 2560x1440 picture now decodes on an 8 MB task stack,
  which the suite checks.
- A refinement bit is ORed into a coefficient rather than added, in both
  entropy coders, for the DC and for AC coefficients: a bit already set --
  which only a corrupt stream sends twice at one plane -- leaves the
  coefficient as it is, as libjpeg leaves it, instead of growing it past what
  the bit can mean.
- Fix three faults in progressive DCT streams that other encoders write and
  that the round trips here could not see, every one found on one 1920x1080
  progressive JFIF from libjpeg: a DC refinement scan of several components
  is interleaved by MCU with each component's sampling factors, and was walked
  as one component in block order, so the scan ended early and the marker
  that was not there was refused; a ZRL in an AC refinement scan ends on the
  sixteenth zero-history coefficient, and stopping one later read the
  correction bits between as if they came before the next symbol; and the DC
  point transform is an arithmetic shift (T.81 G.1.2.1), so a refinement bit
  is ORed into the two's complement whatever the sign -- the decoder took the
  step away from a negative DC and the encoder wrote the magnitude's bit, so a
  negative odd DC was off by two steps in both directions, and libjpeg read
  this library's refined progressive output off by two levels. Both entropy
  coders' encoders and decoders now agree with libjpeg: a progressive file
  decodes to the same pixels as the baseline file of the same coefficients,
  and the refined progressive fixtures are regenerated.
- Add `Raw_Byte_Order` decode options for high-bit-depth raw component output,
  keeping big-endian 16-bit samples as the default while allowing callers to
  request little-endian preserved or widened samples.
- Preserve full reconstructed DCT sample values before raw component precision
  conversion, so 12-bit DCT raw output uses the same two-byte packing policy as
  lossless raw output.
- Expand 12-bit DCT decode coverage to SOF1 grayscale, YCbCr, and CMYK streams
  through public image, raw component, and coefficient entry points.
- Add public SOF1 12-bit DCT coefficient encoding for grayscale, YCbCr, CMYK,
  and YCCK streams, with public decoder round-trip coverage.
- Add `Jpeglib.Encoding.Encode_Raw_Grayscale_Twelve_Bit`,
  `Encode_Raw_YCbCr_Twelve_Bit`, `Encode_Raw_CMYK_Twelve_Bit`, and
  `Encode_Raw_YCCK_Twelve_Bit` for stateful
  SOF1 sequential and SOF2 progressive DCT encoding from packed big- or
  little-endian 12-bit grayscale, full-resolution YCbCr, CMYK, and YCCK samples.
- Add public raw component sizing helpers for effective precision, bytes per
  sample, and minimum row bytes so high-bit-depth callers can size output views
  with the same policy used by decoder validation.
- Add `Raw_Accessible_Bytes` so callers can compute raw component storage
  requirements, including stride and high-bit-depth sample width, before decode.
- Saturate raw component sizing helpers at `Byte_Count'Last` for oversized
  high-bit-depth caller dimensions so validation rejects impossible views
  without arithmetic overflow.
- Add `Raw_Component_View_Is_Valid` so callers can preflight raw component
  output views with the same high-bit-depth validation used by the decoder.
- Add `Raw_Sample_At` so callers can read packed 8-bit or 16-bit raw component
  samples using the same byte-order policy as decoder output.
- Add an options-based `Raw_Sample_At` overload so callers can read raw samples
  with the same effective precision and byte-order settings used for decode.
- Add `Raw_Sample_Position_Is_Valid` helpers so callers can preflight packed raw
  sample coordinates and storage before using `Raw_Sample_At`.
- Add `Try_Raw_Sample_At` helpers for non-raising packed raw sample reads with a
  `Result` outcome on invalid coordinates or insufficient storage.
- Add the complete-plus competitive gap matrix and `jpeglib_complete_plus`
  tracker for multi-platform CI, expanded corpus, transform, optimization,
  precision/buffer, and performance work, explicitly excluding libjpeg API/ABI
  compatibility.
- Close the multi-platform CI complete-plus gap with a Linux, macOS, and Windows
  `jpeglib_complete` GitHub Actions matrix, including platform-local Alire lock
  refresh, explicit external dependency setup, and file-based raw oracle output
  for Windows-safe binary comparisons.
- Close the expanded real-world corpus complete-plus gap by making
  `jpeglib_real_world` verify a typed manifest with pinned file digests,
  header/metadata fields, decoded output SHA-256 values, and deterministic
  malformed rejection outcomes.
- Add public coefficient image transforms with component-major layout/window
  validation, full-image and block-aligned crop remapping, AUnit coverage, and
  a `jpeglib_transform --self-test` CLI gate.
- Add `Jpeglib.Coefficients.Encoding` for emitting baseline Huffman grayscale
  and YCbCr JPEG streams plus progressive Huffman grayscale and YCbCr streams
  from quantized coefficient blocks, with AC-preserving public coefficient
  decode round-trip coverage.
- Close the lossless-transform complete-plus gap by adding
  `Optimize_Huffman` coefficient-derived DHT output and an optional
  `jpeglib_transform --self-test` comparison against `jpegtran` when available.
- Close the encoder-optimization complete-plus gap with public
  `Optimize_Huffman`, `Target_Bytes`, and perceptual preset controls, optimized
  image-level Huffman DHT generation, and a deterministic
  `jpeglib_encoder_optimization` matrix gate.
- Close the progressive-coefficient-extraction complete-plus gap with public
  encoder-generated balanced and fast-preview progressive coefficient decode
  coverage for grayscale, YCbCr/RGB, CMYK, and YCCK streams with AC detail.
- Close the precision-buffer complete-plus gap with public raw component
  precision policies for scaling, clamping, source-precision preservation, and
  mismatch rejection, plus the `jpeglib_precision_buffer` matrix gate.
- Close the performance-architecture complete-plus gap with a hostkit-backed
  performance matrix covering deterministic encode/decode equivalence and broad
  runtime thresholds.
- Route direct-output subsampled CMYK/YCCK DCT decode rows through staged
  component buffers and the existing row output kernels, keeping reduced-scale
  and oriented output on the scalar coordinate-mapping path.
- Expand the public V1 encode/decode matrix so CMYK/YCCK DCT modes exercise
  4:4:4, 4:2:2, 4:2:0, and 4:1:1 subsampling layouts across all DCT
  progressive-script choices.
- Add compiler-vectorized SIMD RGB-to-YCbCr row kernels, route encoder
  RGB-family plane filling through them, advertise `SIMD_Acceleration`, and add
  `jpeglib_simd_matrix` scalar-equivalence coverage across RGB/BGR/RGBA/BGRA
  layouts.
- Extend the SIMD color path with compiler-vectorized YCbCr-to-RGB-family row
  output kernels and expand `jpeglib_simd_matrix` to compare decode-side row
  packing against scalar `Write_YCbCr`.
- Route direct full-size lossless YCbCr image decode output through the
  YCbCr-to-RGB-family row output path, with the existing scalar pixel path kept
  for reduced-IDCT and EXIF-oriented outputs.
- Add compiler-vectorized direct RGB row output packing, route direct full-size
  RGB-labelled lossless and 4:4:4 DCT decode output through row writers, and
  expand `jpeglib_simd_matrix` to cover every public output format.
- Add compiler-vectorized gray and gray-alpha row output packing, route direct
  full-size grayscale and two-component lossless decode output through row
  writers, and extend `jpeglib_simd_matrix` scalar-equivalence coverage across
  every public output format.
- Add compiler-vectorized CMYK and YCCK row output packing, route direct
  full-size four-component lossless and DCT decode output through row writers,
  and extend `jpeglib_simd_matrix` scalar-equivalence coverage for
  four-component row output across every public output format.
- Add compiler-vectorized CMYK/YCCK row input plane filling, route
  four-component DCT encoder plane assembly through row readers, and extend
  `jpeglib_simd_matrix` scalar-equivalence coverage for CMYK/YCCK input rows.
- Add compiler-vectorized gray-alpha row input plane splitting, route
  gray-alpha DCT encoder plane assembly through row readers, and extend
  `jpeglib_simd_matrix` scalar-equivalence coverage for gray/alpha input rows.
- Route direct-output three-component subsampled DCT image decode through
  staged row writers after chroma upsampling, so 4:2:0, 4:2:2, and 4:1:1
  YCbCr/RGB output uses the SIMD row packing path while reduced-IDCT and
  EXIF-oriented coordinate mapping keep the scalar pixel path.
- Add compiler-vectorized encoder chroma downsampling paths for 4:4:4, 4:2:2,
  4:2:0, and 4:1:1 plane layouts, with `jpeglib_simd_matrix`
  scalar-equivalence coverage for odd-width and odd-height edge handling.
- Add compiler-vectorized full-block sample loaders for grayscale and component
  plane DCT block extraction, keeping scalar edge-padding semantics for
  right/bottom partial blocks.
- Add explicit acceleration backend/detail reporting for the portable
  compiler-vectorized SIMD path, plus JSON-style `jpeglib_performance_matrix`
  evidence records for host identity, output sizes, iteration counts, elapsed
  seconds, thresholds, and determinism.
- Split decoder DNL/color-model/lossless-block helpers and encoder optimized
  Huffman definition generation into focused internal packages, and move
  capability/release plus coefficient-encoding limit tests into separate AUnit
  cases.
- Enforce `Jpeglib.Coefficients.Encoding` caller limits for dimensions, pixels,
  coefficient storage, and minimum output budget instead of accepting the limit
  set as a dormant argument.
- Make GitHub Actions run the full `jpeglib_complete` gate for push, pull
  request, and manual CI runs instead of stopping at release readiness.
- Close the library-complete gate by finalizing LC1 external oracle rows,
  adding the SPARK-proved `Jpeglib.Internal.Library_Policy` boundary for LC4,
  and updating documentation/release checks so `jpeglib_complete` passes with
  zero open matrix rows.
- Extend opt-in public image decode for wider DCT and lossless streams by
  consuming all decoded components while projecting the first four into public
  byte output formats, and route ambiguous non-YCbCr/non-CMYK/non-YCCK color
  models through direct component projection instead of rejecting them solely
  for color-model ambiguity.
- Strengthen the public V1 encode mode/format matrix test so every advertised
  mode and byte input format round-trips deterministic non-flat channel data
  instead of only constant sample planes.
- Expand Huffman balanced progressive grayscale encode from one refinement
  pass to a six-scan two-bitplane successive-approximation script with direct
  scan-count and round-trip coverage.
- Expand Huffman balanced progressive RGB-family encode to a 16-scan
  two-bitplane successive-approximation script with direct scan-count and
  round-trip coverage while keeping fast-preview at first scans only.
- Expand Huffman balanced progressive `Gray_Alpha_16` encode to a 12-scan
  two-bitplane successive-approximation script with direct scan-count,
  restarted, and round-trip coverage.
- Expand Huffman balanced progressive CMYK/YCCK encode to a 24-scan
  two-bitplane successive-approximation script with direct scan-count and
  per-channel round-trip coverage while keeping fast-preview at first scans
  only.
- Expand arithmetic balanced progressive grayscale, `Gray_Alpha_16`,
  RGB-family, and CMYK/YCCK encode from one refinement pass to six-scan,
  12-scan, 18-scan, and 24-scan two-bitplane successive-approximation scripts
  with direct scan-count and round-trip coverage.
- Establish repository foundation, public package map, structured result model,
  checked arithmetic, tests child crate, and documentation skeleton.
- Add baseline Huffman decode for grayscale, YCbCr, RGB JPEG, and plain CMYK
  image paths, plus public coefficient decode.
- Add baseline grayscale and RGB-family encode for non-progressive,
  metadata-discarding image views with quality, subsampling, and restart
  coverage.
- Add baseline two-component `Gray_Alpha_16` DCT encode for non-progressive
  image views with quality, restart, and public decoder round-trip coverage.
- Extend two-component `Gray_Alpha_16` DCT encode to the covered progressive
  SOF2 script slice with fast-preview, balanced DC/AC refinement, restart,
  deterministic nonzero AC coverage in both planes, and public decoder
  round-trip coverage.
- Add progressive grayscale and RGB-family encode for the current script slice,
  including Balanced refinement scans and Fast Preview first-scan output.
- Add public lossless Huffman grayscale and RGB-family encode for the covered
  SOF3 slices, including configurable predictor selections 1 through 7 and
  point-transform emission for transformed 8-bit samples, with decoder
  coverage and deterministic unsupported-option rejection for out-of-scope
  lossless encode requests, including direct four-component CMYK/YCCK
  progressive-policy rejection coverage.
- Extend public lossless Huffman encode to covered two-component
  `Gray_Alpha_16` SOF3 streams with restart and decoder round-trip coverage.
- Add public non-hierarchical differential lossless Huffman/arithmetic
  SOF7/SOF15 encode modes for the covered grayscale, `Gray_Alpha_16`, and
  RGB-family/CMYK/YCCK slices, with public differential-lossless decoder round-trip
  coverage.
- Add public hierarchical lossless Huffman/arithmetic SOF3/SOF7/SOF11/SOF15
  encode modes for the covered grayscale, `Gray_Alpha_16`, and RGB-family
  plus CMYK/YCCK slices, emitting DHP and round-tripping through public
  hierarchical decode.
- Extend non-differential public hierarchical lossless encode to write
  multi-frame streams: a base SOF3/SOF11 frame followed by a same-geometry
  SOF7/SOF15 zero-residual continuation frame, including restarted scan
  coverage for base and continuation payloads.
- Decode sampled four-component Huffman differential-lossless hierarchical
  continuation scans through parsed component geometry, including nonzero
  residual composition in public coefficient, raw-component, and image decode
  and separate one-component continuation scans, while rejecting duplicate and
  incomplete separate continuation scan sequences deterministically.
- Cover sampled four-component arithmetic differential-lossless hierarchical
  continuation scans split across separate one-component SOS segments through
  public coefficient, raw-component, and image decode, with duplicate and
  incomplete separate continuation scan rejection.
- Compose hierarchical DCT residual frames in the direct raw-component and
  image decode paths after the base entropy decoder reports SOF5/SOF13,
  and compose coefficient/raw/image output after SOF6/SOF14 progressive continuation
  frames, preserving DHP-only single-frame streams while covering
  three-component Huffman 4:2:0 separate-scan coefficient/raw/image
  reconstruction.
- Extend non-differential public Huffman/arithmetic hierarchical sequential
  DCT encode to write explicit same-geometry SOF5/SOF13 zero-residual
  continuation frames for grayscale, `Gray_Alpha_16`, RGB-family, CMYK, and
  YCCK output, and make arithmetic sequential single-component scan decode
  consume MCU-padded component extents for subsampled separate color scans,
  with marker and 4:2:0/4:1:1 round-trip coverage in the hierarchical and
  arithmetic DCT tests.
- Extend arithmetic progressive RGB-family encode/decode so subsampled SOF10
  fast-preview/balanced output uses MCU-padded luma/chroma component storage
  while preserving the established visible component ordering for Huffman
  separate-scan fixtures.
- Cover unknown-color four-component progressive DCT image decode through the
  direct-channel RGBA output policy using separate component DC-first scans.
- Expand unknown-color two-component direct-channel image decode coverage to
  Huffman and arithmetic differential-lossless streams across every public
  byte-output format.
- Expand progressive-script rejection coverage for lossless encode modes across
  every public byte input format, preserving the no-partial-output policy.
- Extend Huffman and arithmetic lossless point-transform encode/decode coverage
  to same-format CMYK and YCCK output for every point-transform value.
- Extend Huffman and arithmetic differential-lossless SOF7/SOF15 encode/decode
  coverage to point-transform values `0 .. 7` across grayscale, gray-alpha,
  RGB, CMYK, and YCCK output.
- Extend hierarchical Huffman/arithmetic lossless and differential-lossless
  encode/decode coverage to point-transform values `0 .. 7` across every
  public byte input/output format, including RGB-alpha alpha-fill behavior.
- Extend the conformance gate so ImageMagick external reference decode checks
  cover generated baseline/progressive grayscale output and RGB
  4:4:4/4:2:2/4:2:0/4:1:1 encode output, while arithmetic DCT encode probes
  and CMYK/YCCK four-channel probes are kept as explicit self-decode plus
  external-support diagnostics.
- Expand deterministic fuzzing to 81 cases by adding malformed segment-length,
  truncated-Huffman-table, invalid-progressive-SOS inputs and generated-valid
  baseline, restarted, progressive, arithmetic, arithmetic-progressive,
  lossless, and arithmetic-lossless seeds with truncated-prefix coverage.
- Add `docs/external_reference_matrix.md` to document required versus
  diagnostic external reference coverage, and extend diagnostic conformance
  probes to lossless, differential, and hierarchical RGB encode streams.
- Add `tests/bin/jpeglib_decode_raw` as a required native process oracle for
  advanced conformance rows, so arithmetic, CMYK/YCCK, lossless, differential,
  and hierarchical encode artifacts must decode through a separate raw-byte
  process while ImageMagick remains a third-party diagnostic for unsupported
  host modes.
- Require `ffmpeg` raw gray/RGB decode for lossless Huffman grayscale/RGB
  conformance artifacts, promoting the installed third-party oracle where the
  host can decode the advanced JPEG family.
- Extend that required `ffmpeg` lossless Huffman oracle to restarted grayscale
  and RGB conformance artifacts that must contain emitted restart markers.
- Require `ffmpeg` RGB-conversion decode for baseline/progressive CMYK and YCCK
  conformance artifacts, while keeping ImageMagick raw-CMYK output diagnostic
  because its channel convention differs on this host.
- Add required `ffmpeg` limitation sentinels for arithmetic, differential, and
  hierarchical conformance artifacts so the documented host-tool boundary is
  release-gated.
- Expand the executable proof profile to include restart-state configuration
  and expected-marker bounds in `Jpeglib.Internal.Restarts`.
- Add `project_tools` manifest validation to the release gate so the root crate
  stays pin-free and tests keep the required `../project_tools` and `../hostkit`
  sibling pins.
- Add a `Project_Tools.Release_Checks` tests GPR main inventory check to the
  release gate so listed test executables require source and documentation
  coverage.
- Reopen library-complete scope beyond the current release gate: diagnostic
  external decoder rows, proof expansion, and real-world corpus coverage are
  tracked as remaining work instead of being hidden behind V1 boundary wording.
- Add a library-complete implementation roadmap covering external oracle
  closure, real-world corpus, public API policy matrix, proof expansion,
  streaming/large-image behavior, and a final completeness gate.
- Add `jpeglib_complete` as the executable library-complete gate scaffold; it
  runs the release baseline and reports explicit LC blockers until the complete
  JPEG-library criteria are closed.
- Add the `jpeglib_external_matrix` checker and initial LC1 external oracle
  matrix with explicit open rows for diagnostic/sentinel interoperability work.
- Add the `jpeglib_real_world` manifest checker and initial LC2 manifest
  location for the real-world interoperability corpus.
- Populate the LC2 corpus manifest with pinned representative JPEG fixture rows
  and make `jpeglib_real_world` validate that each listed file exists and
  matches its SHA-256 digest.
- Add the `jpeglib_policy_matrix` checker and initial LC3 public API policy
  matrix with explicit open rows for library-complete coverage.
- Close the LC3 public API policy matrix rows against the existing complete
  decode/encode AUnit evidence for advertised frame families, color models,
  limits, states, metadata policies, progressive scripts, restart behavior, and
  output formats.
- Add the `jpeglib_proof_matrix` checker and initial LC4 proof expansion matrix
  with explicit open rows for library-complete coverage.
- Add the `jpeglib_stress_matrix` checker and initial LC5 streaming/large-image
  stress matrix with explicit open rows for library-complete coverage.
- Close the LC5 stress matrix with dedicated chunked restarted RGB stream
  roundtrip coverage, chunked metadata callback stress coverage, and existing
  large-dimension/resource-limit evidence.
- Add required ImageMagick-generated baseline/progressive gray and RGB decode
  artifacts to the conformance gate, expanding the external interoperability
  corpus beyond `jpeglib`-generated streams.
- Expand that ImageMagick-generated decode corpus beyond 2x2 fixtures with
  required RGB 4x3/5x2/17x9/9x17 and grayscale 5x3/4x4/17x1/2x17
  artifacts at varied quality, progressive, odd-dimension, edge-row, and RGB
  sampling settings.
- Expand the executable proof profile from checked arithmetic to include the
  SPARK-legal descriptor-only image validation layer in `Jpeglib.Images`
  including row-span overflow rejection, and the segment boundary helpers in
  `Jpeglib.Internal.Segments`, and the ownership budget/lease transitions in
  `Jpeglib.Internal.Ownership`; the proof runner now fails on unproved checks,
  severity diagnostics, or skipped declared SPARK bodies in the GNATprove
  summary.
- Add the pure public `Jpeglib.Capabilities` surface to the executable proof
  profile and mark its V1 capability invariant as proof-designated.
- Add `Jpeglib.Internal.Markers` marker classification helpers to the executable
  proof profile and mark the marker-classification invariant as proof-designated.
- Add `docs/limits_and_safety.md` to make the caller-buffer contract explicit,
  including the SPARK-proved descriptor arithmetic boundary and runtime-checked access-bearing views,
  configured output/metadata limits, and test-only `Unchecked_Access` usage.
- Classify APP13 Photoshop resource metadata as `Photoshop_APP13`, while
  preserving unknown APP policy coverage on APP15.
- Expand `jpeglib_benchmark` from one RGB baseline smoke case to a fixed matrix
  covering RGB baseline, progressive, arithmetic, lossless, plus CMYK baseline
  and lossless encode/decode timing.
- Add an executable proof profile under `proof/jpeglib_proof.gpr`, mark
  `Jpeglib.Internal.Checked_Arithmetic` for SPARK analysis, teach
  `jpeglib_prove --run` to invoke GNATprove through `alr exec`, and promote the
  release wrapper from proof-readiness audit to running the proof profile.
- Remove the last unused test-tooling placeholder helper now that all documented
  workflow executables are implemented.
- Extend the managed image fixture corpus with encoder-generated progressive
  RGB, arithmetic progressive RGB, differential DCT RGB, hierarchical DCT RGB,
  arithmetic lossless RGB, differential lossless RGB, and hierarchical lossless
  RGB streams pinned by decoded SHA-256 output.
- Expand the managed image fixture corpus with encoder-generated
  four-component arithmetic progressive CMYK/YCCK and arithmetic lossless
  CMYK/YCCK streams pinned by decoded SHA-256 output.
- Fix non-restarted arithmetic progressive encoder AC probability-state
  continuity between AC-first and AC-refinement scans, enabling balanced
  detailed 2x2 RGB, CMYK, and YCCK SOF10/DAC fixture coverage without
  weakening restarted progressive output.
- Fix arithmetic progressive AC first-scan encoding for successive
  approximation so odd coefficients are encoded with shifted significance and
  completed by refinement scans, and accept arithmetic termination bytes before
  scan-ending marker handoff. The managed arithmetic progressive RGB fixture now
  uses the detailed 2x2 encoder-generated stream instead of the flat fallback.
- Widen public component count/index types to the JPEG SOF/SOS byte ceiling
  while keeping the default decode component limit at four, and add opt-in
  five-component interleaved and separate-scan SOF3/SOF7/SOF11/SOF15 lossless
  and differential-lossless coefficient and raw-component decode coverage.
- Add opt-in five-component baseline, arithmetic sequential DCT, and
  Huffman/arithmetic differential sequential DCT coefficient/raw decode
  coverage using caller-raised component limits while preserving default
  rejection.
- Add opt-in five-component Huffman/arithmetic progressive and differential
  progressive DCT coefficient/raw decode coverage for SOF2/SOF6/SOF10/SOF14
  DC-first streams while preserving default rejection.
- Add opt-in 255-component baseline DCT coefficient/raw decode coverage at the
  JPEG SOF/SOS byte ceiling while preserving default four-component rejection.
- Add opt-in 255-component arithmetic sequential DCT SOF9 coefficient/raw
  decode coverage at the JPEG SOF/SOS byte ceiling while preserving default
  four-component rejection.
- Add opt-in 255-component Huffman/arithmetic progressive and
  differential-progressive DCT SOF2/SOF6/SOF10/SOF14 DC-first coefficient/raw
  decode coverage at the JPEG SOF/SOS byte ceiling while preserving default
  four-component rejection.
- Extend post-scan DNL coverage to Huffman and arithmetic differential-lossless
  streams, including matching raw-component decode and mismatched image-decode
  rejection with DNL marker context.
- Cover unknown-color three- and four-component Huffman/arithmetic
  differential-lossless image decode through the direct RGB/RGBA channel policy.
- Add opt-in 255-component Huffman lossless SOF3 coefficient/raw decode
  coverage at the JPEG SOF/SOS byte ceiling while preserving default
  four-component rejection.
- Add opt-in 255-component arithmetic lossless SOF11 coefficient/raw decode
  coverage at the JPEG SOF/SOS byte ceiling while preserving default
  four-component rejection.
- Add opt-in 255-component Huffman/arithmetic differential-lossless
  SOF7/SOF15 coefficient/raw decode coverage at the JPEG SOF/SOS byte ceiling
  while preserving default four-component rejection.
- Extend opt-in five-component coefficient/raw decode coverage to DHP-marked
  Huffman/arithmetic hierarchical lossless SOF3/SOF7/SOF11/SOF15 streams while
  preserving default four-component rejection.
- Add opt-in 255-component DHP-marked Huffman/arithmetic hierarchical lossless
  SOF3/SOF7/SOF11/SOF15 coefficient/raw decode coverage at the JPEG SOF/SOS
  byte ceiling while preserving default four-component rejection.
- Add opt-in 255-component DHP-marked Huffman/arithmetic hierarchical
  sequential DCT SOF0/SOF9 coefficient/raw decode coverage at the JPEG SOF/SOS
  byte ceiling while preserving default four-component rejection.
- Compose DHP-marked Huffman/arithmetic hierarchical DCT SOF0/SOF5 and
  SOF9/SOF13 coefficient streams by adding same-geometry differential
  sequential DCT residual coefficients while preserving base hierarchical
  header reporting, covering three-component arithmetic coefficient/raw/image
  composition for unit-sampled component geometry and three-component Huffman
  4:2:0 coefficient/raw/image composition with separate one-component
  base/residual continuation scans,
  and route covered Huffman/arithmetic SOF0/SOF5 and SOF9/SOF13 grayscale
  raw/image decode through the composed coefficient path.
- Cover deterministic `Balanced_Progressive` and `Fast_Preview_Progressive`
  rejection for every public Huffman/arithmetic, differential, and hierarchical
  lossless encode mode without writing partial output.
- Add public `CMYK_32` and `YCCK_32` image formats and route them through
  Huffman/arithmetic, differential, and hierarchical lossless and DCT encode
  modes, including Adobe APP14 transform 2 emission for YCCK and same-format
  public decoder round-trip coverage across progressive-script choices.
- Expand direct CMYK/YCCK advanced encode coverage to per-channel nonzero AC
  same-format round trips for Huffman/arithmetic differential DCT and
  hierarchical DCT streams.
- Expand direct CMYK/YCCK lossless encode coverage to predictor selections 1
  through 7 for Huffman and restarted arithmetic lossless streams, plus
  restarted same-format differential-lossless and hierarchical-lossless
  round trips with entropy, restart, color-model, and hierarchical header
  assertions.
- Add public differential DCT Huffman/arithmetic SOF5/SOF6/SOF13/SOF14 encode
  modes for the covered grayscale, `Gray_Alpha_16`, and RGB-family slices, with
  balanced and fast-preview progressive public differential DCT decoder
  round-trip coverage, including RGB-family 4:2:2/4:2:0/4:1:1 sequential and
  balanced/fast-preview progressive sampling layouts.
- Add public hierarchical DCT Huffman/arithmetic SOF0/SOF2/SOF5/SOF6/SOF9/SOF10/SOF13/SOF14
  encode modes for the covered grayscale, `Gray_Alpha_16`, and RGB-family
  slices, emitting DHP and round-tripping balanced and fast-preview
  progressive output through public hierarchical decode, including RGB-family
  4:2:2/4:2:0/4:1:1 sequential and balanced/fast-preview progressive
  sampling layouts.
- Align Huffman progressive YCbCr subsampled encode/decode traversal so
  interleaved DC-first scans consume padded MCU edge blocks while separate AC
  and refinement scans emit the visible component grid, covering 4:2:0 and
  4:1:1 balanced-progressive advanced DCT round trips.
- Report parsed lossless predictor selection and point transform in public
  image header information.
- Add exact DAC conditioning-table segment emission as arithmetic encode
  groundwork.
- Add SOF9/SOF10/SOF11 arithmetic frame writer primitives for grayscale,
  YCbCr, and lossless RGB-family/CMYK/YCCK encode groundwork with exact byte
  coverage.
- Add a public `Arithmetic_Sequential_DCT` encode mode for the covered
  grayscale SOF9/DAC slice, including zero-coefficient output, a deterministic
  nonzero AC single-block pattern, and restarted multi-block scans,
  with decoder round-trip coverage.
- Allow covered single-block `Arithmetic_Sequential_DCT` streams to emit restart
  intervals beyond 1 with decoder round-trip coverage.
- Extend public `Arithmetic_Sequential_DCT` encode to the covered RGB-family
  zero-block 4:4:4 SOF9/DAC slice using separate-component arithmetic color
  scans and decoder round-trip coverage.
- Extend public `Arithmetic_Sequential_DCT` encode to the covered
  two-component `Gray_Alpha_16` zero-block SOF9/DAC slice using separate
  arithmetic component scans and decoder round-trip coverage.
- Cover zero-block arithmetic sequential encode/decode for the public
  `BGR_24`, `RGBA_32`, and `BGRA_32` input layouts.
- Add covered RGB-family arithmetic sequential encode/decode coverage for the
  deterministic nonzero luma AC single-block pattern.
- Add covered RGB-family arithmetic sequential encode/decode coverage for
  deterministic nonzero Cb and Cr chroma AC single-block patterns.
- Extend the covered RGB-family arithmetic sequential encode slice to restarted
  4:4:4, 4:2:2, 4:2:0, and 4:1:1 zero-block color scans.
- Add public arithmetic progressive grayscale encode, emitting SOF10/DAC
  fast-preview DC-first/AC-first scans and balanced DC/AC refinement scans
  with restart and nonzero AC coefficient coverage.
- Extend public arithmetic progressive encode to RGB-family SOF10/DAC color
  streams using separate-component Y, Cb, and Cr scans with fast-preview,
  balanced refinement, restart, and decoder round-trip coverage.
- Extend public arithmetic progressive encode to the covered two-component
  `Gray_Alpha_16` SOF10/DAC script slice with fast-preview, balanced DC/AC
  refinement, restart, shared arithmetic conditioning state across component
  scans, nonzero AC coefficient coverage in both planes, and decoder
  round-trip coverage.
- Align arithmetic progressive color separate scans with the decoder's
  component-grid traversal for subsampled images, covering restarted 4:1:1
  balanced output, and continue AC refinement across the rest of the spectral
  band after newly significant coefficients.
- Cover arithmetic progressive RGB-family encode/decode for deterministic
  nonzero luma, Cb, and Cr AC single-block patterns under both fast-preview and
  balanced scripts.
- Preflight arithmetic sequential encode block/restart support so unsupported
  options fail deterministically before any partial JPEG stream bytes are
  written.
- Add a public `Arithmetic_Lossless` encode mode for the covered grayscale,
  two-component `Gray_Alpha_16`, and RGB-family SOF11/DAC slices, including
  zero-difference output, deterministic grayscale first-sample
  differences in `-32`, `-16`, `-8`, `-5 .. 5`, `8`, `16`, and `32`,
  gray-alpha and RGB-family single-component first-sample differences in
  `-32`, `-16`, `-8`, `-5 .. 5`, `8`, `16`, and `32`,
  point-transform output, and optionally restarted multi-sample scans, with
  decoder round-trip coverage.
- Extend covered arithmetic lossless `Gray_Alpha_16` encode/decode to
  deterministic first-component and second-component first-sample differences
  in `-32`, `-16`, `-8`, `-5 .. 5`, `8`, `16`, and `32`.
- Extend covered arithmetic lossless RGB-family encode/decode to deterministic
  first-sample differences in `-32`, `-16`, `-8`, `-5 .. 5`, `8`, `16`, and
  `32` on each individual color component.
- Extend covered arithmetic lossless grayscale encode/decode to deterministic
  non-restarted second-sample differences in that same set except the ambiguous
  `-1` case, when the restart segment begins with a zero-difference sample.
- Expand covered arithmetic lossless grayscale encode/decode to exhaustive
  first-sample and non-restarted second-sample differences across `-128 .. 127`,
  and expand gray-alpha/RGB-family single-component first-pixel and
  non-restarted second-pixel deltas to exhaustive `-128 .. 127` coverage on
  each covered component.
- Cover arithmetic lossless predictor selections 1 through 7 for public
  grayscale, `Gray_Alpha_16`, and RGB-family encode/decode slices.
- Add dedicated arithmetic lossless point-transform encode/decode coverage for
  public grayscale, `Gray_Alpha_16`, and RGB-family image views across all
  point-transform values `0 .. 7`.
- Expand public lossless Huffman point-transform encode/decode coverage for
  public grayscale, `Gray_Alpha_16`, and RGB-family image views across all
  point-transform values `0 .. 7`.
- Cover `RGBA_32` and `BGRA_32` input layouts for the public lossless Huffman
  and arithmetic lossless RGB-family encode/decode slices.
- Extend public lossless Huffman and arithmetic lossless predictor coverage
  across `BGR_24`, `RGBA_32`, and `BGRA_32` RGB-family encode layouts.
- Expand public lossless Huffman encode/decode coverage to larger signed
  difference categories across grayscale, `Gray_Alpha_16`, and RGB-family
  slices.
- Expand the public V1 encode mode/format matrix so every public encode mode
  round-trips same-format `Gray_8`, `Gray_Alpha_16`, `RGB_24`, `BGR_24`,
  `RGBA_32`, and `BGRA_32` image views through the public decoder across the
  supported DCT progressive-script and lossless non-progressive policy choices,
  including alpha-fill behavior for JPEG color output.
- Preflight arithmetic-lossless encode differences so unsupported samples fail
  deterministically before any partial JPEG stream bytes are written.
- Add deterministic unsupported-policy coverage for header-visible differential
  Huffman/arithmetic SOF decode paths across public coefficient, raw component,
  and image decode.
- Decode covered lossless and differential-lossless coefficient requests by
  exposing reconstructed source-precision component samples as DC-only
  coefficient blocks.
- Decode covered DHP-marked hierarchical streams through public coefficient,
  raw component, and image decode while retaining hierarchical header
  reporting, including same-geometry Huffman and arithmetic
  differential-lossless continuation frames with zero residual deltas from
  initialized and header-ready decoder states, plus public coefficient,
  grayscale raw/image, 2/3/4-component raw, and covered three- and
  four-component image composition for same-geometry Huffman
  continuation frames carrying nonzero residual deltas from initialized and
  header-ready decoder states, plus generated single-component, two-component,
  three-component, and four-component arithmetic coefficient/raw/image
  continuation coverage carrying nonzero residual deltas from initialized and
  header-ready decoder states.
- Extend covered single-frame DHP-marked hierarchical coefficient, raw
  component, and image decode coverage to header-ready public decoder state.
- Accept matching post-scan DNL markers for known-height baseline, arithmetic,
  progressive, differential DCT, arithmetic differential DCT, differential
  progressive DCT, arithmetic differential progressive DCT, and lossless streams
  and reject pre-scan or mismatched DNL deterministically with marker context;
  EXP remains rejected instead of being treated as a generic skipped
  length-bearing segment.
- Reject reserved JPG/JPGn marker families deterministically during public
  header/image decode instead of treating them as skippable extension segments.
- Add covered progressive grayscale, YCbCr, and RGB image decode paths through
  the public decoder.
- Add a public `Gray_Alpha_16` image format and use it to decode covered
  unknown-color two-component DCT and 8/12-bit lossless streams while
  preserving both reconstructed component samples.
- Extend SOF3 lossless Huffman 12-bit decode from grayscale to covered YCbCr,
  RGB, CMYK, and YCCK raw component and image output with source-precision
  predictor state and byte scaling.
- Extend SOF11 lossless arithmetic 12-bit decode from grayscale to covered
  YCbCr, RGB, CMYK, and YCCK raw component and image output with
  source-precision predictor state and byte scaling.
- Enable covered non-hierarchical SOF7/SOF15 differential lossless grayscale,
  unknown-color two-component `Gray_Alpha_16`, YCbCr, RGB, CMYK, and YCCK raw
  component, image, and coefficient decode through the predictor-based
  lossless paths while exposing covered lossless coefficient output as
  source-precision DC-only sample blocks, including 12-bit grayscale SOF7/SOF15
  coverage.
- Enable covered single-frame SOF5/SOF6/SOF13/SOF14 differential DCT grayscale
  plus SOF5/SOF6 Huffman RGB, YCbCr, CMYK, and YCCK, and SOF13/SOF14 arithmetic
  RGB, YCbCr, CMYK, and YCCK coefficient, raw component, and image decode through
  the existing sequential/progressive DCT reconstruction paths.
- Extend covered grayscale SOF5/SOF6/SOF13/SOF14 differential DCT coefficient,
  raw component, and image decode coverage to header-ready public decoder state.
- Extend covered SOF13/SOF14 arithmetic YCbCr differential DCT coefficient, raw
  component, and image decode coverage to header-ready public decoder state.
- Extend covered SOF5/SOF6 Huffman YCbCr and SOF13/SOF14 arithmetic RGB
  differential DCT coefficient, raw component, and image decode coverage to
  header-ready public decoder state.
- Extend covered SOF5 Huffman and SOF13 arithmetic CMYK/YCCK sequential
  differential DCT coefficient, raw component, and image decode coverage to
  header-ready public decoder state.
- Extend covered SOF6 Huffman and SOF14 arithmetic CMYK/YCCK progressive
  differential DCT coefficient, raw component, and image decode coverage to
  header-ready public decoder state.
- Expand covered SOF14 arithmetic differential progressive YCbCr, RGB, CMYK,
  and YCCK decode coverage with nonzero component AC detail through public
  coefficient, raw component, and image reconstruction.
- Extend covered arithmetic lossless YCbCr decode to separate component scans
  through public raw component, coefficient, and image reconstruction.
- Extend covered arithmetic lossless RGB decode to separate component scans
  through public raw component, coefficient, and image reconstruction.
- Extend covered arithmetic lossless YCCK decode to separate component scans
  through public raw component, coefficient, and image reconstruction.
- Extend covered Huffman lossless RGB and YCCK decode to separate component
  scans through public raw component, coefficient, and image reconstruction.
- Extend Huffman and arithmetic lossless coefficient and raw-component decode to sampled
  separate two-component, YCbCr, CMYK, and YCCK scans, preserving parsed per-component dimensions.
- Extend arithmetic lossless coefficient and raw-component decode to sampled interleaved
  YCCK scans, preserving MCU-order per-component sample traversal.
- Extend lossless image decode to allocate parsed component-plane dimensions for
  sampled interleaved YCCK streams before composing full-size output pixels.
- Add decode-side metadata summaries, bounded metadata retention, callback
  streaming, and ICC fragment validation/profile-byte retention, with ICC
  preservation advertised for bounded APP2 fragment assembly.
- Add encoder-side queued APP/COM metadata emission with public limit checks and
  decoder retention round-trip coverage.
- Add Exif APP1/TIFF orientation parsing and opt-in decode coordinate
  application, with capability advertising.
- Add public raw component access for caller-buffered reconstructed component
  sample planes without color conversion.
- Add explicit public SOF3 RGB lossless Huffman raw-component decode coverage
  through encoder-produced streams.
- Add Adobe APP14 transform 2 YCCK decode with color-model reporting and
  RGB-family output conversion.
- Add opt-in reduced output scaling for full, half, quarter, and eighth-size
  DCT image decode, and extend reduced public image output to covered
  Huffman/arithmetic grayscale, YCbCr, RGB, YCCK, SOF7/SOF15 differential
  lossless, and DHP-marked hierarchical lossless streams through the
  raw-component reconstruction path.
- Add public coefficient block transforms for flips, rotations, transpose, and
  transverse operations on natural-order DCT blocks.
- Add arithmetic DAC conditioning-table parsing groundwork.
- Add the arithmetic binary decision decoder primitive with stuffed-byte and
  marker handoff coverage.
- Add arithmetic DC difference decoding groundwork with DC conditioning context
  updates.
- Add arithmetic AC EOB decision decoding groundwork for all-zero AC tails.
- Add arithmetic DC/EOB block decoding groundwork for DC-only arithmetic block
  reconstruction.
- Add internal arithmetic DC/EOB scan decoding groundwork for single-component
  baseline scans.
- Add arithmetic sequential block decoding groundwork for a nonzero AC
  coefficient followed by EOB.
- Add internal arithmetic sequential scan decoding groundwork for a
  single-component baseline scan with a nonzero AC coefficient.
- Extend internal arithmetic sequential scan decoding groundwork to covered
  interleaved color traversal.
- Parse SOF9 arithmetic baseline headers with arithmetic entropy metadata while
  keeping public arithmetic coefficient/image decode unsupported.
- Add internal arithmetic coefficient decode groundwork for a covered SOF9/DAC
  single-block stream.
- Route public coefficient decode through the covered SOF9 arithmetic
  coefficient scope.
- Route post-header public coefficient decode through the covered SOF9
  arithmetic coefficient scope.
- Route restarted public SOF9 arithmetic coefficient decode through restart
  marker preservation and arithmetic probability-state reset.
- Route public SOF9 arithmetic coefficient decode across covered separate color
  scans with per-scan arithmetic probability-state initialization.
- Route public grayscale image decode through the covered SOF9 arithmetic
  coefficient scope.
- Route restarted public grayscale image decode through the covered SOF9
  arithmetic coefficient scope.
- Route public image decode through covered separate color SOF9 arithmetic
  scans.
- Route public raw component decode through the covered SOF9 arithmetic
  coefficient scope.
- Route restarted public raw component decode through the covered SOF9
  arithmetic coefficient scope.
- Route public raw component decode through covered separate color SOF9
  arithmetic scans.
- Route two-component SOF9 arithmetic sequential DCT streams through public raw
  component decode without color conversion.
- Route two-component SOF2/SOF10 progressive DCT streams through public raw
  component decode without color conversion.
- Route 8/12-bit two-component SOF3 Huffman lossless streams through public raw
  component decode without color conversion.
- Route 8/12-bit two-component SOF11 arithmetic lossless streams through public raw
  component decode without color conversion.
- Cover nonzero point-transform round-trips for public SOF11 arithmetic
  lossless grayscale and RGB-family encoding.
- Route post-header public grayscale image and raw component decode through the
  covered SOF9 arithmetic coefficient scope.
- Reject covered public SOF9 arithmetic coefficient streams missing required
  DAC conditioning tables with deterministic table-definition failures.
- Reject post-header covered public SOF9 arithmetic coefficient streams missing
  required DAC conditioning tables before reporting decoded blocks.
- Reject covered public SOF9 arithmetic image and raw component streams missing
  required DAC conditioning tables before writing caller output.
- Reject post-header covered public SOF9 arithmetic raw component streams missing
  required DAC conditioning tables before writing caller output.
- Reject post-header covered public SOF9 arithmetic image streams missing
  required DAC conditioning tables before writing caller output.
- Reject covered public SOF9 arithmetic coefficient streams with partial
  DC-only or AC-only DAC conditioning-table state.
- Reject post-header covered public SOF9 arithmetic coefficient streams with
  partial DC-only or AC-only DAC conditioning-table state.
- Reject covered public SOF9 arithmetic image and raw component streams with
  partial DC-only or AC-only DAC conditioning-table state before writing caller
  output.
- Reject post-header covered public SOF9 arithmetic raw component streams with
  partial DC-only or AC-only DAC conditioning-table state before writing caller
  output.
- Reject post-header covered public SOF9 arithmetic image streams with partial
  DC-only or AC-only DAC conditioning-table state before writing caller output.
- Reject covered public SOF9 arithmetic image and raw component streams missing
  required quantization tables before arithmetic entropy decode or caller output
  writes.
- Reject post-header covered public SOF9 arithmetic image and raw component
  streams missing required quantization tables before arithmetic entropy decode
  or caller output writes.
- Reject covered public SOF9 arithmetic coefficient streams with undersized
  caller block storage before entropy decode.
- Add an internal byte-ownership reservation primitive with AUnit coverage and
  proof-readiness documentation for idempotent release behavior.
- Represent advanced SOF frame families during header parsing instead of
  treating them as unsupported marker families.
- Cover advanced SOF marker families with header mode, entropy, and precision
  tests.
- Route covered SOF1 extended sequential 8-bit grayscale coefficient and image
  decode through the sequential Huffman path.
- Route covered SOF1 extended sequential 12-bit grayscale, YCbCr, CMYK, and
  YCCK image/raw/coefficient decode through precision-aware IDCT reconstruction
  into byte output.
- Route covered SOF3 lossless Huffman 8-bit grayscale image and raw component
  decode through direct predictor-1 through predictor-7 sample reconstruction,
  including nonzero category-bit deltas, header-ready decode entry points, and
  restart marker predictor resets.
- Route covered SOF3 lossless Huffman 8-bit YCbCr image decode through direct
  interleaved component sample reconstruction.
- Route covered SOF3 lossless Huffman 8-bit YCbCr raw component decode through
  direct interleaved component sample reconstruction.
- Route covered SOF3 lossless Huffman 8-bit CMYK image and raw component decode
  through direct interleaved component sample reconstruction.
- Route covered SOF3 lossless Huffman 8-bit YCCK image and raw component decode
  through Adobe APP14 transform 2 color-model reconstruction.
- Route covered SOF3 lossless Huffman 12-bit grayscale image and raw component
  decode through source-precision predictor reconstruction and byte-output
  scaling.
- Route covered SOF11 lossless arithmetic 8-bit grayscale image and raw
  component decode through direct arithmetic DC-difference reconstruction.
- Route covered SOF11 lossless arithmetic 12-bit grayscale image and raw
  component decode through source-precision predictor reconstruction and
  byte-output scaling.
- Route covered SOF11 lossless arithmetic 8-bit YCbCr and RGB image/raw
  component decode through interleaved arithmetic DC-difference reconstruction.
- Route covered SOF11 lossless arithmetic 8-bit CMYK and YCCK image/raw
  component decode through interleaved arithmetic DC-difference reconstruction.
- Route covered SOF10 arithmetic progressive DC-first/refine, nonzero
  AC-first, AC-refine grayscale including arithmetic magnitude-ladder newly
  nonzero coefficients, YCbCr coefficient AC-first, plus DC-first YCbCr, RGB,
  CMYK, and YCCK
  coefficient, image, and raw component decode through progressive scan-state
  validation and arithmetic reconstruction.
- Extend covered SOF2 Huffman progressive YCbCr coefficient decode from
  interleaved DC-only scans to a follow-on single-component luma AC-first scan.
- Extend the internal arithmetic DC/EOB scan helper from single-component scans
  to interleaved color scans with MCU-order restart accounting.
- Report DHP hierarchical header presence in public image information.
- Add unsupported advanced SOF input to the deterministic fuzz corpus.
- Route covered progressive grayscale streams through public raw component
  decode without color conversion.
- Add fixture generation, conformance, deterministic fuzz, documentation,
  proof-readiness, benchmark, and release-readiness project tools under the
  Alire tests crate.
- Enforce the canonical `alr exec -- tests/bin/...` command policy in
  contributing documentation plus the documentation and release readiness
  checkers.
- Advertise the V1 capability flags for arithmetic coding, 12-bit DCT,
  lossless JPEG, and hierarchical JPEG after their covered public scopes landed.
- Align README V1 wording with the advertised capability surface instead of
  describing enabled public features as slices.
