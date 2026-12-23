# jpeglib

`jpeglib` is a native Ada 2022 JPEG codec library. The current release-gated
scope covers broad 8-bit JPEG decoding and encoding, including baseline,
progressive, metadata preservation, resource limits, streaming interfaces, and
deterministic error reporting. The library-complete gate is stricter than the
baseline release gate: it requires closed external-oracle, real-world corpus,
public API policy, proof expansion, streaming stress, documentation, benchmark,
and packaging evidence.

This repository supports baseline Huffman JPEG decode for grayscale, YCbCr,
RGB JPEG, and plain CMYK inputs, progressive grayscale, YCbCr, and RGB JPEG
decode, including grayscale DC+AC multi-scan reconstruction. Public
`Encode_Image` covers the V1 mode/format matrix for `Gray_8`,
`Gray_Alpha_16`, `RGB_24`, `BGR_24`, `RGBA_32`, `BGRA_32`, `CMYK_32`, and
`YCCK_32` image views:
sequential, arithmetic sequential, differential, hierarchical, Huffman
lossless, arithmetic lossless, differential lossless, and hierarchical
lossless modes round-trip through the public decoder for the supported
non-progressive or built-in progressive policy choices. CMYK/YCCK public encode
is covered across the DCT and lossless mode families, including direct
four-channel same-format round trips and Adobe APP14 transform 2 emission for
YCCK.
Decode-side metadata summaries, bounded caller-buffer retention, metadata
callbacks, APP13 Photoshop resource classification, ICC fragment validation,
and encoder-side queued APP/COM metadata emission are implemented. ICC APP2
fragments are preserved as assembled profile payload bytes when retained
metadata is requested. Exif APP1/TIFF orientation is parsed into header
information and can be applied during image decode. Raw
component access decodes reconstructed component sample planes into
caller-provided buffers without color conversion; the default decode limits cap
streams at four components, while callers can raise `Max_Components` for
wider Huffman/arithmetic lossless and differential-lossless coefficient and
raw-component streams. Adobe APP14 transform 2 YCCK
decode is implemented for four-component images. Reduced IDCT output can decode
at full, half, quarter, or eighth size. Arithmetic-coded and differential DCT
decode and encode, DHP-marked hierarchical DCT encode, multi-frame
hierarchical lossless encode, 12-bit sequential DCT byte-output decode
through the public image/raw/coefficient decode paths, 12-bit sequential DCT
coefficient encode for grayscale, YCbCr, CMYK, and YCCK streams,
packed raw 12-bit grayscale, full-resolution YCbCr, CMYK, and YCCK sequential
and progressive DCT encode,
Huffman, arithmetic, differential, and hierarchical lossless decode and encode
(lossless decode at every precision P = 2 .. 16 of T.81 Table B.2: coefficient
output keeps the samples; raw component output writes them at
`Raw_Output_Precision`, or at P under `Preserve_Source_Precision`, one byte a
sample up to 8 bits and two above; `Decode_Image` rescales them to its 8-bit
formats, rounding S x 255 / (2 ** P - 1) to nearest; lossless encode at every
precision P = 2 .. 16 through `Encode_Raw_Lossless`, which takes one to four
packed two-byte component planes and writes a SOF3 stream with an
image-optimised Huffman table or a SOF11 arithmetic stream, refusing samples
above 2 ** P - 1; `Encode_Image` encodes lossless at P = 8),
and hierarchical header reporting are implemented for the public V1 API. Unknown
two-component image decode maps the first component as gray and the second as
alpha where the requested output format carries alpha; unknown three-component
image decode maps the component channels directly to RGB-family outputs,
unknown four-component image decode maps the first three channels to RGB and
the fourth to alpha where the requested output format carries alpha, and
opt-in wider DCT and lossless image decode consumes all component data while
projecting the first four components through the same direct-channel policy.
Public coefficient block transforms support flips, rotations, transpose, and
transverse operations on natural-order 8x8 DCT blocks.

Policy boundaries are explicit: lossless encode modes reject progressive-script
requests, EXP expansion markers are skipped as length-bearing syntax, standalone
TEM markers are skipped in marker-stream positions, unsupported special JPEG
marker families fail deterministically, and
SOF zero-height/DNL-defined images are reported by header parsing with
`Height_Defined = False`; full-size public raw and image decode can use the
caller output views as provisional geometry, and public coefficient decode can
use exact caller block geometry, then validate them against DNL.
Known-height post-scan DNL markers are accepted only when they match the parsed
frame height.

