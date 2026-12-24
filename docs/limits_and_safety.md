# Limits And Safety Boundaries

This project keeps caller storage ownership explicit. Public image and stream
APIs operate on caller-provided buffers; they do not allocate hidden pixel
buffers for normal decode or encode output.

## Proved Arithmetic Boundary

The SPARK-proved descriptor arithmetic boundary is the descriptor-only image
validation predicate: `Jpeglib.Images.Descriptor_Is_Valid`. That predicate
checks:

- the minimum row byte count for the selected public pixel format
- `Stride >= Minimum_Row_Bytes`
- row-span overflow before multiplying stride by `Height - 1`
- `Accessible_Bytes` reaching the last visible row
- caller storage length covering `Accessible_Bytes`

The runtime-checked access-bearing views, `Image_View` and
`Mutable_Image_View`, are not SPARK-analyzed because they contain anonymous
access components. Their public validators first reject null storage and then
delegate all descriptor arithmetic to `Descriptor_Is_Valid`.

Raw component output is also caller-buffered. `Jpeglib.Decoding` exposes
runtime helpers for that contract because raw output can be either one byte per
sample or two bytes per sample when callers preserve a precision above 8 bits
(12-bit DCT, or lossless up to 16 bits):

- `Effective_Raw_Output_Precision` derives the output precision from decode
  options and source precision
- `Raw_Bytes_Per_Sample`, `Raw_Minimum_Row_Bytes`, and
  `Raw_Accessible_Bytes` compute row and storage requirements, saturating at
  `Byte_Count'Last` for impossible dimensions
- `Raw_Component_View_Is_Valid` applies the same storage checks used by
  `Decode_Raw_Components`
- `Raw_Sample_Position_Is_Valid` and `Try_Raw_Sample_At` let callers preflight
  or perform packed 8-bit and 16-bit raw sample reads without raising on
  invalid coordinates or short storage

A lossless decode reconstructs every sample of every component before it writes
any output. Those samples (four bytes each) are held on the heap by
`Jpeglib.Internal.Lossless_Heap`, never on the stack, and given back on every
exit path; `Decode_Image` holds its byte planes in `Jpeglib.Internal.Plane_Heap`.
Before allocating, the decoder counts each component's samples with checked
arithmetic (`Integer_Overflow` when a count exceeds what a `Natural` index holds)
and charges the samples, with `Decode_Image`'s planes, against
`Max_Allocation_Bytes` (`Output_Limit_Exceeded`, detail the bytes needed). A
4096 x 4096 grey lossless picture (64 MiB of samples) decodes with the default
limits in a task with a 1 MiB stack (`lossless_decode_fix.large_grey_image_on_heap`).
`Decode_Image` of a lossless frame of more than four components (with
`Max_Components` raised) allocates and clears each component's byte plane on the
heap and charges the planes with the samples
(`lossless_decode_fix.wide_frame_planes_on_heap`).

The lossless scan writer keeps the differences of the row above and of the
current row, which the arithmetic model conditions on (T.81 H.1.2.3), in
`Jpeglib.Internal.Lossless_Heap` holders: up to 1 MiB each at 65535 columns of
four components. A 65535 x 2 four-component image encodes through
`Encode_Raw_Lossless` and `Encode_Image` in a task with a 256 KiB stack
(`lossless_encode_precision.wide_rows_on_heap`). The encoder charges no working
buffer to `Max_Allocation_Bytes`, a decode limit; these rows are bounded by the
largest width.

## Runtime-Enforced Boundaries

The release gate keeps runtime tests tied to the proved boundary:
`foundation.images.descriptor_overflow` covers descriptor overflow rejection and
`foundation.decoder.decode_invalid_view` covers public decoder rejection of
invalid caller views before writing pixels.
`foundation.decoder.raw_component_helpers` covers raw high-bit-depth sizing,
view validation, packed sample coordinate validation, byte-order-aware sample
reads, and non-raising sample failures.

High-bit-depth raw caller-buffer behavior is runtime-checked by
`jpeglib_precision_buffer`, covering 12-bit DCT and lossless precision policies,
and by `foundation.decoder.decode_twelve_bit_dct_color`, covering public 12-bit
YCbCr/CMYK DCT image, raw component, and coefficient decode. The matrix also
checks byte order, raw view sizing, saturated oversized-dimension handling,
single-row views with oversized strides, packed sample position validation, and
non-raising packed sample reads.

The public decoder also enforces configured output byte limits before pixel
writes through `foundation.decoder.decode_output_limit`. The public encoder
enforces output destination limits through `foundation.encoder.encode_output_limit`.

