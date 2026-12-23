# External Reference Matrix

`jpeglib_conformance` uses external tools only as reference or compatibility
oracles. The library implementation and release gate must not depend on a
system JPEG codec for production behavior. Every external row has a final
required outcome: either a positive raw-byte oracle or a compatibility-boundary
check that pins the behavior of host tools that cannot decode a JPEG family.

| JPEG scope | Current external tool | Gate policy | Notes |
| --- | --- | --- | --- |
| Baseline grayscale encode | ImageMagick `magick` | Required | Decodes `jpeg:-` to `gray:-` and compares raw samples with bounded tolerance. |
| Progressive grayscale encode | ImageMagick `magick` | Required | Same raw `gray:-` comparison as baseline grayscale. |
| Baseline RGB encode, 4:4:4/4:2:2/4:2:0/4:1:1 | ImageMagick `magick` | Required | Decodes to `rgb:-` and compares raw RGB bytes with bounded tolerance. |
| Progressive RGB encode, 4:4:4/4:2:2/4:2:0/4:1:1 | ImageMagick `magick` | Required | Decodes to `rgb:-` and compares raw RGB bytes with bounded tolerance. |
| Arithmetic sequential/progressive DCT encode | `tests/bin/jpeglib_decode_raw`; `ffmpeg`; ImageMagick `magick` | Required native process oracle; required compatibility-boundary check | Encoded artifacts must decode through the separate raw-decoder process and compare to source pixels. This host's `ffmpeg` and ImageMagick builds reject arithmetic JPEG external decode, so the conformance gate requires the documented external rejection behavior. |
| CMYK/YCCK four-channel encode | `tests/bin/jpeglib_decode_raw`; `ffmpeg`; ImageMagick `magick` | Required native process oracle; required third-party `ffmpeg` RGB-conversion oracle | Encoded artifacts must decode through the separate raw-decoder process and compare to source channels; `ffmpeg` must decode baseline/progressive CMYK/YCCK artifacts to stable RGB bytes derived from the source channels; ImageMagick raw `cmyk:-` output is recorded as tool-specific telemetry. |
| Lossless Huffman grayscale/RGB encode, including restarted artifacts | `tests/bin/jpeglib_decode_raw`; `ffmpeg`; ImageMagick `magick` | Required native process oracle; required third-party `ffmpeg` oracle | Encoded artifacts must decode through the separate raw-decoder process and `ffmpeg` raw gray/RGB output; restarted artifacts must contain emitted restart markers before the raw-byte oracles run; external ImageMagick acceptance is recorded as tool-specific telemetry. |
| Raw lossless encode at P = 2 .. 16 (`Encode_Raw_Lossless`) | jpeglib's decoder; `ffmpeg` | Required (AUnit `lossless_encode_precision.*`) | Huffman and arithmetic streams of every precision, predictor, point transform and restart interval round-trip through `Decode_Raw_Components`; single-component Huffman streams with P /= 8 decode through `ffmpeg` (`gray`, `gray16le`, samples shifted to the top) to the same samples. Streams coding the difference 32768 are excluded from `ffmpeg`, which reads 16 extra bits after SSSS = 16 against T.81 Table H.2; the encoder's SSSS = 16 coding is checked by its entropy-coded length. |
| Differential DCT, hierarchical DCT, and hierarchical lossless encode | `tests/bin/jpeglib_decode_raw`; `ffmpeg`; ImageMagick `magick` | Required native process oracle; required compatibility-boundary check | Encoded artifacts must decode through the separate raw-decoder process and compare to source pixels. Installed third-party tools do not provide a stable raw-byte oracle for these marker families, so conformance requires the documented external rejection or mismatch behavior. |
| JBIG2 decode (T.88 generic procedures) | Poppler `pdfimages`; MuPDF `mutool draw` (jbig2dec) | Required positive oracle per case, with pinned known divergences | `jpeglib_jbig2_oracle` puts each known-answer stream of the test encoder into a PDF image with `/JBIG2Decode` (and `/JBIG2Globals`), decodes it with both tools to PBM and compares the rows with the expected page. |

Advanced rows fail if `jpeglib` cannot encode, in-process self-decode, or decode
through the separate `jpeglib_decode_raw` process oracle. CMYK/YCCK rows also
fail if the installed `ffmpeg` command cannot decode baseline/progressive
artifacts to matching RGB conversion bytes. Lossless Huffman grayscale/RGB rows,
including restarted artifacts, also fail if `ffmpeg` cannot decode the generated
artifact to matching raw gray/RGB bytes. Arithmetic sequential/progressive rows
fail if `ffmpeg` stops rejecting the generated advanced artifact on this host.
Differential DCT and hierarchical DCT/lossless rows fail if `ffmpeg` no longer
returns the documented same-length mismatching byte stream (a differential mode
writes a hierarchical stream: DHP, a non-differential frame, then a differential
frame, T.81 Annex J; `ffmpeg` decodes only the first frame). Those outcomes are
part of the current conformance contract.