JPEG 2000 Part 1 (ISO/IEC 15444-1) decoding is provided by
`Jpeglib.JPEG2000`, separate from the JPEG decoder: raw codestreams and JP2
files (colour specification with the ICC profile bytes, palette and component
mapping applied, channel definitions reported for opacity), every Part 1
coding tool (5/3 and 9/7 wavelets, all progression orders and progression
changes, layers, precincts, tiles and tile-parts, all code-block styles, ROI,
PPM/PPT packed headers, SOP/EPH), 1- to 38-bit signed and unsigned
components with sub-sampling. It reads the header first, then decodes every
channel's samples as integers into caller storage, bounded by
`JPEG2000.Options` limits and cancellable through `Options.Continue`.
`Options.Reduce` discards the highest resolution levels for fast thumbnails
(like OpenJPEG's `-r`): the discarded subbands' code-blocks are not decoded,
`Read_Reduced_Header` reports the reduced geometry (ISO/IEC 15444-1 B-15),
and a reduction beyond the smallest number of decomposition levels of any
tile-component fails with `Invalid_State`. `Decode_Tiles` delivers the image tile by tile to a
caller procedure without any output buffer, and `Working_Bytes_Needed`
reports the exact working memory a decode will hold, so a caller can reserve
it beforehand; planes take 4 bytes per sample whenever the codestream's
parameters prove 32 bits suffice. JPX files (ISO/IEC 15444-2 Annex
M) are read as far as their first codestream needs: the `jpx ` brand, the
colr box chosen by precedence among several, the extended enumerated colour
spaces with CIELab/CIEJab parameters, Codestream and Compositing Layer
Header boxes overriding the JP2 header, the Opacity box (including chroma
keys) and fragment tables whose fragments lie in the file; external
fragments (URLs) are refused and never fetched. Part 2 codestream
extensions are refused with `Unsupported_Feature`; there is no JPEG 2000
encoder.

`Jpeglib.JBIG2` decodes a JBIG2 page (ITU-T T.88, generic decoding
procedures, bi-level) from PDF's `/JBIG2Decode` embedded stream with optional
globals or from a `.jb2` file: generic regions (arithmetic templates 0-3 with
TPGDON and adaptive pixels, the extended template of T.88 Amendment 2 with
twelve adaptive pixels, and MMR), refinement regions, symbol dictionaries
and text regions (arithmetic and Huffman, with refinement and aggregation),
pattern dictionaries and halftone regions, standard and user Huffman tables,
and page composition including striped pages of unknown height.
`Read_Page_Info` reports the page and `Decode` writes packed rows, 1 = black,
into a caller buffer of `Required_Length` bytes. The extended template with
TPGDON (whose SLTP context T.88 does not define), colour palettes and colour
extensions return `Unsupported_Feature`. The
tests crate holds a T.88 test encoder; `jpeglib_jbig2_oracle` cross-checks its
streams with Poppler and MuPDF.

## Crates

- Root crate: `jpeglib`
- Root package: `Jpeglib`
- Child crate: `tests`

The production crate is Ada-only and does not depend on AUnit,
`project_tools`, `cryptolib`, `zlib`, libjpeg, or any other JPEG codec.

Local development expects sibling checkouts for dependencies under `../`,
including `../hostkit`, `../project_tools`, `../cryptolib`, and `../zlib`.

## Development checks

Use Alire for every build and toolchain command:

```sh
alr build
alr --chdir tests build
alr exec -- tests/bin/jpeglib_tests
alr exec -- tests/bin/jpeglib_tests scan_order   # only routines whose name contains it (any case)
alr exec -- tests/bin/jpeglib_check
alr exec -- tests/bin/jpeglib_generate
alr exec -- tests/bin/jpeglib_conformance
alr exec -- tests/bin/jpeglib_fuzz
alr exec -- tests/bin/jpeglib_jbig2_oracle
alr exec -- tests/bin/jpeglib_benchmark
alr exec -- tests/bin/jpeglib_docs
alr exec -- tests/bin/jpeglib_prove
alr exec -- tests/bin/jpeglib_prove --run
alr exec -- tests/bin/jpeglib_release
alr exec -- tests/bin/jpeglib_complete
alr exec -- tests/bin/jpeglib_complete_plus --allow-open
alr exec -- tests/bin/jpeglib_external_matrix
alr exec -- tests/bin/jpeglib_real_world --allow-empty
alr exec -- tests/bin/jpeglib_policy_matrix --allow-open
alr exec -- tests/bin/jpeglib_proof_matrix --allow-open
alr exec -- tests/bin/jpeglib_stress_matrix --allow-open
```

`jpeglib_tests` is the AUnit test runner. `jpeglib_check` is the aggregate local
gate: it verifies the AUnit suite inventory with `project_tools`, runs the root
and tests crate builds through Alire, verifies the coefficient and image fixture
corpora, runs the ImageMagick-backed conformance check, including generated
baseline/progressive gray and RGB JPEGs decoded by `jpeglib` across 2x2, 4x3,
5x2, 5x3, 4x4, 17x9, 9x17, 17x1, and 2x17 samples with varied quality and
sampling, runs the JBIG2 external oracles (`pdfimages` and `mutool` on
`PATH`), runs the deterministic fuzz corpus, checks documentation policy, and
then runs the AUnit suite. The conformance step requires the `magick` command on
`PATH`.
The external reference policy is tracked in `docs/external_reference_matrix.md`;
ImageMagick-supported grayscale/RGB cases are required, and advanced arithmetic,
CMYK/YCCK, lossless, differential, and hierarchical modes are required to pass
the separate `tests/bin/jpeglib_decode_raw` native process oracle. CMYK/YCCK
baseline/progressive conformance also requires the installed `ffmpeg` command as
a third-party RGB-conversion oracle.
Arithmetic, differential, and hierarchical rows run required compatibility
boundary checks that lock the documented host-tool behavior when the installed
tools do not expose a stable byte oracle for an advanced mode. Lossless Huffman
grayscale/RGB conformance, including restarted artifacts with emitted restart
markers, also requires `ffmpeg` as a third-party raw-byte oracle.
`jpeglib_prove` audits proof-readiness by default; `jpeglib_prove --run` runs
the current proof boundary for checked arithmetic, descriptor-only image view
bounds via `Jpeglib.Images.Descriptor_Is_Valid`, segment boundary helpers,
ownership budget/lease transitions, marker classification helpers,
restart-state configuration, and the pure public capability surface in
`Jpeglib.Capabilities` through `alr exec -- gnatprove`. Caller-buffer limits and
the boundary between
SPARK-proved descriptor arithmetic and runtime-checked access-bearing views are
documented in `docs/limits_and_safety.md`.
The release gate also uses `project_tools` manifest checks to keep the root
crate publishable without local pins and to require the tests crate's sibling
pins for `../project_tools` and `../hostkit`. It also runs the
`Project_Tools.Release_Checks` tests GPR main inventory so every executable
listed in `tests/tests.gpr` has a matching `tests/src/mains` source and
implementation-plan coverage.
`jpeglib_complete` is the library-complete gate. It runs the release baseline,
the external oracle matrix, real-world corpus, public API policy matrix, proof
expansion matrix, streaming stress matrix, and final documentation closure
checks.
`jpeglib_complete_plus` validates the out-of-scope-for-release competitive gap
matrix in `docs/competitive_gap_matrix.md`. It is strict and requires the
multi-platform CI,
expanded-corpus, lossless-transform, encoder-optimization, precision/buffer,
and performance-architecture rows to be closed. libjpeg-compatible API or ABI
compatibility is explicitly out of scope. `--allow-open` is retained only for
staging future matrix rows while they are being implemented.
`jpeglib_external_matrix` validates the LC1 external oracle matrix and requires
every external row to have required positive or required compatibility-boundary
evidence.
`jpeglib_real_world --allow-empty` validates the LC2 corpus manifest shape while
the real-world corpus is being populated; without `--allow-empty` it requires
at least one manifest entry.
`jpeglib_policy_matrix` validates the closed LC3 public API policy matrix and
requires every row to be closed by evidence. `--allow-open` is retained only for
staging future policy rows.
`jpeglib_proof_matrix` validates the closed LC4 proof expansion matrix and
requires every proof row to be closed by evidence or an explicit
runtime-boundary policy. `--allow-open` is retained only for staging future
proof rows.
`jpeglib_stress_matrix` validates the closed LC5 streaming and large-image
stress matrix and requires every stress row to be closed. `--allow-open` is
retained only for staging future stress rows.

Fixture files live under `tests/fixtures/coefficients` and
`tests/fixtures/images`. Refresh them with:

```sh
alr exec -- tests/bin/jpeglib_fixtures --generate
```