Cancellation is cooperative. With `Decoding.Options.Continue` set, a decode
calls it at least once per 4,096 input bytes and, in `Decode_Image`, once per
MCU row and output row of reconstruction, so the time from a False answer to the
return is at most one such interval of work. `decoder.continue.image_every_poll`
stops baseline, progressive, arithmetic and lossless decodes at every poll and
checks the `Operation_Cancelled` result, the `Cancelled` state and that the
function is not called again.

The JBIG2 decoder (`Jpeglib.JBIG2`) bounds every decode by
`Jpeglib.JBIG2.Options`: page pixels, region pixels (symbols, collective
bitmaps, grey-scale images), symbols, symbol instances, segments and
referred-to segments, user Huffman table lines, patterns, aggregation
instances, working bytes (bitmaps, contexts, tables and copies of the input
together) and pixel operations (time). Each is checked before the memory or
the work it bounds; the page bitmap goes into caller storage whose length is
checked before the decode starts. Every length, offset, count, dimension,
symbol ID and referred-to segment read from the data is checked before use,
with overflow-checked arithmetic; aggregation does not recurse, MMR and
Huffman loops consume input or end, and a striped page of unknown height is
bounded by its end-of-stripe rows. Malformed input ends with a failed result
and no exception reaches the caller (`Storage_Error` becomes
`Output_Limit_Exceeded`, anything else `Internal_Invariant_Failed`).
`Options.Continue` is polled at least once per 4,096 bytes of coded data
decoded and once per region row, symbol and symbol instance.
`Jpeglib_Testing.Test_JBIG2` stops a decode at every poll, trips every limit,
truncates and damages streams at every byte, and `jpeglib_fuzz` adds
deterministic random damage.

Metadata retention is bounded separately from image output. Segment count,
per-segment byte, retained buffer, callback count, and ICC profile byte limits
remain runtime-checked in the metadata invariants.

## JPEG 2000

`Jpeglib.JPEG2000` takes its limits from `JPEG2000.Options`, each checked
before the allocation or loop it bounds: `Max_Components` (Csiz, at most 256),
`Max_Samples` (output samples summed over the channels, default 2**28),
`Max_Tiles`, `Max_Layers`, `Max_Code_Blocks` and `Max_Precincts` (per tile),
`Max_Packets` (packet positions a tile's progression visits, which bounds the
work of progression order changes), `Max_Working_Bytes` (coefficients,
wavelet planes, code-block data and packed headers held at once, default
1 GiB) and `Max_Box_Depth` (JP2 superbox nesting, default 8). A count limit
fails with `Pixel_Count_Exceeded`, memory with `Output_Limit_Exceeded`, box
depth with `Metadata_Limit_Exceeded`. Every offset and length read from a box
or marker segment is checked against its enclosing box or segment, canvas
arithmetic is done in 64 bits with checked additions and multiplications, and
the tier-1 decoder refuses more coding passes than the bit-planes allow, so no
input drives a loop past its data. `Options.Reduce` is checked against the
decomposition levels of every tile-component (main and tile-part COD/COC)
before anything is allocated for a tile or written; a larger value fails with
`Invalid_State` rather than being clamped. A JPX fragment table's
fragments must lie within the input, are counted against
`Max_Working_Bytes` when assembled, and a fragment in another resource is
refused without any I/O. `Max_Samples` counts the reduced output
and the working-memory charge of a reduced decode is that of the reduced
planes. Sample planes are charged by their element size: 5/3 planes are
Integer_32 only when a bound over the bands' magnitude bit counts (guard bits,
exponent and ROI shift), every lifting step of every kept level and the
inverse RCT proves no value or lifting sum can leave that range, so no input
can overflow them; otherwise Integer_64, and when no 64-bit bound holds either,
an overflow fails with `Integer_Overflow`. 9/7 planes are Float for components
of at most 16 bits whose bound stays below 2 ** 100, else Long_Float.
`Working_Bytes_Needed` runs the same reservations without decoding
code-blocks or allocating planes and returns the exact peak; it is itself
limited by `Max_Working_Bytes`. `Decode_Tiles` needs no output storage and
holds one tile at a time. Malformed input returns a failed result;
a failed run-time check inside the decoder (a programming error) is reported as
`Internal_Invariant_Failed` and storage exhaustion as `Output_Limit_Exceeded`, never propagated. Output goes
only into the caller's array after `Required_Length` was checked against it.
`Options.Continue` is called at least once per 4,096 input bytes, per
code-block and per output row (per tile for `Decode_Tiles`, whose Sink can
also stop the decode); a False answer ends the call with
`Operation_Cancelled` and the function is not called again. The JPEG 2000
tests truncate fixtures at every byte, corrupt them deterministically, set
each limit just below what an image needs and cancel at every call of
`Continue`; `jpeglib_fuzz` mutates test-encoder codestreams and JP2 files.

