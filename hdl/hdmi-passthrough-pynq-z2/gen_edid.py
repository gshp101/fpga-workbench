"""Prints the EDID table for edid_rom.v:  python3 gen_edid.py

Change a value here (for example the monitor name), run it, and paste the
output over the table in edid_rom.v. It works out the checksum for you.
"""

NAME = b"FPGA PASSTHRU"          # at most 13 characters; the Pi can show this

# 640x480 at 60 Hz, the numbers from video_timing.v
CLOCK_10KHZ = 2518               # 25.175 MHz, rounded to the 10 kHz EDID can express
H, H_FRONT, H_SYNC, H_BLANK = 640, 16, 96, 160
V, V_FRONT, V_SYNC, V_BLANK = 480, 10, 2, 45

assert len(NAME) <= 13
timing = bytes([
    CLOCK_10KHZ & 255, CLOCK_10KHZ >> 8,
    H & 255, H_BLANK & 255, (H >> 8) << 4 | H_BLANK >> 8,
    V & 255, V_BLANK & 255, (V >> 8) << 4 | V_BLANK >> 8,
    H_FRONT, H_SYNC, V_FRONT << 4 | V_SYNC, 0,
    0, 0, 0, 0, 0,               # physical size and border: not given
    0x18,                        # separate sync wires, both pulses negative
])
name = bytes([0, 0, 0, 0xFC, 0]) + NAME + (b"\n" + b" " * 12)[:13 - len(NAME)]
limits = bytes([0, 0, 0, 0xFD, 0, 59, 61, 31, 32, 3, 0]) + b"\n      "   # 59-61 Hz, 31-32 kHz, <= 30 MHz
unused = bytes([0, 0, 0, 0x10, 0]) + bytes(13)

edid = (bytes([0, 255, 255, 255, 255, 255, 255, 0])      # fixed header
        + bytes([0x1A, 0x07, 1, 0, 0, 0, 0, 0, 1, 36])   # maker "FPG", product 1, made in 1990+36
        + bytes([1, 3])                                  # EDID version 1.3
        + bytes([0x81, 0, 0, 0x78, 0x0E])                # digital (DVI), gamma 2.2, sRGB, first timing is the preferred one
        + bytes([0xEE, 0x91, 0xA3, 0x54, 0x4C, 0x99, 0x26, 0x0F, 0x50, 0x54])   # sRGB colours
        + bytes([0x20, 0, 0])                            # also in the short list: 640x480 at 60 Hz
        + bytes([1, 1]) * 8                              # no other standard timings
        + timing + name + limits + unused
        + bytes([0]))                                    # no extension block
edid += bytes([-sum(edid) & 255])                        # all 128 bytes add up to 0
assert len(edid) == 128

for row in range(0, 128, 16):
    print("        128'h" + "_".join(edid[row + i:row + i + 4].hex().upper() for i in range(0, 16, 4))
          + ("," if row < 112 else ""))
