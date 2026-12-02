# Local changes to openXC7/toolchain-nix

This folder is a copy of https://github.com/openXC7/toolchain-nix at commit
`68a64b2137d6229599ae149f43c8dfa43235cd26` (MIT licence, see `LICENSE`),
with two changes so it builds on an Apple Silicon Mac:

1. **`flake.nix`**: `fpga-assembler` is removed from the dev shell's
   `buildInputs`. It is packaged for Linux only (its Bazel cache hash exists
   only for x86_64-linux). The Makefiles in `../hdl` use the older two-step
   `fasm2frames` + `xc7frames2bit` instead, which openXC7 says produce the
   same frames.
2. **`nix/nextpnr.nix`**: `-DUSE_OPENMP=ON` became `-DUSE_OPENMP=OFF`, because
   Apple's clang has no `omp.h`. nextpnr places and routes single-threaded,
   which is fine for designs this size.

Verilator for the board simulator is deliberately **not** in this shell. This
flake's pinned nixpkgs has no prebuilt Verilator for Apple Silicon, so Nix
compiled it from source, that failed, and the failure blocked every Build.
It comes from the `sim` shell in `../flake.nix` instead, whose newer nixpkgs
has it prebuilt.

To move to a newer upstream: copy the new upstream tree over this folder,
re-apply the edits above, and keep `flake.lock` from upstream.
