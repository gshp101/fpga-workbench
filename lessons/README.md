# Lessons

A course of twelve short FPGA exercises, built into the IDE. Each lesson
explains one idea, gives you a starting project with the interesting part
left out, and checks your answer automatically in a simulator. Every lesson
ends with a design you can run on the simulated board and on the real
PYNQ-Z2.

The lessons go from switches and LEDs to drawing over video, which is the
road to the HDMI pass-through and overlay:

| # | Lesson | You write | It runs on the board as |
|---|---|---|---|
| 1 | Wires | `assign` | switches and buttons light LEDs |
| 2 | Logic gates | `& \| ^ ~`, reduction, replication | LEDs show AND/OR/XOR of buttons |
| 3 | Choosing | `always @(*)`, `case`, avoiding latches | switches pick an LED and LD4's colour |
| 4 | Clocks and counters | flip-flops, `<=`, parameters | a binary counter ticking 4 times a second |
| 5 | Buttons | synchronizer, edge detector | a press counter |
| 6 | Debouncing | a reusable `debounce` module | a press counter that works with real, bouncy buttons |
| 7 | State machines | a Moore FSM | a combination lock (BTN0, BTN2, BTN1, BTN3) |
| 8 | PWM | a `pwm` module | dimmed and breathing LEDs |
| 9 | Video timing | the 640×480 raster | a test picture on HDMI OUT |
| 10 | Drawing | colour as a function of (x, y), signed maths | checkerboard, stripes, disc, gradient |
| 11 | Animation | per-frame updates | a bouncing box |
| 12 | Overlay | a sprite ROM, scaling, transparency | a sprite bouncing over colour bars |

They were written for this repository. The ideas follow the usual path
taken by good free tutorials such as HDLBits, Project F and ZipCPU's
beginner's tutorial, which are worth reading alongside.

## Using them in the IDE

![The Lessons tab, with lesson 12 passed and running on the simulated board](screenshot.png)

Open the **Lessons** tab (next to Project, or **Lessons ▸ Show Lessons**).

1. Pick a lesson and read it.
2. **Start Lesson** copies its starting project to `my-lessons/NN-name/`
   at the top of the repository and opens the file you need to change.
   That folder is yours: Build, Simulate and Program work on it like on any
   project, and starting a lesson again never overwrites it.
3. **Check** (⌘⇧C, or the toolbar's **Check My Work**) compiles the
   lesson's checker with your files and runs it. The panel shows what's
   wrong, with the first few failing cases; the Output tab has the rest.
   Syntax errors land in Problems as usual and are clickable.
4. **Hint** reveals the hints one at a time, at the bottom of the lesson.
   **Solution…** opens the reference solution read-only next to your file.
5. **Lessons ▸ Start This Lesson Over…** moves your folder to
   `my-lessons/.old/` (nothing is deleted) and gives you a fresh copy.

Passed lessons get a ✔ in the list. Progress and hints seen are kept in
`my-lessons/progress.json`. `my-lessons/` is not ignored by git, so you can
commit your work if you like.

## From the command line

Inside `nix develop` (for Verilator):

```sh
python -m lessons list                 # the lessons, ✔ = passed, • = started
python -m lessons start 3              # copy lesson 3 to my-lessons/03-choosing
python -m lessons check 3              # check my-lessons/03-choosing
python -m lessons check 3 --solution   # check the reference solution
```

## How a lesson is put together

```
lessons/NN-name/
  lesson.md        the text shown in the IDE (Markdown)
  lesson.json      title, top module, the files you edit, the checker's
                   sources, files copied in from elsewhere, the hints
  project/         the starting project: Makefile, .xdc, starter .v files
  solution/        the reference version of each file you edit
  check/tb.sv      the checker
lessons/common/
  check.svh        the checkers' tiny test framework
  hdmi_out.v       TMDS encoders + serializers, shared by the video lessons
```

The **checker** is a SystemVerilog testbench: a module `tb` that
instantiates your design (usually the one module you wrote, with small
parameters so it runs fast), drives its inputs, and compares the outputs
with its own model. It includes `check.svh` and reports with `check()`,
`fail()` and `done()`, which print `TEST`, `FAIL` and `RESULT` lines that
`check.py` reads. Verilator's `--binary` mode compiles the testbench and
your files into one program (`my-lessons/NN-name/check_build/`), which runs
in your lesson folder so `$readmemh` finds your files.

Lesson projects sit two folders below the repository root, so their
Makefiles include `../../hdl/openXC7.mk` and share `../../hdl/chipdb`.
Video lessons copy the clock, encoder and serializer files from
`hdl/hdmi-colorbars-pynq-z2/`, and later lessons copy earlier lessons'
solutions (lesson 10 gets lesson 9's `video_timing.v`), listed under
`"copy"` in `lesson.json`.

To add a lesson, copy a folder, renumber it, and run the tests:
`lessons/test_lessons.py` checks that every lesson is complete, that every
solution passes, that every starting project fails, and that a typical
mistake in each lesson is caught.
