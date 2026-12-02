{
  # `nix develop` here gives Python with PySide6 (the IDE), pyftdi (the JTAG
  # programmer) and pytest, plus Verilator so the simulator tests run too.
  # Then ./ide.sh starts the IDE.
  # The FPGA toolchain itself is the separate flake in ./toolchain; the IDE
  # enters it on its own when you press Build.
  description = "FPGA Workbench: PySide6 IDE + JTAG programmer for the PYNQ-Z2";
  inputs.nixpkgs.url = "nixpkgs/nixos-unstable";
  outputs = { self, nixpkgs }:
    let
      systems = [ "aarch64-darwin" "x86_64-darwin" "x86_64-linux" "aarch64-linux" ];
      forAll = f: nixpkgs.lib.genAttrs systems (s: f nixpkgs.legacyPackages.${s});
      python = pkgs: pkgs.python3.withPackages (p: [ p.pyside6 p.pyftdi p.pytest ]);
    in {
      devShells = forAll (pkgs: {
        default = pkgs.mkShell { packages = [ (python pkgs) pkgs.verilator ]; };
        # Just Verilator (plus the C++ compiler mkShell brings), for the IDE's
        # Simulate and lesson Check.  Kept out of ./toolchain on purpose; see
        # toolchain/PATCHES.md.
        sim = pkgs.mkShell { packages = [ pkgs.verilator ]; };
      });
    };
}
