"""Turn an FPGA project folder into a simulator program.

    project/                    project/sim_build/
      blinky.v        ──┐         boardsim_top.v   (generated wrapper)
      blinky.xdc      ──┼──▶      obj/boardsim     (the simulator, via Verilator)
      Makefile        ──┘

Steps:
  1. Read the Makefile for the top module and the source files.
  2. Read the .xdc to learn which of the design's ports sit on which pins.
  3. Write boardsim_top.v: it instantiates your top module and connects each
     port to the board part on that pin (board.py).
  4. Run Verilator on the wrapper + your sources + our Xilinx models +
     the harness (harness/sim_main.cpp). Verilator writes C++ and compiles it.

No Qt here, so it can be used from the command line (python -m boardsim)
and tested on its own.
"""

import re
from dataclasses import dataclass, field
from pathlib import Path

from . import board

HERE = Path(__file__).resolve().parent
MODELS = HERE / "models" / "xilinx_cells.v"
HARNESS = HERE / "harness" / "sim_main.cpp"
BUILD_DIR = "sim_build"
EXE_NAME = "boardsim"


# ---- reading the project -------------------------------------------------------

def _make_vars(project_dir: Path):
    """The simple `NAME = value` lines of the project's Makefile."""
    mk = project_dir / "Makefile"
    if not mk.exists():
        return {}
    text = mk.read_text(errors="replace").replace("\\\n", " ")
    out = {}
    for m in re.finditer(r"^\s*([A-Za-z_][A-Za-z0-9_]*)\s*[:?]?=\s*(.*?)\s*(?:#.*)?$", text, re.M):
        out.setdefault(m.group(1), m.group(2))
    return out


@dataclass
class Project:
    dir: Path
    top: str                 # top module name
    sources: list            # Verilog files, top first
    xdc: Path = None

    @property
    def build_dir(self):
        return self.dir / BUILD_DIR

    @property
    def exe(self):
        return self.build_dir / "obj" / EXE_NAME


def load_project(project_dir) -> Project:
    """Find the top module, the sources and the constraints, the same way
    the Makefile (openXC7.mk) does: PROJECT, TOP, TOP_VERILOG,
    ADDITIONAL_SOURCES and XDC."""
    d = Path(project_dir).resolve()
    v = _make_vars(d)
    # Without a Makefile, guess the project name from the .xdc (blinky.xdc
    # -> module blinky), else from the folder.
    xdcs = sorted(d.glob("*.xdc"))
    project = v.get("PROJECT", xdcs[0].stem if len(xdcs) == 1 else d.name)
    top = v.get("TOP_MODULE", v.get("TOP", project)).replace("${PROJECT}", project)
    top_file = v.get("TOP_VERILOG", f"{top}.v").replace("${TOP}", top).replace("${PROJECT}", project)
    sources = []
    if (d / top_file).exists():
        sources.append(d / top_file)
        sources += [d / s for s in v.get("ADDITIONAL_SOURCES", "").split() if (d / s).exists()]
    else:                                    # no usable Makefile: every .v/.sv here
        sources = sorted(p for p in d.iterdir() if p.suffix in (".v", ".sv"))
    xdc_name = v.get("XDC", f"{project}.xdc").replace("${PROJECT}", project)
    xdc = d / xdc_name if (d / xdc_name).exists() else (xdcs[0] if xdcs else None)
    return Project(d, top, sources, xdc)


# ---- constraints ----------------------------------------------------------------

_PORT = r"\[\s*get_ports\s+(?:\{\s*([^}]+?)\s*\}|([^\]\s]+))\s*\]"
_PIN_LINE = re.compile(r"set_property\s+PACKAGE_PIN\s+(\w+)\s+" + _PORT, re.I)
_DICT_LINE = re.compile(r"set_property\s+-dict\s+\{([^}]*)\}\s+" + _PORT, re.I)


def parse_xdc(text: str):
    """Returns {port: pin}, where port is "clk" or "led[0]". Handles both
    `set_property PACKAGE_PIN R14 [get_ports {led[0]}]` and the
    `-dict { PACKAGE_PIN R14 IOSTANDARD LVCMOS33 }` style."""
    ports = {}
    for raw in text.splitlines():
        line = raw.split("#", 1)[0]
        m = _PIN_LINE.search(line)
        if m:
            ports[(m.group(2) or m.group(3)).strip()] = m.group(1).upper()
            continue
        m = _DICT_LINE.search(line)
        if m:
            pin = re.search(r"PACKAGE_PIN\s+(\w+)", m.group(1), re.I)
            if pin:
                ports[(m.group(2) or m.group(3)).strip()] = pin.group(1).upper()
    return ports


def split_port(port: str):
    """"led[3]" -> ("led", 3), "clk" -> ("clk", None)."""
    m = re.fullmatch(r"\\?([A-Za-z_][\w$]*)\s*(?:\[(\d+)\])?", port.strip())
    if not m:
        raise ValueError(f"can't read port name {port!r}")
    return m.group(1), (int(m.group(2)) if m.group(2) is not None else None)


# ---- the top module's ports -------------------------------------------------------

def module_ports(source_text: str, module: str):
    """Names of the ports of `module` (from its header), or None if the
    header can't be found. A light parse, enough to know which .xdc ports
    really exist on the design."""
    text = re.sub(r"//[^\n]*|/\*.*?\*/", " ", source_text, flags=re.S)
    m = re.search(rf"\bmodule\s+{re.escape(module)}\b\s*(#\s*\((?:[^()]|\([^()]*\))*\)\s*)?\((.*?)\)\s*;",
                  text, re.S)
    if not m:
        return None
    names = []
    for piece in m.group(2).split(","):
        piece = re.sub(r"\[[^\]]*\]", " ", piece)
        words = re.findall(r"[A-Za-z_][\w$]*", piece)
        if words:
            names.append(words[-1])
    return names


