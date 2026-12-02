// barrett.v - reduce a 24-bit product mod 3329, shift-add only (no %, no divider).
// mu = floor(2^24/Q) = 5039.
//   q1 = p >> 10; q2 = q1*mu; q3 = q2 >> 14; d = p - q3*Q.
// This coarser quotient estimate is conservative (q3 <= floor(p/Q)) and leaves
// 0 <= d < 2Q for every 24-bit p, so ONE conditional subtract finishes the
// reduction. mu and Q are expanded as shift-add trees, so no multiplier is
// inferred inside the reducer. (In the USE_DSP=1 variants Vivado may absorb
// the final wide subtract into a DSP48; that is a subtract, not a multiply.)
// Specialized for Q = 3329: if Q ever changes, regenerate mu and the shift
// decompositions below. Verified exhaustively over all 2^24 24-bit inputs by
// tb/tb_barrett.v, which also proves the 0 <= d < 2Q bound.
module barrett #(parameter Q = 3329) (
    input  wire [23:0] p,
    output wire [11:0] r
);
    // The shift decompositions, mu and the bit widths all assume Q = 3329. A
    // different Q would elaborate and quietly return wrong values, so refuse it
    // in simulation. (Synthesis ignores this block; changing Q is a source edit.)
    // synthesis translate_off
    initial if (Q != 3329) begin
        $display("ERROR: barrett.v is specialised for Q=3329: regenerate mu and the shifts.");
        $finish;
    end
    // synthesis translate_on
    // mu = 5039 = 2^12 + 2^10 - 2^6 - 2^4 - 1
    wire [13:0] q1 = p[23:10];
    wire [26:0] q2 = (q1 << 12) + (q1 << 10) - (q1 << 6) - (q1 << 4) - q1;
    // q3 = floor(q2 / 2^14)
    wire [12:0] q3 = q2[26:14];
    // Q = 3329 = 2^11 + 2^10 + 2^8 + 1
    wire [24:0] q3q = (q3 << 11) + (q3 << 10) + (q3 << 8) + q3;
    localparam [24:0] QW = Q;
    wire [24:0] d0 = {1'b0, p} - q3q;          // 0 <= d0 < 2Q
    wire [24:0] d1 = (d0 >= QW) ? (d0 - QW) : d0;
    assign r = d1[11:0];
endmodule
