# Lesson 8: PWM

**You'll learn:** pulse-width modulation, the way digital chips fake an
in-between level: switch fully on and off, faster than anything can follow,
and vary the fraction of time spent on.

## Dimming an LED with only 0 and 1

An FPGA pin is either 0 V or 3.3 V; there's no "half on". But switch an LED
on for 1 µs and off for 3 µs, over and over, and your eye (which averages
over about 20 ms) sees it at a quarter brightness. That's **PWM**:

```
duty = 64/256:   ‾‾\___________‾‾\___________‾‾\_______   (25%: dim)
duty = 192/256:  ‾‾‾‾‾‾‾‾‾‾‾\__‾‾‾‾‾‾‾‾‾‾‾\__‾‾‾‾‾‾‾‾\_   (75%: bright)
                 |<- 256 clock cycles ->|
```

The same trick drives motors, speakers, and the backlight of the laptop
screen you're reading this on.

## Building one

A free-running counter and a comparison:

```
counter:   0  1  2  3  4  5  ...  255  0  1  2  ...
duty = 3:  1  1  1  0  0  0  ...   0   1  1  1  ...      out = counter < duty
```

At 125 MHz, 256 cycles take 2 µs, so the LED switches 488,000 times a
second: much faster than any eye.

Generalise it with a `WIDTH` parameter: a WIDTH-bit counter and duty, high
for `duty` cycles out of every 2^WIDTH. The checker tests WIDTH = 8 and 4.

## Brightness isn't linear

Your eye's response to light is roughly logarithmic: duty 128 looks much
more than half as bright as 255. That's why `dimmer.v` uses the staircase
4, 16, 64, 255 for LD0-LD3, and squares the level for LD4's breathing.

## Your task

Write `pwm.v`: `out` is high for `duty` clock cycles out of every 2^WIDTH.

`dimmer.v` (already written) uses ten of your PWMs:

- **LD0-LD3**: four brightness steps
- **LD4**: breathes slowly, in a colour chosen by the switches
- **LD5**: hold BTN0, BTN1, BTN2 to mix red, green and blue

## Try it

The simulator measures each LED's brightness as the fraction of time it's
on, which is exactly what PWM controls, so the staircase shows on the
simulated board too. Then **Program** the real board and compare.
