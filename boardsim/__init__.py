"""boardsim: a virtual PYNQ-Z2 for designs in this repository.

Verilator compiles your Verilog into a fast C++ program; the harness around
it plays the board: it makes the 125 MHz clock, presses buttons and flips
switches when told, measures how bright each LED is, and decodes the HDMI
OUT pins into pictures like a monitor would.

    build.py           project folder -> wrapper Verilog + Verilator command
    board.py           which FPGA pin is which LED, button, switch, HDMI pair
    protocol.py        the messages the running simulator sends
    harness/           the C++ main() that runs the design
    models/            simulation models of Xilinx primitives (PLL, OSERDES...)
    __main__.py        command line: python -m boardsim <project>

The IDE uses all of this for its Simulate button; see README.md here.
"""
