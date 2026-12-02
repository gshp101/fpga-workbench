// =============================================================================
// check.svh: the little test framework every lesson's checker uses
// =============================================================================
//
// A lesson's checker is a SystemVerilog testbench (check/tb.sv): a module
// with no ports that instantiates your design, wiggles its inputs and looks
// at its outputs, much like a unit test. It is never built for the FPGA:
// the IDE has it compiled (by Verilator) into a normal program and runs it.
//
// The testbench `include`s this file inside its module and then calls:
//
//     check(got == want, $sformatf("led should be %b, got %b", want, got));
//     done();            // prints the result and ends the simulation
//
// The IDE (lessons/check.py) reads the lines printed here:
//     TEST <name>                 a group of checks starts
//     FAIL <what went wrong>      (only the first few failures are printed)
//     RESULT PASS <n> checks      or   RESULT FAIL <k> of <n> checks failed
//
// In a hot loop (every pixel of a frame, say) building the message string
// for every check is slow, so test first and only call fail() when needed:
//     if (got != want) fail($sformatf(...)); else passed();
// and failed() counts a failure without printing anything.
// =============================================================================

int checks_run    = 0;
int checks_failed = 0;
localparam int MAX_PRINTED_FAILS = 8;

task automatic passed();
    checks_run++;
endtask

task automatic fail(input string what);
    checks_run++;
    checks_failed++;
    if (checks_failed <= MAX_PRINTED_FAILS)
        $display("FAIL %s", what);
    else if (checks_failed == MAX_PRINTED_FAILS + 1)
        $display("FAIL (more failures not shown)");
endtask

// A failure that isn't printed (when you've already printed enough of them).
task automatic failed();
    checks_run++;
    checks_failed++;
endtask

task automatic check(input bit ok, input string what);
    if (ok) passed(); else fail(what);
endtask

task automatic test(input string name);
    $display("TEST %s", name);
endtask

task automatic done();
    if (checks_failed == 0)
        $display("RESULT PASS %0d checks", checks_run);
    else
        $display("RESULT FAIL %0d of %0d checks failed", checks_failed, checks_run);
    $finish;
endtask

// Formatting helpers for messages.
function automatic string bin4(input logic [3:0] v);
    return $sformatf("%b", v);
endfunction

// opt(cond, " (a hint)") is the hint when cond is true and "" otherwise.
// (A plain `cond ? "..." : ""` pads the shorter string with blanks.)
function automatic string opt(input bit cond, input string text);
    if (cond) return text;
    return "";
endfunction
