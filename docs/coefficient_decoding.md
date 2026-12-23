# Public Coefficient Decoding Contract

`Jpeglib.Decoding.Decode_Coefficients` exposes quantized DCT coefficients before
pixel reconstruction. This is the first public decode surface that can become
supported independently of `Decode_Image`.

## Supported Inputs

- 8-bit baseline DCT JPEG streams using Huffman entropy coding.
- Grayscale scans.
- Interleaved color scans.
- Separate baseline color scans where each component is scanned once.
- Restart intervals with the expected marker sequence.
- Covered 8-bit progressive DCT coefficient streams using Huffman entropy
  coding: grayscale DC-first, restarted DC-first, DC-first-plus-AC-first,
  interleaved color DC-first scans, YCbCr single-component luma AC-first scans
  after interleaved DC scans, and public-encoder-generated balanced/fast-preview
  grayscale, YCbCr/RGB, CMYK, and YCCK progressive scan scripts with AC detail.
- Covered Huffman and arithmetic lossless plus differential-lossless streams
  expose reconstructed source-precision component samples as DC-only
  coefficient blocks, one block per sample, including covered grayscale,
  two-component, YCbCr, RGB, CMYK, and YCCK component sets.
- Public SOF/SOS component counts can represent the JPEG byte ceiling. The
  default `Max_Components` limit remains four, and callers can raise it to
  decode wider Huffman/arithmetic lossless and differential-lossless coefficient
  streams and raw-component streams into supplied component planes.

Progressive pixel reconstruction is covered for the current grayscale DC-only,
grayscale DC+AC multi-scan, Huffman YCbCr/RGB, and arithmetic DC-first
YCbCr/RGB/CMYK/YCCK image scopes. DHP-marked hierarchical streams (T.81 Annex J) are reconstructed in the sample
domain: the non-differential first frame, then any number of differential
frames of one or more sequential, progressive or lossless scans, each
upsampled by a preceding EXP segment with the J.1.1.2 filter and refined by its
differences added modulo 2^16 (J.2.1). Coefficient decode of a hierarchical DCT
stream returns the first frame's coefficients when every differential frame
codes zero differences without EXP, and refuses any other stream with
`Unsupported_Feature`: the refined image is not a set of coefficients.
Lossless coefficient decode exposes the final samples as DC-only blocks.
A lossless or differential lossless scan header must have Ah = 0 (T.81 Table
B.3); one with Ah /= 0 fails with `Scan_Invalid_Definition`, and the encoder
writes Ah = 0 in every lossless scan.
Duplicate color scan and incomplete color scan inputs remain unsupported or
invalid according to the parsed structure.

Quantization tables between scans (T.81 B.2.2): each component is dequantized
with the table its destination Tqi held when the first scan containing the
component began, whatever DQT segments later redefine that destination. A
destination may be defined or redefined between the scans of a frame for the
components of later scans, and redefined once every scan of the components
using it is complete. A DQT segment that leaves different values in the
destination of a component another scan of which follows fails that scan, in
`Decode_Coefficients`, `Decode_Raw_Components` and `Decode_Image`, with
`Table_Invalid_Definition` (the component, and the destination as detail); a
segment that repeats a table with the same values changes nothing. Huffman and
arithmetic conditioning tables may change between scans (B.2.4). libjpeg-turbo
also copies a component's table at its first scan (`latch_quant_tables` in
`jdinput.c`) but ignores a later change instead of refusing it.

## Fixture Corpus

Managed coefficient fixtures live under `tests/fixtures/coefficients`; managed
image decode fixtures live under `tests/fixtures/images`.

Use:

```sh
alr exec -- tests/bin/jpeglib_fixtures --generate
alr exec -- tests/bin/jpeglib_fixtures --check
```

The fixture tool writes both corpora, verifies their manifests, decodes
coefficient fixtures through the public coefficient API, and decodes image
fixtures through the public image API. Image fixture manifests include SHA-256
digests of the complete decoded output buffer, computed through `cryptolib`.
The coefficient corpus covers baseline grayscale, baseline grayscale with
restart markers, baseline YCbCr 4:2:0, wrong restart marker rejection, and
incomplete separate color scan rejection. The image corpus covers baseline
grayscale, restarted grayscale, restarted baseline YCbCr 4:2:0, interleaved and
separate-scan baseline YCbCr 4:2:0, baseline RGB, interleaved plus separate-scan
plain CMYK pixel decode fixtures, and encoder-generated progressive RGB,
arithmetic progressive RGB, differential DCT RGB, hierarchical DCT RGB,
arithmetic lossless RGB, differential lossless RGB, hierarchical lossless RGB,
arithmetic progressive CMYK/YCCK, and arithmetic lossless CMYK/YCCK image
fixtures pinned by decoded SHA-256 output.
The AUnit suite also reads these files through
`foundation.fixtures.coefficients_valid` and
`foundation.fixtures.coefficients_invalid` plus
`foundation.fixtures.images_valid`, so the corpus is part of the normal test
gate.

## Output Order

Blocks are written in deterministic decode order:

