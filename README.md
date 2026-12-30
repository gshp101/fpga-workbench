# FPGA Workbench

<img src="icon.png" width="128" alt="FPGA Workbench icon">

Everything for learning FPGA design on a Mac with the **TUL PYNQ-Z2**
(Zynq XC7Z020), in one repository:

| Folder | What it is |
|---|---|
| `ide/` | A small IDE written in Python + PySide6 (Qt): project files, Verilog/XDC editor, **Build**, **Program**, **Scan**, **Simulate**, clickable errors, waveform viewer |
| `boardsim/` | A virtual PYNQ-Z2: Verilator runs your design while the IDE shows the LEDs, buttons, switches and a monitor on HDMI OUT (see `boardsim/README.md`) |
| `lessons/` | Twelve guided exercises, from wiring LEDs to drawing over video, checked automatically in the IDE's **Lessons** tab (see `lessons/README.md`) |
| `jtagprog/` | Our own JTAG programmer (pyftdi, FT2232H MPSSE): `scan.py` lists the chain, `program.py` loads a `.bit` |
| `toolchain/` | The open-source openXC7 toolchain (yosys + nextpnr-xilinx + prjxray) as a Nix flake, patched for Apple Silicon (see `toolchain/PATCHES.md`) |
| `hdl/` | FPGA projects. `blinky-pynq-z2/` is the first one and the template for new ones; `hdmi-colorbars-pynq-z2/` sends a test picture out of HDMI OUT; `hdmi-passthrough-pynq-z2/` passes HDMI IN through to HDMI OUT. `openXC7.mk` holds the shared build rules |

Everything runs natively on Apple Silicon; no Vivado, VM or Docker.

## Why Nix?

Nix is a package manager that installs each package into its own folder
under `/nix/store`, pinned to exact versions, and gives you a shell
(`nix develop`) in which only those packages are on your PATH. We use it
because:

- **It is the only way the open FPGA toolchain runs on a Mac.** Xilinx's own
  tool, Vivado, has no macOS version, and there are no Homebrew packages for
  nextpnr-xilinx, the prjxray database tools or the FASM tools. openXC7 ships
  the whole set (yosys, nextpnr-xilinx, prjxray, fasm, openFPGALoader) as a
  Nix flake, and that is what `toolchain/` is.
- **It builds the same toolchain every time.** `toolchain/flake.lock` pins
  every input, so a fresh Mac, or this Mac a year from now, gets exactly the
  versions this repository was tested with. Tools that must agree with each
  other, such as nextpnr and its chip database, can't drift apart.
- **It stays out of the rest of your Mac.** Nothing is installed into
  `/usr/local` or Homebrew, so it can't clash with other Python or compiler
  versions you use. Leaving the shell takes the tools off your PATH, and
  uninstalling Nix removes all of it.
- **The patches live in the repository.** The two Apple Silicon fixes are
  ordinary edits in `toolchain/` (see `toolchain/PATCHES.md`), not steps you
  have to remember.

The IDE and programmer only need Python, PySide6 and pyftdi, so for those
Nix is just a convenience. Step 4 below shows a venv alternative.

## Fresh installation

You need: an Apple Silicon Mac, several GB of free disk, and an hour or two
for the first toolchain build (Nix compiles nextpnr and friends once, then
caches them).

### 1. Install Nix

Use the Determinate Systems installer, which turns on flakes for you:

```sh
curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix | sh -s -- install
```

Open a new Terminal window afterwards so `nix` is on your PATH. (With the
official installer instead, add `experimental-features = nix-command flakes`
to `~/.config/nix/nix.conf`.)

### 2. Get this repository

```sh
cd ~/Documents
git clone <this repository's URL> fpga-workbench
cd fpga-workbench
```

Nix flakes only see files that git tracks, so after adding new files under
`toolchain/` run `git add` before `nix develop`.

### 3. Build the FPGA toolchain (once)

```sh
nix develop ./toolchain --command bash -c 'yosys -V && nextpnr-himbaechel --version && which nextpnr-xilinx fasm2frames xc7frames2bit'
```

The first run builds nextpnr, prjxray and the FASM tools from source; later
runs start in seconds. It should print the yosys and nextpnr
versions and three paths. (`nextpnr-xilinx` is a wrapper that needs a chip database, so
ask `nextpnr-himbaechel`, the real binary, for the version.) You can skip this step and let the IDE do it on your
first Build, but the IDE's output is quieter while Nix works, so the first
time is nicer in Terminal.

### 4. Set up the IDE and programmer

**With Nix (recommended, nothing else to install):**

```sh
nix develop          # Python with PySide6, pyftdi and pytest
./ide.sh
```

