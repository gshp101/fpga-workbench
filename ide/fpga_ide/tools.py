"""Everything the IDE knows about the outside world, kept free of widgets so
it is easy to read and to test:

  * where the repository's pieces live
  * how to get the openXC7 toolchain's environment out of Nix
  * the command lines for Build / Program / Scan
  * turning tool output into clickable "problems"
"""

import os
import re
import shutil
import sys
from dataclasses import dataclass
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
TOOLCHAIN_FLAKE = REPO / "toolchain"
JTAGPROG = REPO / "jtagprog"
HDL = REPO / "hdl"
TEMPLATE = HDL / "blinky-pynq-z2"

# The simulator package (boardsim/) sits next to ide/ at the top of the repository.
if str(REPO) not in sys.path:
    sys.path.insert(0, str(REPO))

TEXT_SUFFIXES = {".v", ".sv", ".vh", ".svh", ".xdc", ".mk", ".md", ".txt",
                 ".py", ".tcl", ".json", ".yaml", ".yml", ".nix", ".sh", ".mem"}


def is_text_file(path: Path):
    return path.suffix.lower() in TEXT_SUFFIXES or path.name in ("Makefile", "README")


# ---- toolchain environment -------------------------------------------------
#
# The toolchain lives in a Nix dev shell.  Starting `nix develop` costs a few
# seconds, so we do it once: run `env -0` inside the shell, keep the result,
# and launch make with that environment from then on.

def toolchain_env_command(flake=TOOLCHAIN_FLAKE):
    return ["nix", "develop", str(flake), "--command", "env", "-0"]


def parse_env0(data: bytes):
    env = {}
    for item in data.split(b"\0"):
        key, sep, value = item.decode("utf-8", "replace").partition("=")
        if sep and key and "\n" not in key:
            env[key] = value
    return env


def already_in_toolchain(environ=os.environ):
    """True when the IDE itself was started inside the openXC7 shell."""
    return "NEXTPNR_XILINX_DIR" in environ and "PRJXRAY_DB_DIR" in environ


# ---- commands --------------------------------------------------------------

def make_command(target=None):
    return ["make"] + ([target] if target else [])


PROGRAMMERS = ("jtagprog", "openFPGALoader")


def program_command(bitfile: Path, programmer="jtagprog"):
    """Returns (argv, needs_toolchain_env)."""
    if programmer == "openFPGALoader":
        return ["openFPGALoader", "-c", "ft2232", str(bitfile)], True
    return [sys.executable, "-u", str(JTAGPROG / "program.py"), str(bitfile)], False


def sim_command(argv, environ=os.environ):
    """Run a Verilator command line.  Verilator comes from the repository's own
    `sim` shell (flake.nix at the root), not the toolchain shell, so a Verilator
    problem can never stop Build.  If verilator is already on PATH (e.g. the IDE
    was started inside `nix develop`), it is used directly."""
    if which("verilator", environ):
        return list(argv)
    return ["nix", "develop", f"{REPO}#sim", "--command"] + list(argv)


def scan_command():
    return [sys.executable, "-u", str(JTAGPROG / "scan.py")]


def which(cmd, env):
    return shutil.which(cmd, path=env.get("PATH"))


# ---- projects --------------------------------------------------------------

def project_name(project_dir: Path):
    """PROJECT = ... from the Makefile, else the folder name."""
    mk = project_dir / "Makefile"
    if mk.exists():
        m = re.search(r"^\s*PROJECT\s*[:?]?=\s*(\S+)", mk.read_text(errors="replace"), re.M)
        if m:
            return m.group(1)
    return project_dir.name


def find_bitfile(project_dir: Path):
    bit = project_dir / f"{project_name(project_dir)}.bit"
    if bit.exists():
        return bit
    bits = sorted(project_dir.glob("*.bit"), key=lambda p: p.stat().st_mtime)
    return bits[-1] if bits else None


def new_project_from_template(dest: Path, name: str, template=TEMPLATE):
    """Copy the blinky project to dest/, renaming blinky -> name everywhere."""
    if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name):
        raise ValueError("A project name must be a Verilog identifier (letters, digits, _).")
    if dest.exists():
        raise FileExistsError(f"{dest} already exists")
    old = project_name(template)
    dest.mkdir(parents=True)
    for src in template.iterdir():
        if src.is_dir() or src.suffix in (".bit", ".json", ".fasm", ".frames", ".vcd"):
            continue
        text = src.read_text()
        text = re.sub(rf"\b{old}\b", name, text)
        (dest / src.name.replace(old, name)).write_text(text)
    # Projects one level below hdl/ share ../openXC7.mk and ../chipdb.
    if dest.parent.resolve() != template.parent.resolve():
        mk = dest / "Makefile"
        rel = os.path.relpath(template.parent, dest)
        mk.write_text(mk.read_text()
                      .replace("include ../openXC7.mk", f"include {rel}/openXC7.mk")
                      .replace("CHIPDB ?= ../chipdb", f"CHIPDB ?= {rel}/chipdb"))
    return dest


# ---- problems --------------------------------------------------------------

@dataclass
class Problem:
    severity: str        # "error" | "warning"
    message: str
    file: str = None
    line: int = None


# yosys:   blinky.v:12: ERROR: syntax error, unexpected ...
# yosys:   ERROR: Module `foo' referenced in module `blinky' ... is not part of the design.
# nextpnr: ERROR: no package pin 'X99' ... / Warning: ...
# make:    make: *** [Makefile:12: blinky.json] Error 1
_LOC = re.compile(r"(?P<file>[\w./+-]+\.(?:sv|svh|vh|v|xdc)):(?P<line>\d+)")
# Python (jtagprog): "RuntimeError: ...", and program.py's failure summary.
_ERR = re.compile(r"\b(ERROR|Error|error)\b|\*\*\*|^\w*(Error|Exception):|DONE stayed low")
_WARN = re.compile(r"\b(WARNING|Warning|warning)\b")


def classify(line: str):
    """Returns "error", "warning" or None for one line of tool output."""
    if _ERR.search(line):
        return "error"
    if _WARN.search(line):
        return "warning"
    return None


def location(line: str):
    m = _LOC.search(line)
    return (m.group("file"), int(m.group("line"))) if m else (None, None)


def parse_problem(line: str):
    sev = classify(line)
    if not sev:
        return None
    # make's own "*** [...] Error 1" just repeats an error above it.
    if line.startswith("make") and "***" in line:
        return None
    file, num = location(line)
    return Problem(sev, line.strip(), file, num)