- Grayscale: left-to-right, top-to-bottom block order.
- Interleaved color: MCU order, then component order within each MCU, then each
  component's local horizontal and vertical sampling order.
- Separate color scans: frame component order, with each component written in
  its own left-to-right, top-to-bottom block order over the blocks its samples
  reach, whatever order the scans come in.
- A sequential frame may code its components in any order and grouping of scans
  (T.81 B.2.3, A.2). Its first scan decides the layout: MCU order when the first
  scan is interleaved, frame component order when it codes one component. A
  component coded in its own scan of an MCU-order frame has zero MCU padding
  blocks; the padding blocks of an interleaved scan in a component-order frame
  are decoded and dropped. Huffman and arithmetic, baseline, extended and
  differential frames (the first frame of a hierarchical image included) store
  their blocks this way.
- Progressive color: entropy is consumed in scan order, while completed blocks
  are exposed in component-major order. Raw component output uses the same
  completed progressive coefficient blocks and preserves caller-selected
  high-bit-depth packing for covered 12-bit grayscale, YCbCr, RGB, CMYK, and
  YCCK streams.
- Lossless and differential-lossless coefficient output: source-precision
  samples (P = 2 .. 16, T.81 Table B.2) are exposed in component-major
  row-major order as DC-only blocks.

Each block contains 64 quantized coefficients in natural coefficient order, not
zig-zag order.

## Coefficient Transforms

`Jpeglib.Coefficients.Transform` returns a transformed natural-order 8x8 DCT
block. `Jpeglib.Coefficients.Apply_Transform` applies the same operation
in-place.

The public block and image transform scope covers:

- `Identity`
- `Flip_Horizontal`
- `Flip_Vertical`
- `Rotate_180`
- `Transpose`
- `Rotate_90`
- `Rotate_270`
- `Transverse`

`Component_Block_Layout` describes the component-major block grid returned by
public coefficient decoding. `Full_Windows` builds a full-image transform
window, while callers that need lossless block-aligned crops can supply one
`Component_Block_Window` per component. `Transform_Image` validates the layouts
and windows, derives transformed component layouts, remaps component-major
blocks, and applies the coefficient-domain block operation to each moved block
without allocation.

`Transform_Image` reports deterministic status values for mismatched layout
ranges, zero-sized layouts, invalid crop windows, and insufficient input or
output block storage.

`Jpeglib.Coefficients.Encoding.Encode_Grayscale_Baseline` emits a baseline
Huffman grayscale JPEG stream from quantized coefficient blocks.
`Encode_YCbCr_Baseline` emits a baseline Huffman YCbCr JPEG stream from
component-major Y, Cb, and Cr coefficient blocks and layout metadata.
`Encode_Grayscale_Progressive` emits a progressive Huffman grayscale JPEG
stream from quantized coefficient blocks, including AC coefficients.
`Encode_YCbCr_Progressive` emits a progressive Huffman YCbCr JPEG stream from
component-major Y, Cb, and Cr coefficient blocks and layout metadata.
`Encode_Grayscale_Twelve_Bit`, `Encode_YCbCr_Twelve_Bit`,
`Encode_CMYK_Twelve_Bit`, and `Encode_YCCK_Twelve_Bit` emit SOF1 extended
sequential precision-12 Huffman
JPEG streams from the same coefficient-domain inputs. These entry points
validate block counts against the image dimensions and component layouts,
reject coefficients outside the baseline encoding range, preserve restart
interval signaling, and are covered by public encode/decode coefficient
round-trip tests. Set `Optimize_Huffman => True` to emit coefficient-derived DHT
tables instead of the standard Huffman tables; the option is covered by
baseline grayscale and YCbCr coefficient round trips plus the 12-bit
CMYK/YCCK coefficient round trips.
With `Refine => True` the optimized tables also cover the symbols of the
successive-approximation refinement scans (T.81 G.1.2.3), so progressive
refinement output is optimized as well. `Encode_YCbCr_Progressive` codes each
non-interleaved scan over the blocks the component's samples reach (T.81 A.2.2),
not over the MCU padding of the layouts.

`Jpeglib.Encoding.Encode_Raw_Lossless` takes the same packed two-byte views,
one to four of them, and writes a lossless (SOF3 or SOF11) stream at the
caller's precision P = 2 .. 16, refusing samples above 2 ** P - 1.

`Jpeglib.Encoding.Encode_Raw_Grayscale_Twelve_Bit`,
`Encode_Raw_YCbCr_Twelve_Bit`, `Encode_Raw_CMYK_Twelve_Bit`, and
`Encode_Raw_YCCK_Twelve_Bit` cover the
corresponding stateful encoder paths for packed 12-bit grayscale,
full-resolution YCbCr, CMYK, and YCCK samples. They accept two bytes per sample in
caller-selected byte order, use the stateful encoder quality, restart,
progressive-script, metadata, and Huffman optimization options, emit SOF1
precision-12 Huffman output for sequential requests and SOF2 precision-12
Huffman output for `Fast_Preview_Progressive`/`Balanced_Progressive` requests,
reject invalid packed raw views, wrong component counts, and mismatched
predefined image descriptors before writing output, emit queued metadata
segments, enforce coefficient workspace limits, and reject packed values above
the 12-bit sample range.

