// barrett.v - divider baseline (comparison only).
// This is the pre-Barrett reducer: Verilog % infers a divider in Vivado.
// It is kept so the reducer comparison in the README is reproducible.
module barrett #(parameter Q = 3329) (
    input  wire [23:0] p,
    output wire [11:0] r
);
    assign r = p % Q;
endmodule
