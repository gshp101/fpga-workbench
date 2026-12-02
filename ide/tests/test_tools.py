from pathlib import Path

from fpga_ide import tools


def test_parse_yosys_error():
    p = tools.parse_problem("blinky.v:12: ERROR: syntax error, unexpected TOK_ID")
    assert (p.severity, p.file, p.line) == ("error", "blinky.v", 12)


def test_parse_warning_without_location():
    p = tools.parse_problem("Warning: unused net count[3]")
    assert p.severity == "warning" and p.file is None


def test_make_summary_line_is_not_a_problem():
    assert tools.parse_problem("make: *** [Makefile:20: blinky.json] Error 1") is None
    assert tools.parse_problem("Info: placed 30 cells") is None


def test_parse_env0():
    env = tools.parse_env0(b"A=1\0B=x=y\0MULTI=line1\nline2\0")
    assert env == {"A": "1", "B": "x=y", "MULTI": "line1\nline2"}


def test_template_project(tmp_path):
    assert tools.project_name(tools.TEMPLATE) == "blinky"
    dest = tools.new_project_from_template(tmp_path / "counter", "counter")
    assert sorted(p.name for p in dest.iterdir()) == ["Makefile", "counter.v", "counter.xdc"]
    mk = (dest / "Makefile").read_text()
    assert "PROJECT = counter" in mk
    assert f"include {Path(__import__('os').path.relpath(tools.HDL, dest))}/openXC7.mk" in mk
    assert "module counter" in (dest / "counter.v").read_text()


def test_template_rejects_bad_names(tmp_path):
    import pytest
    with pytest.raises(ValueError):
        tools.new_project_from_template(tmp_path / "x", "my project")


def test_program_command_uses_jtagprog():
    argv, needs_env = tools.program_command(Path("/x/blinky.bit"))
    assert argv[-2].endswith("jtagprog/program.py") and not needs_env


def test_programmer_failures_are_errors():
    assert tools.classify("RuntimeError: PL not found on the JTAG chain") == "error"
    assert tools.classify("DONE stayed low: not configured") == "error"
    assert tools.classify("DONE is high: configured!") is None


def test_sim_command_uses_sim_shell_without_verilator_on_path():
    argv = tools.sim_command(["verilator", "--version"], environ={"PATH": "/usr/bin:/bin"})
    assert argv[:3] == ["nix", "develop", f"{tools.REPO}#sim"]
    assert argv[-2:] == ["verilator", "--version"]
