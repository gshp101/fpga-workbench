"""Tests for the board simulator.

The first group needs nothing but Python. The second builds real designs
with Verilator and is skipped where verilator isn't on PATH (run pytest
inside `nix develop` at the repository root, which has it)."""

import shutil
import struct
import sys
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(REPO))

from boardsim import board, build, vcd  # noqa: E402
from boardsim.protocol import Frame, MessageReader, Status, Text, format_time  # noqa: E402

HDL = REPO / "hdl"


# ---- no Verilator needed ----------------------------------------------------------

def test_parse_xdc_both_styles():
    text = """
# a comment with set_property PACKAGE_PIN X1 [get_ports nope]
set_property PACKAGE_PIN H16 [get_ports clk]
set_property PACKAGE_PIN R14 [get_ports {led[0]}]
set_property -dict { PACKAGE_PIN D19   IOSTANDARD LVCMOS33 } [get_ports { btn[0] }];
set_property IOSTANDARD LVCMOS33 [get_ports clk]
"""
    assert build.parse_xdc(text) == {"clk": "H16", "led[0]": "R14", "btn[0]": "D19"}


def test_split_port():
    assert build.split_port("led[3]") == ("led", 3)
    assert build.split_port("clk") == ("clk", None)


def test_module_ports():
    src = """
// module blinky (input wire nope);
module blinky #(parameter N = 3) (
    input  wire       clk,   // the clock
    output wire [3:0] led, output reg x
);
endmodule
"""
    assert build.module_ports(src, "blinky") == ["clk", "led", "x"]
    assert build.module_ports(src, "other") is None


def test_load_project_reads_the_makefile():
    p = build.load_project(HDL / "hdmi-colorbars-pynq-z2")
    assert p.top == "hdmi_colorbars"
    assert [s.name for s in p.sources] == ["hdmi_colorbars.v", "hdmi_clocks.v", "video_timing.v",
                                           "tmds_encoder.v", "tmds_serializer.v"]
    assert p.xdc.name == "hdmi_colorbars.xdc"


def test_blinky_wrapper():
    w = build.make_wrapper(build.load_project(HDL / "blinky-pynq-z2"))
    v = w.verilog
    assert "assign clk = bs_clk125;" in v
    assert "assign bs_led[2] = led[2];" in v
    assert "assign bs_has_clock = 1'b1;" in v
    assert "assign bs_hdmi_clk = 1'b0;" in v          # nothing drives HDMI
    assert "blinky dut (" in v and ".led(led)" in v
    assert w.warnings == []
    assert w.used["LD0"] == "led[0]"


def test_wrapper_warns_about_unknown_pins_and_ports(tmp_path):
    (tmp_path / "t.v").write_text("module t(input wire [1:0] sw, output wire led);\n"
                                  "assign led = sw[0]; endmodule\n")
    (tmp_path / "t.xdc").write_text(
        "set_property PACKAGE_PIN M20 [get_ports {sw[0]}]\n"
        "set_property PACKAGE_PIN Y99 [get_ports {sw[1]}]\n"
        "set_property PACKAGE_PIN R14 [get_ports led]\n"
        "set_property PACKAGE_PIN P14 [get_ports gone]\n")
    w = build.make_wrapper(build.load_project(tmp_path))
    assert "assign sw[0] = bs_sw[0];" in w.verilog
    assert "assign bs_led[0] = led;" in w.verilog
    assert "assign bs_has_clock = 1'b0;" in w.verilog
    assert any("Y99" in m for m in w.warnings)
    assert any("gone" in m for m in w.warnings)
    assert ".gone(" not in w.verilog


def test_message_reader_handles_split_messages():
    def msg(kind, body):
        return kind.encode() + struct.pack("<I", len(body)) + body
    data = (msg("S", struct.pack("<QB", 1234, 2) + bytes([255, 0]))
            + msg("M", b"hello")
            + msg("F", struct.pack("<HHQ", 2, 1, 99) + bytes(range(6))))
    r = MessageReader()
    out = []
    for i in range(0, len(data), 3):                  # dribble it in 3 bytes at a time
        out += r.feed(data[i:i + 3])
    assert out[0] == Status(1234, [1.0, 0.0])
    assert out[1] == Text("hello")
    assert out[2] == Frame(2, 1, 99, bytes(range(6)))


def test_format_time():
    assert format_time(1_500_000_000_000) == "1.5 s"
    assert format_time(40_000) == "40 ns"