# ---- the wrapper ------------------------------------------------------------------

@dataclass
class Wrapper:
    verilog: str
    warnings: list = field(default_factory=list)
    used: dict = field(default_factory=dict)     # board pin label -> design port


def make_wrapper(project: Project) -> Wrapper:
    """Write the Verilog that puts `project.top` on the virtual board."""
    warnings = []
    xdc = parse_xdc(project.xdc.read_text(errors="replace")) if project.xdc else {}
    if not project.xdc:
        warnings.append("no .xdc file: the design isn't connected to anything on the board")

    known = None
    for src in project.sources:
        known = module_ports(src.read_text(errors="replace"), project.top)
        if known is not None:
            break

    # Group the xdc entries by port name, so led[0..3] becomes one 4-bit wire.
    widths = {}       # port -> width (1 for scalar ports)
    scalar = {}       # port -> True if it was written without [n]
    links = []        # (port, bit or None, BoardPin)
    used = {}
    for spec, pin in xdc.items():
        try:
            name, bit = split_port(spec)
        except ValueError as e:
            warnings.append(str(e))
            continue
        if known is not None and name not in known:
            warnings.append(f"{project.xdc.name}: port {spec} is not a port of module {project.top}; ignored")
            continue
        widths[name] = max(widths.get(name, 1), (bit or 0) + 1)
        scalar[name] = bit is None
        bp = board.PINS.get(pin)
        if bp is None:
            warnings.append(f"pin {pin} ({spec}) isn't part of the simulated board; it's left unconnected")
            continue
        if bp.signal:
            links.append((name, bit, bp))
            used[bp.label] = spec

    lines = [
        "// Generated by boardsim (boardsim/build.py) from "
        f"{project.xdc.name if project.xdc else 'no .xdc'}. Don't edit: it is rewritten on every simulation.",
        "//",
        f"// Puts module {project.top} on a virtual PYNQ-Z2. The bs_* ports are the",
        "// board; the harness (boardsim/harness/sim_main.cpp) drives and watches them.",
        "`timescale 1ns/1ps",
        "/* verilator lint_off UNUSEDSIGNAL */",
        "/* verilator lint_off UNDRIVEN */",
        "/* verilator lint_off PINMISSING */",
        "module boardsim_top (",
    ]
    lines.append(",\n".join(
        f"    {d:<6} wire " + (f"[{w - 1}:0] " if w > 1 else "") + name
        for name, (d, w) in board.BOARD_PORTS.items()))
    lines += [
        ");",
        "    // The design's ports, as named in the .xdc",
    ]
    for name, w in widths.items():
        lines.append("    wire " + (f"[{w - 1}:0] " if w > 1 or not scalar[name] else "") + name + ";")
    lines.append("")

    driven = set()
    for name, bit, bp in links:
        ref = name if bit is None else f"{name}[{bit}]"
        if bp.direction == "in":
            src = bp.signal if bp.bit is None else f"{bp.signal}[{bp.bit}]"
            lines.append(f"    assign {ref} = {src};   // {bp.label}")
        else:
            dst = bp.signal if bp.bit is None else f"{bp.signal}[{bp.bit}]"
            lines.append(f"    assign {dst} = {ref};   // {bp.label}")
            driven.add((bp.signal, bp.bit))

    uses_clock = any(bp.signal == "bs_clk125" for _, _, bp in links)
    lines.append(f"    assign bs_has_clock = 1'b{int(uses_clock)};")
    driven.add(("bs_has_clock", None))

    # Board outputs nothing drives read as 0.
    for sig, (d, w) in board.BOARD_PORTS.items():
        if d != "output":
            continue
        for b in (range(w) if w > 1 else [None]):
            if (sig, b) not in driven:
                lines.append(f"    assign {sig if b is None else f'{sig}[{b}]'} = 1'b0;")

    lines += ["", f"    {project.top} dut ("]
    lines.append(",\n".join(f"        .{n}({n})" for n in widths))
    lines += ["    );", "endmodule", ""]
    return Wrapper("\n".join(lines), warnings, used)


# ---- Verilator --------------------------------------------------------------------

def verilator_command(project: Project, jobs=0):
    """The command that builds project.exe. Run it in project.build_dir after
    write_wrapper()."""
    b = project.build_dir
    return [
        "verilator",
        "--cc", "--exe", "--build",       # C++ model + our main(), then compile it
        "--timing",                       # support `#delay` (clocks, PLL models)
        "--trace",                        # allow recording waveforms (VCD)
        "-j", str(jobs),                  # 0 = use every CPU core
        "-O3", "--x-assign", "fast", "--x-initial", "fast",
        "-Wno-fatal",                     # warnings are shown, they don't stop the build
        # ...except these two, which are normal in FPGA code and would bury
        # the useful ones: "8 bits assigned to 9 bits" (yosys allows it
        # silently) and "primitive pin left unconnected".
        "-Wno-WIDTH", "-Wno-PINMISSING",
        "--timescale", "1ns/1ps",         # for files without `timescale
        "--top-module", "boardsim_top",
        "-Mdir", str(b / "obj"),
        "-o", EXE_NAME,
        "-CFLAGS", "-O2",
        "-MAKEFLAGS", "-s",               # don't print every compiler command
        str(b / "boardsim_top.v"),
        str(MODELS),
        *[str(s) for s in project.sources],
        str(HARNESS),
    ]


def write_wrapper(project: Project) -> Wrapper:
    w = make_wrapper(project)
    project.build_dir.mkdir(exist_ok=True)
    (project.build_dir / "boardsim_top.v").write_text(w.verilog)
    (project.build_dir / ".gitignore").write_text("*\n")
    return w
