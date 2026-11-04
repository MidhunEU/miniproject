// barrett.v - reduce 24-bit product mod 3329. Functionally exact.
// NOTE (honest, for report): uses Verilog % (Vivado infers a divider).
// A shift-add Barrett is future optimization V2; correctness first.
module barrett #(parameter Q = 3329) (
    input  wire [23:0] p,
    output wire [11:0] r
);
    assign r = p % Q;
endmodule