## Stack Use

Every public decode and encode path runs in a task with a 64 KiB stack:
`Decoding.Read_Header`, `Decode_Image`, `Decode_Coefficients` and
`Decode_Raw_Components` of every process (baseline, progressive, arithmetic,
lossless, hierarchical and differential frames), `Encoding.Encode_Image` in
every mode and progressive script for grey, grey + alpha, RGB and CMYK input,
with and without Huffman optimisation, `Encode_Raw_Lossless`,
`JBIG2.Read_Page_Info` and `JBIG2.Decode`, and `JPEG2000.Read_Header`,
`Read_Reduced_Header`, `Decode`, `Decode_Wide`, `Decode_Tiles`,
`Working_Bytes_Needed` and `Copy_ICC_Profile`. The
`stack_budget` tests (`Jpeglib_Testing.Test_Stack_Budget`) run each of them on
every fixture or generated case and measure the stack each one uses, the
inputs allocated before the case runs. Each case runs in a task with a 1 MiB
stack, part of which is first filled with a pattern; afterwards the test
counts how much of the pattern the case overwrote and fails when that exceeds
64 KiB. A case over the budget therefore fails with its measured use rather
than by overflowing the stack, which could hang the test when the overflow
hits inside the allocator. With `JPEGLIB_STACK_PROBE` set, each case's use is
also printed. On x86_64 Linux with GNAT 15.2 the largest measured use is
40 KiB (a hierarchical or differential RGB image through `Decode_Image`), of
which about 7 KiB are the test's own frames; most decodes measure 25 to
32 KiB, encodes at most 25 KiB, JBIG2 21 KiB and JPEG 2000 19 KiB, which
leaves room for the larger frames of other targets. The deepest path holds no
large record: its jpeglib frames are 1 to 7.5 KiB each, mostly compiler
temporaries and the per-component DC predictors (one entry for each of the
255 possible components). `lossless_decode_fix.wide_frame_planes_on_heap` decodes six
1024 x 1024 components (1 MiB a plane) in a 64 KiB task.

Records of several kilobytes are not held on the stack. Inside a header or
result record, a frame's component table, a scan's components, the Huffman
tables defined and compiled, the quantization tables and those latched for a
frame, and a progressive frame's approximation state are each a
`Jpeglib.Internal.Heap_Values` value: a pointer with value semantics
(assignment copies, finalization frees). Working records a call needs for its
duration (a header or coefficient result, a JPEG 2000 box container, header
or view context, an arithmetic scan's statistics and conditioning) are held in
`Jpeglib.Internal.Heap_Boxes` holders, which allocate when the scope is
elaborated and free when it is left, by any path. Arrays whose length the
input chooses (a lossless decoder's rows and difference rings, an encoder's
residual blocks, a JPEG 2000 codestream header of up to 256 components, a
tile's planes, coefficients and code-block flags) use
`Jpeglib.Internal.Heap_Arrays`, `Plane_Heap`, `Lossless_Heap`, `Block_Heap` or
the codestream's `Header_Holder`.

Allocation policy: these records are fixed-size bookkeeping (bounded by their
types, not by the input) or rows bounded by the image width and component
count, like the lossless scan writer's rows above, and are not charged to
`Max_Allocation_Bytes`; only the image-sized buffers already described above
are. JPEG 2000 codestream headers and tile planes stay under the decoder's
existing checks (`Max_Components`, `Max_Working_Bytes`). Running out of heap
raises `Storage_Error` where running out of stack did; a JPEG 2000 call
reports it as `Output_Limit_Exceeded`. A heap value copied in an assignment
reports an allocation failure as `Program_Error` (RM 7.6.1).

## `Unchecked_Access` Usage

The library-facing tests and command-line tools use `Unchecked_Access` only to
bind stack-allocated test buffers to the public view and stream APIs. Those
objects outlive the call using the view or stream. Production library code must
not use `Unchecked_Access` to bypass caller-buffer validation; public entry
points must validate descriptors and configured limits before writing. The one
production use binds the decoder's input, for the length of one guarded decode
call, to a local source that polls `Options.Continue`; the decoder's own input is
restored before the call returns, on success, failure or exception.

## External Tools

ImageMagick and `ffmpeg` are conformance oracles only, as are Poppler's
`pdfimages` and MuPDF's `mutool` for JBIG2. They are not production
dependencies and do not define library safety boundaries. Required versus
diagnostic external oracle coverage is tracked in
`docs/external_reference_matrix.md`.
