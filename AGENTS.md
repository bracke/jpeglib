# Agent instructions — jpeglib

Native Ada JPEG decoding and encoding library.

This crate pins its GNAT toolchain via Alire (`gnat_native = "^15"`). Build and test with `alr`, not
system GNAT / GPRBuild / GNATprove / GNATdoc tools on `PATH` — `alr exec -- gnatls --version` must report the pinned GNAT.

```sh
alr build
```

For standalone Ada diagnostics, use [the probe project](CONTRIBUTING.md#standalone-diagnostics)
to keep compiler outputs under `obj/probes/`. Avoid running bare `gnatmake` in the repository root.

## Ada automation

Use Ada 2022 for automation, including builds, tests, fixture generators,
benchmarks, release checks and CI helpers. Do not create, generate, restore
or run scripts. This includes temporary wrappers and inline interpreter
commands. Use the existing compiled tools and pass arguments directly.
If a tool is missing, implement it in Ada and document how to build and
test it. Keep test inputs as data and use compiled helpers for executable
fixtures.