## State Transitions

`Decode_Coefficients` is valid only from `Initialized` or `Header_Ready`.

- From `Initialized`, the decoder reads the structural header and coefficient
  scan data in one call.
- From `Header_Ready`, the decoder continues from the saved scan state produced
  by `Read_Header`.
- On success, the decoder enters `Completed`.
- On failure, the decoder enters `Failed` and `Last_Error` matches the returned
  result's first error.

Calling from any other state fails with `Invalid_State`.

## Output Storage

The caller owns the `DCT_Block_Array`. The array must contain at least
`Header.Coefficient_Blocks` elements for the image being decoded.

If the array is too small:

- the call fails with `Output_Limit_Exceeded`;
- `Blocks_Decoded` is zero;
- existing caller storage is left unchanged;
- the decoder enters `Failed`.

On success, `Blocks_Decoded` is the number of blocks written.

## Restart Behavior

When `DRI` declares a nonzero restart interval:

- the decoder resets DC predictors at restart boundaries;
- restart markers must appear in the expected modulo-8 sequence;
- wrong, missing, or misplaced restart markers fail deterministically.

## Error Behavior

Malformed coefficient input must return a `Jpeglib.Results.Failure` with a
stable `Jpeglib.Errors.Error_Code`. Public coefficient decoding must not raise
exceptions for malformed JPEG bytes, undersized output storage, truncated
streams, missing tables, invalid scan parameters, invalid Huffman symbols, or
restart marker errors.

Current public AUnit contract coverage:

- `foundation.decoder.public_coefficients`
- `foundation.decoder.public_coefficients_after_header`
- `foundation.decoder.public_progressive_coefficients`
- `foundation.decoder.public_progressive_coefficients_after_header`
- `foundation.decoder.public_progressive_coefficients_restart`
- `foundation.decoder.public_progressive_coefficients_interleaved_color`
- `foundation.decoder.public_progressive_coefficients_generated`
- `foundation.coefficients.public_transforms`
- `foundation.coefficients.public_image_transforms`
- `foundation.coefficients.public_encode_grayscale_baseline`
- `foundation.coefficients.public_encode_grayscale_progressive`
- `foundation.coefficients.public_encode_ycbcr_baseline`
- `foundation.coefficients.public_encode_ycbcr_progressive`
- `coefficient_encoding.twelve_bit_invalid_coefficient`
- `coefficient_encoding.twelve_bit_grayscale`
- `coefficient_encoding.twelve_bit_ycbcr`
- `coefficient_encoding.twelve_bit_cmyk`
- `coefficient_encoding.twelve_bit_ycck`
- `coefficient_encoding.raw_twelve_bit_out_of_range`
- `coefficient_encoding.raw_twelve_bit_invalid_view`
- `coefficient_encoding.raw_twelve_bit_wrong_component_count`
- `coefficient_encoding.raw_twelve_bit_coefficient_byte_limit`
- `coefficient_encoding.raw_twelve_bit_default_byte_order`
- `coefficient_encoding.raw_twelve_bit_mismatched_geometry`
- `coefficient_encoding.raw_twelve_bit_progressive`
- `coefficient_encoding.raw_twelve_bit_defined_image_mismatch`
- `coefficient_encoding.raw_twelve_bit_metadata`
- `coefficient_encoding.raw_twelve_bit_grayscale`
- `coefficient_encoding.raw_twelve_bit_ycbcr`
- `coefficient_encoding.raw_twelve_bit_cmyk`
- `coefficient_encoding.raw_twelve_bit_ycck`
- `foundation.decoder.public_coefficients_small_output`
- `foundation.decoder.public_coefficients_invalid_state`
- `foundation.decoder.public_coefficients_restart_wrong_marker`
- `foundation.decoder.public_coefficients_incomplete_color_scans`
- `foundation.fixtures.coefficients_valid`
- `foundation.fixtures.coefficients_invalid`
- `foundation.fixtures.images_valid`

## Capability Flag

`Jpeglib.Capabilities.Coefficients` is `True` for this contract: public access
to quantized DCT coefficients from supported Huffman-coded streams.
`Jpeglib.Capabilities.Coefficient_Transforms` is `True` for the public
block-level transform operations documented above.
`Jpeglib.Capabilities.Twelve_Bit_DCT_Encode` is `True` for the SOF1
coefficient-domain grayscale, YCbCr, CMYK, and YCCK encoding entry points plus
the packed raw grayscale, YCbCr, CMYK, and YCCK entry points documented above,
including SOF1 sequential and SOF2 progressive raw output.
`Jpeglib.Capabilities.Baseline_Decode` is also `True` for the current baseline
image scope: grayscale, YCbCr, RGB, and plain CMYK Huffman-coded image decode.
Progressive coefficient extraction is covered for the supported public SOF2
coefficient scope described above. `Jpeglib.Capabilities.Progressive_Decode` is
`True` for the current progressive grayscale, YCbCr, and RGB image-decode scope.
