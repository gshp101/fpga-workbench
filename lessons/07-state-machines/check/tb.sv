// Checker for lesson 7: sends button presses to the state machine.
`timescale 1ns/1ps
module tb;
    `include "check.svh"

    logic clk = 0;
    logic [3:0] press = 0;
    wire  [3:0] led;
    wire        unlocked;

    lock_fsm dut (.clk(clk), .press(press), .led(led), .unlocked(unlocked));

    always #5 clk = ~clk;

    // The model: how far along the code we are (0-3, 4 = open).
    int got = 0;
    int code[4] = '{0, 2, 1, 3};
    string history = "";

    function automatic logic [3:0] want_led(input int g);
        return g == 4 ? 4'b1111 : 4'((1 << g) - 1);
    endfunction

    task automatic push(input int b);
        @(posedge clk); #1;
        press = 4'(1 << b);
        @(posedge clk); #1;
        press = 0;
        repeat (3) @(posedge clk);
        #1;
        history = {history, $sformatf(" BTN%0d", b)};
        if (got == 4) got = 0;
        else if (b == code[got]) got++;
        else got = 0;
        check(led == want_led(got) && unlocked == (got == 4),
              $sformatf("after pressing%s: LD3..0 should be %b and unlocked %0d, got %b and %0d",
                        history, want_led(got), got == 4, led, unlocked));
    endtask

    task automatic fresh();
        // Get back to the start: one wrong press always does it.
        push(3);
        if (got != 0) push(3);
        history = "";
    endtask

    initial begin
        repeat (3) @(posedge clk);
        #1;
        test("starts locked with all LEDs off");
        check(led == 0 && unlocked == 0, $sformatf("at power-up LD3..0 should be 0000 and unlocked 0, got %b and %0d", led, unlocked));

        test("the right code opens it, one step at a time");
        history = "";
        push(0); push(2); push(1); push(3);

        test("any press locks it again");
        push(1);

        test("a wrong press goes back to the start");
        fresh(); push(0); push(2); push(0);
        fresh(); push(0); push(1);
        fresh(); push(0); push(2); push(1); push(2);
        fresh(); push(2);

        test("then the code still works");
        fresh(); push(0); push(2); push(1); push(3);

        test("nothing happens between presses");
        repeat (50) @(posedge clk);
        #1;
        check(unlocked == 1, "the lock closed by itself while no button was pressed");

        test("random presses");
        fresh();
        for (int i = 0; i < 300; i++) begin
            if (i % 40 == 0) history = "";
            push($urandom_range(0, 3));
        end
        done();
    end

    initial begin
        #1000000;
        fail("timed out");
        done();
    end
endmodule
