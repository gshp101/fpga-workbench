"""The list of lessons, and your copy of each one.

A lesson is a folder lessons/NN-name/ (see __init__.py). Starting a lesson
copies its project/ folder, plus any shared files it lists under "copy",
to my-lessons/NN-name/. From then on that folder is yours: the IDE opens it
like any project, and the checker tests the files in it.

Progress (which lessons passed, how many hints you have seen) is kept in
my-lessons/progress.json, so it travels with your work.
"""

import json
import shutil
import time
from dataclasses import dataclass, field
from pathlib import Path

LESSONS = Path(__file__).resolve().parent
REPO = LESSONS.parent
WORK = REPO / "my-lessons"
COMMON = LESSONS / "common"


@dataclass
class Lesson:
    id: str                  # folder name, e.g. "01-wires"
    dir: Path
    title: str
    summary: str
    top: str                 # project name and top module
    edit: list               # the files you write (have a solution)
    check_tb: Path
    check_sources: list      # file names, looked up in your work folder
    copy: list = field(default_factory=list)    # repo-relative files copied in at start
    hints: list = field(default_factory=list)

    @property
    def number(self):
        return int(self.id.split("-", 1)[0])

    @property
    def text(self):
        return (self.dir / "lesson.md").read_text(encoding="utf-8")

    def work_dir(self, work=WORK):
        return Path(work) / self.id

    def solution(self, name):
        return self.dir / "solution" / name


def load(lesson_dir: Path) -> Lesson:
    d = Path(lesson_dir)
    meta = json.loads((d / "lesson.json").read_text(encoding="utf-8"))
    return Lesson(
        id=d.name, dir=d, title=meta["title"], summary=meta.get("summary", ""),
        top=meta["top"], edit=meta["edit"],
        check_tb=d / meta["check"]["tb"], check_sources=meta["check"]["sources"],
        copy=meta.get("copy", []), hints=meta.get("hints", []))


def all_lessons(root=LESSONS):
    return [load(d) for d in sorted(Path(root).iterdir())
            if d.is_dir() and (d / "lesson.json").exists()]


def find(lesson_id, root=LESSONS):
    """By folder name ("01-wires") or number ("1", "01")."""
    for lesson in all_lessons(root):
        if lesson.id == lesson_id or lesson.id.split("-", 1)[0].lstrip("0") == str(lesson_id).lstrip("0"):
            return lesson
    raise KeyError(f"no lesson {lesson_id!r}")


# ---- your copy ---------------------------------------------------------------

def is_started(lesson: Lesson, work=WORK):
    return (lesson.work_dir(work) / "Makefile").exists()


def start(lesson: Lesson, work=WORK):
    """Copy the lesson's starting project into my-lessons/. Does nothing if
    it is already there, so your work is never overwritten."""
    dest = lesson.work_dir(work)
    if is_started(lesson, work):
        return dest
    dest.mkdir(parents=True, exist_ok=True)
    for src in sorted((lesson.dir / "project").iterdir()):
        if src.is_file():
            shutil.copy2(src, dest / src.name)
    for rel in lesson.copy:
        src = REPO / rel
        shutil.copy2(src, dest / src.name)
    return dest


def reset(lesson: Lesson, work=WORK):
    """Start over: move your folder aside to my-lessons/.old/ (nothing is
    deleted) and copy the starting project again. Returns the backup path."""
    dest = lesson.work_dir(work)
    backup = None
    if dest.exists():
        backup = Path(work) / ".old" / f"{lesson.id}-{time.strftime('%Y%m%d-%H%M%S')}"
        backup.parent.mkdir(parents=True, exist_ok=True)
        shutil.move(str(dest), str(backup))
    start(lesson, work)
    return backup


# ---- progress ----------------------------------------------------------------

class Progress:
    """my-lessons/progress.json: {"01-wires": {"passed": "2026-12-01 10:00", "hints": 1}}"""

    def __init__(self, work=WORK):
        self.path = Path(work) / "progress.json"
        try:
            self.data = json.loads(self.path.read_text())
        except (OSError, ValueError):
            self.data = {}

    def _save(self):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.path.write_text(json.dumps(self.data, indent=2, sort_keys=True) + "\n")

    def passed(self, lesson_id):
        return "passed" in self.data.get(lesson_id, {})

    def mark_passed(self, lesson_id):
        self.data.setdefault(lesson_id, {})["passed"] = time.strftime("%Y-%m-%d %H:%M")
        self._save()

    def hints_seen(self, lesson_id):
        return self.data.get(lesson_id, {}).get("hints", 0)

    def set_hints_seen(self, lesson_id, n):
        self.data.setdefault(lesson_id, {})["hints"] = n
        self._save()