**Without Nix for the Python side** (if Nix's PySide6 gives you trouble):

```sh
brew install libusb                  # pyftdi needs it
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
./ide.sh                             # uses .venv automatically
```

Check everything with `python -m pytest` at the repository root (inside
`nix develop`, or `.venv/bin/python -m pytest`). No board is needed: the
programmer is tested against a simulated JTAG chain and the IDE runs its
tests on fake builds.

### 5. Set up the board

- Boot-mode jumper **JP1** on **JTAG**, power jumper **J9** on **USB**.
- Connect the micro-USB port labelled PROG/UART (J8) to the Mac.
- No driver setup is needed: on current macOS, pyftdi and openFPGALoader open
  the board's JTAG channel without sudo, even though macOS also shows it as
  `/dev/cu.usbserial-…`. If a future macOS blocks this, pyftdi reports a USB
  access or busy error; try running the IDE with sudo first.

## Starting the IDE without Terminal

`ide.sh` finds Python and Nix on its own, so it works where there is no
shell setup, such as Finder, the Dock or Automator. Pick one:

**A Mac app (double-click, keep in the Dock):**

```sh
./make-app.sh        # creates ~/Applications/FPGA Workbench.app with the icon
```

The app just runs this checkout's `ide.sh`, so `git pull` updates it. Run
`make-app.sh` again if you move the repository. Its output goes to
`~/Library/Logs/fpga-workbench.log`.

**Automator:** either add a *Launch Application* action and choose
FPGA Workbench, or add a *Run Shell Script* action with:

```sh
~/Documents/fpga-workbench/ide.sh >/dev/null 2>&1 &
```

The trailing `&` lets the Automator workflow finish while the IDE keeps
running.

The first launch without a `.venv` enters the repository's Nix shell, which
can take a minute while Nix downloads PySide6. Later launches take a few
seconds.

## Using the IDE

`./ide.sh` opens the last project, or `hdl/blinky-pynq-z2` the first time.
`./ide.sh path/to/project` opens a specific one.

- **Build** (⌘B) saves your files and runs `make` in the project folder,
  inside the toolchain's Nix shell. The IDE enters that shell once per session
  and reuses it, so later builds start straight away. The first build of a
  project also generates the XC7Z020 chip database into `hdl/chipdb/`, which
  takes a few minutes once.
- **Program FPGA** (⌘R) builds if anything changed, then loads the `.bit`
  with your programmer (`jtagprog/program.py`), or with openFPGALoader if you
  picked it under **Device**. Double-clicking a `.bit` in the file list
  programs that file without building.
- **Scan JTAG Chain** runs `jtagprog/scan.py`: on a PYNQ-Z2 you should see the
  ARM DAP (0x4ba00477) and the XC7Z020.
- Errors and warnings go to the **Problems** tab. Click a line in **Output**
  or double-click a problem that names `file.v:12` to jump to it.
- **Simulate** (⌘⇧R) runs the design on a virtual board instead: the
  **Board** panel lights the LEDs, lets you press buttons and flip switches,
  and the **HDMI Monitor** panel shows what HDMI OUT sends. It runs slower
  than the real chip (blinky at ~1/10 speed, HDMI at ~1 picture a second).
  **Record** saves a waveform (`waves.vcd`) and opens it in the viewer;
  double-click any `.vcd` to open it. Verilator comes from the repository's own
  `sim` Nix shell (`nix develop .#sim`), separate from the FPGA toolchain, so
  the first Simulate may take a minute while Nix downloads it. Details in `boardsim/README.md`.
- **Lessons** (the tab next to Project): a course of twelve exercises, from
  switches and LEDs to drawing a sprite over video. **Start Lesson** copies a
  starting project to `my-lessons/`, **Check** (⌘⇧C) tests your answer in a
  simulator and says what's wrong, and **Hint** and **Solution…** help when
  you're stuck. Details in `lessons/README.md`.
- **File ▸ New Project** copies the blinky project under a new name (renaming
  the module, files and Makefile), so every new design starts from one that
  builds.

The build flow behind the button is the plain Makefile, so `make` in
`nix develop ./toolchain` does exactly the same from Terminal:

```
blinky.v ──yosys──▶ blinky.json ──nextpnr-xilinx──▶ blinky.fasm
          ──fasm2frames──▶ blinky.frames ──xc7frames2bit──▶ blinky.bit
```

## Where the code is

`ide/fpga_ide/`:

| File | Role |
|---|---|
| `tools.py` | No Qt: paths, the commands for each button, Nix environment capture, error parsing, new-project template. Start here to change what a button runs |
| `mainwindow.py` | The window, menus, toolbar, and the step runner that chains Build → Program |
| `runner.py` | Runs one tool at a time with QProcess and streams its output |
| `simpanel.py` | The simulated board, the HDMI monitor and the Run/Pause/Record controls |
| `lessonpanel.py` | The Lessons tab (the lessons themselves and their checker are in `lessons/`) |
| `waveview.py` | The waveform (.vcd) viewer |
| `editor.py` | The code editor (line numbers, indentation) |
| `highlight.py` | Verilog, XDC and Makefile syntax colours |
| `icons/` | The app icon: `app.svg` is the source, `app.png` and `app.icns` are rendered from it (`icon.png` at the root is a 512 px copy) |

## Licences

`toolchain/` is from openXC7/toolchain-nix (MIT). `hdl/openXC7.mk` is from
openXC7/demo-projects (BSD-3-Clause, `hdl/LICENSE.openXC7-demo-projects`).