The current required advanced oracle is native and process-isolated:
`jpeglib_conformance` writes the generated JPEG artifact, launches
`tests/bin/jpeglib_decode_raw`, captures raw output bytes, and compares them with
bounded tolerances. For CMYK/YCCK artifacts the gate also launches `ffmpeg` and
requires matching RGB conversion bytes. For lossless Huffman grayscale/RGB
artifacts, including restarted artifacts with emitted restart markers, the gate
also launches `ffmpeg` and requires matching raw gray/RGB bytes. The restarted
lossless cases use two-dimensional predictors (4 and 5) and an interval of whole
rows, because T.81 H.1.1 requires a lossless restart interval to be a multiple of
the MCUs in a row and resets the prediction at every restart (H.1.2.1); the
encoder refuses other intervals with `Restart_Invalid_State`. The test package
`Jpeglib_Testing.Test_Lossless_Fixes` (`lossless_fix.*`) also uses `ffmpeg` as
the raw-byte oracle for Huffman lossless restarts, predictors 5 and 6, the point
transform and the padding samples of interleaved 4:2:0 scans.
`Jpeglib_Testing.Test_Lossless_Decode_Fixes` (`lossless_decode_fix.*`) uses
`ffmpeg` as the oracle for Huffman lossless grey at every precision P = 2 .. 16
(T.81 Table B.2) and for point transforms 13 .. 15 at P = 16; `ffmpeg` shifts
each sample to the top of its output (`gray` for P <= 8, `gray16le` above), so
the expected bytes are the samples times 2 ** (8 - P) or 2 ** (16 - P). It is
not an oracle for the difference 32768 (SSSS = 16): its decoder reads 16 extra
bits after that category, where T.81 Table H.2 appends none. Arithmetic,
differential, and hierarchical rows launch `ffmpeg` as a required compatibility
boundary check, not a positive oracle.

The JBIG2 row is a decode oracle: the streams come from the test encoder
(`Jpeglib_Testing.JBIG2_Encoder`), whose expected pages are the bitmaps it
encoded, and `jpeglib_jbig2_oracle` (run by `jpeglib_check`) requires both
Poppler 24.02 and MuPDF 1.23.10 to decode every case to that page, except
where `Jpeglib_Testing.JBIG2_Cases` records a known defect of that decoder;
then it requires a different page, so a fixed or changed tool fails the gate
until the record is updated. The defects recorded, each checked against T.88
and the tool's source: Poppler codes a white run after MMR pass modes in the
reference line's colour, decodes the TPGRON bit before every pixel, adds the
pattern size to the HSKIP test in 1/256-pixel units, loses an AND-combined
overlapping symbol instance, and composes a 32-pixel-wide REPLACE region at
x = 0 wrongly; MuPDF's jbig2dec ignores the reference offset when refining the
page, does not keep intermediate generic regions, uses the wrong SLTP context
for TPGRON template 1, does not restart the arithmetic decoder for Huffman
text refinements, ignores SDRAT in aggregate refinement, and fills HDEFPIXEL 1
with 0x01 bytes. Neither tool implements the extended template of T.88
Amendment 2 (both read the 8-byte AT field of the 2000 edition), so the
`generic.extended.*` cases pin a different page from both; their evidence is
the T.88 text and the equivalence checks in `Jpeglib_Testing.Test_JBIG2`
(no external decoder of the extended template is available). Every case agrees with at least one of the two tools except
refinement with TPGRON template 1 and refinement of the page at an offset with
TPGRON, which rest on the T.88 text (Figures 14 and 15) alone. Both tools must
be on `PATH`.

The executable LC1 manifest is closed: every row is required positive evidence
or required compatibility-boundary evidence, and tool behavior changes must be
accepted by updating both conformance evidence and this matrix.
The executable LC1 manifest is `tests/fixtures/external/oracle_matrix.txt`; it
is validated during bootstrap with:

```sh
alr exec -- tests/bin/jpeglib_external_matrix
```

## JPEG 2000

The JPEG 2000 decoder is checked against decodes by other tools, recorded as
files so that the gate needs no external tool:
`tests/fixtures/jpeg2000/MANIFEST.md` lists each fixture, the command and tool
version that encoded it (OpenJPEG 2.5.0 through Pillow 10.2.0, the ffmpeg
6.1.1 native encoder, ImageMagick 7.1.1-43), the command that decoded its
oracle (ffmpeg or ImageMagick/OpenJPEG) and SHA-256 digests.
`Jpeglib_Testing.Test_JPEG2000` requires reversible (5/3) decodes to equal the
oracle and 9/7 decodes to be within 1. Features no installed encoder writes
(code-block styles, ROI, PPM/PPT, POC, interleaved tile-parts, signed and
high-precision components, sub-sampling grids) come from the test encoder
`Jpeglib_Testing.J2K_Writer`; its committed outputs decoded exactly with
OpenJPEG 2.5.0 or ffmpeg when they were made, and the test requires the
encoder to reproduce them byte for byte and jpeglib to return the encoded
samples. During development about 500 further OpenJPEG and ffmpeg encodes
(every progression order, tiles, precincts, layers, offsets, 4:2:0, 4:2:2,
4:1:0, 4:1:1, palettes, 8/12/16-bit) matched the same way; ffmpeg's decoder
differs from OpenJPEG and jpeglib by 1 on some 12-bit reversible samples,
where jpeglib agrees with OpenJPEG.

Resolution reduction (`Options.Reduce`) is checked by
`Jpeglib_Testing.Test_JPEG2000_Reduce` against OpenJPEG 2.5.0's reduced
decode (`opj_set_decoded_resolution_factor`, what `opj_decompress -r` uses)
for every reduction of 16 fixtures, and against ffmpeg `-lowres` for the
16-bit 9/7 file; the oracles and the cross-checks with ffmpeg and Pillow
(`im.reduce`), which both fail on some of these files, are recorded in
`tests/fixtures/jpeg2000/MANIFEST.md`.

JPX reading (ISO/IEC 15444-2 Annex M) has no independent oracle for its
box semantics; `Jpeglib_Testing.Test_JPX` builds JPX files around the
codestreams and JP2 header boxes of the oracle-checked fixtures (fragment
tables splitting them in 1 to 7 pieces, in order, out of order and in one
Media Data box; header boxes moved into jpch/jplh; several colr boxes) and
requires them to decode to exactly the samples of the fixture, and checks
the box semantics against the clauses of ITU-T T.801 (06/2021) cited in
`Jpeglib.JPEG2000`.
