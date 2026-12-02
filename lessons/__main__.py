"""Lessons from the command line.

    python -m lessons list              the lessons, and which ones you passed
    python -m lessons start 3           copy lesson 3 to my-lessons/03-...
    python -m lessons check 3           check your my-lessons/03-... files
    python -m lessons check 3 --solution    check the reference solution

Run it where verilator is on PATH (inside `nix develop`).
"""

import argparse
import shutil
import sys
import tempfile
from pathlib import Path

from . import catalog, check


def check_solution(lesson):
    """Copy the starting project, put the solution files in, and check it."""
    with tempfile.TemporaryDirectory() as tmp:
        work = catalog.start(lesson, Path(tmp))
        for name in lesson.edit:
            shutil.copy2(lesson.solution(name), work / name)
        return check.run(lesson, work)


def main(argv=None):
    ap = argparse.ArgumentParser(prog="python -m lessons", description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("list")
    p = sub.add_parser("start")
    p.add_argument("lesson")
    p = sub.add_parser("check")
    p.add_argument("lesson")
    p.add_argument("--solution", action="store_true", help="check the reference solution instead")
    p.add_argument("-v", "--verbose", action="store_true", help="print all the checker's output")
    a = ap.parse_args(argv)

    if a.cmd == "list":
        progress = catalog.Progress()
        for lesson in catalog.all_lessons():
            mark = "✔" if progress.passed(lesson.id) else ("•" if catalog.is_started(lesson) else " ")
            print(f" {mark} {lesson.id:<20} {lesson.title}")
        return 0

    lesson = catalog.find(a.lesson)
    if a.cmd == "start":
        print(catalog.start(lesson))
        return 0

    if a.solution:
        result, output = check_solution(lesson)
    else:
        if not catalog.is_started(lesson):
            print(f"lesson {lesson.id} isn't started; run: python -m lessons start {a.lesson}")
            return 1
        result, output = check.run(lesson, lesson.work_dir())
        if result.passed:
            catalog.Progress().mark_passed(lesson.id)
    if a.verbose or not result.finished:
        print(output)
    for t in result.tests:
        print("test:", t)
    for f in result.failures:
        print("FAIL:", f)
    print(("PASSED: " if result.passed else "NOT YET: ") + result.summary)
    return 0 if result.passed else 1


if __name__ == "__main__":
    sys.exit(main())