def test_vcd(tmp_path):
    f = tmp_path / "w.vcd"
    f.write_text("""$timescale 1ns $end
$scope module TOP $end
$scope module dut $end
$var wire 1 ! clk $end
$var wire 4 " led [3:0] $end
$upscope $end
$upscope $end
$enddefinitions $end
#0
$dumpvars
0!
b0000 "
$end
#5
1!
#10
0!
b0011 "
""")
    w = vcd.load(f)
    assert [s.path for s in w.signals] == ["TOP.dut.clk", "TOP.dut.led"]
    assert w.end_time == 10_000                       # ps
    assert w.value_at("!", 7_000) == "1"
    assert vcd.format_value(w.value_at('"', 10_000), 4) == "3"


def test_board_ports_cover_every_pin():
    for pin, bp in board.PINS.items():
        assert bp.signal is None or bp.signal in board.BOARD_PORTS, pin


# ---- real simulations ---------------------------------------------------------------

needs_verilator = pytest.mark.skipif(shutil.which("verilator") is None,
                                     reason="verilator not on PATH (use nix develop)")


def copy_project(src: Path, dest: Path):
    """Simulate a copy, so the test doesn't leave sim_build/ in the repository."""
    shutil.copytree(src, dest, ignore=shutil.ignore_patterns("sim_build", "*.bit", "*.vcd"))
    return dest


@needs_verilator
def test_buttons_and_switches_drive_leds(tmp_path):
    from boardsim.__main__ import build_sim, run
    (tmp_path / "io.v").write_text(
        "module io(input wire [3:0] btn, input wire [1:0] sw, output wire [3:0] led,\n"
        "          output wire led5_b);\n"
        "  assign led = btn ^ {2'b00, sw};\n"
        "  assign led5_b = sw[1];\n"
        "endmodule\n")
    (tmp_path / "io.xdc").write_text("".join(
        f"set_property PACKAGE_PIN {pin} [get_ports {{{port}}}]\n" for pin, port in [
            ("D19", "btn[0]"), ("D20", "btn[1]"), ("L20", "btn[2]"), ("L19", "btn[3]"),
            ("M20", "sw[0]"), ("M19", "sw[1]"),
            ("R14", "led[0]"), ("P14", "led[1]"), ("N16", "led[2]"), ("M14", "led[3]"),
            ("G14", "led5_b")]))
    project = build.load_project(tmp_path)
    assert build_sim(project, quiet=True)
    last = None
    for m in run(project, ms=200, inputs=["btn 2 1", "sw 1 1"]):
        if isinstance(m, Status):
            last = m
    on = [round(b) for b in last.leds]
    # btn = 0100, sw = 10  ->  led = 0110; LD5 blue follows sw[1]
    assert on[:4] == [0, 1, 1, 0]
    assert on[board.LED_NAMES.index("LD5 blue")] == 1


@needs_verilator
def test_blinky_counts(tmp_path):
    from boardsim.__main__ import build_sim, run
    project = build.load_project(copy_project(HDL / "blinky-pynq-z2", tmp_path / "blinky"))
    assert build_sim(project, quiet=True)
    statuses = [m for m in run(project, ms=300) if isinstance(m, Status)]
    # led = count[27:24]: count[24] flips every 2^24 clocks = 134 ms, so
    # by 300 ms LD0 has been on (134..268 ms) and LD1 has come on.
    assert max(s.leds[0] for s in statuses) > 0.9
    assert statuses[-1].leds[1] > 0.9


@needs_verilator
def test_hdmi_colour_bars(tmp_path):
    from boardsim.__main__ import build_sim, run
    project = build.load_project(copy_project(HDL / "hdmi-colorbars-pynq-z2", tmp_path / "bars"))
    assert build_sim(project, quiet=True)
    frames = [m for m in run(project, frames=1) if isinstance(m, Frame)]
    f = frames[0]
    assert (f.width, f.height) == (640, 480)

    def px(x, y):
        i = (y * f.width + x) * 3
        return f.rgb[i:i + 3].hex()

    # border, then the eight bars in the middle of each, then the grey ramp
    assert px(0, 100) == px(320, 0) == "ffffff"
    bars = [px(40 + 80 * i, 100) for i in range(8)]
    assert bars == ["ffffff", "ffff00", "00ffff", "00ff00", "ff00ff", "ff0000", "0000ff", "000000"]
    assert px(5, 400) < px(320, 400) < px(630, 400)
