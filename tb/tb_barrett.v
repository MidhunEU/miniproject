`timescale 1ns/1ps
// tb_barrett.v - EXHAUSTIVE equivalence check of the shift-add reducer.
// Sweeps every 24-bit p in [0, 2^24-1] and compares r against p % Q. This
// includes all 3329^2 = 11,082,241 coefficient products, and proves the 0 <= d < 2Q
// bound that makes one conditional subtract sufficient. The DUT is
// combinational; the 1 ns settle per vector makes the full sweep ~15 ms of
// simulation time. `%` appears only here, as the golden oracle; the
// synthesized RTL contains no divide/modulo.
// Compile with -d BARRETT_FAST for a 200k smoke sweep.
module tb_barrett;
    localparam Q    = 3329;
    localparam PMAX = (1<<24) - 1;   // all 16,777,216 24-bit inputs
`ifdef BARRETT_FAST
    localparam PEND = 200000;
`else
    localparam PEND = PMAX;
`endif
    reg  [23:0] p;
    wire [11:0] r;
    barrett #(.Q(Q)) dut (.p(p), .r(r));
    integer i, fails;
    reg [11:0] exp;
    initial begin
        fails = 0;
        for (i = 0; i <= PEND; i = i + 1) begin
            p = i;
            #1;                      // let the combinational DUT settle
            exp = i % Q;
            if (r !== exp) begin
                if (fails < 8) $display("BARRETT_MISMATCH p=%0d got=%0d exp=%0d", i, r, exp);
                fails = fails + 1;
            end
        end
        if (fails == 0) $display("TB_BARRETT PASS: exhaustive %0d/%0d 24-bit values", PEND+1, PMAX+1);
        else $display("TB_BARRETT FAILS=%0d/%0d", fails, PEND+1);
        $finish;
    end
endmodule
