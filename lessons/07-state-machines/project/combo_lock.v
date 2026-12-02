`default_nettype none

// Lesson 7: a combination lock. You write lock_fsm.v; this file connects it
// to the board.
//
//   Code: BTN0, BTN2, BTN1, BTN3.
//   LD0-LD3: how far you've got (all four lit = open)
//   LD4: red while locked, green when open
module combo_lock (
    input  wire       clk,
    input  wire [3:0] btn,
    output wire [3:0] led,
    output wire [5:0] rgb       // {LD5 b,g,r, LD4 b,g,r}
);
    wire [3:0] press;
    buttons buttons (.clk(clk), .btn(btn), .held(), .press(press));

    wire unlocked;
    lock_fsm fsm (.clk(clk), .press(press), .led(led), .unlocked(unlocked));

    // A real LED at full power is dazzling; light LD4 1/8 of the time.
    reg [2:0] dim = 0;
    always @(posedge clk)
        dim <= dim + 1'b1;
    wire on = (dim == 0);

    assign rgb = {3'b000, 1'b0, on & unlocked, on & ~unlocked};
endmodule
