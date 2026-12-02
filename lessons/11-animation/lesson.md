# Lesson 11: Animation

**You'll learn:** how to make the picture move: keep the state of the scene
in registers, and update it once per frame.

## Once per frame

Lesson 10's picture was a fixed function of (x, y). To animate, add state:
here, the position of a box, in two registers `box_x` and `box_y`. The
drawing logic reads them:

```verilog
wire in_box = (x >= box_x) && (x < box_x + SIZE) &&
              (y >= box_y) && (y < box_y + SIZE);
```

and some other logic changes them. When? Not every pixel clock: that's 25
million times a second, and if the box moved in the middle of a frame, the
top of it would be drawn in one place and the bottom in another
("tearing"). Update it **once per frame**, during vertical blanking, when
nothing is being drawn. `animation.v` makes the one-clock pulse:

```verilog
wire frame = (x == 0) && (y == 480);    // the first line below the picture
```

This is the same idea as a game loop's update step, run 60 times a second,
with the drawing done by the video circuit while the next update waits.

## Bouncing

Each frame the box moves `SPEED` pixels across and `SPEED` down. Two more
registers remember the direction. At an edge it stops exactly on the edge
and turns round:

```
moving right:  if box_x + SPEED >= MAX_X:  box_x = MAX_X, turn left
               else                        box_x = box_x + SPEED
moving left:   if box_x <= SPEED:          box_x = 0, turn right
               else                        box_x = box_x - SPEED
```

with `MAX_X = 640 - SIZE`, so the box never leaves the screen. y works the
same way with `MAX_Y = 480 - SIZE`.

Note the left-hand test: `box_x <= SPEED`, not `box_x - SPEED < 0`. `box_x`
is unsigned, so `box_x - SPEED` is never negative: 1 − 2 wraps around to
1023.

## Your task

Write `bouncer.v`:

- `reset` = 1: the box goes to `(START_X, START_Y)`, moving right and down.
- On each clock with `frame` = 1 and `pause` = 0, it moves as above.
- At all other times nothing changes.

The checker runs two bouncers (the defaults, and SIZE 50 with SPEED 7) for
1,800 frames with pauses and resets, and compares every position with its
own model.

## Try it

**Simulate**. The simulator shows about one frame a second, so the box
moves slowly; the real board does 60. Hold **BTN0** to pause, press
**BTN3** to start again, and turn **SW0** on for a grid that shows each
step. LD2 and LD3 show which way the box is going.
