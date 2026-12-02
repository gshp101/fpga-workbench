"""Tests for the lessons: every lesson is complete, every reference solution
passes its checker, and every starting project fails it (so the checker
really checks something). The checker runs need verilator on PATH, which it
is in `nix develop` at the repository root."""

import json
import shutil
import subprocess

import pytest

from lessons import catalog, check
from lessons.__main__ import check_solution

LESSONS = catalog.all_lessons()
needs_verilator = pytest.mark.skipif(shutil.which("verilator") is None, reason="verilator not on PATH")


def test_lessons_are_numbered_in_order():
    assert [l.number for l in LESSONS] == list(range(1, len(LESSONS) + 1))


@pytest.mark.parametrize("lesson", LESSONS, ids=lambda l: l.id)
def test_lesson_is_complete(lesson, tmp_path):
    assert lesson.text.startswith(f"# Lesson {lesson.number}:")
    assert lesson.hints, "every lesson has hints"
    assert lesson.check_tb.exists()
    for name in lesson.edit:
        assert (lesson.dir / "project" / name).exists(), f"starter {name}"
        assert lesson.solution(name).exists(), f"solution {name}"
    for rel in lesson.copy:
        assert (catalog.REPO / rel).exists(), rel
    work = catalog.start(lesson, tmp_path)
    assert (work / f"{lesson.top}.v").exists()
    assert (work / f"{lesson.top}.xdc").exists()
    assert f"PROJECT = {lesson.top}" in (work / "Makefile").read_text()
    assert check.missing_sources(lesson, work) == []
    # Everything the Makefile builds is there.
    mk = (work / "Makefile").read_text()
    for line in mk.splitlines():
        if line.startswith("ADDITIONAL_SOURCES"):
            for src in line.split("=", 1)[1].split():
                assert (work / src).exists(), src
    # The Makefile's include paths work from my-lessons/NN-name/.
    assert "include ../../hdl/openXC7.mk" in mk


def test_start_never_overwrites_and_reset_keeps_a_backup(tmp_path):
    lesson = LESSONS[0]
    work = catalog.start(lesson, tmp_path)
    mine = work / lesson.edit[0]
    mine.write_text("my work")
    catalog.start(lesson, tmp_path)
    assert mine.read_text() == "my work"
    backup = catalog.reset(lesson, tmp_path)
    assert (backup / lesson.edit[0]).read_text() == "my work"
    assert mine.read_text() != "my work"


def test_progress(tmp_path):
    p = catalog.Progress(tmp_path)
    assert not p.passed("01-wires")
    p.mark_passed("01-wires")
    p.set_hints_seen("02-gates", 2)
    p = catalog.Progress(tmp_path)
    assert p.passed("01-wires") and p.hints_seen("02-gates") == 2
    assert "01-wires" in json.loads((tmp_path / "progress.json").read_text())


def test_find():
    assert catalog.find("3").id.startswith("03-")
    assert catalog.find("03").id == catalog.find(LESSONS[2].id).id


def test_parse_results():
    r = check.parse(["- V e r i l a t i o n", "TEST a", "FAIL led should be 1", "RESULT FAIL 1 of 4 checks failed"])
    assert (r.passed, r.finished, r.tests, r.failures) == (False, True, ["a"], ["led should be 1"])
    assert r.summary == "1 of 4 checks failed"
    assert check.parse(["RESULT PASS 4 checks"]).passed
    r = check.parse(["%Error: wires.v:3:1: syntax error"])
    assert not r.passed and not r.finished


@needs_verilator
@pytest.mark.parametrize("lesson", LESSONS, ids=lambda l: l.id)
def test_solution_passes(lesson):
    result, output = check_solution(lesson)
    assert result.passed, output[-3000:]


@needs_verilator
@pytest.mark.parametrize("lesson", LESSONS, ids=lambda l: l.id)
def test_starter_fails(lesson, tmp_path):
    work = catalog.start(lesson, tmp_path)
    result, output = check.run(lesson, work)
    assert result.finished, output[-3000:]       # it compiles...
    assert not result.passed                     # ...but doesn't do the job yet
    assert result.failures


# Plausible wrong answers, to make sure the checkers catch them.
MISTAKES = {
    "01-wires": ("wires.v", "assign led[0] = sw[0];", "assign led[0] = sw[1];"),
    "02-gates": ("gates.v", "btn[0] ^ btn[1],", "btn[0] | btn[1],"),
    "04-counters": ("ticker.v", "if (cycles == TICKS - 1) begin", "if (cycles == TICKS) begin"),
    "05-buttons": ("press_counter.v", "wire [3:0] pressed = btn_sync & ~btn_last;", "wire [3:0] pressed = btn_sync;"),
    "06-debounce": ("debounce.v", "end else if (stable == STABLE_CYCLES - 1) begin", "end else if (1) begin"),
    "07-state-machines": ("lock_fsm.v", "else if (press != 0)  state <= GOT0;\n            GOT2", "\n            GOT2"),
    "08-pwm": ("pwm.v", "out     <= (counter < duty);", "out     <= (counter <= duty);"),
    "09-video-timing": ("video_timing.v", "(x < H_VISIBLE + H_FRONT + H_SYNC)", "(x <= H_VISIBLE + H_FRONT + H_SYNC)"),
    "10-drawing": ("pattern.v", "wire signed [10:0] dx = $signed({1'b0, x}) - 11'sd320;", "wire [10:0] dx = x - 11'd320;"),
    "11-animation": ("bouncer.v", "if (box_x <= SPEED)", "if (box_x < SPEED)"),
    "12-overlay": ("sprite.v", "wire [3:0] col = dx[5:2];", "wire [3:0] col = dx[3:0];"),
}


@needs_verilator
@pytest.mark.parametrize("lesson_id", sorted(MISTAKES))
def test_checker_catches_a_mistake(lesson_id, tmp_path):
    lesson = catalog.find(lesson_id)
    name, old, new = MISTAKES[lesson_id]
    work = catalog.start(lesson, tmp_path)
    for n in lesson.edit:
        shutil.copy2(lesson.solution(n), work / n)
    text = (work / name).read_text()
    assert old in text
    (work / name).write_text(text.replace(old, new, 1))
    result, output = check.run(lesson, work)
    assert result.finished and not result.passed, output[-3000:]
