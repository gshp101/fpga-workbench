"""Guided lessons: a series of small FPGA exercises with automatic checks.

    lessons/
      NN-name/              one folder per lesson
        lesson.md           the explanation and the task (shown in the IDE)
        lesson.json         title, which files you edit, the checker, hints
        project/            the starting point: Makefile, .xdc, starter .v
        solution/           a reference solution for the files you edit
        check/tb.sv         the checker: a testbench run with Verilator
      common/               files shared by several lessons
      catalog.py            finding lessons, starting one, saving progress
      check.py              building and running a checker, reading its result
      __main__.py           command line: python -m lessons ...

Your own work goes in my-lessons/NN-name/ at the top of the repository: a
normal project folder you can Build, Simulate and Program like any other.
No Qt here, so it can be used and tested without the IDE.
"""
