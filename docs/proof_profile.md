# Proof Profile

The release gate runs `jpeglib_prove --run` as an executable proof pass. The
same proof pass is available directly through:

```sh
alr exec -- tests/bin/jpeglib_prove --run
```

`jpeglib_prove --run` invokes proof tooling only through `alr exec`; it does not
call GNATprove from the system `PATH`. This executable proof profile is the
current proof boundary. It uses `proof/jpeglib_proof.gpr` and targets these
proof-designated units:

- `Jpeglib.Internal.Checked_Arithmetic`
- `Jpeglib.Images`
- `Jpeglib.Internal.Segments`
- `Jpeglib.Internal.Ownership`
- `Jpeglib.Capabilities`
- `Jpeglib.Internal.Markers`
- `Jpeglib.Internal.Restarts`
- `Jpeglib.Internal.Library_Policy`

The broader proof-designated invariant registry remains in `docs/invariants.md`.
The caller-buffer and unsafe-boundary policy is documented in
`docs/limits_and_safety.md`.
`Jpeglib.Internal.Segments` is proved for the segment-length and bounded-skip
state-transition helpers used by the public segment reader.
`Jpeglib.Internal.Ownership` is proved for budget/lease accounting, failed
reservation side effects, and idempotent release through SPARK-visible
`Reserve_State` and `Release_State` transitions. `Jpeglib.Images` is proved for
the descriptor-only
`Descriptor_Is_Valid` arithmetic layer, including overflow-safe row-span rejection
before stride-height multiplication. The access-bearing public view
validators stay outside SPARK because anonymous access components are not
SPARK-legal and only delegate null-checked descriptors into that predicate.
This means the proved boundary is descriptor arithmetic; access lifetime is a
caller-buffer contract enforced at runtime by null checks and by descriptor
validation before public decode/encode writes. `Jpeglib.Capabilities` is proved
as the pure, constant public capability surface that the runtime
`foundation.capabilities.v1` test keeps synchronized with implemented behavior.
`Jpeglib.Internal.Markers` is proved for its marker classification helpers; the
stream-backed marker reader is intentionally runtime-checked because it depends
on class-wide source IO. `Jpeglib.Internal.Restarts` is proved for restart-state
configuration and expected-marker bounds; DRI segment parsing and restart
acceptance failure diagnostics are intentionally runtime-checked because they
depend on segment-reader IO and diagnostic construction.
`Jpeglib.Internal.Library_Policy` is proved for IO-free public decode/encode
entry-state predicates, metadata total/segment/callback accounting, metadata
retention policy, frame sample-precision legality (T.81 Table B.2), scan-header
legality (T.81 B.2.3, G.1.1.1, Table H.1), and output span/resource-limit
arithmetic. The encoder's frame writers (`Jpeglib.Internal.Encoder_Headers`) and
SOS writers (`Jpeglib.Internal.Writers`) call the frame-precision and scan-header
predicates before writing a header, so these proved predicates are the single
statement of those rules. The runtime-heavy callers keep their stream, marker, and diagnostic
work outside SPARK while the proved predicates define the boundary conditions
they enforce.

`jpeglib_prove --run` also checks current GNATprove output for unproved checks,
severity diagnostics, and declared SPARK bodies that were skipped. `jpeglib_release`
runs this profile as its release proof gate. Direct GNATprove invocations are
intentionally outside the project workflow; use the `alr` command above.
The library-complete proof expansion matrix is tracked in
`tests/fixtures/proof/proof_expansion_matrix.txt` and validated by:

```sh
alr exec -- tests/bin/jpeglib_proof_matrix --allow-open
```

The library-complete proof expansion matrix is closed for the current native
JPEG surface. Future feature additions should add SPARK-clean helper boundaries
to `proof/jpeglib_proof.gpr` before exposing new runtime-heavy public paths.
