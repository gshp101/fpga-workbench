"""Syntax highlighting for Verilog and Xilinx constraint (.xdc) files.

Qt calls `highlightBlock` once per line ("block").  Multi-line /* */ comments
are carried from one line to the next with `setCurrentBlockState`.
"""

import re

from PySide6.QtGui import QColor, QFont, QSyntaxHighlighter, QTextCharFormat


def _fmt(color, bold=False, italic=False):
    f = QTextCharFormat()
    f.setForeground(QColor(color))
    if bold:
        f.setFontWeight(QFont.Weight.Bold)
    f.setFontItalic(italic)
    return f


# One palette that reads on both light and dark window themes.
KEYWORD = _fmt("#3d7bd9", bold=True)
TYPE = _fmt("#2a9d8f", bold=True)
NUMBER = _fmt("#c77d1a")
STRING = _fmt("#4d9a3a")
COMMENT = _fmt("#8a8a8a", italic=True)
DIRECTIVE = _fmt("#b04fc4")
SYSTASK = _fmt("#b04fc4")

VERILOG_KEYWORDS = """
    module endmodule input output inout parameter localparam assign always
    always_ff always_comb always_latch initial begin end if else case casez
    casex endcase default for while repeat forever function endfunction task
    endtask generate endgenerate genvar posedge negedge or and not automatic
    signed unsigned defparam fork join disable wait
""".split()
VERILOG_TYPES = "wire reg logic integer real time tri supply0 supply1 bit byte int".split()


class _RuleHighlighter(QSyntaxHighlighter):
    rules: list = []          # (compiled regex, format)
    line_comment = None       # regex for a comment to end of line
    block_comments = False    # support /* ... */

    def highlightBlock(self, text):
        for rx, fmt in self.rules:
            for m in rx.finditer(text):
                self.setFormat(m.start(), m.end() - m.start(), fmt)

        if self.line_comment:
            m = self.line_comment.search(text)
            if m:
                self.setFormat(m.start(), len(text) - m.start(), COMMENT)

        if not self.block_comments:
            return
        # 1 = this line ends inside a /* comment
        self.setCurrentBlockState(0)
        if self.previousBlockState() == 1:
            start, search_from = 0, 0
        else:
            start = text.find("/*")
            search_from = start + 2
        while start >= 0:
            end = text.find("*/", search_from)
            if end < 0:
                self.setCurrentBlockState(1)
                length = len(text) - start
            else:
                length = end - start + 2
            self.setFormat(start, length, COMMENT)
            start = text.find("/*", start + length)
            search_from = start + 2


class VerilogHighlighter(_RuleHighlighter):
    rules = [
        (re.compile(r"\b(" + "|".join(VERILOG_KEYWORDS) + r")\b"), KEYWORD),
        (re.compile(r"\b(" + "|".join(VERILOG_TYPES) + r")\b"), TYPE),
        # 28'd0, 4'b1010, 'hFF, plain 125, 1_000
        (re.compile(r"(\b\d+)?'[sS]?[bBoOdDhH][0-9a-fA-FxXzZ_?]+|\b\d[\d_]*(\.\d+)?\b"), NUMBER),
        (re.compile(r"`\w+"), DIRECTIVE),
        (re.compile(r"\$\w+"), SYSTASK),
        (re.compile(r'"([^"\\]|\\.)*"'), STRING),
    ]
    line_comment = re.compile(r"//.*")
    block_comments = True


class XdcHighlighter(_RuleHighlighter):
    rules = [
        (re.compile(r"\b(set_property|get_ports|get_pins|get_nets|get_cells|"
                    r"create_clock|create_generated_clock|set_input_delay|"
                    r"set_output_delay|set_false_path)\b"), KEYWORD),
        (re.compile(r"-\w+"), TYPE),
        (re.compile(r"\b(PACKAGE_PIN|IOSTANDARD|LVCMOS33|LVCMOS18|TMDS_33|"
                    r"DRIVE|SLEW|PULLUP|PULLDOWN)\b"), DIRECTIVE),
        (re.compile(r"\b\d+(\.\d+)?\b"), NUMBER),
        (re.compile(r'"([^"\\]|\\.)*"'), STRING),
    ]
    line_comment = re.compile(r"(^|;)\s*#.*")


class MakeHighlighter(_RuleHighlighter):
    rules = [
        (re.compile(r"^[\w.${}()/-]+(?=\s*:)"), KEYWORD),
        (re.compile(r"^\s*[A-Z_]+\s*(?=[?:+]?=)"), TYPE),
        (re.compile(r"\$[{(][^})]+[})]"), DIRECTIVE),
        (re.compile(r"^\s*(include|ifeq|ifneq|ifdef|endif|else)\b"), KEYWORD),
    ]
    line_comment = re.compile(r"#.*")


def highlighter_for(path):
    name = path.name
    suffix = path.suffix.lower()
    if suffix in (".v", ".sv", ".vh", ".svh"):
        return VerilogHighlighter
    if suffix == ".xdc":
        return XdcHighlighter
    if name == "Makefile" or suffix == ".mk":
        return MakeHighlighter
    return None
