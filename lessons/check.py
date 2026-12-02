"""Run a lesson's checker against your files.

The checker is a testbench (lessons/NN-name/check/tb.sv). Checking is two
steps, the same two the IDE shows in its Output tab:

  1. compile:  Verilator turns tb.sv + your files into a program
               (my-lessons/NN-name/check_build/check)
  2. run:      the program exercises your design and prints TEST / FAIL /
               RESULT lines (see lessons/common/check.svh)

parse() turns that output into a Result. No Qt here; the IDE and the
command line (python -m lessons check 3) both use these functions.
"""

import subprocess
from dataclasses import dataclass, field
from pathlib import Path

from .catalog import COMMON, Lesson

BUILD_DIR = "check_build"
EXE = "check"


def build_dir(work_dir: Path):
    return Path(work_dir) / BUILD_DIR


def exe_path(work_dir: Path):
    return build_dir(work_dir) / "obj" / EXE


def missing_sources(lesson: Lesson, work_dir: Path):
    return [s for s in lesson.check_sources if not (Path(work_dir) / s).exists()]


def compile_command(lesson: Lesson, work_dir: Path, jobs=0):
    """Verilator, in --binary mode: the testbench is the whole program, no
    C++ main() of our own. Run it in build_dir(work_dir)."""
    w = Path(work_dir)
    return [
        "verilator",
        "--binary",                 # testbench + design -> one executable
        "--quiet",                  # no build statistics
        "--timing",                 # the testbench uses #delays and @(edges)
        "-j", str(jobs),
        "-Wno-fatal",               # warnings are shown; only errors stop it
        "-Wno-WIDTH", "-Wno-PINMISSING", "-Wno-TIMESCALEMOD",
        "--top-module", "tb",
        "-I" + str(COMMON),         # for `include "check.svh"
        "-Mdir", str(build_dir(w) / "obj"),
        "-o", EXE,
        "-CFLAGS", "-O1",           # the checkers are short: compile fast
        "-MAKEFLAGS", "-s",
        str(lesson.check_tb),
        *[str(w / s) for s in lesson.check_sources],
    ]


def run_command(work_dir: Path):
    """Runs the compiled checker. Run it in work_dir (some lessons read files there)."""
    return [str(exe_path(work_dir)), "+verilator+quiet"]


def prepare(work_dir: Path):
    d = build_dir(work_dir)
    d.mkdir(parents=True, exist_ok=True)
    (d / ".gitignore").write_text("*\n")
    return d


@dataclass
class Result:
    passed: bool = False
    finished: bool = False       # saw the RESULT line
    summary: str = ""
    failures: list = field(default_factory=list)
    tests: list = field(default_factory=list)


def parse(lines) -> Result:
    r = Result()
    for line in lines:
        line = line.strip()
        if line.startswith("TEST "):
            r.tests.append(line[5:])
        elif line.startswith("FAIL "):
            if line != "FAIL (more failures not shown)":
                r.failures.append(line[5:])
        elif line.startswith("RESULT "):
            r.finished = True
            r.passed = line.startswith("RESULT PASS")
            r.summary = line[7:].split(" ", 1)[-1]     # "64 checks", "3 of 64 checks failed"
    if not r.finished:
        r.summary = "the checker stopped before it finished"
    return r


def run(lesson: Lesson, work_dir: Path, timeout=600):
    """Compile and run the checker. Returns (Result, full output text)."""
    work_dir = Path(work_dir)
    missing = missing_sources(lesson, work_dir)
    if missing:
        return Result(summary="missing file(s): " + ", ".join(missing)), ""
    b = prepare(work_dir)
    c = subprocess.run(compile_command(lesson, work_dir), cwd=b, capture_output=True, text=True,
                       timeout=timeout)
    if c.returncode != 0:
        return Result(summary="the design didn't compile"), c.stdout + c.stderr
    r = subprocess.run(run_command(work_dir), cwd=work_dir, capture_output=True, text=True,
                       timeout=timeout)
    out = r.stdout + r.stderr
    return parse(out.splitlines()), c.stdout + c.stderr + out
